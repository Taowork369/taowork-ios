import SwiftUI
import UIKit
import MarcoMovieIOS

/// Marco Movie 原生体验的 SwiftUI 宿主。
/// 以 NavigationLink push 呈现，沿用 iOS 原生侧滑返回，不额外叠加自绘关闭键。
struct MMHostView: View {
  var body: some View {
    MMViewControllerRepresentable()
      .ignoresSafeArea()
      .navigationBarHidden(true)
      .navigationTitle("MM")
  }
}

private struct MMViewControllerRepresentable: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> UIViewController {
    TaoWorkMMBridge.makeRootViewController()
  }

  func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
