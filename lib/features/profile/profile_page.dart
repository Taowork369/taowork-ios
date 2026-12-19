import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/app_cache.dart';
import '../../core/app_state.dart';
import '../../core/control_server.dart';
import '../../core/relay_client.dart';
import '../../core/storage.dart';
import '../../core/theme.dart';
import '../tv/source_registry.dart';
import '../tv/subscription_page.dart';
import '../../widgets/ui.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _nicknameController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _nicknameController.text = context.read<AppState>().nickname;
  }

  @override
  void dispose() {
    _nicknameController.dispose();
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  Future<void> _clearCache() async {
    final bool? ok = await showAppConfirmDialog(
      context,
      title: '清除缓存数据',
      message: '只清理图片、站点响应与检测缓存，报数草稿、排班、订阅源等本机记录都会保留。',
      confirmText: '清除',
    );
    if (ok != true) return;
    final Map<String, dynamic> result = AppCache.clearCache();
    _snack(result['message']?.toString() ?? '已清除缓存');
  }

  Future<void> _clearAll() async {
    final bool? ok = await showAppConfirmDialog(
      context,
      title: '一键清空软件数据',
      message: '将删除报数草稿与历史、排班、设置、订阅源、收藏和播放进度，且不可恢复。'
          '建议先导出备份。小豆控制令牌会保留。',
      confirmText: '全部清空',
      destructive: true,
    );
    if (ok != true) return;
    final Map<String, dynamic> result = await AppCache.clearAll(
      appState: context.read<AppState>(),
      theme: context.read<ThemeController>(),
    );
    if (!mounted) return;
    _nicknameController.text = context.read<AppState>().nickname;
    setState(() {});
    _snack(result['message']?.toString() ?? '已清空全部数据');
  }

  Future<void> _pickAvatar() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1024,
      );
      if (picked == null || !mounted) return;
      await context.read<AppState>().setAvatarPath(picked.path);
      _snack('头像已更新');
    } catch (e) {
      _snack('选择头像失败：$e');
    }
  }

  Future<void> _saveNickname() async {
    await context.read<AppState>().setNickname(_nicknameController.text);
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    _snack('昵称已保存');
  }

  Future<void> _exportBackup() async {
    final keys = <String>[
      StorageKeys.nickname,
      StorageKeys.avatarPath,
      StorageKeys.emojiOn,
      StorageKeys.myName,
      StorageKeys.hourlyWages,
      StorageKeys.reportDrafts,
      StorageKeys.reportHistory,
      StorageKeys.shifts,
    ];
    final backup = <String, dynamic>{};
    for (final key in keys) {
      final value = Storage.getString(key);
      if (value != null) backup[key] = value;
    }
    await Clipboard.setData(
      ClipboardData(text: jsonEncode(<String, dynamic>{'version': 1, 'data': backup})),
    );
    _snack('备份 JSON 已复制到剪贴板');
  }

  Future<void> _importBackup() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text;
    if (text == null || text.isEmpty) {
      _snack('剪贴板为空，没有可导入的备份');
      return;
    }
    try {
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final data = decoded['data'] as Map<String, dynamic>?;
      if (data == null) throw const FormatException();
      for (final entry in data.entries) {
        await Storage.setString(entry.key, entry.value.toString());
      }
      if (!mounted) return;
      final appState = context.read<AppState>();
      final theme = context.read<ThemeController>();
      await Future.wait<void>(<Future<void>>[appState.load(), theme.load()]);
      if (!mounted) return;
      _nicknameController.text = appState.nickname;
      _snack('备份已导入');
    } catch (_) {
      _snack('剪贴板内容不是有效备份');
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final theme = context.watch<ThemeController>();
    final relay = context.watch<RelayClient>();
    final avatar = appState.avatarPath;
    final secondary = AppTokens.secondary(context);
    final trimmedName = appState.nickname.trim();
    final initial =
        trimmedName.isEmpty ? 'T' : String.fromCharCodes(trimmedName.runes.take(1));
    File? avatarFile;
    // 小豆远程下发的 emoji 头像用 `emoji:` 前缀标记；本地图片仍是文件路径。
    final emojiAvatar = avatar != null && avatar.startsWith('emoji:')
        ? avatar.substring(6)
        : null;
    if (avatar != null && !avatar.startsWith('emoji:') && File(avatar).existsSync()) {
      avatarFile = File(avatar);
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: ListView(
        clipBehavior: Clip.none,
        padding: EdgeInsets.fromLTRB(
          16,
          AppTokens.topContentPadding(context),
          16,
          AppTokens.bottomContentPadding(context),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: <Widget>[
          const PageHeading(
            title: '我的',
            subtitle: '门店信息、外观与常用设置',
          ),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: Column(
              children: <Widget>[
                Semantics(
                  button: true,
                  label: '更换头像',
                  child: Pressable(
                    onTap: _pickAvatar,
                    child: Stack(
                      children: <Widget>[
                        Container(
                          width: 76,
                          height: 76,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTokens.accentSoft(context),
                          ),
                          child: emojiAvatar != null && emojiAvatar.isNotEmpty
                              ? Center(
                                  child: Text(
                                    emojiAvatar,
                                    style: const TextStyle(fontSize: 40),
                                  ),
                                )
                              : avatarFile != null
                              ? Image.file(
                                  avatarFile,
                                  width: 76,
                                  height: 76,
                                  fit: BoxFit.cover,
                                  errorBuilder: (BuildContext context,
                                      Object error, StackTrace? stack) {
                                    return Center(
                                      child: Text(
                                        initial,
                                        style: TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w600,
                                          color: AppTokens.accentInk(context),
                                        ),
                                      ),
                                    );
                                  },
                                )
                              : Center(
                                  child: Text(
                                    initial,
                                    style: TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w600,
                                      color: AppTokens.accentInk(context),
                                    ),
                                  ),
                                ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTokens.hairline(context),
                                width: 0.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.photo_camera_outlined,
                              size: 14,
                              color: secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '点击头像更换本地图片',
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.only(bottom: 2),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: AppTokens.hairline(context),
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _nicknameController,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _saveNickname(),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: AppTokens.primaryText(context),
                          ),
                          cursorColor: AppTokens.accent(context),
                          decoration: InputDecoration(
                            isDense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 11),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: '输入昵称',
                            hintStyle: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w400,
                              color: secondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      AppSecondaryButton(
                        text: '保存',
                        compact: true,
                        onPressed: _saveNickname,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle(title: '外观'),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: AppSegmented<AppThemeMode>(
              values: AppThemeMode.values,
              labels: const <String>['浅色', '深色'],
              groupValue: theme.mode,
              onChanged: (AppThemeMode value) => unawaited(theme.setMode(value)),
            ),
          ),
          const SectionTitle(title: '数据'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Column(
              children: <Widget>[
                SettingsRow(
                  icon: Icons.ios_share_outlined,
                  title: '导出备份到剪贴板',
                  subtitle: '包含报数草稿、历史、排班与设置',
                  onTap: _exportBackup,
                ),
                SettingsRow(
                  icon: Icons.content_paste_go_outlined,
                  title: '从剪贴板导入备份',
                  subtitle: '粘贴之前导出的备份 JSON 即可恢复',
                  onTap: _importBackup,
                ),
                SettingsRow(
                  icon: Icons.cleaning_services_outlined,
                  title: '清除缓存数据',
                  subtitle: '只清图片与网络缓存，不动本机记录',
                  onTap: _clearCache,
                ),
                SettingsRow(
                  icon: Icons.delete_forever_outlined,
                  title: '一键清空软件数据',
                  subtitle: '删除全部本机数据，操作不可恢复',
                  onTap: _clearAll,
                  showDivider: false,
                ),
              ],
            ),
          ),
          const SectionTitle(title: '小豆配置'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: SettingsRow(
              icon: Icons.link,
              title: '连接设置',
              subtitle: relay.isOnline ? '已连接 · 可远程控制' : '查看中继、令牌与调试服务',
              onTap: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (BuildContext context) => const XiaodouSettingsPage(),
                  ),
                );
              },
              showDivider: false,
            ),
          ),
          const SectionTitle(title: '订阅源'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: SettingsRow(
              icon: Icons.live_tv_outlined,
              title: '订阅源',
              subtitle: '${SourceRegistry.load().length} 条 · 检测通过的源才会加入',
              onTap: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (BuildContext context) => const SubscriptionPage(),
                  ),
                );
                if (!mounted) return;
                setState(() {});
              },
              showDivider: false,
            ),
          ),
          const SectionTitle(title: '关于'),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Tao work',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: AppTokens.primaryText(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '版本 2.0.1 · Bundle ID com.taowork.taowork',
                  style: TextStyle(fontSize: 12, color: secondary),
                ),
                const SizedBox(height: 10),
                Text(
                  'iOS 独立版当前包含报数、排班工时、娱乐与个人设置。'
                  '数据默认保存在本机，可通过剪贴板 JSON 备份迁移。',
                  style: TextStyle(fontSize: 13, height: 1.45, color: secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 小豆配置的二级页面：中继状态、分享码、令牌与本机调试信息收在这里，
/// 「我的」首页只保留常规入口名称。
class XiaodouSettingsPage extends StatefulWidget {
  const XiaodouSettingsPage({super.key});

  @override
  State<XiaodouSettingsPage> createState() => _XiaodouSettingsPageState();
}

class _XiaodouSettingsPageState extends State<XiaodouSettingsPage> {
  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copyToken() async {
    final String token = RelayConfig.token;
    if (token.isEmpty) {
      _snack('令牌尚未配置');
      return;
    }
    await Clipboard.setData(ClipboardData(text: token));
    _snack('中继令牌已复制');
  }

  Future<void> _copyRelayConfig() async {
    await Clipboard.setData(ClipboardData(text: RelayConfig.configText));
    _snack('中继配置已复制，可直接发给小豆');
  }

  @override
  Widget build(BuildContext context) {
    final relay = context.watch<RelayClient>();
    final control = ControlServer.instance;
    final secondary = AppTokens.secondary(context);

    return Scaffold(
      backgroundColor: AppTokens.isDark(context)
          ? AppTokens.darkBackground
          : AppTokens.lightBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('小豆配置'),
        iconTheme: IconThemeData(color: AppTokens.primaryText(context)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          AppTokens.bottomContentPadding(context),
        ),
        children: <Widget>[
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: relay.isOnline
                            ? AppTokens.statusGreen(context)
                            : relay.state == RelayState.offline
                                ? AppTokens.danger
                                : relay.state == RelayState.connecting
                                    ? AppTokens.accent(context)
                                    : secondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '跨网中继（固定公网地址）',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: AppTokens.primaryText(context),
                        ),
                      ),
                    ),
                    Text(
                      relay.stateLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: relay.isOnline
                            ? AppTokens.statusGreen(context)
                            : secondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  relay.isOnline
                      ? '已连接 · 小豆可跨任意网络下发指令，换网自动重连（App 需保持前台）'
                      : (relay.lastError ?? '暂时无法连接公网中继，正在自动重试'),
                  style: TextStyle(fontSize: 12, height: 1.45, color: secondary),
                ),
                const SizedBox(height: 10),
                Text('中继地址', style: TextStyle(fontSize: 12, color: secondary)),
                const SizedBox(height: 2),
                SelectableText(
                  RelayConfig.baseUrl,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppTokens.primaryText(context),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '分享码 ${RelayConfig.shareCode} · 返回统一 {code, message, data}',
                  style: TextStyle(fontSize: 11, height: 1.4, color: secondary),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: AppSecondaryButton(
                        text: '复制中继配置',
                        icon: Icons.copy,
                        compact: true,
                        onPressed: _copyRelayConfig,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppSecondaryButton(
                        text: '重新连接',
                        icon: Icons.refresh,
                        compact: true,
                        onPressed: () => RelayClient.instance.reconnect(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: AppTokens.hairline(context)),
                const SizedBox(height: 10),
                Text('访问令牌', style: TextStyle(fontSize: 13, color: secondary)),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTokens.softFill(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    RelayConfig.token,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: AppTokens.primaryText(context),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                AppSecondaryButton(
                  text: '复制令牌',
                  icon: Icons.copy,
                  compact: true,
                  onPressed: _copyToken,
                ),
                const SizedBox(height: 10),
                Text(
                  '本机调试服务：${control.isRunning ? '0.0.0.0:${control.port} 运行中' : '未启动'}（仅同一 Wi-Fi 调试可选）。',
                  style: TextStyle(fontSize: 12, height: 1.45, color: secondary),
                ),
                const SizedBox(height: 8),
                Text(
                  '动作：status · report.fill · shift.add · navigate · tv.*',
                  style: TextStyle(fontSize: 11, height: 1.5, color: secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
