import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/control_server.dart';
import '../../core/native_service.dart';
import '../../core/storage.dart';
import '../../models/models.dart';
import '../../widgets/molecular_effects.dart';
import '../../widgets/ui.dart';
import 'report_logic.dart';

class ReportPage extends StatefulWidget {
  const ReportPage({super.key});

  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  static const String _customKey = 'report_custom_fields';
  static const String _autosaveKey = 'report_autosave_v1';

  final TextEditingController _storeController = TextEditingController();
  final Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};
  final Map<String, TextEditingController> _customControllers =
      <String, TextEditingController>{};
  List<CustomField> _customFields = <CustomField>[];
  Map<String, String> _emojis = <String, String>{};
  String _storeName = '';
  int _historyCount = 0;
  int _draftCount = 0;
  StreamSubscription<Map<String, String>>? _fillSub;
  StreamSubscription<String>? _actionSub;
  Timer? _saveTimer;
  DateTime? _lastSavedAt;
  final ScrollController _scrollController = ScrollController();

  /// 每个数值输入框的锚点，用于把粒子精确汇聚到对应输入框。
  final Map<String, GlobalKey> _fieldKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    for (final id in inputIds) {
      _controllers[id] = TextEditingController();
    }
    final savedCustom = Storage.getJsonList(_customKey);
    _customFields = sanitizeCustomFields(savedCustom);
    for (final field in _customFields) {
      _ensureCustomControllers(field);
    }
    _emojis = createEmojis(_customFields);
    _storeName = context.read<AppState>().nickname;
    _storeController.text = _storeName;
    _refreshCounts();
    _restoreAutosave();
    // 小豆通过中继代填报数时，实时写入当前输入框，无需退出重进。
    _fillSub = ControlServer.instance.reportFillEvents.listen(_applyRemoteFill);
    // 小豆远程动作：一键复制 / 清空报数 / 印章 / 草稿历史。
    _actionSub = ControlServer.instance.actionStream.listen((String action) {
      if (!mounted) return;
      switch (action) {
        case 'copy':
          unawaited(_copy());
          break;
        case 'clear':
          unawaited(_clearAllData());
          break;
        case 'stamp':
          _showStamp();
          break;
        case 'records':
          unawaited(_openRecords());
          break;
        case 'quickcopy':
          unawaited(_copyQuickSummary());
          break;
        case 'openwecom':
          unawaited(_openWeCom());
          break;
      }
    });
  }

  GlobalKey _fieldKey(String id) =>
      _fieldKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'report_$id'));

  /// 输入聚焦时把该行滚到键盘上方，避免输入框被软键盘遮住。
  void _ensureFieldVisible(String id) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _fieldKey(id).currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
        alignment: 0.46,
      );
    });
  }

  /// 被清空区域的整体矩形，用于环形消散的圆心和半径。
  Rect? _fieldsBounds(Iterable<String> keys) {
    Rect? box;
    for (final key in keys) {
      final object = _fieldKey(key).currentContext?.findRenderObject();
      if (object is! RenderBox || !object.hasSize) continue;
      final rect = object.localToGlobal(Offset.zero) & object.size;
      box = box == null ? rect : box.expandToInclude(rect);
    }
    return box;
  }

  /// 输入框里那段数值的屏幕锚点，用于从真实笔画位置生成粒子。
  /// 右对齐数值锚点就是输入框右端；左对齐类目名按实际文字宽度算右端。
  MoleculeText? _textSpec(
    String key,
    String value, {
    TextAlign align = TextAlign.right,
    double fontSize = 17,
  }) {
    if (!mounted || value.trim().isEmpty) return null;
    final box = _fieldKey(key).currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final text = value.trim();
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = align == TextAlign.left
      ? (2 + painter.width).clamp(0.0, box.size.width).toDouble()
      : (box.size.width - 2).clamp(0.0, box.size.width).toDouble();
    final anchor = box.localToGlobal(Offset(dx, box.size.height / 2));
    return MoleculeText(
      anchor: anchor,
      text: text,
      color: AppTokens.primaryText(context),
      fontSize: fontSize,
    );
  }

  /// 自动暂存：编辑后 0.65 秒落盘，切后台/重启不会丢当前填写内容。
  void _scheduleAutoSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      final data = _values();
      data['store'] = _storeName;
      unawaited(Storage.setString(_autosaveKey, jsonEncode(data)));
      setState(() => _lastSavedAt = DateTime.now());
    });
  }

  void _restoreAutosave() {
    final raw = Storage.getString(_autosaveKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      decoded.forEach((key, value) {
        final text = value?.toString() ?? '';
        if (key == 'store') {
          _storeName = text;
          _storeController.text = text;
        } else if (_controllers.containsKey(key)) {
          _controllers[key]!.text = text;
        } else {
          _customController(key).text = text;
        }
      });
      _lastSavedAt = DateTime.now();
    } catch (_) {
      // 损坏的暂存数据直接忽略，不影响正常填写。
    }
  }

  void _applyRemoteFill(Map<String, String> values) {
    if (!mounted || values.isEmpty) return;
    var applied = 0;
    final changed = <String>[];
    values.forEach((key, value) {
      final standard = _controllers[key];
      if (standard != null) {
        standard.text = value;
        applied++;
        changed.add(key);
        return;
      }
      final custom = _customControllers[key];
      if (custom != null) {
        custom.text = value;
        applied++;
        changed.add(key);
      }
    });
    if (applied == 0 || !mounted) return;
    setState(_refreshCounts);
    HapticFeedback.mediumImpact();
    AppEffects.instance.toast('小豆数据已输入 · $applied 项');
    _scheduleAutoSave();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final specs = <MoleculeText>[];
      for (final key in changed) {
        final spec = _textSpec(key, values[key] ?? '');
        if (spec != null) specs.add(spec);
      }
      unawaited(AppEffects.instance.assembleText(specs));
    });
  }

  @override
  void dispose() {
    _fillSub?.cancel();
    _actionSub?.cancel();
    _saveTimer?.cancel();
    _scrollController.dispose();
    _storeController.dispose();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final controller in _customControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _ensureCustomControllers(CustomField field) {
    // 名称与数值分开保存：field.id 永远是“数值”，_name 才是类目名称。
    // 旧版本把名称直接放在 field.id 里导致“结果”输出的是名称而不是数字。
    final name = _customControllers.putIfAbsent(
      '${field.id}_name',
      () => TextEditingController(),
    );
    if (name.text.isEmpty && field.label.isNotEmpty) {
      name.text = field.label;
    }
    _customControllers.putIfAbsent(field.id, () => TextEditingController());
    _customControllers.putIfAbsent(
      '${field.id}1',
      () => TextEditingController(),
    );
    _customControllers.putIfAbsent(
      '${field.id}2',
      () => TextEditingController(),
    );
  }

  TextEditingController _customController(String key) =>
      _customControllers.putIfAbsent(key, () => TextEditingController());

  void _refreshCounts() {
    _historyCount = Storage.getJsonList(StorageKeys.reportHistory).length;
    _draftCount = Storage.getJsonList(StorageKeys.reportDrafts).length;
  }

  List<String> get _numericKeys {
    final keys = <String>[...inputIds];
    for (final field in _customFields) {
      if (field.rule == 'ratio') {
        keys.add('${field.id}1');
        keys.add('${field.id}2');
      } else {
        keys.add(field.id);
      }
    }
    return keys;
  }

  int get _filledCount {
    final values = _values();
    return _numericKeys
        .where((key) => values[key]?.trim().isNotEmpty ?? false)
        .length;
  }

  Map<String, String> _values() {
    final map = <String, String>{};
    _controllers.forEach(
      (key, controller) => map[key] = controller.text.trim(),
    );
    _customControllers.forEach((key, controller) {
      if (key.endsWith('_name')) return;
      map[key] = controller.text.trim();
    });
    return map;
  }

  String get _text {
    final emojiOn = context.read<AppState>().emojiOn;
    return buildText(
      storeName: _storeName,
      values: _values(),
      emojis: _emojis,
      showEmoji: emojiOn,
      customFields: _customFields,
    );
  }

  List<ReportRow> get _rows {
    final emojiOn = context.read<AppState>().emojiOn;
    return buildRows(
      storeName: _storeName,
      values: _values(),
      emojis: _emojis,
      showEmoji: emojiOn,
      customFields: _customFields,
    );
  }

  Future<void> _saveCustom() async {
    await Storage.setJsonList(
      _customKey,
      _customFields.map((f) => f.toJson()).toList(),
    );
  }

  void _addCustom() {
    final field = makeCustomField();
    setState(() {
      _customFields.add(field);
      _ensureCustomControllers(field);
      _emojis = createEmojis(_customFields);
    });
    unawaited(_saveCustom());
  }

  void _removeCustom(CustomField field) {
    // 删除类目：用与清空表单一致的环形消散，粒子从卡片范围向光环汇聚后抹除。
    final cardCtx = _fieldKey('${field.id}_card').currentContext;
    final object = cardCtx?.findRenderObject();
    Rect? cardRect;
    if (object is RenderBox && object.hasSize) {
      cardRect = object.localToGlobal(Offset.zero) & object.size;
    }
    final label = _customControllers['${field.id}_name']?.text ?? '';
    final value = _customControllers[field.id]?.text ?? '';
    // 直接取真实输入框的渲染位置，而不是按卡片猜偏移，粒子才会从文字上被卷走。
    final specs = <MoleculeText?>[
      _textSpec(
        '${field.id}_name', label,
        align: TextAlign.left, fontSize: 16,
      ),
      if (field.rule == 'ratio')
        _textSpec('${field.id}1', _customControllers['${field.id}1']?.text ?? '',
            fontSize: 16)
      else
        _textSpec(field.id, value, fontSize: 16),
    ].whereType<MoleculeText>().toList();
    if (specs.isNotEmpty) {
      unawaited(
        AppEffects.instance.ringDissolve(specs, bounds: cardRect),
      );
    }
    HapticFeedback.lightImpact();
    setState(() {
      _customFields.removeWhere((f) => f.id == field.id);
      _customControllers.remove(field.id)?.dispose();
      _customControllers.remove('${field.id}_name')?.dispose();
      _customControllers.remove('${field.id}1')?.dispose();
      _customControllers.remove('${field.id}2')?.dispose();
      _emojis = createEmojis(_customFields);
    });
    unawaited(_saveCustom());
    _scheduleAutoSave();
    AppEffects.instance.toast('已删除类目${label.trim().isEmpty ? '' : '「$label」'}');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  void _showStamp() {
    if (!mounted) return;
    AppEffects.instance.stamp(
      AppTokens.isDark(context)
          ? const Color(0xFF1E7A55)
          : const Color(0xFF006241),
    );
  }

  Future<void> _copy({bool showStamp = true}) async {
    // 每次复制前都收焦点并复位所有光标，避免反复点击后多个输入框同时残留光标乱闪。
    _dismissKeyboard();
    for (final controller in _controllers.values) {
      final v = controller.value;
      controller.value = v.copyWith(
        selection: const TextSelection.collapsed(offset: 0),
        composing: TextRange.empty,
      );
    }
    for (final controller in _customControllers.values) {
      final v = controller.value;
      controller.value = v.copyWith(
        selection: const TextSelection.collapsed(offset: 0),
        composing: TextRange.empty,
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusManager.instance.primaryFocus?.unfocus();
    });
    final text = _text;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    if (showStamp) _showStamp();
    AppEffects.instance.toast('已复制 · 可粘贴到企微');
  }

  /// 隐藏彩蛋：长按顶部概览复制「一句话报数摘要」——门店 + 日期 + 关键指标，
  /// 适合快速发到店长群。界面上不写按钮，留给用户自己发现。
  Future<void> _copyQuickSummary() async {
    final v = _values();
    String val(String key) =>
        (v[key] ?? '').trim().isEmpty ? '—' : v[key]!.trim();
    final now = DateTime.now();
    final date =
        '${now.month}月${now.day}日 ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final store = _storeName.trim().isEmpty ? '' : '${_storeName.trim()} · ';
    final text = '$store$date\n'
        'Sales ${val('sales')}  ADT ${val('adt')}  AT ${val('at')}\n'
        'food ${val('foodStore')}  sr ${val('sr')}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    AppEffects.instance.toast('已复制快速摘要');
  }

  Future<void> _openWeCom() async {
    // 先把报表文字与图片放进剪贴板，拉起企微后长按粘贴即可发送。
    await _copy(showStamp: false);
    final opened = await NativeService.openWeCom();
    if (!mounted) return;
    _showStamp();
    if (!opened) {
      _snack('未检测到企业微信，请先安装后再试；内容已复制到剪贴板');
    } else {
      AppEffects.instance.toast('已跳转企业微信');
    }
  }

  Future<void> _saveDraft() async {
    final entry = ReportEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      values: _values(),
    );
    final list = Storage.getJsonList(StorageKeys.reportDrafts);
    list.insert(0, entry.toJson());
    final ok = await Storage.setJsonList(
      StorageKeys.reportDrafts,
      list.take(50).toList(),
    );
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(_refreshCounts);
    _snack(ok ? '草稿已保存（共 $_draftCount 份）' : '保存失败，请检查系统存储权限后重试');
  }

  Future<void> _saveHistory() async {
    final entry = ReportEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      createdAt: DateTime.now(),
      values: _values(),
    );
    final list = Storage.getJsonList(StorageKeys.reportHistory);
    list.insert(0, entry.toJson());
    final ok = await Storage.setJsonList(
      StorageKeys.reportHistory,
      list.take(200).toList(),
    );
    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(_refreshCounts);
    _snack(ok ? '已归档到历史（共 $_historyCount 条）' : '保存失败，请检查系统存储权限后重试');
  }

  Future<void> _openRecords() async {
    FocusScope.of(context).unfocus();
    final action = await showModalBottomSheet<_RecordAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext ctx) => _RecordsSheet(
        drafts: Storage.getJsonList(StorageKeys.reportDrafts),
        history: Storage.getJsonList(StorageKeys.reportHistory),
      ),
    );
    if (action == null || !mounted) return;
    switch (action.kind) {
      case _RecordActionKind.load:
        _loadEntry(action.entry);
        break;
      case _RecordActionKind.deleteDraft:
        await _deleteRecord(StorageKeys.reportDrafts, action.entry);
        break;
      case _RecordActionKind.deleteHistory:
        await _deleteRecord(StorageKeys.reportHistory, action.entry);
        break;
      case _RecordActionKind.saveDraft:
        await _saveDraft();
        break;
      case _RecordActionKind.saveHistory:
        await _saveHistory();
        break;
    }
  }

  void _loadEntry(Map<String, dynamic>? entry) {
    final raw = entry?['values'];
    if (raw is! Map) return;
    setState(() {
      raw.forEach((key, value) {
        final k = key.toString();
        final text = value?.toString() ?? '';
        if (k == 'store') {
          _storeName = text;
          _storeController.text = text;
        } else if (_controllers.containsKey(k)) {
          _controllers[k]!.text = text;
        } else {
          _customController(k).text = text;
        }
      });
    });
    _scheduleAutoSave();
    AppEffects.instance.toast('已载入记录');
  }

  Future<void> _deleteRecord(String key, Map<String, dynamic>? entry) async {
    final id = entry?['id']?.toString();
    final list = Storage.getJsonList(key)
        .where((item) => item['id']?.toString() != id)
        .toList();
    await Storage.setJsonList(key, list);
    if (!mounted) return;
    setState(_refreshCounts);
    AppEffects.instance.toast('已删除该记录');
  }

  void _dismissKeyboard() {
    FocusScope.of(context).unfocus();
  }

  Future<void> _clearAllData() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '清空报数数据',
      message: '将清空所有报数数值与自定义类目数值；门店名称、自定义类目名称、草稿和历史都会保留。',
      cancelText: '取消',
      confirmText: '清空',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    // 对话框关闭后立刻移除所有焦点，避免清空后多个输入框同时残留光标乱闪。
    _dismissKeyboard();
    final keys = <String>[..._controllers.keys];
    for (final field in _customFields) {
      keys.add(field.id);
      keys.add('${field.id}1');
      keys.add('${field.id}2');
    }
    final specs = <MoleculeText>[];
    for (final key in keys) {
      final text =
          _controllers[key]?.text ?? _customControllers[key]?.text ?? '';
      final spec = _textSpec(key, text);
      if (spec != null) specs.add(spec);
    }
    unawaited(
      AppEffects.instance.ringDissolve(specs, bounds: _fieldsBounds(keys)),
    );
    HapticFeedback.lightImpact();
    // 光环先扩散并吞掉文字；动画结束后再真正清空控制器。
    await Future<void>.delayed(const Duration(milliseconds: 540));
    if (!mounted) return;
    setState(() {
      for (final controller in _controllers.values) {
        controller.clear();
        controller.selection = const TextSelection.collapsed(offset: 0);
      }
      for (final field in _customFields) {
        // 类目名称保留：只有手动删除类目（或小豆删除）时才移除，清空数据不动它。
        for (final key in <String>[field.id, '${field.id}1', '${field.id}2']) {
          final controller = _customControllers[key];
          controller?.clear();
          controller?.selection = const TextSelection.collapsed(offset: 0);
        }
      }
      _storeController.selection = const TextSelection.collapsed(offset: 0);
    });
    // 重建完成后再移除一次焦点，确保新挂载的 TextField 不会抢占光标。
    _dismissKeyboard();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      FocusManager.instance.primaryFocus?.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) FocusManager.instance.primaryFocus?.unfocus();
      });
    });
    _scheduleAutoSave();
    AppEffects.instance.toast('已清空报数数据');
  }

  Widget _input(
    String id,
    String label,
    String placeholder, {
    String? suffix,
    bool showDivider = true,
  }) {
    return FieldRow(
      key: _fieldKey(id),
      label: label,
      controller: _controllers[id]!,
      hint: placeholder,
      suffix: suffix,
      showDivider: showDivider,
      onFocusChange: (focused) {
        if (focused) _ensureFieldVisible(id);
      },
      onChanged: (_) {
        setState(() {});
        _scheduleAutoSave();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final values = _values();
    final bottom = MediaQuery.of(context).viewPadding.bottom;
    final keyboardVisible = MediaQuery.of(context).viewInsets.bottom > 0;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _dismissKeyboard,
      child: Stack(
        children: <Widget>[
          ListView(
            controller: _scrollController,
            clipBehavior: Clip.none,
            padding: EdgeInsets.fromLTRB(
              16,
              AppTokens.topContentPadding(context),
              16,
              keyboardVisible
                  ? 18
                  : AppTokens.bottomContentPadding(context) + 56,
            ),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: <Widget>[
              // 顶部大标题区已移除：标题统一由原生/玻璃导航栏的「Tao-Work」承担，
              // 首屏直接展示概览，减少一层视觉重复（用户要求取消该标题区）。
              GestureDetector(
                onLongPress: _copyQuickSummary,
                child: _ReportOverview(
                  sales: values['sales'] ?? '',
                  adt: values['adt'] ?? '',
                  at: values['at'] ?? '',
                  food: values['foodStore'] ?? '',
                  sr: values['sr'] ?? '',
                  savedAt: _lastSavedAt,
                ),
              ),
              const SizedBox(height: 4),
              AppCard(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          '门店',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTokens.secondary(context),
                          ),
                        ),
                        const Spacer(),
                        Pressable(
                          onTap: _clearAllData,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              '清空表单',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTokens.accentInk(context),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    FieldRow(
                      key: _fieldKey('store'),
                      label: '门店名称',
                      controller: _storeController,
                      hint: '填写门店',
                      numeric: false,
                      showDivider: false,
                      onFocusChange: (focused) {
                        if (focused) _ensureFieldVisible('store');
                      },
                      onChanged: (String value) {
                        setState(() => _storeName = value);
                        _scheduleAutoSave();
                      },
                    ),
                  ],
                ),
              ),
              const SectionTitle(title: '基础数据'),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: <Widget>[
                    _input('comps', 'Comps', '如 30', suffix: '%'),
                    _input('fp', 'FP', '如 45', suffix: '%'),
                    _input('sales', 'Sales', '如 10320.5'),
                    _input('adt', 'ADT', '如 233'),
                    _input('at', 'AT', '如 44.29'),
                    _input('posAdt', 'POS ADT', '如 96'),
                    _input('mopAdt', 'MOP ADT', '如 51', showDivider: false),
                  ],
                ),
              ),
              const SectionTitle(title: '自动计算', trailing: '手填值 ÷ 基数 × 1000'),
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 2,
                ),
                child: Column(
                  children: <Widget>[
                    _calcRow(
                      'sr',
                      'SR usd/upt',
                      '手填 22',
                      'adt',
                      showDivider: true,
                    ),
                    _calcRow(
                      'foodUsd',
                      'Food USD/upt',
                      '手填 45',
                      'adt',
                      showDivider: true,
                    ),
                    _calcRow(
                      'foodStore',
                      'Food in store upt',
                      '手填 8',
                      'posAdt',
                      showDivider: false,
                    ),
                  ],
                ),
              ),
              const SectionTitle(title: '其他数据'),
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 2,
                ),
                child: Column(
                  children: <Widget>[
                    StatRow(
                      label: 'Bev apu',
                      value: computeBevApu(values),
                      emphasize: true,
                    ),
                    _input('bev1', 'Bev 数值1', '如 21'),
                    _input('bev2', 'Bev 数值2', '如 1'),
                    _input('mer', 'MER', '如 2'),
                    _input('cupMix', '升杯/加类', '可留空'),
                    _input('mopScan', 'Mop 扫码率', '如 72', suffix: '%'),
                    _input('ext', '延伸服务', '如 9'),
                    _input('lto', 'lto', '如 49', showDivider: false),
                  ],
                ),
              ),
              const SectionTitle(title: '自定义类目', trailing: '+ 添加一项'),
              AppCard(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final field in _customFields)
                      _customFieldEditor(field, values),
                    if (_customFields.isNotEmpty) const SizedBox(height: 12),
                    AppSecondaryButton(
                      text: '添加一项',
                      icon: Icons.add,
                      onPressed: _addCustom,
                    ),
                  ],
                ),
              ),
              const SectionTitle(title: '复制效果预览'),
              _previewCard(),
              const SizedBox(height: 12),
            ],
          ),
          // 键盘弹出时隐藏常驻操作条，避免像截图那样压住输入框。
          if (!keyboardVisible)
            Positioned(
              left: 16,
              right: 16,
              bottom: 74 + bottom,
              child: _primaryBar(),
            ),
        ],
      ),
    );
  }

  /// 一行里同时放「手填值 + 计算结果」，避免同一指标出现两张卡。
  Widget _calcRow(
    String id,
    String label,
    String hint,
    String baseId, {
    required bool showDivider,
  }) {
    final base = _controllers[baseId]?.text ?? '';
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        border: showDivider
            ? Border(
                bottom: BorderSide(
                  color: AppTokens.hairline(context),
                  width: 0.5,
                ),
              )
            : null,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                color: AppTokens.primaryText(context),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Focus(
              onFocusChange: (focused) {
                if (focused) _ensureFieldVisible(id);
              },
              child: TextField(
                key: _fieldKey(id),
                controller: _controllers[id]!,
                textAlign: TextAlign.right,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  setState(() {});
                  _scheduleAutoSave();
                },
                style: TextStyle(
                  fontSize: 17,
                  color: AppTokens.primaryText(context),
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: hint,
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: AppTokens.secondary(context),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Text(
              computeValue(_controllers[id]!.text, base),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTokens.accentInk(context),
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 点击「已填 N 项」查看完整发送文案：有填写内容才可触发。
  Future<void> _showFullPreview() async {
    if (_filledCount == 0 || !mounted) return;
    _dismissKeyboard();
    final fullText = _text;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            16, 16, 16, MediaQuery.of(ctx).viewPadding.bottom + 20,
          ),
          child: AppCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.article_outlined,
                        size: 18, color: AppTokens.accentInk(context)),
                    const SizedBox(width: 8),
                    Text(
                      '完整预览',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppTokens.primaryText(context),
                      ),
                    ),
                    const Spacer(),
                    Pressable(
                      onTap: () => Navigator.of(ctx).pop(),
                      child: const Icon(Icons.close, size: 22),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.5,
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      fullText.isEmpty ? '（空）' : fullText,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.6,
                        color: AppTokens.primaryText(context),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                AppPrimaryButton(
                  text: '复制全部',
                  icon: Icons.copy_all_outlined,
                  onPressed: () {
                    unawaited(
                      Clipboard.setData(ClipboardData(text: fullText)),
                    );
                    Navigator.of(ctx).pop();
                    AppEffects.instance.toast('已复制 · 可粘贴到企微');
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _previewCard() {
    final emojiOn = context.read<AppState>().emojiOn;
    final values = _values();
    final filled = _filledCount;
    // 只列出已填字段，且把最后一项放在摘要里：任何一次输入都会立刻改变预览。
    final highlights = <String>[
      for (final cfg in lineOrder)
        if (!cfg.isDivider && (values[cfg.id] ?? '').trim().isNotEmpty)
          '${cfg.label} ${values[cfg.id]!.trim()}',
      for (final field in _customFields)
        if (field.label.trim().isNotEmpty && customValue(field, values).isNotEmpty)
          '${field.label.trim()} ${customValue(field, values)}',
    ];
    final summary = filled == 0
        ? '尚未填写 · 填好数字后这里实时显示发送文案'
        : '已填 $filled 项${highlights.isEmpty ? '' : ' · 最近 ${highlights.last}'}';
    final preview = highlights.isEmpty
        ? ''
        : (highlights.length <= 5
            ? highlights.join(' · ')
            : '${highlights.sublist(0, 4).join(' · ')} … ${highlights.last}');
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '随机表情',
                style: TextStyle(
                  fontSize: 14,
                  color: AppTokens.primaryText(context),
                ),
              ),
              const Spacer(),
              SizedBox(
                height: 28,
                child: Switch(
                  value: emojiOn,
                  onChanged: (bool value) {
                    unawaited(context.read<AppState>().setEmojiOn(value));
                    setState(() {});
                  },
                ),
              ),
            ],
          ),
          Divider(height: 1, color: AppTokens.hairline(context)),
          const SizedBox(height: 10),
          // 实时摘要：强调色 + 等宽数字，任何输入都会即时反映。
          // 有填写内容时整行可点击，展开完整发送文案预览。
          Pressable(
            onTap: filled == 0 ? null : _showFullPreview,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      color: filled == 0
                          ? AppTokens.secondary(context)
                          : AppTokens.accentInk(context),
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
                if (filled > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: AppTokens.accentInk(context),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            preview.isEmpty ? '填写数据后在这里预览发送文案' : preview,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppTokens.secondary(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _primaryBar() {
    // 三个操作同一条玻璃操作条：一键复制（透明玻璃、缩小）+ 草稿历史 + 跳转企微。
    // 草稿历史与企微按钮大小/样式完全一致；一键复制改用与顶栏/底栏同源的玻璃材质，
    // opacity 更低（更通透），保留强调色文字保证对比度。
    final glassText = AppTokens.accentInk(context);
    return AppGlassSurface(
      blur: 24,
      opacity: 0.22,
      borderRadius: BorderRadius.circular(25),
      padding: const EdgeInsets.all(5),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Pressable(
              onTap: () => _copy(),
              child: Container(
                height: 46,
                alignment: Alignment.center,
                // 与顶栏/Dock 同款单层玻璃：不再叠第二层 glassFill，避免发白不透明。
                decoration: BoxDecoration(
                  color: AppTokens.glassFill(context, opacity: 0.06),
                  borderRadius: BorderRadius.circular(21),
                  border: Border.all(
                    color: AppTokens.glassBorder(context),
                    width: 0.5,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.copy_all_outlined, size: 16, color: glassText),
                    const SizedBox(width: 6),
                    Text(
                      '一键复制',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: glassText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          // 草稿/历史：样式、尺寸与企微按钮一致，位于企微左侧。
          Pressable(
            onTap: _openRecords,
            child: Container(
              width: 72,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.accentSoft(context),
                borderRadius: BorderRadius.circular(21),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Text(
                    '历史',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTokens.accentInk(context),
                    ),
                  ),
                  Positioned(
                    right: 2,
                    top: 3,
                    child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppTokens.accent(context),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '$_draftCount/$_historyCount',
                          style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                            color: Colors.white,
                            fontFeatures: <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(width: 6),
          Pressable(
            onTap: _openWeCom,
            child: Container(
              width: 56,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.accentSoft(context),
                borderRadius: BorderRadius.circular(21),
              ),
              child: Icon(
                Icons.send_outlined,
                size: 19,
                color: AppTokens.accentInk(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _customFieldEditor(CustomField field, Map<String, String> values) {
    final secondary = AppTokens.secondary(context);
    final accentInk = AppTokens.accentInk(context);
    final ruleName =
        rules.firstWhere(
          (r) => r['key'] == field.rule,
          orElse: () => rules.first,
        )['name'] ??
        '';

    // 计算规则下拉（移到标题行，删除原来单独一行）。
    Widget ruleChip() {
      return Pressable(
        onTap: () async {
          final picked = await showAppOptionSheet<String>(
            context,
            title: '计算规则',
            selected: field.rule,
            options: rules
                .map(
                  (r) => AppSelectOption<String>(
                    value: r['key'] ?? 'direct',
                    label: r['name'] ?? '',
                  ),
                )
                .toList(),
          );
          if (picked == null || picked == field.rule || !mounted) return;
          setState(() {
            field.rule = picked;
            _emojis = createEmojis(_customFields);
          });
          unawaited(_saveCustom());
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: AppTokens.accentSoft(context),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                ruleName,
                style: TextStyle(fontSize: 12, color: accentInk),
              ),
              const SizedBox(width: 2),
              Icon(Icons.arrow_drop_down, size: 15, color: accentInk),
            ],
          ),
        ),
      );
    }

    // 数值输入：填写后右侧直接显示结果（结果行已删除）。
    Widget valueRow({required String label, required String key, String hint = '如 21'}) {
      final result = customValue(field, values);
      return Container(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 72,
              child: Text(label, style: TextStyle(fontSize: 14, color: secondary)),
            ),
            Expanded(
              child: Focus(
                onFocusChange: (focused) {
                  if (focused) _ensureFieldVisible(key);
                },
                child: TextField(
                  key: _fieldKey(key),
                  controller: _customController(key),
                  textAlign: TextAlign.right,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) {
                    setState(() {});
                    _scheduleAutoSave();
                  },
                  style: TextStyle(
                    fontSize: 16,
                    color: AppTokens.primaryText(context),
                    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: hint,
                    hintStyle: TextStyle(fontSize: 13, color: secondary),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 64,
              child: Text(
                result.isEmpty ? '—' : result,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: accentInk,
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: _fieldKey('${field.id}_card'),
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppTokens.hairline(context), width: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Focus(
                  onFocusChange: (focused) {
                    if (focused) _ensureFieldVisible('${field.id}_name');
                  },
                  child: TextField(
                    key: _fieldKey('${field.id}_name'),
                    controller: _customController('${field.id}_name'),
                    onChanged: (String value) {
                      field.label = value;
                      setState(() {});
                      _scheduleAutoSave();
                      unawaited(_saveCustom());
                    },
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    textInputAction: TextInputAction.done,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: AppTokens.primaryText(context),
                    ),
                    cursorColor: AppTokens.accent(context),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: '类目名称',
                      hintStyle: TextStyle(fontSize: 15, color: secondary),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ruleChip(),
              const SizedBox(width: 2),
              Semantics(
                button: true,
                label: '删除类目 ${field.label}',
                child: Pressable(
                  onTap: () => _removeCustom(field),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: AppTokens.dangerInk(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (field.rule == 'base')
            Align(
              alignment: Alignment.centerLeft,
              child: Pressable(
                onTap: () async {
                  final picked = await showAppOptionSheet<String>(
                    context,
                    title: '基数',
                    selected: field.base,
                    options: baseIds
                        .map(
                          (id) => AppSelectOption<String>(value: id, label: id),
                        )
                        .toList(),
                  );
                  if (picked == null || picked == field.base || !mounted) return;
                  setState(() => field.base = picked);
                  unawaited(_saveCustom());
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '基数 ${field.base} ▾',
                    style: TextStyle(fontSize: 12, color: accentInk),
                  ),
                ),
              ),
            ),
          if (field.rule == 'ratio') ...<Widget>[
            valueRow(label: '数值1', key: '${field.id}1', hint: '如 21'),
            valueRow(label: '数值2', key: '${field.id}2', hint: '如 1'),
          ] else
            valueRow(
              label: field.rule == 'base' ? '数值' : '填写数值',
              key: field.id,
            ),
        ],
      ),
    );
  }
}

/// 报数概览：一眼看到 Sales、ADT、AT、food、sr 五个关键数字。
class _ReportOverview extends StatelessWidget {
  const _ReportOverview({
    required this.sales,
    required this.adt,
    required this.at,
    required this.food,
    required this.sr,
    required this.savedAt,
  });

  final String sales;
  final String adt;
  final String at;
  final String food;
  final String sr;
  final DateTime? savedAt;

  @override
  Widget build(BuildContext context) {
    final secondary = AppTokens.secondary(context);
    String show(String raw) => raw.trim().isEmpty ? '—' : raw.trim();
    final time = savedAt == null
        ? '编辑后自动暂存'
        : '已自动保存 ${_two(savedAt!.hour)}:${_two(savedAt!.minute)} · 切到后台也不会丢';
    final now = DateTime.now();
    const weekNames = <String>['一', '二', '三', '四', '五', '六', '日'];
    final dateText = '${now.month}月${now.day}日';
    final weekText = '周${weekNames[now.weekday - 1]}';
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Sales', style: TextStyle(fontSize: 12, color: secondary)),
                    const SizedBox(height: 3),
                    Text(
                      show(sales),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.0,
                        color: AppTokens.primaryText(context),
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTokens.accentSoft(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      dateText,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTokens.accentInk(context),
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      weekText,
                      style: TextStyle(fontSize: 12, color: secondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Container(
            height: 0.5,
            margin: const EdgeInsets.only(top: 14, bottom: 12),
            color: AppTokens.hairline(context),
          ),
          Row(
            children: <Widget>[
              Expanded(child: _mini(context, 'ADT', show(adt), false)),
              _divider(context),
              Expanded(child: _mini(context, 'AT', show(at), false)),
              _divider(context),
              Expanded(child: _mini(context, 'food', show(food), true)),
              _divider(context),
              Expanded(child: _mini(context, 'sr', show(sr), true)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTokens.statusGreen(context),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  time,
                  style: TextStyle(fontSize: 11, color: secondary),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _two(int n) => n < 10 ? '0$n' : '$n';

  Widget _divider(BuildContext context) =>
      Container(width: 0.5, height: 26, color: AppTokens.hairline(context));

  Widget _mini(BuildContext context, String label, String value, bool accent) {
    return Column(
      children: <Widget>[
        Text(
          label,
          style: TextStyle(fontSize: 11, color: AppTokens.secondary(context)),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: accent
                ? AppTokens.accentInk(context)
                : AppTokens.primaryText(context),
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

enum _RecordActionKind {
  load,
  deleteDraft,
  deleteHistory,
  saveDraft,
  saveHistory,
}

class _RecordAction {
  const _RecordAction(this.kind, [this.entry]);

  final _RecordActionKind kind;
  final Map<String, dynamic>? entry;
}

/// 草稿 / 历史统一入口：可查看、载入、删除，也能从这里补存。
class _RecordsSheet extends StatefulWidget {
  const _RecordsSheet({required this.drafts, required this.history});

  final List<Map<String, dynamic>> drafts;
  final List<Map<String, dynamic>> history;

  @override
  State<_RecordsSheet> createState() => __RecordsSheetState();
}

class __RecordsSheetState extends State<_RecordsSheet> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTokens.isDark(context);
    final list = _tab == 0 ? widget.drafts : widget.history;
    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: <Widget>[
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            decoration: BoxDecoration(
              color: AppTokens.softFill(context),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: Row(
              children: <Widget>[
                Text(
                  '报数记录',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppTokens.primaryText(context),
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: Icon(
                    Icons.close,
                    size: 20,
                    color: AppTokens.secondary(context),
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: AppSecondaryButton(
                    text: '存草稿 (${widget.drafts.length})',
                    icon: Icons.drafts_outlined,
                    compact: true,
                    onPressed: () => Navigator.of(context)
                        .pop(const _RecordAction(_RecordActionKind.saveDraft)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppSecondaryButton(
                    text: '存历史 (${widget.history.length})',
                    icon: Icons.history,
                    compact: true,
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(const _RecordAction(_RecordActionKind.saveHistory)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: AppSegmented<int>(
              values: const <int>[0, 1],
              labels: <String>[
                '草稿 ${widget.drafts.length}',
                '历史 ${widget.history.length}',
              ],
              groupValue: _tab,
              onChanged: (int value) => setState(() => _tab = value),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: list.isEmpty
                ? EmptyView(
                    text: _tab == 0 ? '暂无草稿' : '暂无历史记录',
                    icon: Icons.inbox_outlined,
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(18, 6, 12, 24),
                    itemCount: list.length,
                    separatorBuilder: (_, __) =>
                        Divider(height: 1, color: AppTokens.hairline(context)),
                    itemBuilder: (BuildContext ctx, int index) {
                      final entry = list[index];
                      final values = entry['values'];
                      String val(String k) =>
                          values is Map ? (values[k]?.toString() ?? '') : '';
                      final created = entry['createdAt']?.toString() ?? '';
                      final time = created.length >= 16
                          ? created.replaceFirst('T', ' ').substring(5, 16)
                          : '—';
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(vertical: 4),
                        title: Row(
                          children: <Widget>[
                            Text(
                              time,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTokens.primaryText(context),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Sales ${val('sales')}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTokens.accentInk(context),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'ADT ${val('adt')} · AT ${val('at')} · food ${val('foodStore')} · sr ${val('sr')}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTokens.secondary(context),
                            ),
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Pressable(
                              onTap: () => Navigator.of(ctx).pop(
                                _RecordAction(_RecordActionKind.load, entry),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '载入',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: AppTokens.accentInk(context),
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: AppTokens.danger,
                              ),
                              onPressed: () => Navigator.of(ctx).pop(
                                _RecordAction(
                                  _tab == 0
                                      ? _RecordActionKind.deleteDraft
                                      : _RecordActionKind.deleteHistory,
                                  entry,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
