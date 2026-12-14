import 'dart:async';

import 'package:flutter/material.dart';

import '../api/navtool_api.dart';
import '../config.dart';
import '../ros/occupancy_grid.dart';
import '../ros/rosbridge.dart';
import '../ui/common.dart';

class StatusPage extends StatefulWidget {
  const StatusPage({super.key});
  @override
  State<StatusPage> createState() => _StatusPageState();
}

class _StatusPageState extends State<StatusPage> {
  Timer? timer;
  Map<String, dynamic>? state;
  Map<String, dynamic>? bringup;
  Map<String, dynamic>? pick;
  String httpError = '';
  final RobotPose pose = RobotPose();
  RosBridge? ros;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    ros = RosBridge.instance;
    ros!.addListener(_onRosChanged);
    _refresh();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    if (ros != null) ros!.removeListener(_onRosChanged);
    super.dispose();
  }

  void _onRosChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    final api = NavToolApi(AppConfig.instance.navtoolBase);
    final results = await Future.wait([api.state(), api.bringupStatus(), api.pickStatus()]);
    if (!mounted) return;
    setState(() {
      loading = false;
      final st = results[0];
      if (st['ok'] == true) {
        state = st;
        httpError = '';
      } else {
        state = null;
        httpError = '${st['error'] ?? '插件连接失败'}';
      }
      final b = results[1];
      bringup = b['ok'] == true ? b : null;
      final p = results[2];
      pick = p['ok'] == true ? p : null;
    });
    _ensureRos();
  }

  Future<void> _ensureRos() async {
    final c = AppConfig.instance;
    if (!ros!.connected) {
      await ros!.connect(c.rosbridgeUrl);
    }
    if (!ros!.connected) return;
    final topic = c.poseTopic;
    if (topic.isNotEmpty && !_poseSubscribed) {
      _poseSubscribed = true;
      try {
        final type = await ros!.topicType(topic);
        ros!.subscribe(topic, type.isEmpty ? 'geometry_msgs/PoseStamped' : type, (msg) {
          pose.updateFrom(msg);
          if (mounted) setState(() {});
        });
      } catch (_) {
        _poseSubscribed = false;
      }
    }
  }

  bool _poseSubscribed = false;

  Widget _card(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 96, child: Text(k, style: const TextStyle(color: Colors.grey))),
          Expanded(child: Text(v)),
        ]),
      );

  Widget _connChip(String label, bool ok, {String detail = ''}) => Chip(
        avatar: Icon(ok ? Icons.check_circle : Icons.error,
            size: 18, color: ok ? Colors.greenAccent : Colors.orangeAccent),
        label: Text(detail.isEmpty ? label : '$label · $detail'),
        visualDensity: VisualDensity.compact,
      );

  @override
  Widget build(BuildContext context) {
    final c = AppConfig.instance;
    final services = (bringup?['services'] as List?) ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('车辆状态'),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
          IconButton(
              onPressed: () async {
                await openAppSettings(context);
                setState(() {});
                _refresh();
              },
              icon: const Icon(Icons.settings)),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Wrap(spacing: 8, runSpacing: 4, children: [
                    _connChip('插件', state != null, detail: c.robotIp),
                    _connChip('ROS', ros!.connected,
                        detail: ros!.connected ? c.rosbridgeUrl : ros!.lastError),
                  ]),
                ),
                if (httpError.isNotEmpty)
                  _card('插件连接失败', [Text(httpError, style: const TextStyle(color: Colors.orangeAccent))]),
                if (state != null)
                  _card('机器人', [
                    _kv('主机', '${state!['hostname'] ?? '-'}'),
                    _kv('地图目录', '${state!['map_root'] ?? '-'}'),
                    _kv('版本', '${state!['version'] ?? '-'}'),
                    _kv('控制模式', state!['control_enabled'] == true ? '编辑 + 控制' : '纯编辑'),
                  ]),
                if (bringup != null)
                  _card('导航服务', [
                    if (services.isEmpty)
                      Text('${bringup!['message'] ?? '未配置服务链'}')
                    else
                      for (final s in services)
                        _kv('${s['name'] ?? '-'}',
                            s['running'] == true ? '运行中 ${s['active'] ?? ''}' : '未运行 ${s['active'] ?? ''}'),
                  ]),
                if (pick != null)
                  _card('采摘程序', [
                    _kv('状态', pick!['running'] == true
                        ? '运行中${pick!['pid'] != null ? ' PID ${pick!['pid']}' : ''}'
                        : '未运行'),
                    _kv('命令', short('${pick!['command'] ?? '-'}', 120)),
                  ]),
                _card('机器人位姿', [
                  if (c.poseTopic.isEmpty)
                    const Text('未配置位姿话题。可在「连接设置 → ROS 探测」里选择。')
                  else if (!pose.valid)
                    Text('等待 ${c.poseTopic} 的数据…（ROS ${ros!.connected ? '已连接' : '未连接'}）')
                  else
                    _kv('位置', 'x=${pose.x.toStringAsFixed(2)}  y=${pose.y.toStringAsFixed(2)}  '
                        'yaw=${(pose.yaw * 180 / 3.1415926).toStringAsFixed(1)}°'),
                ]),
                const SizedBox(height: 24),
              ]),
            ),
    );
  }
}
