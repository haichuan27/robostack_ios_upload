import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

/// rosbridge（ws://IP:9090）客户端：订阅话题、调用服务、rosapi 探测。
class RosBridge {
  RosBridge._();
  static final RosBridge instance = RosBridge._();

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  final Map<String, List<void Function(Map<String, dynamic>)>> _handlers = {};
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final Map<String, String> _subscribedTypes = {};
  int _seq = 0;

  bool connected = false;
  String lastError = '';
  final List<void Function()> _listeners = [];

  Timer? _retryTimer;
  bool _wantConnected = false;
  String _url = '';

  void addListener(void Function() f) => _listeners.add(f);
  void removeListener(void Function() f) => _listeners.remove(f);

  void _notify() {
    for (final f in List.of(_listeners)) {
      try {
        f();
      } catch (_) {}
    }
  }

  Future<void> connect(String url) async {
    if (connected && _url == url) return;
    _wantConnected = true;
    _url = url;
    _retryTimer?.cancel();
    await _closeQuietly();
    try {
      final ch = WebSocketChannel.connect(Uri.parse(url));
      await ch.ready.timeout(const Duration(seconds: 6));
      _channel = ch;
      connected = true;
      lastError = '';
      _notify();
      _sub = ch.stream.listen(
        (data) => _onData(data),
        onError: (e) {
          lastError = '连接出错：$e';
          _onClosed();
        },
        onDone: () {
          lastError = '连接已断开';
          _onClosed();
        },
      );
      // 断线重连后恢复订阅
      for (final entry in _subscribedTypes.entries.toList()) {
        _send({'op': 'subscribe', 'topic': entry.key, 'type': entry.value});
      }
    } catch (e) {
      lastError = '连不上 rosbridge（$e）';
      connected = false;
      _notify();
      _scheduleRetry();
    }
  }

  void _onClosed() {
    connected = false;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('rosbridge 已断开'));
    }
    _pending.clear();
    _notify();
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (!_wantConnected || _url.isEmpty) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 5), () {
      if (!connected) connect(_url);
    });
  }

  Future<void> disconnect() async {
    _wantConnected = false;
    _retryTimer?.cancel();
    await _closeQuietly();
    connected = false;
    _notify();
  }

  Future<void> _closeQuietly() async {
    try {
      await _sub?.cancel();
    } catch (_) {}
    _sub = null;
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    connected = false;
  }

  void _send(Map<String, dynamic> msg) {
    final ch = _channel;
    if (ch == null) throw StateError('rosbridge 未连接');
    ch.sink.add(jsonEncode(msg));
  }

  void _onData(dynamic data) {
    dynamic decoded;
    try {
      decoded = jsonDecode(data as String);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final msg = Map<String, dynamic>.from(decoded);
    final op = msg['op'];
    if (op == 'publish') {
      final topic = msg['topic'] as String?;
      if (topic == null) return;
      final payload = msg['msg'];
      if (payload is Map) {
        final handlers = _handlers[topic];
        if (handlers != null && handlers.isNotEmpty) {
          final m = Map<String, dynamic>.from(payload);
          for (final f in List.of(handlers)) {
            try {
              f(m);
            } catch (_) {}
          }
        }
      }
    } else if (op == 'service_response') {
      final id = msg['id'];
      final completer = _pending.remove(id);
      if (completer == null || completer.isCompleted) return;
      final values = msg['values'];
      if (msg['result'] == true) {
        completer.complete(values is Map ? Map<String, dynamic>.from(values) : <String, dynamic>{});
      } else {
        completer.completeError(StateError('服务调用失败：${msg['values']}'));
      }
    } else if (op == 'status') {
      final level = msg['level'];
      if (level == 'error' || level == 'warning') {
        lastError = '${msg['msg'] ?? ''}';
      }
    }
  }

  /// 订阅话题。type 必须正确（如 nav_msgs/OccupancyGrid）。
  void subscribe(String topic, String type, void Function(Map<String, dynamic>) onMessage) {
    _handlers.putIfAbsent(topic, () => <void Function(Map<String, dynamic>)>[]).add(onMessage);
    _subscribedTypes[topic] = type;
    if (!connected) return;
    _send({
      'op': 'subscribe',
      'id': 'sub_${_seq++}',
      'topic': topic,
      'type': type,
      'throttle_rate': 200,
      'queue_length': 1,
    });
  }

  void unsubscribe(String topic, [void Function(Map<String, dynamic>)? onMessage]) {
    final list = _handlers[topic];
    if (list != null) {
      if (onMessage != null) {
        list.remove(onMessage);
      } else {
        list.clear();
      }
      if (list.isNotEmpty) return; // 还有别的页面在用这个话题
    }
    _handlers.remove(topic);
    _subscribedTypes.remove(topic);
    if (!connected) return;
    try {
      _send({'op': 'unsubscribe', 'topic': topic});
    } catch (_) {}
  }

  /// 调用服务，返回 values 字典（超时抛异常）。
  Future<Map<String, dynamic>> callService(
    String service, {
    Map<String, dynamic> args = const {},
    Duration timeout = const Duration(seconds: 8),
  }) {
    if (!connected) {
      return Future.error(StateError('rosbridge 未连接'));
    }
    final id = 'srv_${_seq++}';
    final completer = Completer<Map<String, dynamic>>();
    _pending[id.hashCode] = completer;
    final msg = <String, dynamic>{'op': 'call_service', 'id': id, 'service': service};
    if (args.isNotEmpty) msg['args'] = args;
    _send(msg);
    return completer.future.timeout(timeout, onTimeout: () {
      _pending.remove(id.hashCode);
      throw TimeoutException('服务 $service 无响应');
    });
  }

  // ------------------------------------------------------------------ rosapi
  Future<List<String>> listTopics() async {
    final v = await callService('/rosapi/topics', timeout: const Duration(seconds: 6));
    final topics = (v['topics'] as List?)?.map((e) => '$e').toList() ?? <String>[];
    return topics;
  }

  Future<Map<String, String>> topicTypes() async {
    final v = await callService('/rosapi/topics', timeout: const Duration(seconds: 6));
    final topics = (v['topics'] as List?)?.map((e) => '$e').toList() ?? <String>[];
    final types = (v['types'] as List?)?.map((e) => '$e').toList() ?? <String>[];
    final out = <String, String>{};
    for (var i = 0; i < topics.length && i < types.length; i++) {
      out[topics[i]] = types[i];
    }
    return out;
  }

  Future<List<String>> listServices() async {
    final v = await callService('/rosapi/services', timeout: const Duration(seconds: 6));
    return (v['services'] as List?)?.map((e) => '$e').toList() ?? <String>[];
  }

  Future<List<String>> listNodes() async {
    final v = await callService('/rosapi/nodes', timeout: const Duration(seconds: 6));
    return (v['nodes'] as List?)?.map((e) => '$e').toList() ?? <String>[];
  }

  /// 查询某个话题的消息类型（用于动态订阅）
  Future<String> topicType(String topic) async {
    try {
      final v = await callService('/rosapi/topic_type',
          args: {'topic': topic}, timeout: const Duration(seconds: 5));
      return '${v['type'] ?? ''}';
    } catch (_) {
      return '';
    }
  }
}
