import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'api/navtool_api.dart';
import 'config.dart';
import 'map_model.dart';
import 'ui/common.dart';

enum Tool { view, addNode, link, direction, delete }

const _toolInfo = {
  Tool.view: (Icons.pan_tool_alt_outlined, '浏览', '单指拖动，双指缩放'),
  Tool.addNode: (Icons.add_location_alt_outlined, '加点', '点空白处添加路网点'),
  Tool.link: (Icons.timeline, '连线', '依次点两个点，连成直线'),
  Tool.direction: (Icons.swap_horiz, '方向', '点连线切换单向/双向，长按反转方向'),
  Tool.delete: (Icons.delete_outline, '删除', '点路网点或连线将其删除'),
};

class MapEditorPage extends StatefulWidget {
  const MapEditorPage({super.key});
  @override
  State<MapEditorPage> createState() => _MapEditorPageState();
}

class _MapEditorPageState extends State<MapEditorPage> {
  MapBundle? map;
  Tool tool = Tool.view;
  int? linkFrom;
  final undo = <String>[];
  final tc = TransformationController();
  bool fitted = false;

  /// 当前地图对应的机器人场景名（null = 本地/演示地图）
  String? robotScene;
  bool dirty = false;
  String? pendingPngB64;
  String? pendingYaml;
  bool busy = false;

  NavToolApi get api => NavToolApi(AppConfig.instance.navtoolBase);

  @override
  void initState() {
    super.initState();
    // 不默认加载任何文件：先让用户从机器人里直接选地图。
  }

  // ---------------------------------------------------------------- 机器人地图
  Future<void> _pickRobotMap() async {
    setState(() => busy = true);
    final r = await api.maps();
    if (!mounted) return;
    setState(() => busy = false);
    if (r['ok'] != true) {
      _showErrorDialog('读取机器人地图列表失败',
          '${r['error'] ?? ''}\n${r['hint'] ?? ''}\n\n提示：机器人上的插件需要 v1.1.0 以上（新增地图资源接口）。如果提示「未知接口」，请先按说明更新插件。');
      return;
    }
    final maps = (r['maps'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];
    if (maps.isEmpty) {
      _showErrorDialog('机器人上没有地图', '机器人地图目录里还没有子文件夹。\n请先在机器人上建图，或检查插件的地图目录配置。');
      return;
    }
    final chosen = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => _MapPickerDialog(maps: maps, current: robotScene),
    );
    if (chosen == null || !mounted) return;
    await _loadBundle('${chosen['scene']}');
  }

  Future<void> _loadBundle(String scene) async {
    setState(() => busy = true);
    final r = await api.mapBundle(scene);
    if (!mounted) return;
    setState(() => busy = false);
    if (r['ok'] != true) {
      _showErrorDialog('打开地图「$scene」失败', '${r['error'] ?? ''}\n${r['hint'] ?? ''}');
      return;
    }
    final pngB64 = '${r['png_b64'] ?? ''}';
    if (pngB64.isEmpty) {
      _showErrorDialog('这张地图没有栅格底图',
          '地图「$scene」里没有找到 grid_map.png + grid_map.yaml，\n无法在手机上显示底图。\n可以继续用电脑版插件编辑任务坐标。');
      return;
    }
    try {
      final m = await MapBundle.load(
        scene,
        base64Decode(pngB64),
        '${r['grid_yaml'] ?? ''}',
        '${r['rdm'] ?? '<rdm version="1.0"></rdm>'}',
      );
      setState(() {
        robotScene = scene;
        pendingPngB64 = null;
        pendingYaml = null;
        dirty = false;
        _setMap(m);
      });
      _toast('已打开机器人地图：$scene');
    } catch (e) {
      _showErrorDialog('解析地图失败', '$e');
    }
  }

  Future<void> _saveToRobot() async {
    final m = map;
    if (m == null) return;
    var scene = robotScene;
    if (scene == null) {
      // 本地/导入地图：选一张机器人上已有的地图作为保存目标
      final r = await api.maps();
      if (!mounted) return;
      if (r['ok'] != true) {
        _showErrorDialog('读取机器人地图列表失败',
          '${r['error'] ?? ''}\n${r['hint'] ?? ''}\n\n提示：机器人上的插件需要 v1.1.0 以上（新增地图资源接口）。如果提示「未知接口」，请先按说明更新插件。');
        return;
      }
      final maps = (r['maps'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];
      final chosen = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (ctx) => _MapPickerDialog(maps: maps, current: null, title: '保存到机器人（选择目标地图）'),
      );
      if (chosen == null || !mounted) return;
      scene = '${chosen['scene']}';
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存到机器人'),
        content: Text('将把当前编辑的路网写入机器人地图「$scene」。\n\n保存前插件会自动备份原文件，可在插件网页里恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => busy = true);
    final r = await api.saveMapBundle(
      scene,
      rdm: m.road.serialize(),
      gridYaml: pendingYaml,
      pngB64: pendingPngB64,
    );
    if (!mounted) return;
    setState(() => busy = false);
    if (r['ok'] == true) {
      final backups = (r['backups'] as List?)?.length ?? 0;
      setState(() {
        robotScene = scene;
        dirty = false;
        pendingPngB64 = null;
        pendingYaml = null;
      });
      _toast('已保存到机器人：$scene${backups > 0 ? '（已备份 $backups 个文件）' : ''}');
    } else {
      _showErrorDialog('保存失败', '${r['error'] ?? ''}\n${r['hint'] ?? ''}');
    }
  }

  // ---------------------------------------------------------------- 本地文件
  Future<void> _import() async {
    final r = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    if (r == null) return;
    PlatformFile? f(String n) => r.files.where((x) => x.name == n).firstOrNull;
    final png = f('grid_map.png'), yaml = f('grid_map.yaml'), rdm = f('road_map.rdm');
    if (png == null || yaml == null) {
      _toast('请同时选中 grid_map.png 和 grid_map.yaml（可再加 road_map.rdm）');
      return;
    }
    final m = await MapBundle.load(
        '导入地图',
        png.bytes!,
        utf8.decode(yaml.bytes!),
        rdm == null ? '<rdm version="1.0"></rdm>' : utf8.decode(rdm.bytes!));
    setState(() {
      robotScene = null;
      pendingPngB64 = base64Encode(png.bytes!);
      pendingYaml = utf8.decode(yaml.bytes!);
      dirty = true;
      _setMap(m);
    });
  }

  Future<void> _loadDemo() async {
    const d = 'assets/maps/lu001/';
    final png = (await rootBundle.load('${d}grid_map.png')).buffer.asUint8List();
    final m = await MapBundle.load('lu001（演示）', png,
        await rootBundle.loadString('${d}grid_map.yaml'),
        await rootBundle.loadString('${d}road_map.rdm'));
    setState(() {
      robotScene = null;
      pendingPngB64 = null;
      pendingYaml = null;
      dirty = false;
      _setMap(m);
    });
  }

  Future<void> _saveLocal() async {
    final m = map!;
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/maps/${m.name}');
    await dir.create(recursive: true);
    await File('${dir.path}/grid_map.png').writeAsBytes(m.pngBytes);
    await File('${dir.path}/grid_map.yaml').writeAsString(m.yaml);
    await File('${dir.path}/road_map.rdm').writeAsString(m.road.serialize());
    if (isIOS) {
      // iOS 上这个目录在「文件」App 里可见（已在 Info.plist 打开 UIFileSharingEnabled）
      _toast('已导出到「文件」App：我的 iPhone → Robostack 手机版 → maps → ${m.name}');
    } else {
      _toast('已导出到手机：${dir.path}');
    }
  }

  // ---------------------------------------------------------------- 通用
  void _setMap(MapBundle m) {
    map = m;
    undo.clear();
    linkFrom = null;
    fitted = false;
  }

  void _toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  void _showErrorDialog(String title, String content) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了'))],
      ),
    );
  }

  void _edit(VoidCallback f) {
    undo.add(map!.road.serialize());
    if (undo.length > 50) undo.removeAt(0);
    setState(() {
      dirty = true;
      f();
    });
  }

  double get _scale => tc.value.getMaxScaleOnAxis();

  RNode? _hitNode(Offset p) {
    final r = 22 / _scale;
    RNode? best;
    var bd = r;
    for (final n in map!.road.nodes) {
      final d = (map!.toPx(n.x, n.y) - p).distance;
      if (d < bd) {
        bd = d;
        best = n;
      }
    }
    return best;
  }

  RWay? _hitWay(Offset p) {
    final r = 18 / _scale;
    for (final w in map!.road.ways) {
      if (w.refs.length < 2) continue;
      final a = map!.road.node(w.refs.first), b = map!.road.node(w.refs.last);
      if (a == null || b == null) continue;
      if (_segDist(p, map!.toPx(a.x, a.y), map!.toPx(b.x, b.y)) < r) return w;
    }
    return null;
  }

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  void _onTap(Offset p) {
    final road = map!.road;
    switch (tool) {
      case Tool.view:
        break;
      case Tool.addNode:
        if (_hitNode(p) != null) return _toast('离已有点太近');
        final (x, y) = map!.toM(p);
        _edit(() => road.nodes.add(RNode(road.nextNodeId(), x, y)));
      case Tool.link:
        final n = _hitNode(p);
        if (n == null) return setState(() => linkFrom = null);
        if (linkFrom == null || linkFrom == n.id) {
          return setState(() => linkFrom = n.id);
        }
        if (road.hasWay(linkFrom!, n.id)) return _toast('这两个点已经连线');
        final a = linkFrom!;
        _edit(() {
          road.ways.add(RWay(road.nextWayId(), [a, n.id]));
          linkFrom = n.id; // 方便连续画折线
        });
      case Tool.direction:
        final w = _hitWay(p);
        if (w != null) _edit(() => w.oneWay = !w.oneWay);
      case Tool.delete:
        final n = _hitNode(p);
        if (n != null) return _edit(() => road.removeNode(n.id));
        final w = _hitWay(p);
        if (w != null) _edit(() => road.ways.remove(w));
    }
  }

  void _onLongPress(Offset p) {
    if (tool != Tool.direction) return;
    final w = _hitWay(p);
    if (w != null) {
      _edit(() {
        w.refs = w.refs.reversed.toList();
        w.oneWay = true;
      });
    }
  }

  void _fit(BoxConstraints c) {
    final img = map!.image;
    final s = math.min(c.maxWidth / img.width, c.maxHeight / img.height) * 0.95;
    tc.value = Matrix4.identity()
      ..translate((c.maxWidth - img.width * s) / 2, (c.maxHeight - img.height * s) / 2)
      ..scale(s);
    fitted = true;
  }

  Future<bool> _confirmDiscard() async {
    if (!dirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('有未保存的修改'),
        content: const Text('切换地图会丢失当前修改，继续吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('继续')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _pickRobotMapGuarded() async {
    if (!await _confirmDiscard()) return;
    await _pickRobotMap();
  }

  Widget _emptyState() {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.edit_road, size: 64, color: cs.primary),
          const SizedBox(height: 16),
          const Text('选择要编辑的地图', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
            '直接从机器人里选地图，不用去手机文件夹找文件。\n选好后可加点、连线、改方向，再一键保存回机器人。',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy ? null : _pickRobotMapGuarded,
              icon: const Icon(Icons.cloud_download),
              label: const Text('从机器人选择地图'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: busy ? null : _import,
              icon: const Icon(Icons.folder_open),
              label: const Text('导入手机里的文件（旧方式）'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: busy ? null : _loadDemo,
              icon: const Icon(Icons.play_circle_outline),
              label: const Text('用内置演示地图看看（离线）'),
            ),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(top: 20),
              child: CircularProgressIndicator(),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = map;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(m == null ? '地图编辑' : '地图 · ${m.name}${dirty ? ' *' : ''}'),
        actions: [
          IconButton(
              tooltip: '撤销',
              icon: const Icon(Icons.undo),
              onPressed: undo.isEmpty
                  ? null
                  : () => setState(() {
                        map!.road = RoadMap.parse(undo.removeLast());
                        linkFrom = null;
                        dirty = true;
                      })),
          IconButton(
              tooltip: '从机器人选择地图',
              icon: const Icon(Icons.cloud_download),
              onPressed: busy ? null : _pickRobotMapGuarded),
          IconButton(
              tooltip: '保存到机器人',
              icon: const Icon(Icons.cloud_upload),
              onPressed: (busy || m == null) ? null : _saveToRobot),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'import') _import();
              if (v == 'export') _saveLocal();
              if (v == 'demo') _loadDemo();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'import', child: Text('导入手机文件')),
              PopupMenuItem(value: 'export', child: Text('导出到手机')),
              PopupMenuItem(value: 'demo', child: Text('内置演示地图')),
            ],
          ),
        ],
      ),
      body: m == null
          ? _emptyState()
          : Column(children: [
              Expanded(
                child: LayoutBuilder(builder: (ctx, c) {
                  if (!fitted) {
                    WidgetsBinding.instance.addPostFrameCallback((_) => setState(() => _fit(c)));
                  }
                  return ClipRect(
                    child: InteractiveViewer(
                      transformationController: tc,
                      constrained: false,
                      minScale: 0.2,
                      maxScale: 40,
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      child: GestureDetector(
                        onTapUp: (d) => _onTap(d.localPosition),
                        onLongPressStart: (d) => _onLongPress(d.localPosition),
                        child: AnimatedBuilder(
                          animation: tc,
                          builder: (_, __) => CustomPaint(
                            size: Size(m.image.width.toDouble(), m.image.height.toDouble()),
                            painter: _MapPainter(m, _scale, linkFrom, cs.primary),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              Container(
                width: double.infinity,
                color: cs.surfaceContainerHigh,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                    '${_toolInfo[tool]!.$3}　·　${m.road.nodes.length} 个点 / ${m.road.ways.length} 条线'
                    '${robotScene != null ? '　·　机器人：$robotScene' : ''}',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
              Container(
                color: cs.surfaceContainerHigh,
                padding: const EdgeInsets.only(bottom: 8),
                // 外层 NavigationBar 已处理 iPhone 底部安全区，这里不再包 SafeArea
                child: Row(
                  children: [
                    for (final t in Tool.values)
                      Expanded(
                        child: _ToolButton(
                          icon: _toolInfo[t]!.$1,
                          label: _toolInfo[t]!.$2,
                          selected: tool == t,
                          onTap: () => setState(() {
                            tool = t;
                            linkFrom = null;
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
    );
  }
}

/// 机器人地图选择框：显示每张地图有哪些资源
class _MapPickerDialog extends StatefulWidget {
  const _MapPickerDialog({required this.maps, required this.current, this.title = '选择机器人地图'});
  final List<Map<String, dynamic>> maps;
  final String? current;
  final String title;

  @override
  State<_MapPickerDialog> createState() => _MapPickerDialogState();
}

class _MapPickerDialogState extends State<_MapPickerDialog> {
  String filter = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.maps
        .where((m) => filter.isEmpty || '${m['scene']}'.toLowerCase().contains(filter.toLowerCase()))
        .toList();
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        height: 460,
        child: Column(children: [
          TextField(
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.filter_alt_outlined),
              hintText: '搜索地图名…',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => filter = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final m = list[i];
                final scene = '${m['scene']}';
                final hasGrid = m['has_grid'] == true;
                final hasRdm = m['has_rdm'] == true;
                final hasTask = (m['task_file'] ?? '') != '';
                final writable = m['writable'] == true;
                return ListTile(
                  enabled: hasGrid,
                  selected: scene == widget.current,
                  leading: Icon(hasGrid ? Icons.map : Icons.map_outlined,
                      color: hasGrid ? null : Colors.grey),
                  title: Row(children: [
                    Expanded(child: Text(scene)),
                    if (scene == widget.current)
                      const Padding(
                        padding: EdgeInsets.only(left: 4),
                        child: Icon(Icons.check, size: 16),
                      ),
                  ]),
                  subtitle: Text([
                    if (!hasGrid) '没有栅格底图',
                    if (hasRdm) '有路网',
                    if (hasTask) '有点位',
                    if (!writable) '只读',
                  ].join(' · ')),
                  trailing: hasGrid ? const Icon(Icons.chevron_right) : null,
                  onTap: hasGrid ? () => Navigator.pop(context, m) : null,
                );
              },
            ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消'))],
    );
  }
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ToolButton({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 60, // 大触控区，戴手套也能点
        margin: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: selected ? cs.primary : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: selected ? cs.onPrimary : cs.onSurfaceVariant),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(fontSize: 12, color: selected ? cs.onPrimary : cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _MapPainter extends CustomPainter {
  final MapBundle m;
  final double scale;
  final int? linkFrom;
  final Color accent;
  _MapPainter(this.m, this.scale, this.linkFrom, this.accent);

  @override
  void paint(Canvas c, Size size) {
    c.drawImage(m.image, Offset.zero, Paint()..filterQuality = FilterQuality.none);
    final k = 1 / scale; // 线宽和点大小在屏幕上保持恒定
    final line = Paint()
      ..color = const Color(0xFFFF7043)
      ..strokeWidth = 3 * k
      ..strokeCap = StrokeCap.round;
    for (final w in m.road.ways) {
      if (w.refs.length < 2) continue;
      final a = m.road.node(w.refs.first), b = m.road.node(w.refs.last);
      if (a == null || b == null) continue;
      final pa = m.toPx(a.x, a.y), pb = m.toPx(b.x, b.y);
      c.drawLine(pa, pb, line);
      if (w.oneWay) _arrow(c, pa, pb, k, line.color);
    }
    for (final n in m.road.nodes) {
      final p = m.toPx(n.x, n.y);
      final sel = n.id == linkFrom;
      c.drawCircle(p, (sel ? 10 : 7) * k, Paint()..color = Colors.white);
      c.drawCircle(p, (sel ? 8 : 5) * k, Paint()..color = sel ? const Color(0xFFFFC400) : accent);
    }
  }

  void _arrow(Canvas c, Offset a, Offset b, double k, Color col) {
    final mid = (a + b) / 2;
    final ang = math.atan2(b.dy - a.dy, b.dx - a.dx);
    final s = 10 * k;
    final path = ui.Path()
      ..moveTo(mid.dx + s * math.cos(ang), mid.dy + s * math.sin(ang))
      ..lineTo(mid.dx + s * math.cos(ang + 2.5), mid.dy + s * math.sin(ang + 2.5))
      ..lineTo(mid.dx + s * math.cos(ang - 2.5), mid.dy + s * math.sin(ang - 2.5))
      ..close();
    c.drawPath(path, Paint()..color = col);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}
