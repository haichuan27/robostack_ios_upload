import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../config.dart';
import '../ui/common.dart';

class PluginPage extends StatefulWidget {
  const PluginPage({super.key});
  @override
  State<PluginPage> createState() => _PluginPageState();
}

class _PluginPageState extends State<PluginPage> {
  late WebViewController controller;
  bool loading = true;
  String error = '';
  String url = '';

  /// iOS 用 WKWebView，并打开「左缘右滑返回上一页」，符合 iPhone 用户习惯；
  /// Android 保持默认 WebView。
  WebViewController _createController() {
    if (Platform.isIOS) {
      final c = WebViewController.fromPlatformCreationParams(
        WebKitWebViewControllerCreationParams(),
      );
      final platform = c.platform;
      if (platform is WebKitWebViewController) {
        platform.setAllowsBackForwardNavigationGestures(true);
      }
      return c;
    }
    return WebViewController();
  }

  @override
  void initState() {
    super.initState();
    _build();
  }

  void _build() {
    url = AppConfig.instance.navtoolBase;
    loading = true;
    error = '';
    controller = _createController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF161D28))
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => loading = true);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => loading = false);
        },
        onWebResourceError: (e) {
          if (mounted) {
            setState(() {
              loading = false;
              error = '加载失败：${e.description}（${e.errorCode}）';
            });
          }
        },
      ))
      ..loadRequest(Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('插件 · ${AppConfig.instance.robotIp}'),
        actions: [
          IconButton(
              tooltip: '刷新',
              onPressed: () => setState(_build),
              icon: const Icon(Icons.refresh)),
          IconButton(
              tooltip: '设置',
              onPressed: () async {
                await openAppSettings(context);
                if (mounted) setState(_build);
              },
              icon: const Icon(Icons.settings)),
        ],
      ),
      body: Stack(children: [
        if (error.isEmpty) WebViewWidget(controller: controller),
        if (error.isNotEmpty)
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_off, size: 56, color: Colors.orangeAccent),
                const SizedBox(height: 12),
                Text(
                    '$error\n\n目标地址：$url\n\n请确认机器人已开机、网页插件服务在运行（端口 ${AppConfig.instance.navtoolPort}）。',
                    textAlign: TextAlign.center),
                if (isIOS) ...[
                  const SizedBox(height: 12),
                  Text(iosLocalNetworkHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                    onPressed: () => setState(_build),
                    icon: const Icon(Icons.refresh),
                    label: const Text('重试')),
                if (isIOS) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                      onPressed: openSystemSettings,
                      icon: const Icon(Icons.settings),
                      label: const Text('打开系统设置')),
                ],
              ]),
            ),
          ),
        if (loading && error.isEmpty)
          const Center(child: CircularProgressIndicator()),
      ]),
    );
  }
}
