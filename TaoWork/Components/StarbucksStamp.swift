import SwiftUI
import UIKit

/// V2 星巴克印章 1:1 复刻。
/// 对齐 taowork_flutter/lib/widgets/molecular_effects.dart 的 _drawStamp：
/// 深绿径向渐变圆 + 双层奶油描边 + 五角星渐变 + STARBUCKS 文字 + 10 粒子收束 +
/// easeOutBack 入场（raw/0.36）+ 0.87 后淡出。
/// progress 由外部 withAnimation 从 0 驱动到 1。
struct StarbucksStamp: UIViewRepresentable {
  let progress: CGFloat
  let isDark: Bool

  func makeUIView(context: Context) -> StarbucksStampCanvas {
    let v = StarbucksStampCanvas()
    v.backgroundColor = .clear
    v.isUserInteractionEnabled = false
    v.contentMode = .redraw
    return v
  }

  func updateUIView(_ uiView: StarbucksStampCanvas, context: Context) {
    uiView.progress = progress
    uiView.isDark = isDark
    uiView.setNeedsDisplay()
  }
}

final class StarbucksStampCanvas: UIView {
  var progress: CGFloat = 0
  var isDark = false

  override func draw(_ rect: CGRect) {
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    let raw = min(max(progress, 0), 1)
    let center = CGPoint(x: rect.midX, y: rect.midY)

    let form = StarbucksStampCanvas.easeOutBack(min(max(raw / 0.36, 0), 1))
    let fade: CGFloat = raw <= 0.87 ? 1 : 1 - min(max((raw - 0.87) / 0.13, 0), 1)
    let green = UIColor(stw_hex: isDark ? 0x1E7A55 : 0x006241)
    let cream = UIColor(stw_hex: 0xF7F3EA)

    // ---- 徽章本体（带 transform）----
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    let scale = max(0.1, form)
    ctx.scaleBy(x: scale, y: scale)

    // 径向渐变圆 r=68，center(-0.35,-0.45)，radius 1.2
    let light = green.stw_lerp(to: .white, t: 0.18).withAlphaComponent(0.94 * fade)
    let mid = green.withAlphaComponent(0.96 * fade)
    let dark = green.stw_lerp(to: .black, t: 0.22).withAlphaComponent(0.96 * fade)
    if let radial = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [light.cgColor, mid.cgColor, dark.cgColor] as CFArray,
                               locations: [0, 0.5, 1]) {
      ctx.drawRadialGradient(radial,
                             startCenter: CGPoint(x: -68 * 0.35, y: -68 * 0.45), startRadius: 0,
                             endCenter: .zero, endRadius: 68 * 1.2, options: [])
    }

    // 双层奶油描边
    ctx.setStrokeColor(cream.withAlphaComponent(0.9 * fade).cgColor)
    ctx.setLineWidth(2)
    ctx.strokeEllipse(in: CGRect(x: -63, y: -63, width: 126, height: 126))
    ctx.setStrokeColor(cream.withAlphaComponent(0.5 * fade).cgColor)
    ctx.setLineWidth(0.7)
    ctx.strokeEllipse(in: CGRect(x: -58, y: -58, width: 116, height: 116))

    // 五角星（外 36 / 内 15，上移 5）
    let starOuter = StarbucksStampCanvas.starPath(outer: 36, inner: 15, offsetY: -5)
    if let linear = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [cream.withAlphaComponent(fade).cgColor,
                                        UIColor(stw_hex: 0xD9E3D6).withAlphaComponent(fade).cgColor] as CFArray,
                               locations: [0, 1]) {
      ctx.saveGState()
      ctx.addPath(starOuter)
      ctx.clip()
      ctx.drawLinearGradient(linear, start: CGPoint(x: -36, y: -36), end: CGPoint(x: 36, y: 36), options: [])
      ctx.restoreGState()
    }
    // 五角星内描边（外 30 / 内 12.5）
    let starInner = StarbucksStampCanvas.starPath(outer: 30, inner: 12.5, offsetY: -5)
    ctx.setStrokeColor(green.withAlphaComponent(0.55 * fade).cgColor)
    ctx.setLineWidth(0.7)
    ctx.addPath(starInner)
    ctx.strokePath()

    // STARBUCKS 文字：裁剪到 r=56 圆内，下移到 y=34
    ctx.saveGState()
    ctx.addPath(CGPath(ellipseIn: CGRect(x: -56, y: -56, width: 112, height: 112), transform: nil))
    ctx.clip()
    let attr = NSAttributedString(string: "STARBUCKS", attributes: [
      .font: UIFont.systemFont(ofSize: 7.6, weight: .bold),
      .kern: 1.3,
      .foregroundColor: cream.withAlphaComponent(fade),
    ])
    let ts = attr.size()
    attr.draw(at: CGPoint(x: -ts.width / 2, y: 34))
    ctx.restoreGState()
    ctx.restoreGState() // 结束徽章 transform

    // ---- 粒子收束（raw < 0.5，画在徽章 transform 之外）----
    if raw < 0.5 {
      let t = StarbucksStampCanvas.easeOutCubic(min(max(raw / 0.42, 0), 1))
      let alpha = (1 - raw / 0.5) * 0.75
      ctx.setFillColor(cream.withAlphaComponent(alpha).cgColor)
      for i in 0..<10 {
        let angle = -CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi / 5
        let radius: CGFloat = i % 2 == 0 ? 34 : 14
        let to = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius - 4)
        let from = CGPoint(x: cos(angle) * 150, y: sin(angle) * 150)
        let pos = CGPoint(x: from.x + (to.x - from.x) * t,
                          y: from.y + (to.y - from.y) * t)
        ctx.fillEllipse(in: CGRect(x: pos.x - 1.4, y: pos.y - 1.4, width: 2.8, height: 2.8))
      }
    }
  }

  // MARK: - 几何 / 缓动

  private static func starPath(outer: CGFloat, inner: CGFloat, offsetY: CGFloat) -> CGPath {
    let p = CGMutablePath()
    for i in 0..<10 {
      let angle = -CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi / 5
      let r: CGFloat = i % 2 == 0 ? outer : inner
      let x = cos(angle) * r
      let y = sin(angle) * r + offsetY
      if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
    }
    p.closeSubpath()
    return p
  }

  private static func easeOutBack(_ x: CGFloat) -> CGFloat {
    let c1: CGFloat = 1.70158
    let c3 = c1 + 1
    return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
  }

  private static func easeOutCubic(_ x: CGFloat) -> CGFloat {
    1 - pow(1 - x, 3)
  }
}

// MARK: - UIColor 工具

private extension UIColor {
  convenience init(stw_hex: UInt32) {
    let r = CGFloat((stw_hex >> 16) & 0xFF) / 255
    let g = CGFloat((stw_hex >> 8) & 0xFF) / 255
    let b = CGFloat(stw_hex & 0xFF) / 255
    self.init(red: r, green: g, blue: b, alpha: 1)
  }

  func stw_lerp(to: UIColor, t: CGFloat) -> UIColor {
    var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
    var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
    getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
    to.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
    return UIColor(red: r1 + (r2 - r1) * t,
                   green: g1 + (g2 - g1) * t,
                   blue: b1 + (b2 - b1) * t,
                   alpha: a1 + (a2 - a1) * t)
  }
}
