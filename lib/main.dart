import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'config.dart';
import 'map_editor_page.dart';
import 'pages/mapping_page.dart';
import 'pages/plugin_page.dart';
import 'pages/status_page.dart';
import 'pages/task_page.dart';
import 'ui/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 全 App 深色主题：iPhone 状态栏用浅色图标，避免深色背景上看不清。
  // statusBarBrightness 在 iOS 上表示「背景明暗」，深色背景要填 Brightness.dark。
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0xFF161D28),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  await AppConfig.instance.load();
  runApp(const RobostackApp());
}

class RobostackApp extends StatelessWidget {
  const RobostackApp({super.key});
  @override
  Widget build(BuildContext context) {
    // 沿用原软件的深蓝底色和品牌蓝
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF308CC6),
      brightness: Brightness.dark,
    ).copyWith(surface: const Color(0xFF161D28), primary: const Color(0xFF4FA8E0));
    return MaterialApp(
      title: 'Robostack 手机版',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
      ),
      // 注：转场动画不用自己配。Flutter 3.50 的 PageTransitionsTheme 默认就是
      // iOS/macOS → CupertinoPageTransitionsBuilder（自带左缘右滑返回），
      // Android → PredictiveBackPageTransitionsBuilder（Android 14+ 预测式返回）。
      builder: (context, child) {
        // iOS「设置 → 显示与亮度 → 文字大小」可调到很大，会把表格/按钮撑破。
        // 统一把文字缩放限制在 0.9~1.3 倍，保证界面不散架。
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3),
          ),
          child: child!,
        );
      },
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int index = 0;

  @override
  void initState() {
    super.initState();
    // 还没填过机器人地址：直接带到「连接设置」
    if (AppConfig.instance.robotIp.trim().isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openAppSettings(context);
      });
    }
  }

  static const _pages = <Widget>[
    StatusPage(),
    MappingPage(),
    MapEditorPage(),
    TaskPage(),
    PluginPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: index, children: _pages),
      // NavigationBar 内部自带 SafeArea，已经让开了 iPhone 底部小黑条，
      // 所以各页面内部不要再包一层底部 SafeArea（否则会多出一条空白）。
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.speed), label: '状态'),
          NavigationDestination(icon: Icon(Icons.explore_outlined), label: '建图'),
          NavigationDestination(icon: Icon(Icons.edit_road), label: '地图'),
          NavigationDestination(icon: Icon(Icons.event_note_outlined), label: '任务'),
          NavigationDestination(icon: Icon(Icons.web), label: '插件'),
        ],
      ),
    );
  }
}
