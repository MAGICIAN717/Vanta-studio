import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'vanta_engine.dart';
import 'editor.dart';

void main() => runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: const Home()));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  static const sizes = {
    'Portrait 1080×1920': (1080, 1920),
    'Landscape 1920×1080': (1920, 1080),
    'Square 1080×1080': (1080, 1080),
  };
  List<Map<String, dynamic>> projects = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final dir = await getApplicationDocumentsDirectory();
    final found = <Map<String, dynamic>>[];
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.vanta')) continue;
      try {
        found.add({
          ...jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
          '_path': f.path
        });
      } catch (_) {/* skip damaged files */}
    }
    if (mounted) setState(() => projects = found);
  }

  Future<void> create(String size) async {
    var typed = '';
    final name = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
              title: const Text('Project name'),
              content: TextField(autofocus: true, onChanged: (v) => typed = v),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, typed.trim()),
                    child: const Text('Create'))
              ],
            ));
    if (name == null || name.isEmpty) return;
    final dir = await getApplicationDocumentsDirectory();
    final (w, h) = sizes[size]!;
    final path = '${dir.path}/${DateTime.now().millisecondsSinceEpoch}.vanta';
    final code = createProject(path, name, width: w, height: h);
    if (code != 0 && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save (error $code)')));
    }
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Vanta Studio'), actions: [
          PopupMenuButton<String>(
              icon: const Icon(Icons.add),
              onSelected: create,
              itemBuilder: (_) => [
                    for (final s in sizes.keys)
                      PopupMenuItem(value: s, child: Text(s))
                  ])
        ]),
        body: projects.isEmpty
            ? const Center(child: Text('Tap + to create a project'))
            : ListView(children: [
                for (final p in projects)
                  ListTile(
                      title: Text('${p['name']}'),
                      subtitle: Text('${p['width']}×${p['height']}'),
                      onTap: () async {
                        await Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => Editor(p['_path'] as String)));
                        await load();
                      })
              ]),
      );
}
