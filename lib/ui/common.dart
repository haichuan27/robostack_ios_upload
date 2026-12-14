import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../pages/connect_page.dart';

/// 是否跑在 iOS（iPhone / iPad）上。
bool get isIOS => Platform.isIOS;

Future<void> openAppSettings(BuildContext context) async {
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectPage()));
}

/// 打开系统「设置」里本 App 的页面（iOS 才有意义）。
/// 用户误点「不允许」本地网络后，只能去系统设置改回来，这里给个直达入口。
Future<bool> openSystemSettings() async {
  if (!Platform.isIOS) return false;
  for (final u in ['app-settings:', 'App-Prefs:']) {
    try {
      if (await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication)) return true;
    } catch (_) {
      // 某些系统版本不支持该 scheme，继续试下一个
    }
  }
  return false;
}

/// iOS 本地网络权限说明（连不上机器人时最可能的原因）。
const String iosLocalNetworkHint =
    'iPhone 首次连接机器人会弹「允许查找并连接本地网络设备」，必须点「允许」。\n'
    '如果之前点了拒绝：设置 → 隐私与安全性 → 本地网络 → 打开本 App。';

void toast(BuildContext context, String msg, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ),
  );
}

String short(String s, [int max = 80]) => s.length <= max ? s : '${s.substring(0, max)}…';

AppConfig get cfg => AppConfig.instance;
