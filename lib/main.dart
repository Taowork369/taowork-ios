import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'core/app_state.dart';
import 'core/control_server.dart';
import 'core/relay_client.dart';
import 'core/storage.dart';
import 'core/theme.dart';
import 'features/media/media_state.dart';
import 'features/media/ui/media_home_page.dart';
import 'features/profile/profile_page.dart';
import 'features/work/work_page.dart';
import 'widgets/molecular_effects.dart';
import 'widgets/native_glass.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Storage.init();

  final theme = ThemeController();
  final appState = AppState();
  final mediaState = MediaState();
  await Future.wait<void>(<Future<void>>[
    theme.load(),
    appState.load(),
    mediaState.load(),
  ]);

  // 本地 HTTP 服务保留为同 Wi-Fi 调试入口；跨网络已改走固定公网中继（RelayClient）。
  final control = ControlServer.instance
    ..bindAppState(appState)
    ..bindTheme(theme)
    ..bindMediaState(mediaState);
  try {
    await control.start();
  } catch (_) {
    // 端口占用或不支持时静默降级
  }

  runApp(
    MultiProvider(
      providers: <SingleChildWidget>[
        ChangeNotifierProvider<ThemeController>.value(value: theme),
        ChangeNotifierProvider<AppState>.value(value: appState),
        ChangeNotifierProvider<MediaState>.value(value: mediaState),
        ChangeNotifierProvider<RelayClient>.value(value: RelayClient.instance),
      ],
      child: const TaoWorkApp(),
    ),
  );

  // 启动跨网络中继：App 主动外连固定公网地址，换 Wi-Fi / 5G 自动重连。
  RelayClient.instance.start();
}

class TaoWorkApp extends StatefulWidget {
  const TaoWorkApp({super.key});

  @override
  State<TaoWorkApp> createState() => _TaoWorkAppState();
}

class _TaoWorkAppState extends State<TaoWorkApp> {
  int _tab = 0;
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  /// 工作页内的分段（0 报数 / 1 排班），由小豆远程导航一起驱动。
  final ValueNotifier<int> _workSection = ValueNotifier<int>(0);

  static const List<String> _titles = <String>['工作', '娱乐', '我的'];

  static const List<IconData> _icons = <IconData>[
    Icons.work_outline,
    Icons.play_circle_outline,
    Icons.person_outline,
  ];

  @override
  void initState() {
    super.initState();
    // 小豆 HTTP 控制接口下发的切页指令（/api/navigate）。
    // 保持旧协议语义：0 报数 / 1 排班 / 2 我的。
    // 新结构是 工作(tab0, 内含报数/排班) / TV(tab1) / 我的(tab2)，
    // 所以 0、1 落到工作页对应分段，2 落到我的页。
    _navSub = ControlServer.instance.navigateEvents.listen((int index) {
      if (!mounted) return;
      if (index == 0) {
        _workSection.value = 0;
        _selectTab(0);
      } else if (index == 1) {
        _workSection.value = 1;
        _selectTab(0);
      } else {
        _selectTab(2);
      }
    });

    // 媒体远程意图：media.navigate / search / detail / play / posterWall
    _media = context.read<MediaState>();
    _media.addListener(_onMediaIntent);
    _searchToken = _media.searchToken;
    _wallToken = _media.posterWallToken;
    _playToken = _media.playToken;
  }

  late final MediaState _media;
  int _searchToken = 0;
  int _wallToken = 0;
  int _playToken = 0;

  void _onMediaIntent() {
    if (!mounted) return;
    if (_media.searchToken != _searchToken) {
      _searchToken = _media.searchToken;
      _selectTab(1);
    }
    if (_media.posterWallToken != _wallToken) {
      _wallToken = _media.posterWallToken;
      _selectTab(1);
    }
    if (_media.playToken != _playToken) {
      _playToken = _media.playToken;
      _selectTab(1);
    }
  }

  @override
  void dispose() {
    _navSub?.cancel();
    _media.removeListener(_onMediaIntent);
    _workSection.dispose();
    super.dispose();
  }

  StreamSubscription<int>? _navSub;

  void _toggleTheme() {
    final theme = context.read<ThemeController>();
    unawaited(
      theme.setMode(theme.isDark ? AppThemeMode.light : AppThemeMode.dark),
    );
  }

  void _selectTab(int index) {
    if (index == _tab) return;
    // 切换页面前先收起键盘，避免键盘和 Dock 同时浮在屏幕上。
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = index);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeController>(
      builder: (BuildContext context, ThemeController theme, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Tao work',
          scaffoldMessengerKey: _messengerKey,
          themeMode: theme.materialThemeMode,
          theme: theme.buildTheme(),
          darkTheme: theme.buildTheme(),
          home: Builder(
            builder: (BuildContext context) {
              final keyboardVisible =
                  MediaQuery.of(context).viewInsets.bottom > 0;
              final topInset = MediaQuery.of(context).viewPadding.top;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarBrightness: theme.isDark
                      ? Brightness.dark
                      : Brightness.light,
                  statusBarIconBrightness: theme.isDark
                      ? Brightness.light
                      : Brightness.dark,
                ),
                child: Scaffold(
                  // 页面从屏幕顶端开始布局，内容可滚动到玻璃导航胶囊下方。
                  body: Stack(
                    children: <Widget>[
                      Positioned.fill(
                        child: IndexedStack(
                          index: _tab,
                          children: <Widget>[
                            WorkPage(sectionNotifier: _workSection),
                            const MediaHomePage(),
                            const ProfilePage(),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: NativeGlassNavigationBar(
                          isDark: theme.isDark,
                          busy: false,
                          topInset: topInset,
                          onThemeToggle: _toggleTheme,
                        ),
                      ),
                      // 粒子特效与轻提示：IgnorePointer 不拦截任何页面交互。
                      const Positioned.fill(child: MolecularEffectHost()),
                      // 关键修复：Dock 直接放进 body 的 Stack，不再经过 Scaffold.bottomSheet。
                      // bottomSheet 内部会包一层 Material（默认取 canvasColor 实色），
                      // 正好垫在原生玻璃 Dock 下方，把玻璃「撑」成不透明、看起来多一层背景。
                      // 放进 Stack 后玻璃背后就是真实页面内容，实现真正的透视；
                      // 键盘弹出时不渲染，把底部空间让给输入。
                      if (!keyboardVisible)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: NativeGlassDock(
                            selected: _tab,
                            titles: _titles,
                            icons: _icons,
                            isDark: theme.isDark,
                            onTap: _selectTab,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
