import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';

/// 导航坐标插件（navtool，端口 8632）的 HTTP 客户端。
class NavToolApi {
  NavToolApi(this.base);

  final String base;
  static const _timeout = Duration(seconds: 10);
  // 地图包含底图（可能几 MB），手机 WiFi 上 10 秒不够
  static const _bigTimeout = Duration(seconds: 90);

  // 登录会话（插件开启密码模式时使用）。所有 NavToolApi 实例共用一份。
  static String? _sid;
  static String _sidBase = '';

  Map<String, String> _cookie() =>
      (_sid != null && _sidBase == base) ? {'Cookie': 'navtool_session=$_sid'} : {};

  void _captureCookie(http.Response r) {
    final sc = r.headers['set-cookie'];
    if (sc == null) return;
    final m = RegExp(r'navtool_session=([^;,\s]*)').firstMatch(sc);
    if (m == null) return;
    final v = m.group(1) ?? '';
    _sid = v.isEmpty ? null : v;
    _sidBase = base;
  }

  /// 登录插件。插件没开密码时也会返回 ok（无需登录）。
  Future<Map<String, dynamic>> login(String password) async {
    try {
      final r = await http
          .post(
            Uri.parse('$base/api/login'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'X-NavTool-CSRF': '1',
            },
            body: jsonEncode({'password': password}),
          )
          .timeout(_timeout);
      _captureCookie(r);
      return await _decode(r);
    } catch (e) {
      return {'ok': false, 'error': '连不上插件服务（$e）'};
    }
  }

  /// 发请求；遇到 401（未登录/会话过期）且设置了密码时，自动登录一次再重试。
  Future<http.Response> _send(Future<http.Response> Function() send,
      [Duration timeout = _timeout]) async {
    var r = await send().timeout(timeout);
    _captureCookie(r);
    final pwd = AppConfig.instance.navtoolPassword;
    if (r.statusCode == 401 && pwd.isNotEmpty) {
      final res = await login(pwd);
      if (res['ok'] == true) {
        r = await send().timeout(timeout);
        _captureCookie(r);
      }
    }
    return r;
  }

  Future<Map<String, dynamic>> _decode(http.Response r) async {
    Map<String, dynamic> body;
    try {
      body = Map<String, dynamic>.from(jsonDecode(utf8.decode(r.bodyBytes)));
    } catch (_) {
      body = {'ok': false, 'error': '返回内容无法解析（HTTP ${r.statusCode}）'};
    }
    if (r.statusCode >= 400) {
      body['ok'] = false;
      body['error'] ??= 'HTTP ${r.statusCode}';
    }
    return body;
  }

  Future<Map<String, dynamic>> get(String path, {Duration timeout = _timeout}) async {
    try {
      final r = await _send(() => http.get(Uri.parse('$base$path'),
          headers: {'Accept': 'application/json', ..._cookie()}), timeout);
      return await _decode(r);
    } catch (e) {
      return {'ok': false, 'error': '连不上插件服务（$e）', 'hint': '确认机器人 IP、8632 端口和网页服务是否在运行'};
    }
  }

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body,
      {Duration timeout = _timeout}) async {
    try {
      final r = await _send(() => http.post(
            Uri.parse('$base$path'),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'X-NavTool-CSRF': '1',
              ..._cookie(),
            },
            body: jsonEncode(body),
          ), timeout);
      return await _decode(r);
    } catch (e) {
      return {'ok': false, 'error': '连不上插件服务（$e）', 'hint': '确认机器人 IP、8632 端口和网页服务是否在运行'};
    }
  }

  // ---------------------------------------------------------------- 状态
  Future<Map<String, dynamic>> state() => get('/api/state');
  Future<Map<String, dynamic>> doctor() => get('/api/doctor');
  Future<Map<String, dynamic>> bringupStatus() => get('/api/bringup/status');
  Future<Map<String, dynamic>> pickStatus() => get('/api/pick/status');

  Future<Map<String, dynamic>> bringupAction(String action) =>
      post('/api/bringup/$action', {});
  Future<Map<String, dynamic>> pickAction(String action) => post('/api/pick/$action', {});

  // ---------------------------------------------------------------- 文件/点位
  Future<Map<String, dynamic>> files() => get('/api/files');
  Future<Map<String, dynamic>> pose(String fileId) =>
      get('/api/pose?file=${Uri.encodeQueryComponent(fileId)}');
  Future<Map<String, dynamic>> backups(String fileId) =>
      get('/api/backups?file=${Uri.encodeQueryComponent(fileId)}');

  /// edits: [{"key": key, "values": {"x": 1.0, "y": 2.0, "yaw": 0.0}}]
  Future<Map<String, dynamic>> savePose(String fileId, List<Map<String, dynamic>> edits,
          {bool dryRun = false}) =>
      post('/api/pose/save', {'file': fileId, 'edits': edits, 'dry_run': dryRun});

  Future<Map<String, dynamic>> restore(String fileId, String backup) =>
      post('/api/pose/restore', {'file': fileId, 'backup': backup});

  Future<Map<String, dynamic>> activateScene(String scene) =>
      post('/api/scene/activate', {'scene': scene});

  // ---------------------------------------------------------------- 地图资源（插件 v6 接口）
  /// 机器人上的所有地图（场景）列表
  Future<Map<String, dynamic>> maps() => get('/api/maps');

  Future<Map<String, dynamic>> mapBundle(String scene) =>
      get('/api/map/bundle?scene=${Uri.encodeQueryComponent(scene)}', timeout: _bigTimeout);

  /// 保存到机器人；只传需要改的部分（rdm / grid_yaml / png_b64）
  Future<Map<String, dynamic>> saveMapBundle(
    String scene, {
    String? rdm,
    String? gridYaml,
    String? pngB64,
  }) {
    final body = <String, dynamic>{'scene': scene};
    if (rdm != null) body['rdm'] = rdm;
    if (gridYaml != null) body['grid_yaml'] = gridYaml;
    if (pngB64 != null) body['png_b64'] = pngB64;
    return post('/api/map/bundle', body, timeout: _bigTimeout);
  }
}
