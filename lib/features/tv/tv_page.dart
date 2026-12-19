import 'package:flutter/material.dart';

import '../../widgets/ui.dart';
import 'live_page.dart';
import 'player_page.dart';
import 'tv_actions.dart';
import 'tv_source.dart';
import 'vod_page.dart';

/// 娱乐页：点播 / 直播。订阅源统一放到「我的 → 订阅源」里管理。
class TvPage extends StatefulWidget {
  const TvPage({super.key});

  @override
  State<TvPage> createState() => _TvPageState();
}

class _TvPageState extends State<TvPage> {
  String _section = 'vod';

  @override
  void initState() {
    super.initState();
    TvActions.sectionRequest.addListener(_onRemoteSection);
    TvActions.playRequest.addListener(_onRemotePlay);
  }

  @override
  void dispose() {
    TvActions.sectionRequest.removeListener(_onRemoteSection);
    TvActions.playRequest.removeListener(_onRemotePlay);
    super.dispose();
  }

  void _onRemoteSection() {
    final String? section = TvActions.sectionRequest.value;
    if (section == null || !mounted) return;
    setState(() => _section = section);
  }

  void _onRemotePlay() {
    final Map<String, dynamic>? req = TvActions.playRequest.value;
    if (req == null || !mounted) return;
    final Object? raw = req['source'];
    if (raw is! TvSource) return;
    // 小豆下发播放指令后，同一套播放器打开，手动/远程完全一致。
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => PlayerPage(source: raw),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        top: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                AppTokens.topContentPadding(context),
                16,
                10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const PageHeading(title: '娱乐', subtitle: '点播 · 直播'),
                  const SizedBox(height: 10),
                  AppSegmented<String>(
                    values: const <String>['vod', 'live'],
                    labels: const <String>['点播', '直播'],
                    groupValue: _section,
                    onChanged: (String v) => setState(() => _section = v),
                  ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _section == 'live' ? 1 : 0,
                children: const <Widget>[
                  VodPage(),
                  LivePage(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
