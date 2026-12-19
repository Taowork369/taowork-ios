import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../features/report/report_logic.dart';
import 'app_cache.dart';
import '../features/tv/tv_actions.dart';
import '../features/tv/tv_remote.dart';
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
      ..get('/api/tv/sources', _tvSources)
      ..post('/api/tv/source/add', _tvSourceAdd)
      ..post('/api/tv/source/add-many', _tvSourceAddMany)
      ..post('/api/tv/source/delete', _tvSourceDelete)
      ..post('/api/tv/source/delete-many', _tvSourceDeleteMany)
      ..post('/api/tv/source/clear', _tvSourceClear)
      ..post('/api/tv/source/delete-invalid', _tvSourceDeleteInvalid)
      ..post('/api/tv/source/retest', _tvSourceRetest)
      ..post('/api/tv/source/test', _tvSourceTest)
      ..post('/api/tv/search', _tvSearch)
      ..post('/api/tv/find', _tvFind)
      ..post('/api/tv/episode', _tvEpisode)
      ..post('/api/tv/detail', _tvDetail)
      ..post('/api/tv/favorite', _tvFavorite)
      ..get('/api/tv/history', _tvHistory)
      ..post('/api/tv/history/clear', _tvHistoryClear)
      ..get('/api/tv/favorites', _tvFavorites)
      ..post('/api/tv/live/search', _tvLiveSearch)
      ..post('/api/tv/ui', _tvUi)
      ..post('/api/tv/play', _tvPlay)
      ..post('/api/tv/navigate', _tvNavigate)
      ..post('/api/tv/refresh', _tvRefresh)
      ..post('/api/cache/clear', _cacheClear)
      ..post('/api/data/clear', _dataClear)
      ..post('/api/settings/update', _updateSettings)
      ..get('/api/diagnostics', _diagnostics)
      ..post('/api/storage/restore', _restoreStorage)
      ..get('/api/logs', _getLogs);

    final handler = Pipeline()
        .addMiddleware(_errors)
        .addMiddleware(_auth)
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
        'GET /api/tv/sources',
        'POST /api/tv/source/add',
        'POST /api/tv/source/add-many',
        'POST /api/tv/source/delete',
        'POST /api/tv/source/delete-many',
        'POST /api/tv/source/clear',
        'POST /api/tv/source/delete-invalid',
        'POST /api/tv/source/retest',
        'POST /api/tv/source/test',
        'POST /api/tv/search',
        'POST /api/tv/find',
        'POST /api/tv/episode',
        'POST /api/tv/detail',
        'POST /api/tv/favorite',
        'GET /api/tv/history',
        'POST /api/tv/history/clear',
        'GET /api/tv/favorites',
        'POST /api/tv/live/search',
        'POST /api/tv/ui',
        'POST /api/tv/play',
        'POST /api/tv/navigate',
        'POST /api/tv/refresh',
        'POST /api/cache/clear',
        'POST /api/data/clear',
        'POST /api/settings/update',
        'GET /api/diagnostics',
        'POST /api/storage/restore',
        'GET /api/logs',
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
    final Object? tab = body?['tab'];
    int index;
    if (tab is num) {
      index = tab.toInt();
    } else {
      final String text = tab?.toString().trim().toLowerCase() ?? '0';
      index = switch (text) {
        'report' || 'work' => 0,
        'shift' || 'schedule' => 1,
        'profile' || 'me' || 'mine' => 2,
        'tv' || 'entertainment' || '娱乐' => 3,
        _ => int.tryParse(text) ?? -1,
      };
    }
    if (index < 0 || index > 3) {
      return _json(200, 1, 'tab 取值应为 0~3（0 报数 / 1 排班 / 2 我的 / 3 娱乐）',
          <String, dynamic>{'tab': tab});
    }
    final delivered = _navController.hasListener;
    if (delivered) _navController.add(index);
    return _json(200, 0, delivered ? '已切换标签' : 'App 未就绪，导航指令已忽略', <String, dynamic>{
      'tab': index,
      'delivered': delivered,
    });
  }

  // ---------- 娱乐页：小豆与界面共用 TvActions ----------

  Future<Response> _tvSources(Request request) async =>
      _json(200, 0, 'ok', TvActions.snapshot());

  Future<Response> _tvSourceAdd(Request request) async {
    final body = await _readJson(request);
    final Object? raw = body?['source'] ?? body?['url'] ?? body?['input'];
    final Object? list = body?['sources'] ?? body?['urls'];
    late final Map<String, dynamic> result;
    if (list is List) {
      result = await TvActions.addMany(list.map((Object? e) => e.toString()).toList());
    } else if (raw != null && raw.toString().trim().isNotEmpty) {
      result = await TvActions.add(raw.toString());
    } else {
      result = <String, dynamic>{'ok': false, 'message': 'source / sources 必填'};
    }
    return _actionsResponse(result);
  }

  Future<Response> _tvSourceDelete(Request request) async {
    final body = await _readJson(request);
    final String id = (body?['id'] ?? '').toString();
    if (id.isEmpty) return _json(200, 1, 'id 必填', <String, dynamic>{});
    return _actionsResponse(await TvActions.delete(id));
  }

  Future<Response> _tvSourceTest(Request request) async {
    final body = await _readJson(request);
    final String input = (body?['source'] ?? body?['url'] ?? body?['input'] ?? '').toString();
    if (input.isEmpty) {
      return _json(200, 1, 'source 必填', <String, dynamic>{});
    }
    final Map<String, dynamic> result = await TvActions.check(input);
    return _json(200, result['ok'] == true ? 0 : 1, result['message']?.toString() ?? '',
        <String, dynamic>{
          'sites': (result['sites'] as List<dynamic>)
              .map((dynamic s) => (s as dynamic).name.toString())
              .toList(),
          'failures': result['failures'],
        });
  }

  Future<Response> _tvSearch(Request request) async {
    final body = await _readJson(request);
    final keyword = (body?['keyword'] ?? body?['wd'] ?? body?['q'] ?? '').toString();
    final String mode = (body?['mode'] ?? 'fuzzy').toString();
    final String siteKey = (body?['siteKey'] ?? '').toString();
    final int limit = body?['limit'] is num
        ? (body!['limit'] as num).toInt()
        : 60;
    return _actionsResponse(await TvRemote.search(
      keyword,
      mode: mode,
      siteKey: siteKey,
      limit: limit,
    ));
  }

  Future<Response> _tvFind(Request request) async {
    final body = await _readJson(request);
    final String name = (body?['name'] ?? body?['keyword'] ?? '').toString();
    final String id = (body?['id'] ?? '').toString();
    final String siteKey = (body?['siteKey'] ?? '').toString();
    final int limit = body?['limit'] is num ? (body!['limit'] as num).toInt() : 8;
    return _actionsResponse(await TvRemote.findSources(
      name: name,
      id: id,
      siteKey: siteKey,
      limit: limit,
    ));
  }

  Future<Response> _tvEpisode(Request request) async {
    final body = await _readJson(request);
    final String name = (body?['name'] ?? '').toString();
    final String episode = (body?['episode'] ?? body?['ep'] ?? '').toString();
    final String id = (body?['id'] ?? '').toString();
    final String siteKey = (body?['siteKey'] ?? '').toString();
    final bool play = body?['play'] is bool
        ? body!['play'] as bool
        : body?['autoPlay'] == true;
    if (name.isEmpty || episode.isEmpty) {
      return _json(200, 1, 'name 与 episode 必填', <String, dynamic>{
        'hint': '例如 {"name":"三体","episode":"第3集","play":true}'
      });
    }
    return _actionsResponse(await TvRemote.findEpisode(
      name: name,
      episode: episode,
      id: id,
      siteKey: siteKey,
      autoPlay: play,
    ));
  }

  Future<Response> _tvDetail(Request request) async {
    final body = await _readJson(request);
    final String name = (body?['name'] ?? '').toString();
    final String id = (body?['id'] ?? '').toString();
    final String siteKey = (body?['siteKey'] ?? '').toString();
    return _actionsResponse(await TvRemote.detail(
      name: name,
      id: id,
      siteKey: siteKey,
    ));
  }

  Future<Response> _tvFavorite(Request request) async {
    final body = await _readJson(request);
    final String name = (body?['name'] ?? '').toString();
    final String id = (body?['id'] ?? '').toString();
    final String siteKey = (body?['siteKey'] ?? '').toString();
    final String pic = (body?['pic'] ?? '').toString();
    final Object? raw = body?['favorite'] ?? body?['on'];
    final bool? target = raw is bool
        ? raw
        : (raw == null ? null : ['true', '1', 'on', 'yes'].contains(raw.toString().toLowerCase()));
    return _actionsResponse(await TvRemote.favorite(
      name: name,
      id: id,
      siteKey: siteKey,
      pic: pic,
      favorite: target,
    ));
  }

  Future<Response> _tvHistory(Request request) async {
    final bool clear = request.url.queryParameters['clear'] == '1';
    return _actionsResponse(await TvRemote.history(clear: clear));
  }

  Future<Response> _tvHistoryClear(Request request) async =>
      _actionsResponse(await TvRemote.history(clear: true));

  Future<Response> _tvFavorites(Request request) async =>
      _actionsResponse(TvRemote.favorites());

  Future<Response> _tvLiveSearch(Request request) async {
    final body = await _readJson(request);
    final String keyword = (body?['keyword'] ?? body?['name'] ?? '').toString();
    return _actionsResponse(TvRemote.liveSearch(keyword));
  }

  Future<Response> _tvUi(Request request) async {
    final body = await _readJson(request);
    final String action = (body?['action'] ?? '').toString();
    if (action.isEmpty) return _json(200, 1, 'action 必填', <String, dynamic>{});
    final Map<String, dynamic> params = Map<String, dynamic>.from(body ?? <String, dynamic>{})
      ..remove('action');
    return _actionsResponse(TvRemote.ui(action: action, params: params));
  }

  Future<Response> _tvSourceAddMany(Request request) async {
    final body = await _readJson(request);
    final Object? list = body?['sources'] ?? body?['urls'] ?? body?['text'];
    if (list == null) {
      return _json(200, 1, 'sources 必填', <String, dynamic>{});
    }
    final List<String> inputs = list is List
        ? list.map((Object? e) => e.toString()).toList()
        : list.toString().split(RegExp(r'\r?\n'));
    return _actionsResponse(await TvActions.addMany(inputs));
  }

  Future<Response> _tvSourceDeleteMany(Request request) async {
    final body = await _readJson(request);
    final Object? ids = body?['ids'];
    if (ids is! List || ids.isEmpty) {
      return _json(200, 1, 'ids 必须是非空数组', <String, dynamic>{});
    }
    return _actionsResponse(await TvActions.deleteMany(
        ids.map((Object? e) => e.toString()).toList()));
  }

  Future<Response> _tvSourceClear(Request request) async =>
      _actionsResponse(await TvActions.clearAll());

  Future<Response> _tvSourceDeleteInvalid(Request request) async =>
      _actionsResponse(await TvActions.deleteInvalid());

  Future<Response> _tvSourceRetest(Request request) async {
    final body = await _readJson(request);
    final String id = (body?['id'] ?? '').toString();
    if (id.isEmpty) return _json(200, 1, 'id 必填', <String, dynamic>{});
    return _actionsResponse(await TvActions.retest(id));
  }

  Future<Response> _tvPlay(Request request) async {
    final body = await _readJson(request);
    final String url = (body?['url'] ?? '').toString();
    final String siteKey = (body?['siteKey'] ?? '').toString();
    final String id = (body?['id'] ?? '').toString();
    final String episode = (body?['episode'] ?? body?['ep'] ?? '').toString();
    late final Map<String, dynamic> result;
    if (url.isNotEmpty) {
      result = TvActions.playLive(url);
    } else if (siteKey.isNotEmpty && id.isNotEmpty) {
      result = await TvActions.playVod(siteKey, id, episode: episode);
    } else {
      result = <String, dynamic>{'ok': false, 'message': 'url 或 siteKey+id 必填'};
    }
    return _actionsResponse(result);
  }

  Future<Response> _tvNavigate(Request request) async {
    final body = await _readJson(request);
    final String section = (body?['section'] ?? body?['tab'] ?? 'vod').toString();
    TvActions.navigate(section);
    return _json(200, 0, '已切换娱乐页板块', <String, dynamic>{'section': section});
  }

  Future<Response> _tvRefresh(Request request) async =>
      _actionsResponse(await TvActions.refreshLive());

  Future<Response> _cacheClear(Request request) async =>
      _actionsResponse(AppCache.clearCache());

  Future<Response> _dataClear(Request request) async => _actionsResponse(
        await AppCache.clearAll(appState: _appStateRef, theme: _themeRef),
      );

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
