import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _media = MethodChannel('vanta/media');

class Editor extends StatefulWidget {
  const Editor(this.path, {super.key});
  final String path;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final Map<String, dynamic> project =
      jsonDecode(File(widget.path).readAsStringSync()) as Map<String, dynamic>;
  List get assets => project['assets'] as List;
  Map? selected;
  bool busy = false;

  void save() {
    final temp = File('${widget.path}.tmp')
      ..writeAsStringSync(jsonEncode(project), flush: true);
    temp.renameSync(widget.path);
  }

  void say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> import(String type) async {
    setState(() => busy = true);
    try {
      final item = await _media.invokeMapMethod<String, dynamic>('pick', type);
      if (item != null && mounted) {
        assets.add(item);
        selected = item;
        save();
      }
    } catch (e) {
      if (mounted) say('Import failed: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  void remove(Map a) {
    for (final key in ['path', 'thumb']) {
      final p = a[key] as String?;
      if (p != null && File(p).existsSync()) File(p).deleteSync();
    }
    setState(() {
      assets.remove(a);
      if (identical(selected, a)) selected = null;
    });
    save();
  }

  Widget picture(Map a, BoxFit fit, int cacheWidth) {
    if (!File(a['path']).existsSync()) {
      return const Center(child: Text('File missing'));
    }
    final shown = a['type'] == 'image' ? a['path'] : a['thumb'];
    if (shown == null) {
      return Icon(a['type'] == 'audio' ? Icons.audiotrack : Icons.movie,
          size: 40);
    }
    return Image.file(File(shown),
        fit: fit,
        cacheWidth: cacheWidth,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${project['name']}')),
        body: Column(children: [
          Expanded(
              child: Container(
                  color: Colors.black,
                  width: double.infinity,
                  child: selected == null
                      ? const Center(child: Text('Select an asset to view it'))
                      : picture(selected!, BoxFit.contain, 1080))),
          if (busy) const LinearProgressIndicator(),
          SizedBox(
              height: 140,
              child: assets.isEmpty
                  ? const Center(child: Text('No media yet'))
                  : ListView(scrollDirection: Axis.horizontal, children: [
                      for (final a in assets.cast<Map>())
                        SizedBox(
                            width: 120,
                            child: InkWell(
                                onTap: () => setState(() => selected = a),
                                onLongPress: () => remove(a),
                                child: Column(children: [
                                  Expanded(
                                      child: picture(a, BoxFit.cover, 240)),
                                  Text('${a['name']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  if ((a['ms'] ?? 0) > 0)
                                    Text(
                                        '${(a['ms'] / 1000).toStringAsFixed(1)} s'),
                                ])))
                    ])),
          SafeArea(
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                for (final t in ['video', 'image', 'audio'])
                  FilledButton.tonal(
                      onPressed: busy ? null : () => import(t),
                      child: Text('+ $t'))
              ])),
        ]),
      );
}
