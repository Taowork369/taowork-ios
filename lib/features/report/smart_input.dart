import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../core/native_service.dart';
import '../../widgets/ui.dart';
import 'report_logic.dart';
import 'smart_input_parser.dart';

/// 智能录入：语音口述自动填表 + 拍照 OCR 自动填表 + 多拍预览。
class SmartInput extends StatefulWidget {
  /// 当前字段值，用于解析时保留未提及字段。
  final Map<String, String> currentValues;

  /// 自定义类目（用于把识别出的自定义名称也填进去）。
  final List<CustomField> customFields;

  /// 解析完成后回填。
  final ValueChanged<Map<String, String>> onFilled;

  /// 拍照/选图后的本地路径列表（供复制图片到剪贴板）。
  final ValueChanged<List<String>> onImagesChanged;

  /// 状态提示。
  final ValueChanged<String>? onHint;

  const SmartInput({
    super.key,
    required this.currentValues,
    required this.customFields,
    required this.onFilled,
    required this.onImagesChanged,
    this.onHint,
  });

  @override
  State<SmartInput> createState() => _SmartInputState();
}

class _SmartInputState extends State<SmartInput> {
  final SpeechToText _speech = SpeechToText();
  final ImagePicker _picker = ImagePicker();
  bool _speechReady = false;
  bool _listening = false;
  bool _busy = false;
  String _heard = '';
  final List<String> _images = <String>[];

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  Future<void> _initSpeech() async {
    try {
      final ready = await _speech.initialize(
        onError: (e) => _hint('语音识别出错：${e.errorMsg}'),
        onStatus: (s) {
          if (s == 'done' || s == 'notListening') {
            if (mounted) setState(() => _listening = false);
          }
        },
      );
      if (mounted) setState(() => _speechReady = ready);
    } catch (_) {
      if (mounted) setState(() => _speechReady = false);
    }
  }

  void _hint(String text) => widget.onHint?.call(text);

  Future<void> _toggleListening() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    if (!_speechReady) {
      _hint('语音识别不可用，请检查麦克风权限');
      return;
    }
    setState(() {
      _listening = true;
      _heard = '';
    });
    try {
      await _speech.listen(
        onResult: (result) {
          if (!mounted) return;
          setState(() => _heard = result.recognizedWords);
          if (result.finalResult) {
            _applyText(result.recognizedWords);
            _speech.stop();
            if (mounted) setState(() => _listening = false);
          }
        },
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
        localeId: 'zh_CN',
      );
    } catch (e) {
      _hint('语音识别启动失败：$e');
      if (mounted) setState(() => _listening = false);
    }
  }

  void _applyText(String text) {
    if (text.trim().isEmpty) return;
    final result = SmartInputParser.parse(text, widget.currentValues);
    widget.onFilled(result.values);
    final matched = result.values.length;
    _hint(matched > 0
        ? '已从语音填入 $matched 项'
        : '没听清字段名，请按“字段名+数字”再说一次');
  }

  Future<void> _pickImages() async {
    if (_busy) return;
    try {
      final files = await _picker.pickMultiImage(imageQuality: 92);
      if (files.isEmpty) return;
      final saved = <String>[];
      final dir = await getApplicationDocumentsDirectory();
      final target = Directory('${dir.path}/capture')
        ..createSync(recursive: true);
      for (final f in files) {
        final name = '${DateTime.now().microsecondsSinceEpoch}.jpg';
        final dest = File('${target.path}/$name');
        await dest.writeAsBytes(await f.readAsBytes());
        saved.add(dest.path);
      }
      if (!mounted) return;
      setState(() => _images.addAll(saved));
      widget.onImagesChanged(List<String>.from(_images));
      _hint('已添加 ${saved.length} 张图片，点“识别图片”自动填表');
    } catch (e) {
      _hint('选择图片失败：$e');
    }
  }

  Future<void> _takePhoto() async {
    if (_busy) return;
    try {
      final x = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 92,
      );
      if (x == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final target = Directory('${dir.path}/capture')
        ..createSync(recursive: true);
      final name = '${DateTime.now().microsecondsSinceEpoch}.jpg';
      final dest = File('${target.path}/$name');
      await dest.writeAsBytes(await x.readAsBytes());
      if (!mounted) return;
      setState(() => _images.add(dest.path));
      widget.onImagesChanged(List<String>.from(_images));
      _hint('已拍照，点“识别图片”自动填表，可继续多拍');
    } catch (e) {
      _hint('拍照失败：$e');
    }
  }

  Future<void> _recognize() async {
    if (_busy || _images.isEmpty) {
      _hint('请先拍照或选择图片');
      return;
    }
    setState(() => _busy = true);
    _hint('正在识别图片，请稍候…');
    try {
      final values = Map<String, String>.from(widget.currentValues);
      for (final path in _images) {
        final items = await NativeService.recognizeText(path);
        final text = items
            .map((e) => (e['text'] as String? ?? ''))
            .where((s) => s.isNotEmpty)
            .join(' ');
        final result = SmartInputParser.parse(text, values);
        values.addAll(result.values);
      }
      widget.onFilled(values);
      _hint('图片识别完成，已填入可识别的字段');
    } catch (e) {
      _hint('识别失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _removeImage(int index) {
    if (index < 0 || index >= _images.length) return;
    setState(() => _images.removeAt(index));
    widget.onImagesChanged(List<String>.from(_images));
  }

  @override
  void dispose() {
    _speech.stop();
    _speech.cancel();
    super.dispose();
  }

  Widget _thumbnail(BuildContext context, int index) {
    final isDark = AppTokens.isDark(context);
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(
            File(_images[index]),
            width: 72,
            height: 72,
            fit: BoxFit.cover,
            errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
              return Container(
                width: 72,
                height: 72,
                color: AppTokens.softFill(context),
                alignment: Alignment.center,
                child: Icon(
                  Icons.broken_image_outlined,
                  size: 22,
                  color: AppTokens.secondary(context),
                ),
              );
            },
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: Semantics(
            button: true,
            label: '移除第 ${index + 1} 张图片',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _removeImage(index),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF3A3A3C) : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppTokens.hairline(context),
                    width: 0.5,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withOpacity(isDark ? 0.35 : 0.14),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.close,
                  size: 15,
                  color: AppTokens.primaryText(context),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final secondary = AppTokens.secondary(context);
    final accentInk = AppTokens.accentInk(context);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: AppSecondaryButton(
                  text: '拍照',
                  icon: Icons.photo_camera_outlined,
                  onPressed: _busy ? null : _takePhoto,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppSecondaryButton(
                  text: '选图',
                  icon: Icons.photo_library_outlined,
                  onPressed: _busy ? null : _pickImages,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: AppSecondaryButton(
                  text: '识别图片',
                  icon: Icons.document_scanner_outlined,
                  onPressed: (_busy || _images.isEmpty) ? null : _recognize,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppPrimaryButton(
                  text: _listening ? '停止识别' : '语音输入',
                  icon: _listening ? Icons.stop : Icons.mic_none,
                  destructive: _listening,
                  onPressed: _speechReady ? _toggleListening : null,
                ),
              ),
            ],
          ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: secondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '正在识别图片…',
                    style: TextStyle(fontSize: 13, color: secondary),
                  ),
                ],
              ),
            ),
          if (_listening || _heard.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: AppTokens.accentSoft(context),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _listening ? '正在听：$_heard' : '识别到：$_heard',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: accentInk,
                  ),
                ),
              ),
            ),
          if (_images.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  for (var i = 0; i < _images.length; i++)
                    _thumbnail(context, i),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
