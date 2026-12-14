import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/navtool_api.dart';
import '../config.dart';
import '../ui/common.dart';

class TaskPage extends StatefulWidget {
  const TaskPage({super.key});
  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  List<Map<String, dynamic>> files = [];
  String fileId = '';
  Map<String, dynamic> info = {};
  final Map<String, Map<String, double>> dirty = {};
  bool loading = true;
  bool saving = false;
  String message = '';

  NavToolApi get api => NavToolApi(AppConfig.instance.navtoolBase);

  @override
  void initState() {
    super.initState();
    _loadFiles();
  }

  Future<void> _loadFiles() async {
    setState(() {
      loading = true;
      message = '';
    });
    final r = await api.files();
    if (!mounted) return;
    if (r['ok'] != true) {
      setState(() {
        loading = false;
        message = '读取文件列表失败：${r['error']}';
      });
      return;
    }
    final list = (r['files'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];
    setState(() {
      files = list;
      if (list.isNotEmpty) {
        final current = list.where((f) => f['id'] == fileId).toList();
        fileId = current.isNotEmpty ? fileId : '${list.first['id']}';
      }
      loading = false;
    });
    if (fileId.isNotEmpty) await _loadFile();
  }

  Future<void> _loadFile() async {
    setState(() {
      loading = true;
      dirty.clear();
    });
    final r = await api.pose(fileId);
    if (!mounted) return;
    setState(() {
      loading = false;
      info = r['ok'] == true ? r : {};
      if (r['ok'] != true) message = '读取文件失败：${r['error']}';
    });
  }

  List<Map<String, dynamic>> get points =>
      (info['points'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];

  String get kind => '${info['kind'] ?? ''}';

  Future<void> _editPoint(int index) async {
    final p = points[index];
    final fields = (p['fields'] as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (fields == null || fields.isEmpty) {
      toast(context, '这个点位没有可编辑字段');
      return;
    }
    final key = '${p['key']}';
    final controllers = <String, TextEditingController>{};
    for (final f in fields) {
      final name = '${f['name']}';
      final value = (dirty[key]?[name] ?? (f['value'] as num?)?.toDouble() ?? 0).toString();
      controllers[name] = TextEditingController(text: value);
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${p['label'] ?? p['name'] ?? key}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: TextField(
                  controller: controllers['${f['name']}'],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9eE+\-.]'))],
                  decoration: InputDecoration(
                    labelText: '${f['name']}',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确定')),
        ],
      ),
    );
    if (ok == true) {
      final vals = <String, double>{};
      var bad = false;
      controllers.forEach((name, c) {
        final v = double.tryParse(c.text.trim());
        if (v == null) bad = true;
        if (v != null) vals[name] = v;
      });
      if (bad) {
        toast(context, '有字段不是数字，未修改', error: true);
      } else {
        setState(() => dirty[key] = vals);
      }
    }
    for (final c in controllers.values) {
      c.dispose();
    }
  }

  Future<void> _save() async {
    if (dirty.isEmpty) {
      toast(context, '没有修改');
      return;
    }
    setState(() => saving = true);
    final edits = dirty.entries
        .map((e) => <String, dynamic>{'key': e.key, 'values': e.value})
        .toList();
    // 先让插件做一次预览（不写盘）：校验数值、给出偏差提醒，再让操作员确认
    final pre = await api.savePose(fileId, edits, dryRun: true);
    if (!mounted) return;
    if (pre['ok'] != true) {
      setState(() => saving = false);
      toast(context, '检查未通过：${pre['error']}\n${pre['hint'] ?? ''}', error: true);
      return;
    }
    if (pre['will_change'] == false) {
      setState(() => saving = false);
      toast(context, '内容与现有文件一致，无需保存');
      return;
    }
    final warnings = ((pre['warnings'] as List?) ?? const []).map((e) => '$e').toList();
    final lines = dirty.entries
        .map((e) => '${e.key}：${e.value.entries.map((x) => '${x.key}=${x.value}').join(', ')}')
        .toList();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('确认保存 ${lines.length} 处修改？'),
        content: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l)),
            if (warnings.isNotEmpty) ...[
              const Divider(height: 24),
              const Text('请核对：', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orangeAccent)),
              for (final w in warnings)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(w)),
            ],
            const SizedBox(height: 12),
            const Text('保存前会自动备份，可在插件里一键恢复。', style: TextStyle(fontSize: 12)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('确认保存')),
        ],
      ),
    );
    if (confirmed != true) {
      if (mounted) setState(() => saving = false);
      return;
    }
    final r = await api.savePose(fileId, edits);
    if (!mounted) return;
    setState(() => saving = false);
    if (r['ok'] == true) {
      dirty.clear();
      toast(context, '已保存（自动备份），${r['message'] ?? ''}');
      await _loadFile();
    } else {
      toast(context, '保存失败：${r['error']}\n${r['hint'] ?? ''}', error: true);
    }
  }

  Future<void> _activate() async {
    final scene = fileId.startsWith('map:') ? fileId.substring(4) : '';
    if (scene.isEmpty) {
      toast(context, '只有地图任务文件可以设为默认地图');
      return;
    }
    final r = await api.activateScene(scene);
    if (!mounted) return;
    toast(context,
        r['ok'] == true ? '已设为默认地图：$scene（重启导航后生效）' : '失败：${r['error']}',
        error: r['ok'] != true);
  }

  String _summary(Map<String, dynamic> p) {
    final key = '${p['key']}';
    final vals = dirty[key];
    if (vals != null) {
      return '已修改：${vals.entries.map((e) => '${e.key}=${e.value}').join(', ')}';
    }
    if (kind == 'map') {
      final yaw = p['yaw'];
      return 'x=${p['x']}  y=${p['y']}${yaw != null ? '  yaw=$yaw' : ''}';
    }
    final fields = (p['fields'] as List?) ?? const [];
    return fields.map((f) => '${f['name']}=${f['value']}').join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final name = files.where((f) => f['id'] == fileId).map((f) => '${f['label']}').toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('任务点位'),
        actions: [
          IconButton(onPressed: _loadFiles, icon: const Icon(Icons.refresh), tooltip: '重新读取'),
          IconButton(
              onPressed: () async {
                await openAppSettings(context);
                _loadFiles();
              },
              icon: const Icon(Icons.settings)),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: files.any((f) => f['id'] == fileId) ? fileId : null,
                      decoration: const InputDecoration(
                          labelText: '选择文件', border: OutlineInputBorder(), isDense: true),
                      items: files
                          .map((f) => DropdownMenuItem(
                              value: '${f['id']}', child: Text(short('${f['label']}', 40))))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => fileId = v);
                        _loadFile();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: saving ? null : _save,
                    child: Text(dirty.isEmpty ? '保存' : '保存(${dirty.length})'),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                child: Row(children: [
                  Text('${points.length} 个点位', style: const TextStyle(color: Colors.grey)),
                  const Spacer(),
                  if (fileId.startsWith('map:'))
                    TextButton.icon(
                      onPressed: _activate,
                      icon: const Icon(Icons.home, size: 18),
                      label: const Text('设为默认地图'),
                    ),
                ]),
              ),
              if (message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(message, style: const TextStyle(color: Colors.orangeAccent)),
                ),
              if (name.isNotEmpty && kind == 'map' && points.isEmpty)
                const Expanded(
                  child: Center(
                      child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      '这张地图还没有任务点位（task.json 不存在或为空）。\n\n点位需要先在 RoboStack Studio 里保存一次，才会出现在这里。',
                      textAlign: TextAlign.center,
                    ),
                  )),
                )
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: points.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = points[i];
                      final changed = dirty.containsKey('${p['key']}');
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                            radius: 14, child: Text('${i + 1}', style: const TextStyle(fontSize: 11))),
                        title: Text('${p['label'] ?? p['name'] ?? p['key']}',
                            style: TextStyle(color: changed ? Colors.amber : null)),
                        subtitle: Text(_summary(p)),
                        trailing: const Icon(Icons.edit, size: 18),
                        onTap: () => _editPoint(i),
                      );
                    },
                  ),
                ),
            ]),
    );
  }
}
