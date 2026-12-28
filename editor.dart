import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

const _media = MethodChannel('vanta/media');
// property: (default, min, max)
const _props = <String, (double, double, double)>{
  'x': (0, -2000, 2000), 'y': (0, -2000, 2000),
  'scaleX': (1, 0.05, 5), 'scaleY': (1, 0.05, 5),
  'rotation': (0, -360, 360), 'anchorX': (0, -1000, 1000),
  'anchorY': (0, -1000, 1000), 'opacity': (1, 0, 1), 'blur': (0, 0, 50),
};
const _eases = [Curves.linear, Curves.easeIn, Curves.easeOut, Curves.easeInOut];
const _easeNames = ['Linear', 'Ease in', 'Ease out', 'Ease in-out', 'Hold'];

// Limits for typed values; sliders cover a smaller everyday range.
double limit(String n, double v) => switch (n) {
      'opacity' => v.clamp(0.0, 1.0),
      'blur' => v.clamp(0.0, 50.0),
      'scaleX' || 'scaleY' => v.clamp(0.01, 100.0),
      _ => v.clamp(-100000.0, 100000.0),
    };

/// A property is a number, or a list of [frame, value, ease] keyframes.
double valueAt(dynamic p, int f) {
  if (p is num) return p.toDouble();
  final keys = p as List;
  if (f <= keys.first[0]) return (keys.first[1] as num).toDouble();
  for (var i = 1; i < keys.length; i++) {
    final a = keys[i - 1], b = keys[i];
    if (f <= b[0]) {
      if (a[2] == 4 && f < b[0]) return (a[1] as num).toDouble();
      final t = _eases[a[2] == 4 ? 0 : a[2] as int].transform((f - a[0]) / (b[0] - a[0]));
      return a[1] + (b[1] - a[1]) * t;
    }
  }
  return (keys.last[1] as num).toDouble();
}

class Editor extends StatefulWidget {
  const Editor(this.path, {super.key});
  final String path;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> with SingleTickerProviderStateMixin {
  late final Map<String, dynamic> project =
      jsonDecode(File(widget.path).readAsStringSync()) as Map<String, dynamic>;
  late final Ticker ticker;
  final undo = <String>[], redo = <String>[];
  int frame = 0, playFrom = 0;
  int? sel;
  String prop = 'x';
  double zoom = 3, drag = 0, baseSx = 1, baseSy = 1, baseRot = 0;
  Offset last = Offset.zero;
  bool busy = false, linked = true;
  double? copied;

  List get assets => project['assets'] as List;
  List get layers => project['compositions'][0]['layers'] as List;
  int get fps => (project['fps'][0] / project['fps'][1]).round();
  int get length => layers.fold(0, (m, l) => max(m, l['start'] + l['dur'] as int));
  Map? get layer => sel != null && sel! < layers.length ? layers[sel!] : null;
  Map? get editable => layer == null || layer!['locked'] == true ? null : layer;
  int get local => frame - (layer?['start'] ?? 0) as int;
  bool get inside => layer != null && local >= 0 && local < layer!['dur'];

  @override
  void initState() {
    super.initState();
    final comps = project['compositions'] as List;
    if (comps.isEmpty) comps.add(<String, dynamic>{'layers': []});
    for (final l in layers) {
      for (final e in _props.entries) {
        (l['props'] as Map).putIfAbsent(e.key, () => e.value.$1);
      }
    }
    ticker = createTicker((elapsed) {
      final f = playFrom + elapsed.inMicroseconds * fps ~/ 1000000;
      if (f >= length) ticker.stop();
      setState(() => frame = min(f, length));
    });
  }

  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }

  void save() {
    final temp = File('${widget.path}.tmp')
      ..writeAsStringSync(jsonEncode(project), flush: true);
    temp.renameSync(widget.path);
  }

  void checkpoint() {
    undo.add(jsonEncode(layers));
    if (undo.length > 50) undo.removeAt(0);
    redo.clear();
  }

  void edit(VoidCallback change) {
    checkpoint();
    setState(change);
    save();
  }

  void step(List<String> from, List<String> to) {
    to.add(jsonEncode(layers));
    setState(() {
      project['compositions'][0]['layers'] = jsonDecode(from.removeLast());
      sel = null;
    });
    save();
  }

  // Writes a value: updates/adds a keyframe if animated, else sets the constant.
  void put(String name, double v) {
    final l = layer!;
    v = limit(name, v);
    final p = l['props'][name];
    if (p is! List) {
      l['props'][name] = v;
      return;
    }
    final i = p.indexWhere((k) => k[0] == local);
    if (i >= 0) {
      p[i][1] = v;
    } else {
      p.add([local, v, 0]);
      p.sort((a, b) => (a[0] as int).compareTo(b[0] as int));
    }
  }

  // Call inside edit(), or after checkpoint().
  void change(String name, double v) {
    v = limit(name, v);
    final other = name == 'scaleX'
        ? 'scaleY'
        : name == 'scaleY'
            ? 'scaleX'
            : null;
    if (linked && other != null) {
      final ratio = v / valueAt(layer!['props'][name], local);
      put(other, valueAt(layer!['props'][other], local) * ratio);
    }
    final anchor = name == 'anchorX' || name == 'anchorY';
    if (anchor && layer!['props'][name] is! List) {
      // Shift position so that moving the pivot does not move the picture.
      double at(String n) => valueAt(layer!['props'][n], local);
      final d = v - at(name);
      final dx = name == 'anchorX' ? d : 0.0, dy = name == 'anchorY' ? d : 0.0;
      final r = at('rotation') * pi / 180;
      final sx = dx * at('scaleX'), sy = dy * at('scaleY');
      shift('x', sx * cos(r) - sy * sin(r) - dx);
      shift('y', sx * sin(r) + sy * cos(r) - dy);
    }
    put(name, v);
  }

  void shift(String name, double by) {
    final p = layer!['props'][name];
    if (p is List) {
      for (final k in p) {
        k[1] += by;
      }
    } else {
      layer!['props'][name] = p + by;
    }
  }

  void jump(int direction) {
    final p = layer!['props'][prop];
    if (p is! List) return;
    final times = [for (final k in p) layer!['start'] + k[0] as int];
    final found = direction > 0
        ? times.where((t) => t > frame)
        : times.reversed.where((t) => t < frame);
    if (found.isNotEmpty) setState(() => frame = max(0, found.first));
  }

  Future<void> typeValue() async {
    var text = '';
    final entered = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(prop),
              content: TextField(
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                      signed: true, decimal: true),
                  onChanged: (t) => text = t),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, text),
                    child: const Text('Set'))
              ],
            ));
    final v = double.tryParse(entered ?? '');
    if (v != null && v.isFinite && mounted) edit(() => change(prop, v));
  }

  void toggleKey() => edit(() {
        final p = layer!['props'][prop];
        final v = valueAt(p, local);
        if (p is! List) {
          layer!['props'][prop] = [[local, v, 0]];
        } else if (p.any((k) => k[0] == local)) {
          p.removeWhere((k) => k[0] == local);
          if (p.isEmpty) layer!['props'][prop] = v;
        } else {
          put(prop, v);
        }
      });

  void split() => edit(() {
        final l = layer!, at = local;
        final right = jsonDecode(jsonEncode(l));
        right['start'] = frame;
        right['dur'] = l['dur'] - at;
        for (final p in (right['props'] as Map).values) {
          if (p is List) {
            for (final k in p) {
              k[0] -= at;
            }
          }
        }
        l['dur'] = at;
        layers.insert(sel! + 1, right);
      });

  void trimStart() => edit(() {
        final l = layer!, cut = local;
        l['start'] = frame;
        l['dur'] -= cut;
        for (final p in (l['props'] as Map).values) {
          if (p is List) {
            for (final k in p) {
              k[0] -= cut;
            }
          }
        }
      });

  void move(int by) {
    final to = sel! + by;
    if (to < 0 || to >= layers.length) return;
    edit(() {
      final l = layers.removeAt(sel!);
      layers.insert(to, l);
      sel = to;
    });
  }

  Future<void> import(String type) async {
    setState(() => busy = true);
    try {
      final item = await _media.invokeMapMethod<String, dynamic>('pick', type);
      if (item != null && mounted) {
        assets.add(item);
        save();
      }
    } catch (e) {
      if (mounted) say('Import failed: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  void say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  void addLayer(Map a) {
    if (a['type'] != 'image') {
      say('Video and audio layers are not built yet');
      return;
    }
    edit(() {
      layers.add(<String, dynamic>{
        'path': a['path'], 'name': a['name'], 'start': frame, 'dur': fps * 5,
        'props': <String, dynamic>{for (final e in _props.entries) e.key: e.value.$1},
      });
      sel = layers.length - 1;
    });
  }

  void removeAsset(Map a) {
    for (final key in ['path', 'thumb']) {
      final p = a[key] as String?;
      if (p != null && File(p).existsSync()) File(p).deleteSync();
    }
    setState(() {
      assets.remove(a);
      layers.removeWhere((l) => l['path'] == a['path']);
      sel = null;
      undo.clear();
      redo.clear();
    });
    save();
  }

  Widget drawn(Map l) {
    final f = frame - l['start'] as int;
    double v(String n) => valueAt(l['props'][n], f);
    Widget w = Image.file(File(l['path']),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Center(child: Text('File missing')));
    if (v('blur') > 0) {
      w = ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: v('blur'), sigmaY: v('blur')),
          child: w);
    }
    return Positioned.fill(
        child: Opacity(
            opacity: v('opacity').clamp(0, 1),
            child: Transform.translate(
                offset: Offset(v('x'), v('y')),
                child: Transform.rotate(
                    angle: v('rotation') * pi / 180,
                    origin: Offset(v('anchorX'), v('anchorY')),
                    child: Transform.scale(
                        scaleX: v('scaleX'),
                        scaleY: v('scaleY'),
                        origin: Offset(v('anchorX'), v('anchorY')),
                        child: w)))));
  }

  Widget preview() => Container(
      color: const Color(0xff222222),
      alignment: Alignment.center,
      child: FittedBox(
          child: GestureDetector(
              onScaleStart: (d) {
                if (editable == null || !inside) return;
                checkpoint();
                last = d.localFocalPoint;
                baseSx = valueAt(layer!['props']['scaleX'], local);
                baseSy = valueAt(layer!['props']['scaleY'], local);
                baseRot = valueAt(layer!['props']['rotation'], local);
              },
              onScaleUpdate: (d) {
                if (editable == null || !inside) return;
                final move = d.localFocalPoint - last;
                last = d.localFocalPoint;
                setState(() {
                  put('x', valueAt(layer!['props']['x'], local) + move.dx);
                  put('y', valueAt(layer!['props']['y'], local) + move.dy);
                  if (d.pointerCount > 1) {
                    put('scaleX', baseSx * d.scale);
                    put('scaleY', baseSy * d.scale);
                    put('rotation', baseRot + d.rotation * 180 / pi);
                  }
                });
              },
              onScaleEnd: (_) => save(),
              child: ClipRect(child: Container(
                  width: (project['width'] as num).toDouble(),
                  height: (project['height'] as num).toDouble(),
                  color: Colors.black,
                  child: Stack(children: [
                    for (final l in layers)
                      if (l['hidden'] != true &&
                          frame >= l['start'] &&
                          frame < l['start'] + l['dur'])
                        drawn(l)
                  ]))))));

  Widget clip(int i) {
    final l = layers[i] as Map;
    return SizedBox(
        height: 34,
        child: Stack(children: [
          Positioned(
              left: l['start'] * zoom,
              width: l['dur'] * zoom,
              top: 2,
              bottom: 2,
              child: GestureDetector(
                  onTap: () => setState(() => sel = i),
                  onHorizontalDragStart: sel != i || l['locked'] == true
                      ? null
                      : (_) {
                          checkpoint();
                          drag = (l['start'] as int).toDouble();
                        },
                  onHorizontalDragUpdate: sel != i || l['locked'] == true
                      ? null
                      : (d) => setState(() {
                            drag += d.delta.dx / zoom;
                            l['start'] = max(0, drag.round());
                          }),
                  onHorizontalDragEnd: (_) => save(),
                  child: Container(
                      clipBehavior: Clip.hardEdge,
                      decoration: BoxDecoration(
                          color: sel == i ? Colors.deepPurple : Colors.blueGrey,
                          borderRadius: BorderRadius.circular(4)),
                      child: Stack(children: [
                        Text(' ${l['name']}', maxLines: 1),
                        for (final p in (l['props'] as Map).values)
                          if (p is List)
                            for (final k in p)
                              Positioned(
                                  left: k[0] * zoom - 5,
                                  bottom: 0,
                                  child: const Text('◆',
                                      style: TextStyle(
                                          fontSize: 10, color: Colors.amber))),
                      ]))))
        ]));
  }

  Widget timeline() {
    void scrub(double dx) {
      ticker.stop();
      setState(() => frame = max(0, (dx / zoom).round()));
    }

    return SingleChildScrollView(
        child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
                width: (length + fps * 5) * zoom,
                child: Column(children: [
                  GestureDetector(
                      onTapDown: (d) => scrub(d.localPosition.dx),
                      onHorizontalDragUpdate: (d) => scrub(d.localPosition.dx),
                      child: Container(
                          height: 24,
                          color: Colors.white12,
                          child: Stack(children: [
                            for (var s = 0; s <= length ~/ fps + 4; s++)
                              Positioned(
                                  left: s * fps * zoom, child: Text('${s}s')),
                            Positioned(
                                left: frame * zoom - 2,
                                top: 0,
                                bottom: 0,
                                width: 4,
                                child: const ColoredBox(color: Colors.red)),
                          ]))),
                  for (var i = layers.length - 1; i >= 0; i--) clip(i),
                ]))));
  }

  Widget button(IconData icon, String tip, VoidCallback? tap) =>
      IconButton(icon: Icon(icon), tooltip: tip, onPressed: tap);

  Widget inspector() {
    final l = layer!;
    final p = l['props'][prop];
    final v = valueAt(p, local);
    final r = _props[prop]!;
    final can = editable != null && inside;
    final keyed = p is List && p.any((k) => k[0] == local);
    final before = p is List ? p.where((k) => k[0] <= local).toList() : [];
    return Column(children: [
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            button(Icons.content_cut, 'Split', can && local > 0 ? split : null),
            button(Icons.first_page, 'Trim start to playhead',
                can && local > 0 ? trimStart : null),
            button(Icons.last_page, 'Trim end to playhead',
                can && local > 0 ? () => edit(() => l['dur'] = local) : null),
            button(Icons.copy, 'Duplicate', () => edit(() {
                  layers.insert(sel! + 1, jsonDecode(jsonEncode(l)));
                  sel = sel! + 1;
                })),
            button(Icons.arrow_upward, 'Bring forward', () => move(1)),
            button(Icons.arrow_downward, 'Send back', () => move(-1)),
            button(l['hidden'] == true ? Icons.visibility_off : Icons.visibility,
                'Hide', () => edit(() => l['hidden'] = l['hidden'] != true)),
            button(l['locked'] == true ? Icons.lock : Icons.lock_open, 'Lock',
                () => edit(() => l['locked'] = l['locked'] != true)),
            button(Icons.delete, 'Delete', editable == null ? null : () => edit(() {
                  layers.removeAt(sel!);
                  sel = null;
                })),
          ])),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final n in _props.keys)
              ChoiceChip(
                  label: Text(l['props'][n] is List ? '$n ◆' : n),
                  selected: prop == n,
                  onSelected: (_) => setState(() => prop = n))
          ])),
      Row(children: [
        button(keyed ? Icons.diamond : Icons.diamond_outlined, 'Keyframe',
            can ? toggleKey : null),
        Expanded(
            child: Slider(
                min: r.$2,
                max: r.$3,
                value: v.clamp(r.$2, r.$3).toDouble(),
                onChangeStart: can ? (_) => checkpoint() : null,
                onChanged: can ? (n) => setState(() => change(prop, n)) : null,
                onChangeEnd: can ? (_) => save() : null)),
        TextButton(
            onPressed: can ? typeValue : null,
            child: Text(v.toStringAsFixed(2))),
      ]),
      SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            button(Icons.skip_previous, 'Previous keyframe',
                p is List ? () => jump(-1) : null),
            button(Icons.skip_next, 'Next keyframe',
                p is List ? () => jump(1) : null),
            button(Icons.restart_alt, 'Reset value',
                can ? () => edit(() => change(prop, r.$1)) : null),
            button(Icons.content_copy, 'Copy value',
                () => setState(() => copied = v)),
            button(Icons.content_paste, 'Paste value',
                can && copied != null
                    ? () => edit(() => change(prop, copied!))
                    : null),
            button(Icons.delete_sweep, 'Remove all keyframes',
                p is List && editable != null
                    ? () => edit(() => l['props'][prop] = v)
                    : null),
            FilterChip(
                label: const Text('Link scale'),
                selected: linked,
                onSelected: (on) => setState(() => linked = on)),
          ])),
      if (before.isNotEmpty)
        DropdownButton<int>(
            value: before.last[2] as int,
            items: [
              for (var i = 0; i < 5; i++)
                DropdownMenuItem(value: i, child: Text(_easeNames[i]))
            ],
            onChanged: editable == null
                ? null
                : (e) => edit(() => before.last[2] = e)),
    ]);
  }

  Widget mediaBar() => SizedBox(
      height: 64,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (final t in ['video', 'image', 'audio'])
          TextButton(
              onPressed: busy ? null : () => import(t), child: Text('+ $t')),
        for (final a in assets.cast<Map>())
          InkWell(
              onTap: () => addLayer(a),
              onLongPress: () => removeAsset(a),
              child: SizedBox(
                  width: 64,
                  child: a['type'] == 'audio'
                      ? const Icon(Icons.audiotrack)
                      : Image.file(File(a['thumb'] ?? a['path']),
                          cacheWidth: 128,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.broken_image)))),
      ]));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${project['name']}'), actions: [
          button(Icons.undo, 'Undo',
              undo.isEmpty ? null : () => step(undo, redo)),
          button(Icons.redo, 'Redo',
              redo.isEmpty ? null : () => step(redo, undo)),
        ]),
        body: SafeArea(
            child: Column(children: [
          Expanded(flex: 4, child: preview()),
          Row(children: [
            button(ticker.isActive ? Icons.pause : Icons.play_arrow, 'Play', () {
              setState(() {
                if (ticker.isActive) {
                  ticker.stop();
                } else {
                  playFrom = frame >= length ? 0 : frame;
                  ticker.start();
                }
              });
            }),
            Text('${(frame / fps).toStringAsFixed(2)} s'),
            const Spacer(),
            button(Icons.zoom_out, 'Zoom out',
                () => setState(() => zoom = max(0.5, zoom / 1.5))),
            button(Icons.zoom_in, 'Zoom in',
                () => setState(() => zoom = min(20, zoom * 1.5))),
          ]),
          if (busy) const LinearProgressIndicator(),
          Expanded(flex: 3, child: timeline()),
          if (layer != null) inspector(),
          mediaBar(),
        ])),
      );
}
