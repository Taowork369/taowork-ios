// 逐函数照搬 MarcoMovie `PosterImageLoader.swift` 的反盗链引擎。
// 来源：.workbuddy/ref/marco/PosterImageLoader.swift（GPL-3.0, Pilipala）
// 去掉 MarcoIOSCore / MarcoColors / TmdbNetworkCoordinator 私有依赖，功能逻辑保持一致。
// 这是封面"加载不出来 / 不清晰"的根因所在：先前只发裸请求（okhttp UA、无 Referer），图床直接 403。

import Foundation
import ImageIO
import UIKit

// MARK: - 抓取尝试（照搬 PosterFetchAttempt）

struct MMFetchAttempt {
  let url: URL
  let headers: [String: String]
}

// MARK: - 反盗链引擎（照搬 PosterImageLoader 静态核心）

enum MMPosterLoader {

  // UA / Accept 常量 —— 与 mm 完全一致
  private static let desktopChromeUA =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
  private static let mobileSafariUA =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
  private static let desktopSafariUA =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
  private static let tvBoxUA = "okhttp/3.15"
  private static let modernAccept = "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"
  private static let genericAccept = "image/webp,image/apng,image/*,*/*;q=0.8"
  private static let iqiyiWebHost = "www.iqiyi.com"

  private static let authSensitiveHeaderKeys: Set<String> = [
    "authorization", "cookie", "x-emby-token", "x-plex-token", "x-api-key",
  ]

  private static let maxImageBytes = 16 * 1024 * 1024

  // 正则 —— 与 mm 一致
  private static let inlineHeaderRegex = try! NSRegularExpression(
    pattern: #"(?:@|\|)(Referer|User-Agent|Cookie|Origin|Authorization)="#,
    options: [.caseInsensitive]
  )
  private static let qnmobPhotoRegex = try! NSRegularExpression(
    pattern: #"/view/photo/large/public/(p\d+\.[a-z]+)"#, options: [.caseInsensitive]
  )
  private static let doubanPhotoFileRegex = try! NSRegularExpression(
    pattern: #"/view/photo/[^/]+/public/(p\d+\.(?:jpg|jpeg|webp|png))"#, options: [.caseInsensitive]
  )
  private static let tmdbSizeSegmentRegex = try! NSRegularExpression(
    pattern: #"/t/p/w\d+/"#, options: [.caseInsensitive]
  )
  private static let bgmResizeRegex = try! NSRegularExpression(
    pattern: #"/r/\d+/pic/cover/"#, options: [.caseInsensitive]
  )
  private static let bgmSizeTierRegex = try! NSRegularExpression(
    pattern: #"/pic/cover/[csgm]/"#, options: [.caseInsensitive]
  )
  private static let biliAtResizeRegex = try! NSRegularExpression(
    pattern: #"@(?:\d+[wh]|[^/?#]+\.(?:webp|jpg|jpeg|png|avif)|[^/?#]*[wh]_[^/?#]*).*$"#,
    options: [.caseInsensitive]
  )
  private static let tencentCoverSizeRegex = try! NSRegularExpression(
    pattern: #"/(?:160|180|220|260|332|350|384|408|496|498|540|640|770|860)$"#, options: []
  )
  private static let iqiyiThumbSuffixRegex = try! NSRegularExpression(
    pattern: #"_\d{3,4}_\d{3,4}(?=\.(?:jpg|jpeg|webp|png)$)"#, options: [.caseInsensitive]
  )
  private static let mangoDoubleExtSuffixRegex = try! NSRegularExpression(
    pattern: #"(\.(?:jpg|jpeg|webp|png))_\d+x\d+\.(?:jpg|jpeg|webp|png)$"#, options: [.caseInsensitive]
  )
  private static let mangoSingleExtSuffixRegex = try! NSRegularExpression(
    pattern: #"_\d+x\d+(\.(?:jpg|jpeg|webp|png))$"#, options: [.caseInsensitive]
  )

  // MARK: - 对外入口：反盗链下载，返回原始字节（供多次降采样）

  /// 照搬 mm `buildFetchAttempts` + `executeFetchAttempts` 的核心：按优先级逐个尝试，
  /// 命中 2xx 且是合法图片即返回原始字节。全部失败返回 nil。
  static func fetchData(
    urlString: String,
    callerHeaders: [String: String] = [:],
    preferHighRes: Bool,
    maxPixelDimension: CGFloat,
    session: URLSession
  ) async -> Data? {
    let attempts = buildFetchAttempts(
      rawUrlString: urlString,
      callerHeaders: callerHeaders,
      preferHighRes: preferHighRes,
      maxPixelDimension: maxPixelDimension
    )
    for attempt in attempts {
      if Task.isCancelled { return nil }
      var request = URLRequest(
        url: attempt.url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 6
      )
      request.httpMethod = "GET"
      for (k, v) in attempt.headers {
        request.setValue(v, forHTTPHeaderField: k)
      }
      do {
        let (data, response) = try await session.data(for: request)
        if Task.isCancelled { return nil }
        guard !data.isEmpty, data.count <= maxImageBytes else { continue }
        if let http = response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) { continue }
        guard looksLikeImage(data) else { continue }
        return data
      } catch {
        continue
      }
    }
    return nil
  }

  // MARK: - buildFetchAttempts（逐行照搬，见 mm 3265-3584）

  static func buildFetchAttempts(
    rawUrlString: String,
    callerHeaders: [String: String] = [:],
    preferHighRes: Bool = false,
    maxPixelDimension: CGFloat = 0
  ) -> [MMFetchAttempt] {
    let extracted = extractUrlAndInlineHeaders(from: rawUrlString)
    var cleaned = extracted.url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { return [] }

    var unwrappedHeaders: [String: String] = [:]
    if let unwrapped = unwrapImageProxy(cleaned) {
      let innerExtracted = extractUrlAndInlineHeaders(from: unwrapped.url)
      let innerUrl = innerExtracted.url.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !innerUrl.isEmpty else { return [] }
      cleaned = innerUrl
      unwrappedHeaders = innerExtracted.headers.isEmpty
        ? unwrapped.headers
        : mergeHeaders(base: unwrapped.headers, override: innerExtracted.headers)
    }

    if cleaned.hasPrefix("//") { cleaned = "https:" + cleaned }

    let lowerPrefix = cleaned.lowercased()
    guard lowerPrefix.hasPrefix("http://") || lowerPrefix.hasPrefix("https://") else {
      return []
    }

    let originalUrl = makeSafeURL(from: cleaned)
    let upgradedString = upgradeUrlToHd(
      cleaned, preferHighRes: preferHighRes, maxPixelDimension: Int(maxPixelDimension)
    )
    guard let primaryUrl = makeSafeURL(from: upgradedString) ?? originalUrl,
          let scheme = primaryUrl.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let rawHost = primaryUrl.host,
          !rawHost.isEmpty
    else {
      return []
    }

    let host = rawHost.lowercased()
    let callerMerged = mergeHeaders(base: callerHeaders, override: extracted.headers)
    let mergedCaller = unwrappedHeaders.isEmpty
      ? callerMerged
      : mergeHeaders(base: unwrappedHeaders, override: callerMerged)
    let preservedAuth = mergedCaller.filter { authSensitiveHeaderKeys.contains($0.key.lowercased()) }

    var attempts: [MMFetchAttempt] = []
    var seenSignatures = Set<String>()

    func addAttempt(_ url: URL?, _ headers: [String: String]) {
      guard let url = url else { return }
      let normalizedHeaders = canonicalizeHeaders(headers)
      let sig = "\(url.absoluteString)|" + normalizedHeaders
        .sorted { $0.key.lowercased() < $1.key.lowercased() }
        .map { "\($0.key.lowercased())=\($0.value)" }
        .joined(separator: "&")
      if seenSignatures.insert(sig).inserted {
        attempts.append(MMFetchAttempt(url: url, headers: normalizedHeaders))
      }
    }

    func rewriteURL(_ base: URL, scheme: String? = nil, host: String? = nil, path: String? = nil) -> URL? {
      guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
      if let s = scheme { comps.scheme = s }
      if let h = host { comps.host = h }
      if let p = path { comps.path = p }
      return comps.url
    }

    // 1. Douban CDN
    if host == "doubanio.com" || host.hasSuffix(".doubanio.com") {
      let desktopDouban = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": desktopChromeUA, "Referer": "https://movie.douban.com/", "Accept": modernAccept,
      ])
      let mobileDouban = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": mobileSafariUA, "Referer": "https://m.douban.com/", "Accept": modernAccept,
      ])
      let primaryNode = (host == "img9.doubanio.com") ? "img3.doubanio.com" : host
      let fallbackNode = (primaryNode == "img3.doubanio.com") ? "img1.doubanio.com" : "img3.doubanio.com"
      let primaryPath = primaryUrl.path.replacingOccurrences(
        of: "/view/photo/raw/public/", with: "/view/photo/l/public/", options: .caseInsensitive
      )
      let primaryJpgPath = primaryPath.lowercased().hasSuffix(".webp")
        ? String(primaryPath.dropLast(5)) + ".jpg" : primaryPath
      addAttempt(rewriteURL(primaryUrl, scheme: "https", host: primaryNode, path: primaryJpgPath), desktopDouban)
      if primaryJpgPath.contains("/view/photo/l/public/") {
        let lRatioPath = primaryJpgPath.replacingOccurrences(of: "/view/photo/l/public/", with: "/view/photo/l_ratio_poster/public/")
        let mRatioPath = primaryJpgPath.replacingOccurrences(of: "/view/photo/l/public/", with: "/view/photo/m_ratio_poster/public/")
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: primaryJpgPath), desktopDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: primaryJpgPath), mobileDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: primaryNode, path: lRatioPath), desktopDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: lRatioPath), mobileDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: primaryNode, path: mRatioPath), desktopDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: mRatioPath), mobileDouban)
      } else if primaryJpgPath.contains("/l_ratio_poster/") {
        let mRatioPath = primaryJpgPath.replacingOccurrences(of: "/l_ratio_poster/", with: "/m_ratio_poster/")
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: primaryNode, path: mRatioPath), desktopDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: primaryJpgPath), mobileDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: mRatioPath), mobileDouban)
      } else {
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: primaryJpgPath), desktopDouban)
        addAttempt(rewriteURL(primaryUrl, scheme: "https", host: fallbackNode, path: primaryJpgPath), mobileDouban)
        if let orig = originalUrl, orig != primaryUrl,
           !primaryJpgPath.contains("_ratio_poster"), !orig.path.contains("_ratio_poster"),
           !orig.path.lowercased().contains("/view/photo/raw/public/") {
          addAttempt(rewriteURL(orig, scheme: "https", host: primaryNode), desktopDouban)
        }
      }
      return attempts
    }

    // 1b. TMDB
    if isTmdbImageHost(host, path: primaryUrl.path) {
      let tmdbHeaders = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": mobileSafariUA, "Accept": modernAccept,
      ])
      addAttempt(primaryUrl, tmdbHeaders)
      if primaryUrl.path.contains("/t/p/original/") {
        let w1280Path = primaryUrl.path.replacingOccurrences(of: "/t/p/original/", with: "/t/p/w1280/")
        let w780Path = primaryUrl.path.replacingOccurrences(of: "/t/p/original/", with: "/t/p/w780/")
        addAttempt(rewriteURL(primaryUrl, path: w1280Path), tmdbHeaders)
        addAttempt(rewriteURL(primaryUrl, path: w780Path), tmdbHeaders)
      } else if preferHighRes && primaryUrl.path.contains("/t/p/w1280/") {
        let w780Path = primaryUrl.path.replacingOccurrences(of: "/t/p/w1280/", with: "/t/p/w780/")
        addAttempt(rewriteURL(primaryUrl, path: w780Path), tmdbHeaders)
      }
      return attempts
    }

    // 2. Bangumi
    if host == "bgm.tv" || host.hasSuffix(".bgm.tv") {
      let bgmHeaders = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": desktopChromeUA, "Referer": "https://bgm.tv/", "Accept": modernAccept,
      ])
      addAttempt(rewriteURL(primaryUrl, scheme: "https"), bgmHeaders)
      if let orig = originalUrl, orig != primaryUrl {
        addAttempt(rewriteURL(orig, scheme: "https"), bgmHeaders)
      }
      return attempts
    }

    // 3. Baidu BCEBOS
    if host == "bcebos.com" || host.hasSuffix(".bcebos.com") {
      let baikeHeaders = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": desktopChromeUA, "Referer": "https://baike.baidu.com/", "Accept": modernAccept,
      ])
      addAttempt(rewriteURL(primaryUrl, scheme: "https"), baikeHeaders)
      if let orig = originalUrl, orig != primaryUrl {
        addAttempt(rewriteURL(orig, scheme: "https"), baikeHeaders)
      }
      return attempts
    }

    // 4. Bilibili
    if host == "hdslb.com" || host.hasSuffix(".hdslb.com")
        || host == "biliimg.com" || host.hasSuffix(".biliimg.com")
        || host == "bilibili.com" || host.hasSuffix(".bilibili.com") {
      let biliHeaders = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": desktopChromeUA, "Referer": "https://www.bilibili.com/", "Accept": modernAccept,
      ])
      addAttempt(rewriteURL(primaryUrl, scheme: "https"), biliHeaders)
      if let orig = originalUrl, orig != primaryUrl {
        addAttempt(rewriteURL(orig, scheme: "https"), biliHeaders)
      }
      return attempts
    }

    // 5. Weibo
    if host == "sinaimg.cn" || host.hasSuffix(".sinaimg.cn") {
      let weiboHeaders = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": desktopChromeUA, "Referer": "https://weibo.com/", "Accept": modernAccept,
      ])
      addAttempt(rewriteURL(primaryUrl, scheme: "https"), weiboHeaders)
      return attempts
    }

    // 6. Tencent Video
    if host == "qpic.cn" || host.hasSuffix(".qpic.cn") {
      let qqHeaders = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": desktopChromeUA, "Referer": "https://v.qq.com/", "Accept": modernAccept,
      ])
      addAttempt(rewriteURL(primaryUrl, scheme: "https"), qqHeaders)
      if let orig = originalUrl, orig != primaryUrl {
        addAttempt(rewriteURL(orig, scheme: "https"), qqHeaders)
      }
      return attempts
    }

    // 6b. iQIYI
    if host == "iqiyipic.com" || host.hasSuffix(".iqiyipic.com") {
      var refComps = URLComponents()
      refComps.scheme = "https"
      refComps.host = iqiyiWebHost
      refComps.path = "/"
      var iqiyiOverride: [String: String] = [
        "User-Agent": desktopChromeUA, "Accept": modernAccept,
      ]
      if let refStr = refComps.url?.absoluteString { iqiyiOverride["Referer"] = refStr }
      let iqiyiHeaders = mergeHeaders(base: preservedAuth, override: iqiyiOverride)
      addAttempt(rewriteURL(primaryUrl, scheme: "https"), iqiyiHeaders)
      if let orig = originalUrl, orig != primaryUrl {
        addAttempt(rewriteURL(orig, scheme: "https"), iqiyiHeaders)
      }
      return attempts
    }

    // 7. Bing
    if host == "bing.net" || host.hasSuffix(".bing.net") {
      let bingHeaders = mergeHeaders(base: preservedAuth, override: [
        "User-Agent": desktopSafariUA, "Referer": "https://cn.bing.com/", "Accept": modernAccept,
      ])
      addAttempt(rewriteURL(primaryUrl, scheme: "https"), bingHeaders)
      return attempts
    }

    // 8. Generic CMS / 第三方片源图床（最多 3 次高命中尝试）
    let portPart = primaryUrl.port.map { ":\($0)" } ?? ""
    let originReferer = "\(scheme)://\(host)\(portPart)/"

    if !mergedCaller.isEmpty {
      var firstHeaders = mergedCaller
      if !hasHeader("user-agent", in: firstHeaders) { firstHeaders["User-Agent"] = mobileSafariUA }
      if !hasHeader("accept", in: firstHeaders) { firstHeaders["Accept"] = genericAccept }
      addAttempt(primaryUrl, firstHeaders)
    } else {
      addAttempt(primaryUrl, mergeHeaders(base: preservedAuth, override: [
        "User-Agent": mobileSafariUA, "Referer": originReferer, "Accept": genericAccept,
      ]))
    }
    // 去 Referer + TvBox UA（突破严格防盗链）
    addAttempt(primaryUrl, mergeHeaders(base: preservedAuth, override: [
      "User-Agent": tvBoxUA, "Accept": genericAccept,
    ]))
    if let orig = originalUrl, orig != primaryUrl {
      addAttempt(orig, mergeHeaders(base: preservedAuth, override: [
        "User-Agent": tvBoxUA, "Accept": genericAccept,
      ]))
    } else if !mergedCaller.isEmpty {
      addAttempt(primaryUrl, mergeHeaders(base: preservedAuth, override: [
        "User-Agent": mobileSafariUA, "Referer": originReferer, "Accept": genericAccept,
      ]))
    }
    if attempts.count < 3 {
      let altScheme = (scheme == "https") ? "http" : "https"
      addAttempt(rewriteURL(primaryUrl, scheme: altScheme), mergeHeaders(base: preservedAuth, override: [
        "User-Agent": tvBoxUA, "Accept": genericAccept,
      ]))
    }
    if attempts.count > 3 { attempts = Array(attempts.prefix(3)) }
    return attempts
  }

  // MARK: - upgradeUrlToHd（逐行照搬 mm 9927-10150）

  static func upgradeUrlToHd(
    _ rawUrl: String, preferHighRes: Bool, maxPixelDimension: Int = 0
  ) -> String {
    var u = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !u.isEmpty else { return "" }
    if u.hasPrefix("//") { u = "https:" + u }
    guard let parsed = makeSafeURL(from: u),
          var comps = URLComponents(url: parsed, resolvingAgainstBaseURL: false),
          let rawHost = comps.host else { return u }
    let host = rawHost.lowercased()

    // Bangumi —— 升级到 /pic/cover/l/
    if host == "lain.bgm.tv" || host.hasSuffix(".bgm.tv") {
      comps.scheme = "https"
      var p = comps.path
      p = bgmResizeRegex.stringByReplacingMatches(in: p, range: NSRange(p.startIndex..., in: p), withTemplate: "/pic/cover/")
      p = bgmSizeTierRegex.stringByReplacingMatches(in: p, range: NSRange(p.startIndex..., in: p), withTemplate: "/pic/cover/l/")
      comps.path = p
      return comps.url?.absoluteString ?? u
    }

    // TMDB —— size 升级（mm 走 coordinator，这里直接替换 size segment）
    if isTmdbImageHost(host, path: comps.path) {
      let target = maxPixelDimension >= 2000 ? "original" : (preferHighRes ? "w1280" : "w780")
      var p = tmdbSizeSegmentRegex.stringByReplacingMatches(
        in: comps.path, range: NSRange(comps.path.startIndex..., in: comps.path), withTemplate: "/t/p/w1280/"
      )
      if p.contains("/t/p/original/") {
        p = p.replacingOccurrences(of: "/t/p/original/", with: "/t/p/\(target)/")
      } else {
        p = p.replacingOccurrences(of: "/t/p/w1280/", with: "/t/p/\(target)/")
      }
      comps.path = p
      return comps.url?.absoluteString ?? u
    }

    // Douban
    if host == "doubanio.com" || host.hasSuffix(".doubanio.com") {
      comps.scheme = "https"
      if host == "img9.doubanio.com" { comps.host = "img3.doubanio.com" }
      var p = comps.path
      let useHeroUhdDirect = preferHighRes && maxPixelDimension >= 1800
      let isIncomingRaw = p.lowercased().contains("/view/photo/raw/public/")
      if host == "qnmob3-sign.doubanio.com",
         let match = qnmobPhotoRegex.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)),
         let range = Range(match.range(at: 1), in: p) {
        comps.host = "img3.doubanio.com"
        comps.query = nil
        let tier = (useHeroUhdDirect || isIncomingRaw) ? "l" : (preferHighRes ? "l_ratio_poster" : "m_ratio_poster")
        var fileName = String(p[range])
        if (preferHighRes || useHeroUhdDirect || isIncomingRaw) && fileName.lowercased().hasSuffix(".webp") {
          fileName = String(fileName.dropLast(5)) + ".jpg"
        }
        comps.path = "/view/photo/\(tier)/public/\(fileName)"
        return comps.url?.absoluteString ?? u
      }
      if (useHeroUhdDirect || isIncomingRaw),
         let match = doubanPhotoFileRegex.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)),
         let fileRange = Range(match.range(at: 1), in: p) {
        var fileName = String(p[fileRange])
        if fileName.lowercased().hasSuffix(".webp") { fileName = String(fileName.dropLast(5)) + ".jpg" }
        comps.path = "/view/photo/l/public/\(fileName)"
        return comps.url?.absoluteString ?? u
      }
      if isIncomingRaw {
        p = p.replacingOccurrences(of: "/view/photo/raw/public/", with: "/view/photo/l/public/", options: .caseInsensitive)
      }
      if preferHighRes {
        p = p
          .replacingOccurrences(of: "/view/photo/s_ratio_poster/", with: "/view/photo/l_ratio_poster/")
          .replacingOccurrences(of: "/view/photo/m_ratio_poster/", with: "/view/photo/l_ratio_poster/")
          .replacingOccurrences(of: "/s_ratio_poster/", with: "/l_ratio_poster/")
          .replacingOccurrences(of: "/m_ratio_poster/", with: "/l_ratio_poster/")
          .replacingOccurrences(of: "/view/photo/spic/", with: "/view/photo/l_ratio_poster/")
          .replacingOccurrences(of: "/view/photo/mpic/", with: "/view/photo/l_ratio_poster/")
          .replacingOccurrences(of: "/view/photo/s/public/", with: "/view/photo/l/public/")
          .replacingOccurrences(of: "/view/photo/m/public/", with: "/view/photo/l/public/")
          .replacingOccurrences(of: "/view/photo/sqxs/public/", with: "/view/photo/l/public/")
          .replacingOccurrences(of: "/view/subject/s/", with: "/view/subject/l/")
          .replacingOccurrences(of: "/view/subject/m/", with: "/view/subject/l/")
        if p.contains("/l_ratio_poster/"), p.lowercased().hasSuffix(".webp") {
          p = String(p.dropLast(5)) + ".jpg"
        }
      } else {
        p = p
          .replacingOccurrences(of: "/s_ratio_poster/", with: "/m_ratio_poster/")
          .replacingOccurrences(of: "/view/photo/spic/", with: "/view/photo/mpic/")
          .replacingOccurrences(of: "/view/photo/sqxs/", with: "/view/photo/m/")
          .replacingOccurrences(of: "/view/photo/s/", with: "/view/photo/m/")
          .replacingOccurrences(of: "/view/subject/s/", with: "/view/subject/m/")
      }
      comps.path = p
      return comps.url?.absoluteString ?? u
    }

    // Bilibili
    if host == "hdslb.com" || host.hasSuffix(".hdslb.com")
        || host == "biliimg.com" || host.hasSuffix(".biliimg.com")
        || host == "bilibili.com" || host.hasSuffix(".bilibili.com") {
      comps.scheme = "https"
      let p = comps.path
      if let m = biliAtResizeRegex.firstMatch(in: p, range: NSRange(p.startIndex..., in: p)),
         let range = Range(m.range, in: p) {
        comps.path = String(p[..<range.lowerBound])
      }
      return comps.url?.absoluteString ?? u
    }

    // Baidu BCEBOS
    if host == "bcebos.com" || host.hasSuffix(".bcebos.com") {
      comps.scheme = "https"
      if (comps.query ?? "").lowercased().contains("x-bce-process=") || host == "bkimg.cdn.bcebos.com" {
        comps.query = nil
      }
      return comps.url?.absoluteString ?? u
    }

    // Tencent
    let lowerPath = comps.path.lowercased()
    if host == "qpic.cn" || host.hasSuffix(".qpic.cn")
        || lowerPath.contains("vcover_vt_pic") || lowerPath.contains("vcover_hz_pic") {
      comps.scheme = "https"
      comps.path = tencentCoverSizeRegex.stringByReplacingMatches(
        in: comps.path, range: NSRange(comps.path.startIndex..., in: comps.path), withTemplate: "/0"
      )
      return comps.url?.absoluteString ?? u
    }

    // iQIYI
    if host.contains("iqiyipic.com") {
      comps.scheme = "https"
      comps.path = iqiyiThumbSuffixRegex.stringByReplacingMatches(
        in: comps.path, range: NSRange(comps.path.startIndex..., in: comps.path), withTemplate: ""
      )
      return comps.url?.absoluteString ?? u
    }

    // MangoTV
    if host.contains("mgtv.com") || host.contains("hunantv.com") {
      comps.scheme = "https"
      var p = comps.path
      let afterDouble = mangoDoubleExtSuffixRegex.stringByReplacingMatches(
        in: p, range: NSRange(p.startIndex..., in: p), withTemplate: "$1"
      )
      if afterDouble != p {
        p = afterDouble
      } else {
        p = mangoSingleExtSuffixRegex.stringByReplacingMatches(
          in: p, range: NSRange(p.startIndex..., in: p), withTemplate: "$1"
        )
      }
      comps.path = p
      return comps.url?.absoluteString ?? u
    }

    // Youku / Alibaba
    if host.contains("ykimg.com") || host.contains("alicdn.com") {
      comps.scheme = "https"
      if let items = comps.queryItems, !items.isEmpty {
        let filtered = items.filter { item in
          let nameLower = item.name.lowercased()
          let valLower = (item.value ?? "").lowercased()
          return !(nameLower == "x-oss-process" && valLower.contains("image/resize"))
        }
        if filtered.count != items.count { comps.queryItems = filtered.isEmpty ? nil : filtered }
      }
      return comps.url?.absoluteString ?? u
    }

    return comps.url?.absoluteString ?? u
  }

  // MARK: - URL / Header helpers（照搬）

  private static func extractUrlAndInlineHeaders(from raw: String) -> (url: String, headers: [String: String]) {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return ("", [:]) }
    guard trimmed.contains("@") || trimmed.contains("|") else { return (trimmed, [:]) }
    let ns = trimmed as NSString
    let matches = inlineHeaderRegex.matches(in: trimmed, options: [], range: NSRange(location: 0, length: ns.length))
    guard let first = matches.first else { return (trimmed, [:]) }
    let cleanUrl = ns.substring(to: first.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
    var headers: [String: String] = [:]
    for idx in 0..<matches.count {
      let m = matches[idx]
      let keyRaw = ns.substring(with: m.range(at: 1))
      let valStart = m.range.location + m.range.length
      let valEnd = (idx + 1 < matches.count) ? matches[idx + 1].range.location : ns.length
      guard valEnd >= valStart else { continue }
      var val = ns.substring(with: NSRange(location: valStart, length: valEnd - valStart))
        .trimmingCharacters(in: .whitespacesAndNewlines)
      while val.hasSuffix("&") || val.hasSuffix("|") { val.removeLast() }
      val = val.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !val.isEmpty, !val.contains("\n"), !val.contains("\r") else { continue }
      let canonicalKey: String
      switch keyRaw.lowercased() {
      case "referer": canonicalKey = "Referer"
      case "user-agent": canonicalKey = "User-Agent"
      case "cookie": canonicalKey = "Cookie"
      case "origin": canonicalKey = "Origin"
      case "authorization": canonicalKey = "Authorization"
      default: canonicalKey = keyRaw
      }
      headers[canonicalKey] = val
    }
    return (cleanUrl, headers)
  }

  private static func makeSafeURL(from raw: String) -> URL? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let direct = URL(string: trimmed) { return direct }
    var allowed = CharacterSet.urlQueryAllowed
    allowed.insert(charactersIn: "#%[]/:;@!$&'()*+,=-._~")
    if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: allowed) {
      return URL(string: encoded)
    }
    return nil
  }

  private static func mergeHeaders(base: [String: String], override: [String: String]) -> [String: String] {
    var out: [String: String] = [:]
    var keyByLower: [String: String] = [:]
    for (k, v) in base {
      let trimmedKey = k.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedKey.isEmpty else { continue }
      let lower = trimmedKey.lowercased()
      if let existing = keyByLower[lower] { out.removeValue(forKey: existing) }
      keyByLower[lower] = trimmedKey
      out[trimmedKey] = v
    }
    for (k, v) in override {
      let trimmedKey = k.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedKey.isEmpty else { continue }
      let lower = trimmedKey.lowercased()
      if let existing = keyByLower[lower] { out.removeValue(forKey: existing) }
      keyByLower[lower] = trimmedKey
      out[trimmedKey] = v
    }
    return out
  }

  private static func canonicalizeHeaders(_ headers: [String: String]) -> [String: String] {
    mergeHeaders(base: [:], override: headers)
  }

  private static func hasHeader(_ lowerName: String, in headers: [String: String]) -> Bool {
    headers.keys.contains { $0.lowercased() == lowerName }
  }

  private static func isTmdbImageHost(_ host: String, path: String) -> Bool {
    let lowerHost = host.lowercased()
    if lowerHost == "image.tmdb.org" { return true }
    if lowerHost == "www.themoviedb.org" && path.contains("/t/p/") { return true }
    return false
  }

  /// CatPaw `/imageProxy?url=...` 解包（mm 走 CatpawSourceHost，这里做等价的最小实现）。
  private static func unwrapImageProxy(_ raw: String) -> (url: String, headers: [String: String])? {
    guard let q = URLComponents(string: raw)?.queryItems,
          let proxy = q.first(where: { $0.name == "url" })?.value,
          proxy.hasPrefix("http") else { return nil }
    var headers: [String: String] = [:]
    if let h = q.first(where: { $0.name == "headers" })?.value {
      for pair in h.split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1)
        if kv.count == 2 {
          headers[String(kv[0])] = String(kv[1]).removingPercentEncoding ?? String(kv[1])
        }
      }
    }
    return (proxy, headers)
  }

  // MARK: - 图片校验 / 降采样 / 方向（照搬 mm 10686-10826）

  static func looksLikeImage(_ data: Data) -> Bool {
    guard data.count >= 12 else { return false }
    let b = [UInt8](data.prefix(12))
    if b[0] == 0xFF && b[1] == 0xD8 { return true }
    if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return true }
    if b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 { return true }
    if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46
        && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50 { return true }
    if b[0] == 0x42 && b[1] == 0x4D { return true }
    if b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 { return true }
    if (b[0] == 0x49 && b[1] == 0x49 && b[2] == 0x2A && b[3] == 0x00)
        || (b[0] == 0x4D && b[1] == 0x4D && b[2] == 0x00 && b[3] == 0x2A) { return true }
    if b[0] == 0x00 && b[1] == 0x00 && b[2] == 0x01 && b[3] == 0x00 { return true }
    return false
  }

  static func decodeDownsampledImage(
    from data: Data, maxPixelDimension: CGFloat, scale: CGFloat = 2.0
  ) -> UIImage? {
    guard looksLikeImage(data) else { return nil }
    let resolvedScale = max(scale, 1.0)
    let clampedMaxPx: CGFloat = maxPixelDimension >= 2000 ? 2800 : max(64, maxPixelDimension)
    let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
    var decoded: UIImage?
    var usedThumbnailTransform = false
    if let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) {
      let downsampleOptions: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: clampedMaxPx,
      ]
      if let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) {
        decoded = UIImage(cgImage: cgThumb, scale: resolvedScale, orientation: .up)
        usedThumbnailTransform = true
      } else if let cgFull = CGImageSourceCreateImageAtIndex(
        source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
      ) {
        var uiOrientation: UIImage.Orientation = .up
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let rawOrient = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value,
           let cgOrient = CGImagePropertyOrientation(rawValue: rawOrient) {
          uiOrientation = uiImageOrientation(from: cgOrient)
        }
        decoded = UIImage(cgImage: cgFull, scale: resolvedScale, orientation: uiOrientation)
      }
    }
    if decoded == nil { decoded = UIImage(data: data, scale: resolvedScale) }
    guard var image = decoded, image.size.width > 0, image.size.height > 0 else { return nil }
    if !usedThumbnailTransform {
      let maxActualPx = max(image.size.width, image.size.height) * image.scale
      if maxActualPx > clampedMaxPx {
        let ratio = clampedMaxPx / maxActualPx
        let targetSize = CGSize(
          width: max(1, floor(image.size.width * ratio)),
          height: max(1, floor(image.size.height * ratio))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(image.scale, 1.0)
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let downscaled = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: targetSize)) }
        if let cg = downscaled.cgImage {
          image = UIImage(cgImage: cg, scale: format.scale, orientation: .up)
        } else {
          image = downscaled
        }
      } else if image.imageOrientation != .up {
        image = normalizeImageOrientationToUp(image)
      }
    } else if image.imageOrientation != .up {
      image = normalizeImageOrientationToUp(image)
    }
    if #available(iOS 15.0, *), let prepared = image.preparingForDisplay() {
      image = prepared
    }
    return image
  }

  static func normalizeImageOrientationToUp(_ image: UIImage) -> UIImage {
    guard image.imageOrientation != .up, image.size.width > 0, image.size.height > 0 else { return image }
    let format = UIGraphicsImageRendererFormat()
    format.scale = max(image.scale, 1.0)
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
    let normalized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }
    if let cg = normalized.cgImage {
      return UIImage(cgImage: cg, scale: format.scale, orientation: .up)
    }
    return normalized
  }

  private static func uiImageOrientation(from cgOrientation: CGImagePropertyOrientation) -> UIImage.Orientation {
    switch cgOrientation {
    case .up: return .up
    case .upMirrored: return .upMirrored
    case .down: return .down
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .right: return .right
    case .rightMirrored: return .rightMirrored
    case .left: return .left
    }
  }
}
