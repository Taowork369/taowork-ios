import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/native_service.dart';
import '../../widgets/ui.dart';
import 'live_page.dart';
import 'maccms.dart';
import 'player_page.dart';
import 'subscription.dart';
import 'tv_actions.dart';
import 'tv_remote.dart';
import 'tv_source.dart';
import 'vod_detail_page.dart';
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
    TvRemote.uiRequest.addListener(_onRemoteUi);
  }

  @override
  void dispose() {
    TvActions.sectionRequest.removeListener(_onRemoteSection);
    TvActions.playRequest.removeListener(_onRemotePlay);
    TvRemote.uiRequest.removeListener(_onRemoteUi);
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
    final Object? alternates = req['alternates'];
    final List<TvSource> lines = alternates is List
        ? alternates.whereType<TvSource>().toList()
        : const <TvSource>[];
    // 小豆下发播放指令后，同一套播放器打开，手动/远程完全一致。
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => PlayerPage(
          source: raw,
          alternates: lines,
        ),
      ),
    );
  }

  void _onRemoteUi() {
    final Map<String, dynamic>? req = TvRemote.uiRequest.value;
    if (req == null || !mounted) return;
    final String action = req['action']?.toString() ?? '';
    if (action == 'detail') {
      unawaited(_openRemoteDetail(req));
    } else if (action == 'orientation') {
      unawaited(NativeService.setLandscape(req['landscape'] == true));
    }
  }

  Future<void> _openRemoteDetail(Map<String, dynamic> req) async {
    final String siteKey = (req['siteKey'] ?? '').toString();
    final String id = (req['id'] ?? '').toString();
    if (siteKey.isEmpty || id.isEmpty) return;
    final List<MaccmsSite> sites = Subscription.loadSites()
        .where((MaccmsSite s) => s.key == siteKey)
        .toList();
    if (sites.isEmpty || !mounted) return;
    try {
      final VodDetail detail = await Maccms.detail(sites.first, id);
      if (!mounted) return;
      final VodItem item = VodItem(
        id: id,
        name: detail.name,
        pic: detail.pic,
        remarks: detail.remarks,
        category: detail.category,
        year: detail.year,
        area: detail.area,
        tag: detail.tag,
        actor: detail.actor,
        director: detail.director,
      );
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => VodDetailPage(
            site: sites.first,
            item: item,
          ),
        ),
      );
    } catch (_) {
      // 远程打开失败不打断当前页，详情页接口本身已有超时与错误提示。
    }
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
