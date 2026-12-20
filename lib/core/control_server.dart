import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../features/media/core/models.dart';
import '../features/media/media_state.dart';
import '../features/report/report_logic.dart';
import 'app_state.dart';
import 'safe_store.dart';
import 'shift_actions.dart';
import 'storage.dart';
import 'theme.dart';

/// App 内置本地 HTTP 控制服务，供小豆 / 外部脚本通过 HTTP 调用 App 能力。
/// 监听 0.0.0.0（所有网卡），同一局域网可直接访问；跨网络需配合内网穿透。
/// 所有接口统一返回 {code, message, data}，Bearer Token 鉴权。
class ControlServer {
  static ControlServer? _instance;
  static ControlServer get instance => _instance ??= ControlServer._internal();
  ControlServer._internal();

  /// 监听所有 IPv4 网卡，供局域网 / 内网穿透访问。
  static const String listenHost = '0.0.0.0';

  HttpServer? _server;
  String _token = '';
  final List<Map<String, dynamic>> _logs = <Map<String, dynamic>>[];
  final StreamController<int> _navController = StreamController<int>.broadcast();
  final StreamController<Map<String, String>> _reportFillController =
      StreamController<Map<String, String>>.broadcast();
  List<String> _lanEndpoints = <String>[];

  AppState? _appStateRef;
  AppState get _appState => _appStateRef!;
  void bindAppState(AppState value) => _appStateRef = value;

  MediaState? _mediaRef;
  MediaState? get mediaState => _mediaRef;
  void bindMediaState(MediaState value) => _mediaRef = value;

  ThemeController? _themeRef;
  ThemeController? get theme => _themeRef;
  void bindTheme(ThemeController value) => _themeRef = value;

  /// 远程动作：把报数页的即时操作（复制/清空/印章）交给页面处理。
  final StreamController<String> actionEvents =
      StreamController<String>.broadcast();
  Stream<String> get actionStream => actionEvents.stream;
  void emitAction(String action) {
    if (!actionEvents.isClosed) actionEvents.add(action);
  }

  String get token => _token;
  List<Map<String, dynamic>> get logs => List.unmodifiable(_logs);
  bool get isRunning => _server != null;
  int get port => _server?.port ?? 0;

  /// 当前手机在局域网内可被访问的完整地址（如 http://192.168.1.8:18888）。
  List<String> get lanEndpoints => List.unmodifiable(_lanEndpoints);

  /// 小豆导航指令：App 前台时切到对应标签（0 报数 / 1 排班 / 2 我的）。
  Stream<int> get navigateEvents => _navController.stream;

  /// 小豆代填报数：报数页监听后把值写入当前输入框（App 前台立即生效）。
  Stream<Map<String, String>> get reportFillEvents =>
      _reportFillController.stream;

  /// 启动服务。返回实际端口。
  Future<int> start({int port = 18888}) async {
    if (_server != null) return port;
    _token = _loadOrCreateToken();

    final router = Router()
      ..get('/api/status', _status)
      ..get('/api/report/schema', _reportSchema)
      ..get('/api/report/draft', _getDraft)
      ..get('/api/report/history', _getHistory)
      ..get('/api/shift/list', _getShifts)
      ..get('/api/shift/summary', _shiftSummary)
      ..get('/api/shift/conflicts', _shiftConflicts)
      ..get('/api/shift/export', _shiftExport)
      ..get('/api/shift/template/list', _shiftTemplateList)
      ..get('/api/shift/swap/list', _shiftSwapList)
      ..post('/api/report/fill', _fillReport)
      ..post('/api/shift/add', _addShift)
      ..post('/api/shift/upsert', _upsertShift)
      ..post('/api/shift/import', _importShifts)
      ..post('/api/shift/update', _updateShift)
      ..post('/api/shift/delete', _deleteShift)
      ..post('/api/shift/template/save', _shiftTemplateSave)
      ..post('/api/shift/template/apply', _shiftTemplateApply)
      ..post('/api/shift/template/delete', _shiftTemplateDelete)
      ..post('/api/shift/swap/add', _shiftSwapAdd)
      ..post('/api/shift/swap/update', _shiftSwapUpdate)
      ..post('/api/shift/swap/delete', _shiftSwapDelete)
      ..post('/api/navigate', _navigate)
      ..post('/api/settings/update', _updateSettings)
      ..get('/api/diagnostics', _diagnostics)
      ..post('/api/storage/restore', _restoreStorage)
      ..get('/api/logs', _getLogs)
      ..get('/api/media/status', _mediaStatus)
      ..get('/api/media/source/list', _mediaSourceList)
      ..post('/api/media/source/add', _mediaSourceAdd)
      ..post('/api/media/source/add-many', _mediaSourceAddMany)
      ..post('/api/media/source/delete', _mediaSourceDelete)
      ..post('/api/media/source/select', _mediaSourceSelect)
      ..post('/api/media/source/test', _mediaSourceTest)
      ..post('/api/media/search', _mediaSearch)
      ..post('/api/media/find', _mediaFind)
      ..post('/api/media/detail', _mediaDetail)
      ..post('/api/media/play', _mediaPlay)
      ..post('/api/media/favorite', _mediaFavorite)
      ..get('/api/media/history', _mediaHistory)
      ..post('/api/media/history/clear', _mediaHistoryClear)
      ..post('/api/media/navigate', _mediaNavigate)
      ..post('/api/media/cache/clear', _mediaCacheClear);

    final handler = Pipeline()
        .addMiddleware(_errors)
        .addMiddleware(_auth)
        .addMiddleware(_deprecatedTv)
        .addMiddleware(_mediaWriteGate)
        .addMiddleware(_logRequests)
        .addHandler(router.call);

    try {
      _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
    } on SocketException {
      // 端口被占用时让系统分配
      _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, 0);
    }
    await _refreshLanEndpoints();
    // iOS 14+ 接收局域网连接需要「本地网络」授权；启动时发一个广播包尽早触发系统弹窗。
    await _promptLocalNetworkPermission();
    Timer(const Duration(seconds: 3), () {
      if (_server != null) _refreshLanEndpoints();
    });
    return _server!.port;
  }

  Future<void> _promptLocalNetworkPermission() async {
    if (!Platform.isIOS) return;
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.send(const <int>[0], InternetAddress('255.255.255.255'), 9);
    } catch (_) {
      // 忽略：仅用于尽早触发系统「本地网络」授权弹窗。
    } finally {
      socket?.close();
    }
  }

  Future<void> _refreshLanEndpoints() async {
    final p = _server?.port ?? 0;
    if (p == 0) return;
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final list = <String>[];
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          list.add('http://$ip:$p');
        }
      }
      _lanEndpoints = list;
    } catch (_) {
      // 无网络或系统尚未授予本地网络权限时忽略。
    }
  }

  Future<void> stop() async {
    await _server?.close();
    _server = null;
  }

  String _loadOrCreateToken() {
    final existing = Storage.getString(StorageKeys.controlToken);
    if (existing != null && existing.isNotEmpty) return existing;
    final token = 'tw_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    Storage.setString(StorageKeys.controlToken, token);
    return token;
  }

  /// 兜底异常中间件：任何接口抛出未捕获异常都回 JSON（含 error / stack），
  /// 避免 shelf 返回纯文本 "Internal Server Error" 让外层只看到 FormatException。
  Middleware get _errors => (Handler inner) => (Request request) async {
        try {
          return await inner(request);
        } catch (e, stack) {
          final trace = stack.toString().split('\n').take(12).join('\n');
          _logs.insert(0, <String, dynamic>{
            'time': DateTime.now().toIso8601String(),
            'method': request.method,
            'path': request.url.path,
            'status': 200,
            'ms': 0,
            'error': '$e',
          });
          if (_logs.length > 100) _logs.removeLast();
          return _json(200, 1, '本地接口内部错误：$e', <String, dynamic>{
            'error': '$e',
            'stack': trace,
          });
        }
      };

  Middleware get _auth => (Handler inner) => (Request request) async {
        final header = request.headers['authorization'] ?? '';
        if (!header.startsWith('Bearer ') ||
            header.substring(7).trim() != _token) {
          return _json(401, 2, '鉴权失败', <String, dynamic>{});
        }
        return inner(request);
      };

  /// 旧 tv.* 明确返回 410，禁止静默 404 让小豆误判为「已执行」。
  Middleware get _deprecatedTv => (Handler inner) => (Request request) async {
        if (request.url.path.startsWith('/api/tv/')) {
          return _json(410, 410, 'tv.* deprecated, use media.*',
              <String, dynamic>{'deprecated': true});
        }
        return inner(request);
      };

  /// 迁移未完成时，media.* 写动作返回 423，小豆侧可重试。
  bool _migrationBlocked() {
    final MediaState? m = _mediaRef;
    return m != null && !m.migrationDone;
  }

  Response get _migrationInProgress => _json(
        423,
        423,
        'migration in progress',
        <String, dynamic>{'retryable': true},
      );

  /// media.* 写动作统一门闸：迁移检查 + 幂等键去重。
  /// 这样每个 handler 不必各自实现，Agent 重试不会重复产生副作用。
  static const Set<String> _mediaWritePaths = <String>{
    '/api/media/source/add',
    '/api/media/source/add-many',
    '/api/media/source/delete',
    '/api/media/source/select',
    '/api/media/source/test',
    '/api/media/play',
    '/api/media/favorite',
    '/api/media/history/clear',
    '/api/media/navigate',
    '/api/media/cache/clear',
  };

  final Map<String, DateTime> _idempotencySeen = <String, DateTime>{};

  Middleware get _mediaWriteGate => (Handler inner) => (Request request) async {
        final String path = request.url.path;
        if (request.method != 'POST' ||
            !path.startsWith('/api/media/') ||
            !_mediaWritePaths.contains(path)) {
          return inner(request);
        }
        if (_migrationBlocked()) return _migrationInProgress;

        final String raw = await request.readAsString();
        Map<String, dynamic>? body;
        try {
          final Object? decoded = jsonDecode(raw);
          if (decoded is Map) body = Map<String, dynamic>.from(decoded);
        } on Object {
          body = null;
        }
        final String key = (body?['idempotencyKey'] ?? '').toString();
        if (key.isNotEmpty) {
          final String cacheKey = '$path:$key';
          final DateTime? seen = _idempotencySeen[cacheKey];
          if (seen != null &&
              DateTime.now().difference(seen) < const Duration(hours: 24)) {
            _logs.insert(0, <String, dynamic>{
              'time': DateTime.now().toIso8601String(),
              'path': path,
              'status': 200,
              'ms': 0,
              'error': 'idempotent replay: $key',
            });
            return _json(200, 0, 'duplicate request ignored', <String, dynamic>{
              'idempotent': true,
              'key': key,
            });
          }
          _idempotencySeen[cacheKey] = DateTime.now();
          if (_idempotencySeen.length > 500) {
            _idempotencySeen.remove(_idempotencySeen.keys.first);
          }
        }

        // 记录来源标记（user / agent），供诊断页读取。
        final String source = (body?['source'] ?? 'agent').toString();
        _lastAgentAction = <String, dynamic>{
          'time': DateTime.now().toIso8601String(),
          'path': path,
          'source': source,
          'key': key,
        };

        final Request rebuilt = Request(
          request.method,
          request.url,
          headers: request.headers,
          body: raw,
        );
        return inner(rebuilt);
      };

  Map<String, dynamic>? _lastAgentAction;
  Map<String, dynamic>? get lastAgentAction => _lastAgentAction;

  Middleware get _logRequests => (Handler inner) => (Request request) async {
        final sw = Stopwatch()..start();
        final response = await inner(request);
        sw.stop();
        _logs.insert(0, <String, dynamic>{
          'time': DateTime.now().toIso8601String(),
          'method': request.method,
          'path': request.url.path,
          'status': response.statusCode,
          'ms': sw.elapsedMilliseconds,
        });
        if (_logs.length > 100) _logs.removeLast();
        return response;
      };

  Response _json(int status, int code, String message, Object data) =>
      Response(
        status,
        headers: <String, String>{
          'content-type': 'application/json; charset=utf-8',
          'access-control-allow-origin': '*',
        },
        body: jsonEncode(<String, dynamic>{
          'code': code,
          'message': message,
          'data': data,
        }),
      );

  Future<Response> _status(Request request) async {
    await _refreshLanEndpoints();
    final schema = _buildReportSchema();
    // 把字段名与「自定义类目名称 ↔ key」映射直接塞进 status，确保小豆即使
    // 调用 report.schema 受阻，也能从 status 一次拿到完整填写字典。
    final nameToKey = <String, String>{};
    for (final f in (schema['fields'] as List)) {
      final key = f['key'].toString();
      nameToKey[f['label'].toString()] = key;
      for (final a in (f['aliases'] as List)) {
        nameToKey[a.toString()] = key;
      }
    }
    for (final c in (schema['custom_fields'] as List)) {
      final keys = (c['value_keys'] as List).cast<String>();
      final label = c['label'].toString().trim();
      if (label.isNotEmpty) nameToKey[label] = keys.first;
      nameToKey[c['key'].toString()] = keys.first;
    }
    return _json(200, 0, 'ok', <String, dynamic>{
      'app': 'Tao work',
      'version': '2.1.0',
      'device': Platform.operatingSystem,
      'nickname': _appState.nickname,
      'server': 'local',
      'bind': listenHost,
      'port': port,
      'lan': _lanEndpoints,
      'report_hint': <String, dynamic>{
        'schema_action': 'report.schema',
        'fill_action': 'report.fill',
        'name_to_key': nameToKey,
        'custom_fields': schema['custom_fields'],
        'tip': '报数字段名与 key 映射见 name_to_key；自定义类目名称直接用 label 填 report.fill，别名会自动归一。',
      },
      'endpoints': const <String>[
        'GET /api/status',
        'GET /api/report/schema',
        'GET /api/report/draft',
        'GET /api/report/history',
        'GET /api/shift/list',
        'GET /api/shift/summary',
        'GET /api/shift/conflicts',
        'GET /api/shift/export',
        'GET /api/shift/template/list',
        'GET /api/shift/swap/list',
        'POST /api/report/fill',
        'POST /api/shift/add',
        'POST /api/shift/upsert',
        'POST /api/shift/import',
        'POST /api/shift/update',
        'POST /api/shift/delete',
        'POST /api/shift/template/save',
        'POST /api/shift/template/apply',
        'POST /api/shift/template/delete',
        'POST /api/shift/swap/add',
        'POST /api/shift/swap/update',
        'POST /api/shift/swap/delete',
        'POST /api/navigate',
        'POST /api/settings/update',
        'GET /api/diagnostics',
        'POST /api/storage/restore',
        'GET /api/logs',
        'GET /api/media/status',
        'GET /api/media/source/list',
        'POST /api/media/source/add',
        'POST /api/media/source/add-many',
        'POST /api/media/source/delete',
        'POST /api/media/source/select',
        'POST /api/media/source/test',
        'POST /api/media/search',
        'POST /api/media/find',
        'POST /api/media/detail',
        'POST /api/media/play',
        'POST /api/media/favorite',
        'GET /api/media/history',
        'POST /api/media/history/clear',
        'POST /api/media/navigate',
        'POST /api/media/cache/clear',
      ],
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  Future<Response> _getDraft(Request request) async {
    final list = Storage.getJsonList(StorageKeys.reportDrafts);
    return _json(200, 0, 'ok', <String, dynamic>{
      'count': list.length,
      'items': list.take(20).toList(),
    });
  }

  Future<Response> _getHistory(Request request) async {
    final list = Storage.getJsonList(StorageKeys.reportHistory);
    return _json(200, 0, 'ok', <String, dynamic>{
      'count': list.length,
      'items': list.take(50).toList(),
    });
  }

  /// 报数字段清单（标签、key、分组、计算规则、可接受别名、当前自定义类目）。
  /// 供小豆直接读取后按 key 代填，不需要猜字段名。
  Map<String, dynamic> _buildReportSchema() {
    final fields = <Map<String, dynamic>>[
      <String, dynamic>{
        'key': 'comps', 'label': 'Comps', 'group': '基础数据',
        'type': 'number', 'unit': '%', 'aliases': <String>['Comps', 'comps%', 'Comps%'],
      },
      <String, dynamic>{
        'key': 'fp', 'label': 'FP', 'group': '基础数据',
        'type': 'number', 'unit': '%', 'aliases': <String>['FP'],
      },
      <String, dynamic>{
        'key': 'sales', 'label': 'Sales', 'group': '基础数据',
        'type': 'number', 'unit': '', 'aliases': <String>['Sales'],
      },
      <String, dynamic>{
        'key': 'adt', 'label': 'ADT', 'group': '基础数据',
        'type': 'number', 'unit': '', 'aliases': <String>['ADT'],
      },
      <String, dynamic>{
        'key': 'at', 'label': 'AT', 'group': '基础数据',
        'type': 'number', 'unit': '', 'aliases': <String>['AT'],
      },
      <String, dynamic>{
        'key': 'posAdt', 'label': 'POS ADT', 'group': '基础数据',
        'type': 'number', 'unit': '', 'aliases': <String>['POS ADT', 'pos_adt', 'posadt'],
      },
      <String, dynamic>{
        'key': 'mopAdt', 'label': 'MOP ADT', 'group': '基础数据',
        'type': 'number', 'unit': '', 'aliases': <String>['MOP ADT', 'mop_adt', 'mopadt'],
      },
      <String, dynamic>{
        'key': 'sr', 'label': 'SR usd/upt', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['SR usd/upt', 'SR'],
        'display': '手填值/ADT×1000',
      },
      <String, dynamic>{
        'key': 'foodUsd', 'label': 'Food USD/upt', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['Food USD/upt', 'food_usd', 'foodusd'],
        'display': '手填值/ADT×1000',
      },
      <String, dynamic>{
        'key': 'foodStore', 'label': 'Food in store upt', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['Food in store upt', 'food_store', 'foodstore', 'Food in store UPT'],
        'display': '手填值/POS ADT×1000',
      },
      <String, dynamic>{
        'key': 'mer', 'label': 'MER', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['MER'],
      },
      <String, dynamic>{
        'key': 'cupMix', 'label': '升杯/加类', 'group': '其他数据',
        'type': 'text', 'unit': '', 'aliases': <String>['升杯/加类'],
      },
      <String, dynamic>{
        'key': 'mopScan', 'label': 'Mop 扫码率', 'group': '其他数据',
        'type': 'number', 'unit': '%', 'aliases': <String>['Mop 扫码率', 'mop_scan', 'mopscan'],
      },
      <String, dynamic>{
        'key': 'ext', 'label': '延伸服务', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['延伸服务'],
      },
      <String, dynamic>{
        'key': 'lto', 'label': 'lto', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['lto', 'LTO'],
      },
      <String, dynamic>{
        'key': 'bev1', 'label': 'Bev 数值1', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['Bev 数值1', 'Bev1'],
      },
      <String, dynamic>{
        'key': 'bev2', 'label': 'Bev 数值2', 'group': '其他数据',
        'type': 'number', 'unit': '', 'aliases': <String>['Bev 数值2', 'Bev2'],
      },
    ];
    final custom = <Map<String, dynamic>>[];
    for (final raw in Storage.getJsonList('report_custom_fields')) {
      final field = CustomField.fromJson(raw);
      if (field.id.isEmpty) continue;
      final ratio = field.rule == 'ratio';
      custom.add(<String, dynamic>{
        'key': field.id,
        'label': field.label,
        'group': '自定义类目',
        'type': ratio ? 'text' : 'number',
        'rule': field.rule,
        'base': field.rule == 'base' ? field.base : null,
        'value_keys': ratio
            ? <String>['${field.id}1', '${field.id}2']
            : <String>[field.id],
      });
    }
    final aliases = <String, String>{};
    void addAlias(String alias, String key) {
      final a = alias.trim().toLowerCase();
      if (a.isNotEmpty) aliases[a] = key;
    }
    for (final f in fields) {
      final key = f['key'].toString();
      addAlias(key, key);
      addAlias(f['label'].toString(), key);
      for (final a in (f['aliases'] as List)) {
        addAlias(a.toString(), key);
      }
    }
    for (final c in custom) {
      final keys = c['value_keys'] as List;
      addAlias(c['key'].toString(), keys.first.toString());
      for (final k in keys) {
        addAlias(k.toString(), k.toString());
      }
      final label = c['label'].toString().trim();
      if (label.isNotEmpty && c['rule'] != 'ratio') {
        addAlias(label, keys.first.toString());
      }
    }
    return <String, dynamic>{
      'version': 1,
      'fields': fields,
      'custom_fields': custom,
      'aliases': aliases,
      'readonly': <String>['bevApu'],
      'entry_schema': <String, dynamic>{
        'keys': <String>['id', 'createdAt', 'values', 'images'],
        'value_type': 'string',
      },
      'storage_keys': <String, dynamic>{
        'draft': StorageKeys.reportDrafts,
        'history': StorageKeys.reportHistory,
        'custom_fields': 'report_custom_fields',
        'shifts': StorageKeys.shifts,
      },
      'example': <String, dynamic>{
        'action': 'report.fill',
        'params': <String, dynamic>{
          'values': <String, String>{
            'sales': '10320.5',
            'adt': '233',
            'foodStore': '20',
          },
        },
      },
    };
  }

  Future<Response> _reportSchema(Request request) async =>
      _json(200, 0, 'ok', _buildReportSchema());

  /// 把外部传入的 values 归一到真实字段 key（支持 key、标签、别名），并收集未知字段。
  Map<String, dynamic> _normalizeReportValues(Map raw) {
    final schema = _buildReportSchema();
    final aliases = (schema['aliases'] as Map).cast<String, String>();
    final out = <String, String>{};
    final unknown = <String>[];
    raw.forEach((key, value) {
      final k = key.toString().trim();
      if (k.isEmpty) return;
      final resolved = aliases[k.toLowerCase()];
      if (resolved == null) {
        unknown.add(k);
        return;
      }
      out[resolved] = value == null ? '' : value.toString().trim();
    });
    return <String, dynamic>{'values': out, 'unknown': unknown};
  }

  Future<Response> _getShifts(Request request) async {
    final list = Storage.getJsonList(StorageKeys.shifts);
    return _json(200, 0, 'ok', <String, dynamic>{
      'count': list.length,
      'items': list.take(200).toList(),
    });
  }

  Future<Response> _fillReport(Request request) async {
    final draftsKey = StorageKeys.reportDrafts;
    try {
      final body = await _readJson(request);
      if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
      final values = body['values'];
      if (values is! Map) {
        return _json(200, 1, 'values 必须是对象', <String, dynamic>{});
      }
      final normalized = _normalizeReportValues(values);
      final clean = (normalized['values'] as Map).cast<String, String>();
      final unknown = (normalized['unknown'] as List).cast<String>();
      if (unknown.isNotEmpty) {
        return _json(
            200, 1, '存在未识别的字段键，未写入；请先调用 report.schema 查看字段清单',
            <String, dynamic>{
              'unknown_keys': unknown,
              'hint': '可用字段 key/别名见 report.schema，例如 Food in store upt 的 key 是 foodStore',
            });
      }
      if (clean.isEmpty) {
        return _json(200, 1, 'values 为空，未写入', <String, dynamic>{});
      }

      final existing = Storage.getJsonList(draftsKey);
      final drafts = List<Map<String, dynamic>>.of(existing);
      final before = drafts.length;
      drafts.insert(0, <String, dynamic>{
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'createdAt': DateTime.now().toIso8601String(),
        'values': clean,
        'images': <String>[],
        'source': 'xiaodou',
      });
      final result = await SafeStore.writeJsonList(draftsKey, drafts);
      var applied = false;
      if (result.ok && _reportFillController.hasListener) {
        try {
          _reportFillController.add(clean);
          applied = true;
        } catch (e) {
          // 前台页面监听异常不应影响已落库的草稿，把原因带回给小豆。
          return _json(200, 0, '已写入报数草稿，但同步到报数页失败：$e',
              <String, dynamic>{
            'count': Storage.getJsonList(draftsKey).length,
            'values': clean,
            'applied_to_page': false,
            'verified': true,
            'restored': result.restored,
            'write_message': result.message,
          });
        }
      }
      return _json(200, result.ok ? 0 : 1,
          result.ok ? '已填入报数草稿并同步到报数页' : result.message,
          <String, dynamic>{
            'count': Storage.getJsonList(draftsKey).length,
            'drafts_before': before,
            'values': clean,
            'applied_to_page': applied,
            'verified': result.ok,
            'restored': result.restored,
            'storage_key': draftsKey,
            'write_ok': result.ok,
            'write_message': result.message,
          });
    } catch (e, stack) {
      final trace = stack.toString().split('\n').take(12).join('\n');
      return _json(200, 1, '写入报数草稿失败：$e', <String, dynamic>{
        'error': '$e',
        'stack': trace,
        'storage_key': draftsKey,
        'drafts_before': null,
      });
    }
  }

  /// 新增班次：委托统一动作层，与 App 界面共用同一套校验 / 冲突 / 写入逻辑。
  Future<Response> _addShift(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    final result = await ShiftActions().add(body);
    return _actionsResponse(result);
  }

  /// 幂等写入：存在则覆盖，不存在才新增，避免批量导入撞车。
  Future<Response> _upsertShift(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().upsert(body));
  }

  Future<Response> _importShifts(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().importShifts(body));
  }

  Future<Response> _updateShift(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().update(body));
  }

  Future<Response> _deleteShift(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().delete(body));
  }

  Future<Response> _shiftConflicts(Request request) async =>
      _actionsResponse(ShiftActions().validateAll());

  Future<Response> _shiftSummary(Request request) async {
    final start = request.url.queryParameters['start'];
    final end = request.url.queryParameters['end'];
    return _json(200, 0, 'ok', ShiftActions().summary(start: start, end: end));
  }

  Future<Response> _shiftExport(Request request) async {
    final q = request.url.queryParameters;
    final format = (q['format'] ?? 'text').toLowerCase();
    final data = <String, dynamic>{
      'text': ShiftActions().exportText(start: q['start'], end: q['end']),
    };
    if (format == 'csv') {
      data['csv'] = ShiftActions().exportCsv(start: q['start'], end: q['end']);
    }
    return _json(200, 0, 'ok', data);
  }

  Future<Response> _shiftTemplateList(Request request) async =>
      _json(200, 0, 'ok', <String, dynamic>{
        'count': ShiftActions().listTemplates().length,
        'items': ShiftActions().listTemplates(),
      });

  Future<Response> _shiftTemplateSave(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().saveTemplate(body));
  }

  Future<Response> _shiftTemplateApply(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().applyTemplate(body));
  }

  Future<Response> _shiftTemplateDelete(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().deleteTemplate(body));
  }

  Future<Response> _shiftSwapList(Request request) async =>
      _json(200, 0, 'ok', <String, dynamic>{
        'count': ShiftActions().listSwaps().length,
        'items': ShiftActions().listSwaps(),
      });

  Future<Response> _shiftSwapAdd(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().addSwap(body));
  }

  Future<Response> _shiftSwapUpdate(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().updateSwap(body));
  }

  Future<Response> _shiftSwapDelete(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    return _actionsResponse(await ShiftActions().deleteSwap(body));
  }

  /// 把统一动作层的返回值映射成统一 HTTP 响应。
  Response _actionsResponse(Map<String, dynamic> result) {
    final ok = result['ok'] == true;
    return _json(200, ok ? 0 : 1, result['message']?.toString() ?? '',
        (result['data'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{});
  }

  Future<Response> _navigate(Request request) async {
    final body = await _readJson(request);
    final tab = body?['tab'];
    final index = tab is num
        ? tab.toInt()
        : (int.tryParse(tab?.toString() ?? '0') ?? 0);
    if (index < 0 || index > 2) {
      return _json(200, 1, 'tab 取值应为 0~2（0 报数 / 1 排班 / 2 我的）',
          <String, dynamic>{'tab': index});
    }
    final delivered = _navController.hasListener;
    if (delivered) _navController.add(index);
    return _json(200, 0, delivered ? '已切换标签' : 'App 未就绪，导航指令已忽略', <String, dynamic>{
      'tab': index,
      'delivered': delivered,
    });
  }

  Future<Response> _updateSettings(Request request) async {
    final body = await _readJson(request);
    if (body == null) return _json(200, 1, '参数缺失', <String, dynamic>{});
    final applied = <String>[];

    // 门店昵称 / 我的名字
    if (body['nickname'] is String) {
      await _appState.setNickname(body['nickname'] as String);
      applied.add('nickname');
    }
    if (body['myName'] is String) {
      await _appState.setMyName(body['myName'] as String);
      applied.add('myName');
    }

    // 随机表情开关
    if (body['emojiOn'] is bool) {
      await _appState.setEmojiOn(body['emojiOn'] as bool);
      applied.add('emojiOn');
    }

    // 日夜切换：light / dark / toggle
    final themeMode = body['theme']?.toString();
    if (themeMode != null && _themeRef != null) {
      final theme = _themeRef!;
      AppThemeMode? target;
      if (themeMode == 'light') target = AppThemeMode.light;
      if (themeMode == 'dark') target = AppThemeMode.dark;
      if (themeMode == 'toggle') {
        target = theme.isDark ? AppThemeMode.light : AppThemeMode.dark;
      }
      if (target != null) {
        await theme.setMode(target);
        applied.add('theme');
      }
    }

    // 头像：小豆无法传图片文件，用 emoji 预设（如 "😀"）或 "default" 重置。
    final avatar = body['avatar']?.toString();
    if (avatar != null && avatar.isNotEmpty) {
      if (avatar == 'default') {
        await _appState.setAvatarPath(null);
      } else {
        await _appState.setAvatarPath('emoji:$avatar');
      }
      applied.add('avatar');
    }

    // 时薪：{hourlyWage: {name: "...", wage: 28.5}}
    final wage = body['hourlyWage'];
    if (wage is Map) {
      final name = wage['name']?.toString() ?? '';
      final value = toNumber(wage['wage']);
      if (name.isNotEmpty && value != null) {
        await _appState.setHourlyWage(name, value);
        applied.add('hourlyWage');
      }
    }

    // 即时动作：复制/清空/印章/草稿历史/快速摘要/跳企微
    final action = body['action']?.toString();
    if (action != null &&
        const <String>{
          'copy', 'clear', 'stamp', 'records',
          'quickcopy', 'openwecom',
        }.contains(action)) {
      emitAction(action);
      applied.add('action:$action');
    }

    return _json(200, 0, applied.isEmpty ? '无可更新项' : '设置已更新', <String, dynamic>{
      'applied': applied,
      'nickname': _appState.nickname,
      'myName': _appState.myName,
      'emojiOn': _appState.emojiOn,
      'avatar': _appState.avatarPath,
      'theme': _themeRef?.mode.name ?? 'light',
    });
  }

  /// 只读诊断（借鉴 WCDuoGlass 的「诊断全只读」）：结构与备份状态如实上报。
  Future<Response> _diagnostics(Request request) async =>
      _json(200, 0, 'ok', SafeStore.diagnostics());

  /// 从最近备份还原指定业务键；仅允许白名单键，避免任意数据操作。
  Future<Response> _restoreStorage(Request request) async {
    const allowed = <String>{
      StorageKeys.reportDrafts,
      StorageKeys.reportHistory,
      StorageKeys.shifts,
      StorageKeys.hourlyWages,
    };
    final body = await _readJson(request);
    final key = body?['key']?.toString() ?? '';
    if (!allowed.contains(key)) {
      return _json(200, 1, '不支持的 key', <String, dynamic>{'allowed': allowed.toList()});
    }
    final result = await SafeStore.restore(key);
    return _json(200, result.ok ? 0 : 1, result.message, result.toJson());
  }

  // ——— 媒体模块 media.* 路由（与 relay switch 同步）———

  MediaState? get _mediaOrNull => _mediaRef;

  Future<Response> _mediaStatus(Request request) async {
    final MediaState? m = _mediaOrNull;
    return _json(200, 0, 'ok', <String, dynamic>{
      'app': 'Tao work',
      'engine': 'media',
      'ready': m != null,
      'sourceCount': m?.sources.length ?? 0,
      'activeSource': m?.activeSourceId ?? '',
      'historyCount': m?.history.length ?? 0,
      'favoriteCount': m?.favoriteIds.length ?? 0,
      'migration': <String, dynamic>{
        'done': m?.migrationDone ?? false,
        'error': m?.migrationError,
      },
      'relay': <String, dynamic>{
        'online': false,
        'note': '中继状态见 relay_client.status，本地服务不持有公网连接',
      },
      'lastAgentAction': _lastAgentAction,
      'endpoints': const <String>[
        'GET /api/media/status',
        'GET /api/media/source/list',
        'POST /api/media/source/add',
        'POST /api/media/source/add-many',
        'POST /api/media/source/delete',
        'POST /api/media/source/select',
        'POST /api/media/source/test',
        'POST /api/media/search',
        'POST /api/media/find',
        'POST /api/media/detail',
        'POST /api/media/play',
        'POST /api/media/favorite',
        'GET /api/media/history',
        'POST /api/media/history/clear',
        'POST /api/media/navigate',
        'POST /api/media/cache/clear',
      ],
    });
  }

  Future<Response> _mediaSourceList(Request request) async {
    final MediaState? m = _mediaOrNull;
    if (m == null) return _json(200, 1, '媒体模块未就绪', <String, dynamic>{});
    return _json(200, 0, 'ok', <String, dynamic>{
      'count': m.sources.length,
      'active': m.activeSourceId,
      'items': m.sources
          .map((MediaSource s) => <String, dynamic>{
                'id': s.id,
                'name': s.name,
                'api': s.api,
              })
          .toList(),
    });
  }

  Future<Response> _mediaSourceAdd(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    if (m == null || body == null) {
      return _json(200, 1, '参数缺失或未就绪', <String, dynamic>{});
    }
    final String api = (body['api'] ?? '').toString();
    if (api.isEmpty) return _json(200, 1, 'api 不能为空', <String, dynamic>{});
    await m.addSource(MediaSource(
      id: (body['id'] ?? DateTime.now().microsecondsSinceEpoch.toString()).toString(),
      name: (body['name'] ?? '采集站').toString(),
      api: api,
    ));
    return _json(200, 0, '片源已添加', <String, dynamic>{'api': api});
  }

  Future<Response> _mediaSourceAddMany(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    if (m == null || body == null) {
      return _json(200, 1, '参数缺失或未就绪', <String, dynamic>{});
    }
    final Object? raw = body['sources'] ?? body['items'];
    if (raw is! List) return _json(200, 1, 'sources 必须是数组', <String, dynamic>{});
    final List<MediaSource> list = raw
        .whereType<Map>()
        .map((dynamic e) {
          final Map<String, dynamic> j = Map<String, dynamic>.from(e as Map);
          return MediaSource(
            id: (j['id'] ?? DateTime.now().microsecondsSinceEpoch.toString() + j.hashCode.toString()).toString(),
            name: (j['name'] ?? '采集站').toString(),
            api: (j['api'] ?? '').toString(),
          );
        })
        .where((MediaSource s) => s.api.isNotEmpty)
        .toList();
    await m.addSources(list);
    return _json(200, 0, '已批量导入', <String, dynamic>{'count': list.length});
  }

  Future<Response> _mediaSourceDelete(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String id = (body?['id'] ?? '').toString();
    if (m == null || id.isEmpty) {
      return _json(200, 1, 'id 不能为空', <String, dynamic>{});
    }
    final bool ok = await m.deleteSource(id);
    return _json(200, ok ? 0 : 1, ok ? '已删除' : '未找到片源', <String, dynamic>{});
  }

  Future<Response> _mediaSourceSelect(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String id = (body?['id'] ?? '').toString();
    if (m == null || id.isEmpty) {
      return _json(200, 1, 'id 不能为空', <String, dynamic>{});
    }
    await m.setActiveSource(id);
    return _json(200, 0, '已切换片源', <String, dynamic>{'active': id});
  }

  Future<Response> _mediaSourceTest(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String id = (body?['id'] ?? '').toString();
    if (m == null || id.isEmpty) {
      return _json(200, 1, 'id 不能为空', <String, dynamic>{});
    }
    final bool ok = await m.testSource(id);
    return _json(200, 0, ok ? '连接正常' : '连接失败', <String, dynamic>{'ok': ok});
  }

  Future<Response> _mediaSearch(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String kw = (body?['keyword'] ?? body?['wd'] ?? body?['q'] ?? '').toString();
    if (m == null || kw.isEmpty) {
      return _json(200, 1, 'keyword 不能为空', <String, dynamic>{});
    }
    final List<MediaItem> rows = await m.search(kw);
    m.requestSearch(kw);
    return _json(200, 0, 'ok', <String, dynamic>{
      'count': rows.length,
      'items': rows.map((MediaItem i) => i.toJson()).toList(),
    });
  }

  Future<Response> _mediaFind(Request request) async {
    final Map<String, dynamic>? body = await _readJson(request);
    final String name = (body?['name'] ?? body?['keyword'] ?? '').toString();
    final MediaState? m = _mediaOrNull;
    if (m == null || name.isEmpty) {
      return _json(200, 1, 'name 不能为空', <String, dynamic>{});
    }
    final List<MediaItem> rows = await m.search(name);
    MediaItem? hit;
    for (final MediaItem i in rows) {
      if (i.name == name) { hit = i; break; }
    }
    hit ??= rows.isEmpty ? null : rows.first;
    if (hit == null) return _json(200, 1, '没有找到影片', <String, dynamic>{});
    return _json(200, 0, 'ok', hit.toJson());
  }

  Future<Response> _mediaDetail(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String id = (body?['id'] ?? '').toString();
    if (m == null || id.isEmpty) {
      return _json(200, 1, 'id 不能为空', <String, dynamic>{});
    }
    final MediaDetail? d = await m.detail(id);
    m.requestDetail(id);
    if (d == null) return _json(200, 1, '详情加载失败', <String, dynamic>{});
    return _json(200, 0, 'ok', d.toJson());
  }

  Future<Response> _mediaPlay(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String url = (body?['url'] ?? '').toString();
    if (m == null || url.isEmpty) {
      return _json(200, 1, 'url 不能为空', <String, dynamic>{});
    }
    m.requestPlay(url, title: (body?['title'] ?? '').toString());
    return _json(200, 0, '已下发播放指令', <String, dynamic>{'url': url});
  }

  Future<Response> _mediaFavorite(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String id = (body?['id'] ?? '').toString();
    if (m == null || id.isEmpty) {
      return _json(200, 1, 'id 不能为空', <String, dynamic>{});
    }
    final Object? favRaw = body?['favorite'] ?? body?['value'];
    final bool? target = favRaw is bool
        ? favRaw
        : (favRaw is String
            ? (favRaw == 'true' || favRaw == '1')
            : null);
    // 显式指定 favorite 时为幂等 set；否则兼容旧语义 toggle。
    final bool added = target == null
        ? await m.toggleFavorite(id)
        : await m.setFavorite(id, favorite: target);
    return _json(200, 0, added ? '已收藏' : '已取消收藏', <String, dynamic>{
      'favorite': added,
      'deprecated': false,
    });
  }

  Future<Response> _mediaHistory(Request request) async {
    final MediaState? m = _mediaOrNull;
    if (m == null) return _json(200, 1, '媒体模块未就绪', <String, dynamic>{});
    return _json(200, 0, 'ok', <String, dynamic>{
      'count': m.history.length,
      'items': m.history.map((HistoryEntry e) => e.toJson()).toList(),
    });
  }

  Future<Response> _mediaHistoryClear(Request request) async {
    final MediaState? m = _mediaOrNull;
    if (m == null) return _json(200, 1, '媒体模块未就绪', <String, dynamic>{});
    await m.clearHistory();
    return _json(200, 0, '历史已清空', <String, dynamic>{});
  }

  Future<Response> _mediaNavigate(Request request) async {
    final MediaState? m = _mediaOrNull;
    final Map<String, dynamic>? body = await _readJson(request);
    final String target = (body?['target'] ?? '').toString();
    if (m == null) return _json(200, 1, '媒体模块未就绪', <String, dynamic>{});
    // tab=1 为娱乐页；search/posterWall 走对应意图。
    if (target == 'search') {
      m.requestSearch((body?['keyword'] ?? '').toString());
    } else if (target == 'history' || target == 'favorite') {
      m.requestPosterWall(tab: target == 'favorite' ? 1 : 0);
    }
    _navController.add(1);
    return _json(200, 0, '已切换到娱乐页', <String, dynamic>{'target': target});
  }

  Future<Response> _mediaCacheClear(Request request) async {
    final MediaState? m = _mediaOrNull;
    if (m == null) return _json(200, 1, '媒体模块未就绪', <String, dynamic>{});
    await m.clearAll();
    return _json(200, 0, '媒体缓存与数据已清空', <String, dynamic>{});
  }

  Future<Response> _getLogs(Request request) async =>
      _json(200, 0, 'ok', <String, dynamic>{'items': _logs});

  Future<Map<String, dynamic>?> _readJson(Request request) async {
    try {
      final raw = await request.readAsString();
      if (raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
