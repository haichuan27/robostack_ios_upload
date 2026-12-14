import 'package:flutter/material.dart';

import '../api/navtool_api.dart';
import '../config.dart';
import '../ros/rosbridge.dart';
import '../ui/common.dart';
import 'probe_page.dart';

class ConnectPage extends StatefulWidget {
  const ConnectPage({super.key});
  @override
  State<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends State<ConnectPage> {
  late final TextEditingController ip;
  late final TextEditingController navPort;
  late final TextEditingController rosPort;
  late final TextEditingController navPwd;
  late final TextEditingController mapTopic;
  late final TextEditingController poseTopic;
  late final TextEditingController startSrv;
  late final TextEditingController stopSrv;
  late final TextEditingController saveSrv;
  late final TextEditingController mapName;
  String httpResult = '';
  String rosResult = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final c = AppConfig.instance;
    ip = TextEditingController(text: c.robotIp);
    navPort = TextEditingController(text: '${c.navtoolPort}');
    rosPort = TextEditingController(text: '${c.rosbridgePort}');
    navPwd = TextEditingController(text: c.navtoolPassword);
    mapTopic = TextEditingController(text: c.mapTopic);
    poseTopic = TextEditingController(text: c.poseTopic);
    startSrv = TextEditingController(text: c.startMappingService);
    stopSrv = TextEditingController(text: c.stopMappingService);
    saveSrv = TextEditingController(text: c.saveMapService);
    mapName = TextEditingController(text: c.mapSaveName);
  }

  @override
  void dispose() {
    for (final c in [ip, navPort, rosPort, navPwd, mapTopic, poseTopic, startSrv, stopSrv, saveSrv, mapName]) {
      c.dispose();
    }
    super.dispose();
  }

  void _apply() {
    final c = AppConfig.instance;
    c.robotIp = ip.text.trim();
    c.navtoolPort = int.tryParse(navPort.text.trim()) ?? 8632;
    c.rosbridgePort = int.tryParse(rosPort.text.trim()) ?? 9090;
    c.navtoolPassword = navPwd.text;
    c.mapTopic = mapTopic.text.trim();
    c.poseTopic = poseTopic.text.trim();
    c.startMappingService = startSrv.text.trim();
    c.stopMappingService = stopSrv.text.trim();
    c.saveMapService = saveSrv.text.trim();
    c.mapSaveName = mapName.text.trim();
  }

  Future<void> _save() async {
    _apply();
    await AppConfig.instance.save();
    if (!mounted) return;
    toast(context, '已保存');
    Navigator.of(context).pop(true);
  }

  Future<void> _testHttp() async {
    _apply();
    setState(() {
      busy = true;
      httpResult = '测试中…';
    });
    final api = NavToolApi(AppConfig.instance.navtoolBase);
    final r = await api.state();
    if (!mounted) return;
    setState(() {
      busy = false;
      httpResult = r['ok'] == true
          ? '连接成功：主机 ${r['hostname'] ?? '-'}，地图目录 ${r['map_root'] ?? '-'}'
          : '失败：${r['error'] ?? '未知错误'}';
    });
  }

  Future<void> _testRos() async {
    _apply();
    setState(() {
      busy = true;
      rosResult = '测试中…';
    });
    final ros = RosBridge.instance;
    await ros.connect(AppConfig.instance.rosbridgeUrl);
    if (!ros.connected) {
      if (!mounted) return;
      setState(() {
        busy = false;
        rosResult = '失败：${ros.lastError}';
      });
      return;
    }
    try {
      final topics = await ros.listTopics();
      final services = await ros.listServices();
      if (!mounted) return;
      setState(() {
        busy = false;
        rosResult = '连接成功：${topics.length} 个话题，${services.length} 个服务';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        rosResult = '已连上 rosbridge，但 rosapi 查询失败：$e';
      });
    }
  }

  /// iOS 才显示的提示卡：本地网络权限没给，连不上机器人且不报错。
  Widget _iosLocalNetworkCard() => Card(
        color: const Color(0xFF2A2118),
        margin: const EdgeInsets.only(bottom: 14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              Icon(Icons.wifi_tethering, size: 18, color: Colors.orangeAccent),
              SizedBox(width: 6),
              Text('iPhone 首次连接需授权', style: TextStyle(fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 6),
            const Text(iosLocalNetworkHint, style: TextStyle(fontSize: 12)),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  final ok = await openSystemSettings();
                  if (!ok && mounted) {
                    toast(context, '请手动打开：设置 → 隐私与安全性 → 本地网络');
                  }
                },
                child: const Text('打开系统设置'),
              ),
            ),
          ]),
        ),
      );

  Widget _field(String label, TextEditingController c,
          {String hint = '', bool obscure = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: TextField(
          controller: c,
          obscureText: obscure,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('连接设置')),
      body: ListView(
        // 这是 push 出来的整页（没有底部导航栏兜底），底部要让开 iPhone 小黑条
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (isIOS) _iosLocalNetworkCard(),
          const Text('机器人连接', style: TextStyle(fontWeight: FontWeight.bold)),
          _field('机器人 IP', ip, hint: '例如 192.168.10.106'),
          Row(children: [
            Expanded(child: _field('插件端口', navPort, hint: '8632')),
            const SizedBox(width: 10),
            Expanded(child: _field('rosbridge 端口', rosPort, hint: '9090')),
          ]),
          _field('插件访问密码', navPwd, hint: '插件没开密码就留空', obscure: true),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
                onPressed: busy ? null : _testHttp,
                icon: const Icon(Icons.cable),
                label: const Text('测试插件')),
            FilledButton.tonalIcon(
                onPressed: busy ? null : _testRos,
                icon: const Icon(Icons.hub),
                label: const Text('测试 ROS')),
            OutlinedButton.icon(
                onPressed: () async {
                  _apply();
                  await Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => const ProbePage()));
                },
                icon: const Icon(Icons.search),
                label: const Text('ROS 探测')),
          ]),
          if (httpResult.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(httpResult,
                  style: TextStyle(
                      color: httpResult.startsWith('连接成功')
                          ? Colors.greenAccent
                          : Colors.orangeAccent)),
            ),
          if (rosResult.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(rosResult,
                  style: TextStyle(
                      color: rosResult.startsWith('连接成功')
                          ? Colors.greenAccent
                          : Colors.orangeAccent)),
            ),
          if (isIOS && (httpResult.startsWith('失败') || rosResult.startsWith('失败')))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(iosLocalNetworkHint,
                  style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)),
            ),
          const Divider(height: 28),
          const Text('建图 / 导航（ROS 话题与服务）',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('不知道填什么？先点上面的「ROS 探测」，在列表里找到对应项点一下即可填入。',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
          _field('实时地图话题（OccupancyGrid）', mapTopic, hint: '/slam/grid_map'),
          _field('机器人位姿话题', poseTopic, hint: '例如 /vehicle/pose'),
          _field('开始建图服务', startSrv, hint: '例如 /slam/start_mapping'),
          _field('结束建图服务', stopSrv, hint: '例如 /slam/stop_mapping'),
          _field('保存地图服务', saveSrv, hint: '例如 /slam/save_map'),
          _field('保存地图名称', mapName, hint: '可选，例如 lu001'),
          const SizedBox(height: 20),
          FilledButton.icon(
              onPressed: busy ? null : _save,
              icon: const Icon(Icons.save),
              label: const Text('保存设置')),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
