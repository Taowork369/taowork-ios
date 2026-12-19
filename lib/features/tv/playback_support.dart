import '../../core/native_service.dart';

/// iOS 播放能力识别。
///
/// 结论：iPhone 原生播放器不是只支持 m3u8。AVPlayer 可稳定播放 HLS(.m3u8)、
/// MP4(.mp4)、MOV(.mov)、M4V(.m4v) 以及音频 MP3/AAC；FLV/MKV/AVI/RMVB/
/// WebM/TS 等需要额外解码器，当前 App 不支持，必须在列表里屏蔽。
class PlaybackSupport {
  static Map<String, dynamic> _caps = <String, dynamic>{
    'systemMajor': 0,
    'machine': 'unknown',
    'physical': true,
  };

  static Future<void> load() async {
    _caps = await NativeService.deviceCapabilities();
  }

  static int get systemMajor {
    final Object? v = _caps['systemMajor'];
    return v is num ? v.toInt() : 0;
  }

  static String get machine => (_caps['machine'] ?? 'unknown').toString();

  static bool get isSimulator => _caps['physical'] == false;

  static const Set<String> _supported = <String>{
    'm3u8',
    'mp4',
    'm4v',
    'mov',
    'mp3',
    'm4a',
    'aac',
  };

  static const Set<String> _unsupported = <String>{
    'flv',
    'mkv',
    'avi',
    'rm',
    'rmvb',
    'wmv',
    'webm',
    'mpg',
    'mpeg',
    'vob',
    'm2ts',
    'ts',
    '3gp',
    'hevc',
    'h265',
  };

  /// 从 URL 里取扩展名，兼容带查询参数的地址。
  static String _ext(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return '';
    final String path = uri.path.toLowerCase();
    final int dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return '';
    return path.substring(dot + 1);
  }

  /// 该地址是否能在本机播放。无扩展名的地址按 HLS/MP4 直链处理，
  /// 因为大量采集站用不带后缀的接口输出 m3u8，直接屏蔽会误杀正常片源。
  static bool supports(String rawUrl) {
    final String url = rawUrl.trim();
    if (url.isEmpty) return false;
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return false;
    final String scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https' && scheme != 'file') return false;
    final String ext = _ext(url);
    if (ext.isEmpty) return true;
    if (_supported.contains(ext)) return true;
    if ((ext == 'hevc' || ext == 'h265') && systemMajor >= 11) return true;
    return false;
  }

  /// 给出用户能看懂的屏蔽原因。
  static String reason(String rawUrl) {
    final String ext = _ext(rawUrl);
    if (ext.isEmpty) return '地址无效';
    if (_unsupported.contains(ext)) {
      return '当前 iPhone 不支持 $ext 格式';
    }
    if ((ext == 'hevc' || ext == 'h265') && systemMajor < 11) {
      return 'HEVC 需要 iOS 11 及以上';
    }
    return '当前 iPhone 不支持 $ext 格式';
  }

  /// 供设置页展示当前识别结果。
  static String get description {
    final int major = systemMajor;
    final String os = major > 0 ? 'iOS $major' : '未知系统';
    return '$os · $machine${isSimulator ? ' · 模拟器' : ''}';
  }
}
