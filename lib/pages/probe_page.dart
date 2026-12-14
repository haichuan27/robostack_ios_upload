import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../ros/rosbridge.dart';
import '../ui/common.dart';

class ProbePage extends StatefulWidget {
  const ProbePage({super.key});
  @override
  State<ProbePage> createState() => _ProbePageState();
}

class _ProbePageState extends State<ProbePage> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 3, vsync: this);
  Map<String, String> topics = {};
  List<String> services = [];
  List<String> nodes = [];
  String error = '';
  bool loading = true;
  String filter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = '';
    });
    final ros = RosBridge.instance;
    await ros.connect(AppConfig.instance.rosbridgeUrl);
    if (!ros.connected) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = '连不上 rosbridge：${ros.lastError}\n请先在「连接设置」里确认 IP 和端口（默认 9090）。';
      });
      return;
    }
    try {
      final t = await ros.topicTypes();
      final s = await ros.listServices();
      final n = await ros.listNodes();
      if (!mounted) return;
      setState(() {
        topics = t;
        services = s;
        nodes = n;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        error = 'rosapi 查询失败：$e\n（机器人上可能没启动 rosapi 节点，但话题列表仍可由 rosbridge 提供）';
      });
    }
  }

  List<String> get _filteredTopics =>
      topics.keys.where((k) => filter.isEmpty || k.toLowerCase().contains(filter.toLowerCase())).toList()
        ..sort();
  List<String> get _filteredServices =>
      services.where((k) => filter.isEmpty || k.toLowerCase().contains(filter.toLowerCase())).toList()
        ..sort();
  List<String> get _filteredNodes =>
      nodes.where((k) => filter.isEmpty || k.toLowerCase().contains(filter.toLowerCase())).toList()
        ..sort();

  Future<void> _assignTopic(String topic, String type) async {
    final c = AppConfig.instance;
    final isMap = type.contains('OccupancyGrid');
    final isPose = type.contains('Pose') || type.contains('Odometry');
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(topic),
              subtitle: Text(type),
              trailing: IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: topic));
                    Navigator.pop(ctx);
                    toast(context, '已复制话题名');
                  })),
          ListTile(
              leading: const Icon(Icons.map),
              title: const Text('设为实时地图话题'),
              subtitle: Text(isMap ? '类型匹配' : '类型可能不是 OccupancyGrid，请确认'),
              onTap: () {
                c.mapTopic = topic;
                c.save();
                Navigator.pop(ctx);
                toast(context, '已设为地图话题');
              }),
          ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('设为机器人位姿话题'),
              subtitle: Text(isPose ? '类型匹配' : '类型可能不是位姿，请确认'),
              onTap: () {
                c.poseTopic = topic;
                c.save();
                Navigator.pop(ctx);
                toast(context, '已设为位姿话题');
              }),
        ]),
      ),
    );
  }

  Future<void> _assignService(String service) async {
    final c = AppConfig.instance;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(service), trailing: IconButton(
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: service));
                Navigator.pop(ctx);
              })),
          ListTile(
              leading: const Icon(Icons.play_circle),
              title: const Text('设为「开始建图」服务'),
              onTap: () {
                c.startMappingService = service;
                c.save();
                Navigator.pop(ctx);
                toast(context, '已设为开始建图服务');
              }),
          ListTile(
              leading: const Icon(Icons.stop_circle),
              title: const Text('设为「结束建图」服务'),
              onTap: () {
                c.stopMappingService = service;
                c.save();
                Navigator.pop(ctx);
                toast(context, '已设为结束建图服务');
              }),
          ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('设为「保存地图」服务'),
              onTap: () {
                c.saveMapService = service;
                c.save();
                Navigator.pop(ctx);
                toast(context, '已设为保存地图服务');
              }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ROS 探测'),
        bottom: TabBar(controller: tabs, tabs: const [
          Tab(text: '话题'),
          Tab(text: '服务'),
          Tab(text: '节点'),
        ]),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: '重新探测'),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error.isNotEmpty
              ? Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(error, style: const TextStyle(color: Colors.orangeAccent)),
                )
              : Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: TextField(
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.filter_alt_outlined),
                        hintText: '搜索…',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => filter = v),
                    ),
                  ),
                  Expanded(
                    // 整页 push 出来的，没有底部导航栏兜底，需要自己让开 iPhone 小黑条
                    child: SafeArea(
                      top: false,
                      child: TabBarView(controller: tabs, children: [
                        _topicList(),
                        _serviceList(),
                        _nodeList(),
                      ]),
                    ),
                  ),
                ]),
    );
  }

  Widget _topicList() => ListView.builder(
        itemCount: _filteredTopics.length,
        itemBuilder: (_, i) {
          final t = _filteredTopics[i];
          return ListTile(
            dense: true,
            title: Text(t),
            subtitle: Text(topics[t] ?? ''),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _assignTopic(t, topics[t] ?? ''),
          );
        },
      );

  Widget _serviceList() => ListView.builder(
        itemCount: _filteredServices.length,
        itemBuilder: (_, i) {
          final s = _filteredServices[i];
          return ListTile(
            dense: true,
            title: Text(s),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _assignService(s),
          );
        },
      );

  Widget _nodeList() => ListView.builder(
        itemCount: _filteredNodes.length,
        itemBuilder: (_, i) => ListTile(dense: true, title: Text(_filteredNodes[i])),
      );
}
