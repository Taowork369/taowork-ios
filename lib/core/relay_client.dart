import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'control_server.dart';

/// 跨网络控制中继配置。
/// App 只需主动外连这个固定公网地址，换 Wi-Fi / 5G / 任意 NAT 后都能自动重连，
/// 不再依赖同一局域网或内网穿透。发布网关会剥离 Authorization 头，因此令牌随
/// query 一起传递（分享码由发布网关校验）。
class RelayConfig {
  static const String baseUrl =
      'https://taowork-control-relay.app.workbuddy.host';
  static const String shareCode = 'TQNQIFRW6R';
  /// 令牌不入库，构建期通过 --dart-define=TW_RELAY_TOKEN=... 注入。
  static const String token = String.fromEnvironment('TW_RELAY_TOKEN');

  static Uri uri(String path, [Map<String, String>? extra]) {
    return Uri.parse('$baseUrl$path').replace(
      queryParameters: <String, String>{
        'sharecode': shareCode,
        'token': token,
        ...?extra,
      },
    );
  }

  static String get pageLink => '$baseUrl/?sharecode=$shareCode';

  static String get configText => <String>[
        'Tao work 跨网中继',
        '地址：$baseUrl',
        '分享码：$shareCode',
        '令牌：$token',
        '用法：POST $baseUrl/v1/call?sharecode=$shareCode&token=...&wait=15',
        '  body: {"action":"status","params":{}}',
        '动作：status / report.schema / report.draft / report.history / report.fill / '
        'shift.list / shift.add / shift.upsert / shift.import / shift.update / shift.delete / shift.conflicts / shift.summary / shift.export / '
        'shift.template.list / shift.template.save / shift.template.apply / shift.template.delete / '
        'shift.swap.list / shift.swap.add / shift.swap.update / shift.swap.delete / '
        'navigate / settings.update（含 theme.set / emoji.set / avatar.set / report.copy / report.clear / report.stamp）/ '
        'tv.sources / tv.source.add / tv.source.add-many / tv.source.delete / tv.source.delete-many / '
        'tv.source.clear / tv.source.delete-invalid / tv.source.retest / tv.source.test / '
        'tv.search / tv.search.exact / tv.search.fuzzy / tv.find / tv.episode / tv.detail / '
        'tv.favorite / tv.history / tv.history.clear / tv.favorites / tv.live.search / '
        'tv.ui / tv.play / tv.navigate / tv.refresh / '
        'cache.clear / data.clear / diagnostics / storage.restore / logs / ping',
      ].join('\n');
}

enum RelayState { idle, connecting, online, offline, paused }

/// 中继客户端：App 主动向固定公网中继建立长轮询，接收并执行小豆下发的指令。
/// - 前台常驻长轮询（每次 15 秒），断网/切网后自动指数退避重连；
/// - 退到后台时暂停（iOS 会挂起 App），回到前台立即重连；
/// - 指令直接转给本机 ControlServer 执行，结果回传中继（失败会暂存重试）。
class RelayClient extends ChangeNotifier with WidgetsBindingObserver {
  static final RelayClient _instance = RelayClient._internal();
  static RelayClient get instance => _instance;
  RelayClient._internal();

  // 长轮询单次 8 秒：更短的空闲连接更不容易被 WiFi 网关/透明代理中途掐断。
  static const Duration _pollWait = Duration(seconds: 8);

  RelayState _state = RelayState.idle;
  String? _lastError;
  DateTime? _lastOnlineAt;
  DateTime? _lastActionAt;
  String _lastAction = '';
  int _commandsHandled = 0;

  bool _started = false;
  bool _loopRunning = false;
  bool _foreground = true;
  int _failures = 0;
  // 首次连接/回到前台/断线重试时先用 wait=0 的快速探测请求立即确认在线，
  // 避免每次切 App 回来都要等完一整轮 8 秒长轮询才显示“在线”。
  bool _probeNext = true;
  HttpClient? _activeClient;
  final List<Map<String, dynamic>> _outbox = <Map<String, dynamic>>[];

  RelayState get state => _state;
  String? get lastError => _lastError;
  DateTime? get lastOnlineAt => _lastOnlineAt;
  DateTime? get lastActionAt => _lastActionAt;
  String get lastAction => _lastAction;
  int get commandsHandled => _commandsHandled;

  String get stateLabel {
    switch (_state) {
      case RelayState.idle:
        return '未启动';
      case RelayState.connecting:
        return '连接中';
      case RelayState.online:
        return '在线';
      case RelayState.offline:
        return '离线';
      case RelayState.paused:
        return '已暂停';
    }
  }

  bool get isOnline => _state == RelayState.online;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _foreground = true;
    _state = RelayState.connecting;
    _lastError = null;
    _probeNext = true;
    notifyListeners();
    _ensureLoop();
  }

  void stop() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    final client = _activeClient;
    _activeClient = null;
    client?.close(force: true);
    _state = RelayState.idle;
    notifyListeners();
  }

  /// 立即放弃当前连接并重新发起长轮询（切网或手动重试时调用）。
  void reconnect() {
    if (!_started) return;
    _failures = 0;
    _foreground = true;
    _probeNext = true;
    if (_state != RelayState.online) {
      _state = RelayState.connecting;
      _lastError = null;
      notifyListeners();
    }
    final client = _activeClient;
    _activeClient = null;
    client?.close(force: true);
    _ensureLoop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (!_started) return;
    if (lifecycle == AppLifecycleState.resumed) {
      _foreground = true;
      _failures = 0;
      _probeNext = true;
      _state = RelayState.connecting;
      _lastError = null;
      notifyListeners();
      // 后台期间旧连接可能已失效，回到前台立即重建。
      final client = _activeClient;
      _activeClient = null;
      client?.close(force: true);
      _ensureLoop();
    } else if (lifecycle == AppLifecycleState.paused ||
        lifecycle == AppLifecycleState.hidden) {
      _foreground = false;
      final client = _activeClient;
      _activeClient = null;
      client?.close(force: true);
      if (_state != RelayState.paused) {
        _state = RelayState.paused;
        notifyListeners();
      }
    }
  }

  void _ensureLoop() {
    if (_loopRunning || !_started) return;
    _loopRunning = true;
    unawaited(_runLoop().whenComplete(() => _loopRunning = false));
  }

  Future<void> _runLoop() async {
    while (_started) {
      if (!_foreground) {
        // 后台/暂停期间保持循环存活但不再占用网络，回前台后从下一轮继续。
        await Future<void>.delayed(const Duration(milliseconds: 200));
        continue;
      }
      HttpClient? client;
      try {
        await _flushOutbox();
        if (!_foreground) continue;

        client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 8)
          ..idleTimeout = const Duration(seconds: 3);
        _activeClient = client;
        final probe = _probeNext;
        _probeNext = false;
        final uri = RelayConfig.uri('/v1/app/poll', <String, String>{
          'wait': probe ? '0' : '${_pollWait.inSeconds}',
        });
        final req = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 8));
        // 每次轮询独立短连接：不复用可能已被代理/网关标记失效的 keep-alive 连接。
        req.persistentConnection = false;
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        req.headers.set(HttpHeaders.connectionHeader, 'close');
        final resp = await req
            .close()
            .timeout(_pollWait + const Duration(seconds: 8));
        final raw = await utf8.decoder
            .bind(resp)
            .join()
            .timeout(const Duration(seconds: 10));

        if (!_foreground) continue;
        if (resp.statusCode != 200) {
          throw HttpException('中继返回 HTTP ${resp.statusCode}');
        }
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic> || decoded['ok'] != true) {
          throw HttpException('中继响应异常');
        }
        _failures = 0;
        _markOnline();

        final cmd = decoded['command'];
        if (cmd is Map) {
          final command = Map<String, dynamic>.from(cmd);
          final id = command['id']?.toString() ?? '';
          final action = command['action']?.toString() ?? '';
          final params = command['params'] is Map
              ? Map<String, dynamic>.from(command['params'] as Map)
              : <String, dynamic>{};
          final result = await _executeLocal(action, params);
          _lastAction = action;
          _lastActionAt = DateTime.now();
          _commandsHandled += 1;
          if (id.isNotEmpty) {
            _outbox.add(<String, dynamic>{
              'id': id,
              'ok': result['code'] == 0,
              'code': result['code'],
              'message': result['message'],
              'data': result['data'],
            });
            if (_outbox.length > 30) _outbox.removeAt(0);
          }
          await _flushOutbox();
          notifyListeners();
        }
      } catch (e) {
        if (!_foreground) {
          if (_state != RelayState.paused) {
            _state = RelayState.paused;
            notifyListeners();
          }
        } else {
          _failures += 1;
          _probeNext = true;
          if (_failures == 1) {
            // 单次被掐断（切网、代理回收连接）很常见：不急着标红“离线”，
            // 立刻快速重连；连续失败才显示离线并按退避重试。
            _state = RelayState.connecting;
            _lastError = _describeError(e);
            notifyListeners();
          } else {
            _markOffline(e);
          }
          if (!_started) break;
          await Future<void>.delayed(_retryDelay());
        }
      } finally {
        if (identical(_activeClient, client)) _activeClient = null;
        client?.close(force: true);
      }
    }
  }

  Duration _retryDelay() {
    if (_failures <= 1) return const Duration(milliseconds: 350);
    if (_failures == 2) return const Duration(milliseconds: 1200);
    if (_failures == 3) return const Duration(seconds: 3);
    return const Duration(seconds: 5);
  }

  void _markOnline() {
    _lastOnlineAt = DateTime.now();
    final changed = _state != RelayState.online || _lastError != null;
    _state = RelayState.online;
    _lastError = null;
    if (changed) notifyListeners();
  }

  void _markOffline(Object error) {
    _state = RelayState.offline;
    _lastError = _describeError(error);
    notifyListeners();
  }

  String _describeError(Object error) {
    if (error is TimeoutException) return '中继响应超时，正在自动重试';
    if (error is SocketException) {
      return '无法连接公网中继（当前网络可能无外网或需要网页登录），正在自动重试';
    }
    if (error is HandshakeException) return '中继安全连接失败，正在重试';
    if (error is HttpException) {
      final msg = error.message;
      if (msg.toLowerCase().contains('connection closed')) {
        return '连接被当前网络中断（可能是 WiFi 需要网页登录/代理限制），正在自动重连';
      }
      return msg;
    }
    return '连接中断：$error';
  }

  Future<void> _flushOutbox() async {
    while (_outbox.isNotEmpty) {
      final item = _outbox.first;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 6);
      try {
        final req = await client
            .postUrl(RelayConfig.uri('/v1/app/result'))
            .timeout(const Duration(seconds: 8));
        req.persistentConnection = false;
        req.headers.set(HttpHeaders.connectionHeader, 'close');
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(item));
        final resp =
            await req.close().timeout(const Duration(seconds: 8));
        final raw = await utf8.decoder
            .bind(resp)
            .join()
            .timeout(const Duration(seconds: 8));
        if (resp.statusCode == 404) {
          // 中继已清理该指令（超时），不再重发。
          _outbox.removeAt(0);
          continue;
        }
        if (resp.statusCode != 200) {
          throw HttpException('回传结果 HTTP ${resp.statusCode}');
        }
        final decoded = jsonDecode(raw);
        if (decoded is! Map || decoded['ok'] != true) {
          throw HttpException('回传结果失败');
        }
        _outbox.removeAt(0);
      } finally {
        client.close(force: true);
      }
    }
  }

  static bool _asBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      return const <String>{'true', '1', 'on', 'yes', '开启', '是'}
          .contains(value.toLowerCase());
    }
    return false;
  }

  Future<Map<String, dynamic>> _executeLocal(
    String action,
    Map<String, dynamic> params,
  ) async {
    if (action == 'ping') {
      return <String, dynamic>{
        'code': 0,
        'message': 'pong',
        'data': <String, dynamic>{
          'app': 'Tao work',
          'version': '2.0.1',
          'relay': stateLabel,
          'online': true,
          'time': DateTime.now().toIso8601String(),
        },
      };
    }

    String method = 'GET';
    String path = '';
    switch (action) {
      case 'status':
        method = 'GET';
        path = '/api/status';
        break;
      case 'report.schema':
        method = 'GET';
        path = '/api/report/schema';
        break;
      case 'report.draft':
        method = 'GET';
        path = '/api/report/draft';
        break;
      case 'report.history':
        method = 'GET';
        path = '/api/report/history';
        break;
      case 'shift.list':
        method = 'GET';
        path = '/api/shift/list';
        break;
      case 'shift.conflicts':
        method = 'GET';
        path = '/api/shift/conflicts';
        break;
      case 'shift.summary':
        method = 'GET';
        path = '/api/shift/summary';
        break;
      case 'shift.export':
        method = 'GET';
        path = '/api/shift/export';
        break;
      case 'shift.template.list':
        method = 'GET';
        path = '/api/shift/template/list';
        break;
      case 'shift.swap.list':
        method = 'GET';
        path = '/api/shift/swap/list';
        break;
      case 'report.fill':
        method = 'POST';
        path = '/api/report/fill';
        break;
      case 'shift.add':
        method = 'POST';
        path = '/api/shift/add';
        break;
      case 'shift.upsert':
        method = 'POST';
        path = '/api/shift/upsert';
        break;
      case 'shift.import':
        method = 'POST';
        path = '/api/shift/import';
        break;
      case 'shift.update':
        method = 'POST';
        path = '/api/shift/update';
        break;
      case 'shift.delete':
        method = 'POST';
        path = '/api/shift/delete';
        break;
      case 'shift.template.save':
        method = 'POST';
        path = '/api/shift/template/save';
        break;
      case 'shift.template.apply':
        method = 'POST';
        path = '/api/shift/template/apply';
        break;
      case 'shift.template.delete':
        method = 'POST';
        path = '/api/shift/template/delete';
        break;
      case 'shift.swap.add':
        method = 'POST';
        path = '/api/shift/swap/add';
        break;
      case 'shift.swap.update':
        method = 'POST';
        path = '/api/shift/swap/update';
        break;
      case 'shift.swap.delete':
        method = 'POST';
        path = '/api/shift/swap/delete';
        break;
      case 'navigate':
        method = 'POST';
        path = '/api/navigate';
        break;
      case 'tv.sources':
        method = 'GET';
        path = '/api/tv/sources';
        break;
      case 'tv.source.add':
        method = 'POST';
        path = '/api/tv/source/add';
        break;
      case 'tv.source.add-many':
        method = 'POST';
        path = '/api/tv/source/add-many';
        break;
      case 'tv.source.delete':
        method = 'POST';
        path = '/api/tv/source/delete';
        break;
      case 'tv.source.delete-many':
        method = 'POST';
        path = '/api/tv/source/delete-many';
        break;
      case 'tv.source.clear':
        method = 'POST';
        path = '/api/tv/source/clear';
        break;
      case 'tv.source.delete-invalid':
        method = 'POST';
        path = '/api/tv/source/delete-invalid';
        break;
      case 'tv.source.retest':
        method = 'POST';
        path = '/api/tv/source/retest';
        break;
      case 'tv.source.test':
        method = 'POST';
        path = '/api/tv/source/test';
        break;
      case 'tv.search.exact':
        method = 'POST';
        path = '/api/tv/search';
        params = <String, dynamic>{...params, 'mode': 'exact'};
        break;
      case 'tv.search.fuzzy':
        method = 'POST';
        path = '/api/tv/search';
        params = <String, dynamic>{...params, 'mode': 'fuzzy'};
        break;
      case 'tv.search':
        method = 'POST';
        path = '/api/tv/search';
        break;
      case 'tv.find':
        method = 'POST';
        path = '/api/tv/find';
        break;
      case 'tv.episode':
        method = 'POST';
        path = '/api/tv/episode';
        break;
      case 'tv.detail':
        method = 'POST';
        path = '/api/tv/detail';
        break;
      case 'tv.favorite':
        method = 'POST';
        path = '/api/tv/favorite';
        break;
      case 'tv.history':
        method = 'GET';
        path = '/api/tv/history';
        break;
      case 'tv.history.clear':
        method = 'POST';
        path = '/api/tv/history/clear';
        break;
      case 'tv.favorites':
        method = 'GET';
        path = '/api/tv/favorites';
        break;
      case 'tv.live.search':
        method = 'POST';
        path = '/api/tv/live/search';
        break;
      case 'tv.ui':
        method = 'POST';
        path = '/api/tv/ui';
        break;
      case 'tv.play':
        method = 'POST';
        path = '/api/tv/play';
        break;
      case 'tv.navigate':
        method = 'POST';
        path = '/api/tv/navigate';
        break;
      case 'tv.refresh':
        method = 'POST';
        path = '/api/tv/refresh';
        break;
      case 'cache.clear':
        method = 'POST';
        path = '/api/cache/clear';
        break;
      case 'data.clear':
        method = 'POST';
        path = '/api/data/clear';
        break;
      case 'settings.update':
        method = 'POST';
        path = '/api/settings/update';
        break;
      // 小豆常用动作的语义别名：统一落到 settings.update，方便记忆与调用。
      case 'theme.set':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{
          'theme': params['mode'] ?? params['theme'] ?? 'toggle',
        };
        break;
      case 'emoji.set':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{
          'emojiOn': _asBool(params['on'] ?? params['emojiOn'] ?? true),
        };
        break;
      case 'avatar.set':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{
          'avatar': params['emoji'] ?? params['avatar'] ?? 'default',
        };
        break;
      case 'report.copy':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{'action': 'copy'};
        break;
      case 'report.clear':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{'action': 'clear'};
        break;
      case 'report.stamp':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{'action': 'stamp'};
        break;
      case 'report.quickcopy':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{'action': 'quickcopy'};
        break;
      case 'openwecom':
        method = 'POST';
        path = '/api/settings/update';
        params = <String, dynamic>{'action': 'openwecom'};
        break;
      case 'diagnostics':
        method = 'GET';
        path = '/api/diagnostics';
        break;
      case 'storage.restore':
        method = 'POST';
        path = '/api/storage/restore';
        break;
      case 'logs':
        method = 'GET';
        path = '/api/logs';
        break;
      default:
        return <String, dynamic>{
          'code': 1,
          'message': '不支持的 action：$action',
          'data': <String, dynamic>{},
        };
    }

    final control = ControlServer.instance;
    final port = control.port;
    if (!control.isRunning || port == 0) {
      return <String, dynamic>{
        'code': 1,
        'message': 'App 本地服务未就绪，请重启 App 后重试',
        'data': <String, dynamic>{},
      };
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      var uri = Uri.parse('http://127.0.0.1:$port$path');
      if (method == 'GET' && params.isNotEmpty) {
        uri = uri.replace(
          queryParameters: params.map(
            (key, value) => MapEntry(key, value?.toString() ?? ''),
          ),
        );
      }
      final req =
          method == 'POST' ? await client.postUrl(uri) : await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${control.token}',
      );
      if (method == 'POST') {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(params));
      }
      final resp = await req.close().timeout(const Duration(seconds: 8));
      final raw = await utf8.decoder
          .bind(resp)
          .join()
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final code = decoded['code'];
        final data = decoded['data'];
        return <String, dynamic>{
          'code': code is num ? code.toInt() : 1,
          'message': decoded['message']?.toString() ?? '',
          'data': data is Map
              ? Map<String, dynamic>.from(data)
              : <String, dynamic>{},
        };
      }
      return <String, dynamic>{
        'code': 1,
        'message': '本地服务返回异常',
        'data': <String, dynamic>{},
      };
    } catch (e) {
      return <String, dynamic>{
        'code': 1,
        'message': '执行失败：$e',
        'data': <String, dynamic>{},
      };
    } finally {
      client.close(force: true);
    }
  }
}
