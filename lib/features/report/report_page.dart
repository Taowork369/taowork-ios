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
  MoleculeText? _textSpec(String key, String value) {
    if (!mounted || value.trim().isEmpty) return null;
    final box = _fieldKey(key).currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final anchor = box.localToGlobal(
      Offset(box.size.width - 26, box.size.height / 2),
    );
    return MoleculeText(
      anchor: anchor,
      text: value.trim(),
      color: AppTokens.primaryText(context),
      fontSize: 17,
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
    setState(() {
      _customFields.removeWhere((f) => f.id == field.id);
      _customControllers.remove(field.id)?.dispose();
      _customControllers.remove('${field.id}_name')?.dispose();
      _customControllers.remove('${field.id}1')?.dispose();
      _customControllers.remove('${field.id}2')?.dispose();
      _emojis = createEmojis(_customFields);
    });
    unawaited(_saveCustom());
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
      message: '将清空当前填写的所有报数数值与自定义类目数值，门店名称保留；已保存的草稿和历史不受影响。',
      cancelText: '取消',
      confirmText: '清空',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    FocusScope.of(context).unfocus();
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
      }
      for (final field in _customFields) {
        _customControllers[field.id]?.clear();
        _customControllers['${field.id}1']?.clear();
        _customControllers['${field.id}2']?.clear();
      }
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Expanded(
                    child: PageHeading(
                      title: '报数',
                      subtitle: '填好数字，复制到企微',
                    ),
                  ),
                  Pressable(
                    onTap: _openRecords,
                    child: Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTokens.accent(context),
                        borderRadius: BorderRadius.circular(
                          AppTokens.radiusPill,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: AppTokens.accent(context).withOpacity(0.28),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.history,
                            size: 15,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '草稿/历史 $_draftCount/$_historyCount',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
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

  Widget _previewCard() {
    final emojiOn = context.read<AppState>().emojiOn;
    final preview = _text;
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
          Text(
            '每行随机表情，行行不重复 · 编辑后自动暂存',
            style: TextStyle(fontSize: 12, color: AppTokens.secondary(context)),
          ),
          const SizedBox(height: 7),
          Text(
            preview.isEmpty ? '填写数据后在这里预览发送文案' : preview,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: AppTokens.primaryText(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _primaryBar() {
    return AppGlassSurface(
      blur: 24,
      opacity: 0.82,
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
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: <Color>[Color(0xFF4F9BFF), Color(0xFF0071EC)],
                  ),
                  borderRadius: BorderRadius.circular(21),
                ),
                child: const Text(
                  '一键复制',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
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
    final ruleName =
        rules.firstWhere(
          (r) => r['key'] == field.rule,
          orElse: () => rules.first,
        )['name'] ??
        '';
    return Container(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppTokens.hairline(context), width: 0.5),
        ),
      ),
      child: Column(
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
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: '类目名称',
                      hintStyle: TextStyle(fontSize: 15, color: secondary),
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: '删除类目 ${field.label}',
                child: Pressable(
                  onTap: () => _removeCustom(field),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.delete_outline,
                      size: 20,
                      color: secondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          AppSelect(
            label: '计算规则',
            value: ruleName,
            showDivider: false,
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
          ),
          if (field.rule == 'base')
            AppSelect(
              label: '基数',
              value: field.base,
              showDivider: false,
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
            ),
          if (field.rule == 'ratio') ...<Widget>[
            FieldRow(
              key: _fieldKey('${field.id}1'),
              label: '数值1',
              controller: _customController('${field.id}1'),
              hint: '如 21',
              onFocusChange: (focused) {
                if (focused) _ensureFieldVisible('${field.id}1');
              },
              onChanged: (_) {
                setState(() {});
                _scheduleAutoSave();
              },
            ),
            FieldRow(
              key: _fieldKey('${field.id}2'),
              label: '数值2',
              controller: _customController('${field.id}2'),
              hint: '如 1',
              showDivider: false,
              onFocusChange: (focused) {
                if (focused) _ensureFieldVisible('${field.id}2');
              },
              onChanged: (_) {
                setState(() {});
                _scheduleAutoSave();
              },
            ),
          ] else
            FieldRow(
              key: _fieldKey(field.id),
              label: field.rule == 'base' ? '数值' : '填写数值',
              controller: _customController(field.id),
              hint: '如 21',
              showDivider: false,
              onFocusChange: (focused) {
                if (focused) _ensureFieldVisible(field.id);
              },
              onChanged: (_) {
                setState(() {});
                _scheduleAutoSave();
              },
            ),
          StatRow(
            label: '结果',
            value: customValue(field, values),
            emphasize: true,
            showDivider: false,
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
