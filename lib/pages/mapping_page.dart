import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';
import '../ros/occupancy_grid.dart';
import '../ros/rosbridge.dart';
import '../ui/common.dart';

class MappingPage extends StatefulWidget {
  const MappingPage({super.key});
  @override
  State<MappingPage> createState() => _MappingPageState();
}

class _MappingPageState extends State<MappingPage> {
  final LiveGrid grid = LiveGrid();
  final RobotPose pose = RobotPose();
  RosBridge? ros;
  String status = '';
  bool busy = false;
  bool subscribed = false;
  final TransformationController tc = TransformationController();
  bool fitted = false;
  void Function(Map<String, dynamic>)? _mapHandler;
  void Function(Map<String, dynamic>)? _poseHandler;

  @override
  void initState() {
    super.initState();
    ros = RosBridge.instance;
    ros!.addListener(_onRosChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    if (ros != null) {
      ros!.removeListener(_onRosChanged);
      final c = AppConfig.instance;
      if (c.mapTopic.isNotEmpty) ros!.unsubscribe(c.mapTopic, _mapHandler);
      if (c.poseTopic.isNotEmpty) ros!.unsubscribe(c.poseTopic, _poseHandler);
    }
    super.dispose();
  }

  void _onRosChanged() {
    if (!mounted) return;
    setState(() {});
    if (ros!.connected) _subscribeAll();
  }

  Future<void> _connect() async {
    final c = AppConfig.instance;
    if (!ros!.connected) {
      await ros!.connect(c.rosbridgeUrl);
    }
    if (ros!.connected) _subscribeAll();
    if (mounted) setState(() {});
  }

  Future<void> _subscribeAll() async {
    final c = AppConfig.instance;
    if (!ros!.connected) return;
    if (c.mapTopic.isNotEmpty && !subscribed) {
      subscribed = true;
      _mapHandler = (msg) async {
        await grid.update(msg);
        if (mounted) setState(() {});
      };
      ros!.subscribe(c.mapTopic, 'nav_msgs/OccupancyGrid', _mapHandler!);
      if (c.poseTopic.isNotEmpty) {
        try {
          final type = await ros!.topicType(c.poseTopic);
          _poseHandler = (msg) {
            pose.updateFrom(msg);
            if (mounted) setState(() {});
          };
          ros!.subscribe(c.poseTopic, type.isEmpty ? 'geometry_msgs/PoseStamped' : type, _poseHandler!);
        } catch (_) {}
      }
      if (mounted) setState(() {});
    }
  }

  Future<void> _callService(String service, String label,
      {Map<String, dynamic> args = const {}, bool tryData = false}) async {
    if (service.isEmpty) {
      toast(context, '还没配置「$label」服务，请到连接设置里填写（可先用 ROS 探测找）');
      return;
    }
    setState(() {
      busy = true;
      status = '$label…';
    });
    var ok = false;
    String? err;
    try {
      await ros!.callService(service, args: args, timeout: const Duration(seconds: 10));
      ok = true;
    } catch (e) {
      err = '$e';
      if (tryData) {
        try {
          await ros!.callService(service, args: {'data': true}, timeout: const Duration(seconds: 10));
          ok = true;
          err = null;
        } catch (e2) {
          err = '$e2';
        }
      }
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      status = ok ? '$label：成功（$service）' : '$label：失败（$err）';
    });
    toast(context, ok ? '$label 已执行' : '$label 失败：$err', error: !ok);
  }

  Future<void> _saveMap() async {
    final c = AppConfig.instance;
    if (c.saveMapService.isEmpty) {
      toast(context, '还没配置「保存地图」服务，请到连接设置里填写');
      return;
    }
    final name = c.mapSaveName.trim();
    Map<String, dynamic> args = {};
    if (name.isNotEmpty) args = {'map_name': name};
    await _callService(c.saveMapService, '保存地图', args: args);
    if (name.isNotEmpty) {
      // 有些服务参数名是 name / map 而不是 map_name，失败时自动换一种再试
      if (status.contains('失败')) {
        await _callService(c.saveMapService, '保存地图', args: {'name': name});
      }
    }
  }

  void _fit(BoxConstraints c) {
    final img = grid.image;
    if (img == null) return;
    final s = math.min(c.maxWidth / img.width, c.maxHeight / img.height) * 0.95;
    tc.value = Matrix4.identity()
      ..translate((c.maxWidth - img.width * s) / 2, (c.maxHeight - img.height * s) / 2)
      ..scale(s);
    fitted = true;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppConfig.instance;
    final img = grid.image;
    return Scaffold(
      appBar: AppBar(
        title: const Text('建图与导航'),
        actions: [
          IconButton(onPressed: _connect, icon: const Icon(Icons.wifi_find), tooltip: '重连 ROS'),
          IconButton(
              onPressed: () async {
                await openAppSettings(context);
                subscribed = false;
                grid.clear();
                pose.valid = false;
                setState(() {});
                _connect();
              },
              icon: const Icon(Icons.settings)),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Wrap(spacing: 8, runSpacing: 4, children: [
            Chip(
              avatar: Icon(ros!.connected ? Icons.check_circle : Icons.error,
                  size: 18, color: ros!.connected ? Colors.greenAccent : Colors.orangeAccent),
              label: Text(ros!.connected ? 'ROS 已连接' : 'ROS 未连接'),
              visualDensity: VisualDensity.compact,
            ),
            if (c.mapTopic.isNotEmpty)
              Chip(
                label: Text('地图：${c.mapTopic}（${grid.updates} 帧）'),
                visualDensity: VisualDensity.compact,
              ),
          ]),
        ),
        Expanded(
          child: img == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.map_outlined, size: 56, color: Colors.grey),
                      const SizedBox(height: 12),
                      Text(
                        c.mapTopic.isEmpty
                            ? '还没有配置实时地图话题。\n\n先在「连接设置 → ROS 探测」里找到地图话题（类型 nav_msgs/OccupancyGrid），点一下设为地图话题。'
                            : '正在等待地图数据：${c.mapTopic}\n\n如果机器人没在建图，请先点下面的「开始建图」。',
                        textAlign: TextAlign.center,
                      ),
                      if (isIOS && !ros!.connected) ...[
                        const SizedBox(height: 12),
                        Text(iosLocalNetworkHint,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.orangeAccent)),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.tonalIcon(
                          onPressed: () async {
                            await openAppSettings(context);
                            subscribed = false;
                            setState(() {});
                            _connect();
                          },
                          icon: const Icon(Icons.settings),
                          label: const Text('去设置')),
                    ]),
                  ),
                )
              : LayoutBuilder(builder: (ctx, box) {
                  if (!fitted) {
                    WidgetsBinding.instance.addPostFrameCallback((_) => setState(() => _fit(box)));
                  }
                  return ClipRect(
                    child: InteractiveViewer(
                      transformationController: tc,
                      constrained: false,
                      minScale: 0.05,
                      maxScale: 40,
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      child: CustomPaint(
                        size: Size(img.width.toDouble(), img.height.toDouble()),
                        painter: _LiveGridPainter(grid, pose, tc.value.getMaxScaleOnAxis()),
                      ),
                    ),
                  );
                }),
        ),
        if (status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Align(
                alignment: Alignment.centerLeft,
                child: Text(status, style: const TextStyle(fontSize: 12, color: Colors.grey))),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: busy ? null : () => _callService(c.startMappingService, '开始建图', tryData: true),
                icon: const Icon(Icons.play_arrow),
                label: const Text('开始建图'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: busy ? null : () => _callService(c.stopMappingService, '结束建图', tryData: true),
                icon: const Icon(Icons.stop),
                label: const Text('结束建图'),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          // 外层 NavigationBar 已处理 iPhone 底部安全区，这里不再包 SafeArea
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy ? null : _saveMap,
                icon: const Icon(Icons.save_alt),
                label: const Text('保存地图'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: '清空画面',
              onPressed: () => setState(() {
                grid.clear();
                fitted = false;
              }),
              icon: const Icon(Icons.layers_clear),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _LiveGridPainter extends CustomPainter {
  _LiveGridPainter(this.grid, this.pose, this.scale);
  final LiveGrid grid;
  final RobotPose pose;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final img = grid.image;
    if (img == null) return;
    canvas.drawImage(img, Offset.zero, Paint()..filterQuality = FilterQuality.low);
    if (!pose.valid) return;
    final p = grid.toPx(pose.x, pose.y);
    final k = 1 / scale;
    final r = 9 * k;
    final paint = Paint()..color = const Color(0xFFFFC107);
    final path = Path()
      ..moveTo(p.dx + r * math.cos(pose.yaw), p.dy - r * math.sin(pose.yaw))
      ..lineTo(p.dx + r * math.cos(pose.yaw + 2.5), p.dy - r * math.sin(pose.yaw + 2.5))
      ..lineTo(p.dx + r * math.cos(pose.yaw - 2.5), p.dy - r * math.sin(pose.yaw - 2.5))
      ..close();
    canvas.drawCircle(p, r * 0.9, Paint()..color = const Color(0x55FFC107));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _LiveGridPainter old) => true;
}
