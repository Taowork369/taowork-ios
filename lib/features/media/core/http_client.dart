import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config.dart';

/// 单例可复用 HttpClient + 请求合并 + 并发闸门。
/// 所有异常向外抛，由调用方写日志与轻提示；禁止空 catch。
class MediaHttpClient {
  MediaHttpClient._();
  static final MediaHttpClient instance = MediaHttpClient._();

  final HttpClient _client = HttpClient()
    ..connectionTimeout = MediaConfig.connectTimeout
    ..maxConnectionsPerHost = MediaConfig.maxConcurrent;

  final Map<String, Future<String>> _inFlight = <String, Future<String>>{};
  int _active = 0;
  final List<_Waiter> _waiters = <_Waiter>[];

  Future<String> getText(String url) {
    final Future<String>? existing = _inFlight[url];
    if (existing != null) return existing;
    final Future<String> task = _acquire().then((_) => _fetch(url)).whenComplete(() {
      _inFlight.remove(url);
      _release();
    });
    _inFlight[url] = task;
    return task;
  }

  Future<void> _acquire() {
    if (_active < MediaConfig.maxConcurrent) {
      _active++;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _waiters.add(_Waiter(completer));
    return completer.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeAt(0).completer.complete();
    } else {
      _active--;
    }
  }

  Future<String> _fetch(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const FormatException('无效地址');
    }
    final HttpClientRequest req = await _client
        .getUrl(uri)
        .timeout(MediaConfig.connectTimeout);
    req.headers.set(HttpHeaders.userAgentHeader, MediaConfig.userAgent);
    req.headers.set(HttpHeaders.acceptHeader, '*/*');
    final HttpClientResponse resp =
        await req.close().timeout(MediaConfig.readTimeout);
    final String raw = await utf8.decoder
        .bind(resp)
        .join()
        .timeout(MediaConfig.readTimeout);
    if (resp.statusCode != 200) {
      throw HttpException('HTTP ${resp.statusCode}', uri: uri);
    }
    return raw;
  }

  /// 连通性测试：拿到文本即成功。
  Future<bool> test(String url) async {
    try {
      final String raw = await getText(url);
      return raw.isNotEmpty;
    } on Object {
      return false;
    }
  }

  /// 起播前轻量可达探测：HEAD 请求 + 2s 短超时，不下载视频体。
  /// 很多源站不支持 HEAD，失败回退到短超时 GET 取消读取。
  Future<bool> probe(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return false;
    try {
      final HttpClientRequest req = await _client
          .headUrl(uri)
          .timeout(MediaConfig.probeTimeout);
      req.headers.set(HttpHeaders.userAgentHeader, MediaConfig.userAgent);
      final HttpClientResponse resp =
          await req.close().timeout(MediaConfig.probeTimeout);
      return resp.statusCode < 500;
    } on Object {
      // HEAD 不支持时用极短 GET 探测连接建立，随后取消。
      try {
        final HttpClientRequest req = await _client
            .getUrl(uri)
            .timeout(MediaConfig.probeTimeout);
        req.headers.set(HttpHeaders.userAgentHeader, MediaConfig.userAgent);
        final HttpClientResponse resp =
            await req.close().timeout(MediaConfig.probeTimeout);
        await resp.drain<void>();
        return resp.statusCode < 500;
      } on Object {
        return false;
      }
    }
  }
}

class _Waiter {
  _Waiter(this.completer);
  final Completer<void> completer;
}
