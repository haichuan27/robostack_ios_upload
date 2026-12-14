import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 实时栅格地图（nav_msgs/OccupancyGrid）：把 ROS 消息画成一张位图。
class LiveGrid {
  ui.Image? image;
  int width = 0;
  int height = 0;
  double resolution = 0.05;
  double originX = 0;
  double originY = 0;
  String frameId = '';
  int updates = 0;
  bool _decoding = false;
  bool _dirty = false;
  DateTime _lastDecode = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> update(Map<String, dynamic> msg) async {
    final info = msg['info'];
    if (info is! Map) return;
    final w = (info['width'] as num?)?.toInt() ?? 0;
    final h = (info['height'] as num?)?.toInt() ?? 0;
    final data = msg['data'];
    if (w <= 0 || h <= 0 || data is! List) return;

    resolution = (info['resolution'] as num?)?.toDouble() ?? resolution;
    final origin = info['origin'];
    if (origin is Map) {
      final pos = origin['position'];
      if (pos is Map) {
        originX = (pos['x'] as num?)?.toDouble() ?? originX;
        originY = (pos['y'] as num?)?.toDouble() ?? originY;
      }
    }
    final header = msg['header'];
    if (header is Map) frameId = '${header['frame_id'] ?? ''}';

    width = w;
    height = h;
    updates++;

    // 控制解码频率，避免高频地图把界面卡死
    final now = DateTime.now();
    if (_decoding || now.difference(_lastDecode).inMilliseconds < 250) {
      _dirty = true;
      return;
    }
    await _decode(data, w, h, now);
  }

  Future<void> _decode(List data, int w, int h, DateTime now) async {
    _decoding = true;
    _dirty = false;
    _lastDecode = now;
    try {
      final pixels = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        final v = i < data.length ? data[i] : -1;
        final int r, g, b, a;
        if (v is! num || v < 0) {
          r = 50; g = 56; b = 66; a = 90; // 未知区域
        } else {
          final occ = v.toDouble().clamp(0.0, 100.0) / 100.0;
          r = (222 - 200 * occ).round();
          g = (228 - 205 * occ).round();
          b = (235 - 212 * occ).round();
          a = 235;
        }
        final p = i * 4;
        pixels[p] = r;
        pixels[p + 1] = g;
        pixels[p + 2] = b;
        pixels[p + 3] = a;
      }
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(pixels, w, h, ui.PixelFormat.rgba8888, completer.complete);
      image = await completer.future;
    } catch (_) {
      // 忽略解码失败的帧
    } finally {
      _decoding = false;
      if (_dirty) {
        _dirty = false; // 等下一帧消息再解码（消息会持续到来）
      }
    }
  }

  bool get hasImage => image != null;

  /// 米 → 像素（图片 y 轴向下，地图 y 轴向上）
  Offset toPx(double x, double y) => Offset(
        (x - originX) / resolution,
        height - (y - originY) / resolution,
      );

  /// 像素 → 米
  Offset toM(Offset p) => Offset(
        p.dx * resolution + originX,
        (height - p.dy) * resolution + originY,
      );

  void clear() {
    image = null;
    width = height = 0;
    updates = 0;
  }
}

/// 位姿叠加显示（不做 TF 变换，假设位姿与地图同一坐标系）
class RobotPose {
  double x = 0;
  double y = 0;
  double yaw = 0;
  bool valid = false;

  void updateFrom(Map<String, dynamic> msg) {
    Map? pos;
    Map? ori;
    final pose = msg['pose'];
    if (pose is Map) {
      final inner = pose['pose'];
      if (inner is Map) {
        pos = inner['position'] as Map?;
        ori = inner['orientation'] as Map?;
      } else {
        pos = pose['position'] as Map?;
        ori = pose['orientation'] as Map?;
      }
    }
    pos ??= msg['position'] as Map?;
    ori ??= msg['orientation'] as Map?;
    if (pos == null) return;
    x = (pos['x'] as num?)?.toDouble() ?? x;
    y = (pos['y'] as num?)?.toDouble() ?? y;
    if (ori != null) {
      final qz = (ori['z'] as num?)?.toDouble() ?? 0;
      final qw = (ori['w'] as num?)?.toDouble() ?? 1;
      yaw = 2 * math.atan2(qz, qw);
    }
    valid = true;
  }
}
