import SwiftUI
import PhotosUI
import Vision
import UIKit

/// 排班文档识别：从相册选图 → Vision 文字识别 → 把识别文本交给表格解析器。
/// 对齐 v2 _openDocumentSheet / _recognizeDocument（v2 用 ML Kit，iOS 侧用原生 Vision 等价实现）。
/// 用 PHPickerViewController（iOS 14+）而非 PhotosPicker（iOS16+），兼容部署目标 iOS 15。
struct OCRSheet: View {
  @EnvironmentObject var theme: AppTheme
  @Environment(\.presentationMode) private var presentationMode
  @State private var recognizedText = ""
  @State private var recognizing = false
  @State private var status = "从相册选择一张排班表照片，自动识别文字"
  @State private var showPicker = false
  let onRecognized: (String) -> Void

  var body: some View {
    NavigationView {
      VStack(alignment: .leading, spacing: 14) {
        Button {
          showPicker = true
        } label: {
          HStack {
            Image(systemName: "photo.on.rectangle.angled")
            Text("选择排班表照片")
          }
          .font(.system(size: DesignToken.Typography.body, weight: .semibold))
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
          .background(theme.accent)
          .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showPicker) {
          ImagePicker { image in recognize(image: image) }
        }

        if recognizing {
          HStack(spacing: 8) {
            ProgressView().tint(theme.accent)
            Text("正在识别文字…")
              .font(.system(size: DesignToken.Typography.footnote))
              .foregroundStyle(theme.secondaryText)
          }
        }

        Text(status)
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.secondaryText)

        if !recognizedText.isEmpty {
          ScrollView {
            Text(recognizedText)
              .font(.system(size: 12))
              .foregroundStyle(theme.primaryText)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .frame(maxHeight: 240)
          .padding(12)
          .background(theme.secondaryFill)
          .cornerRadius(DesignToken.Radius.standard)
        }

        Spacer()
      }
      .padding(DesignToken.Layout.contentInset)
      .background(theme.canvas)
      .navigationTitle("文档识别")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("关闭") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("导入") {
            guard !recognizedText.isEmpty else { return }
            let text = recognizedText
            recognizedText = ""
            // 先回调让父页解析并弹 toast，再关闭 sheet；结果提示由父页 toast 呈现。
            onRecognized(text)
            dismiss()
          }
          .disabled(recognizedText.isEmpty)
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  private func dismiss() {
    recognizedText = ""
    presentationMode.wrappedValue.dismiss()
  }

  private func recognize(image: UIImage) {
    guard let cg = image.cgImage else {
      recognizing = false
      status = "图像处理失败"
      return
    }
    recognizing = true
    status = "正在识别文字…"
    let request = VNRecognizeTextRequest { req, error in
      DispatchQueue.main.async {
        recognizing = false
        if let error {
          status = "识别失败：\(error.localizedDescription)"
          return
        }
        let obs = req.results as? [VNRecognizedTextObservation] ?? []
        // 按纵向位置排序，保持表格行顺序。
        let sorted = obs.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        let text = sorted.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          status = "没有识别到文字，请换一张更清晰的照片"
          recognizedText = ""
        } else {
          status = "识别完成，共 \(sorted.count) 行文字，点「导入」解析排班"
          recognizedText = text
        }
      }
    }
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    DispatchQueue.global(qos: .userInitiated).async {
      try? handler.perform([request])
    }
  }
}

/// iOS 15 兼容的图片选择器（PHPickerViewController）。
private struct ImagePicker: UIViewControllerRepresentable {
  let onPick: (UIImage) -> Void
  @Environment(\.presentationMode) private var presentationMode

  func makeUIViewController(context: Context) -> PHPickerViewController {
    var config = PHPickerConfiguration()
    config.filter = .images
    config.selectionLimit = 1
    let picker = PHPickerViewController(configuration: config)
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject, PHPickerViewControllerDelegate {
    let parent: ImagePicker
    init(_ parent: ImagePicker) { self.parent = parent }
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
      parent.presentationMode.wrappedValue.dismiss()
      guard let provider = results.first?.itemProvider,
            provider.canLoadObject(ofClass: UIImage.self) else { return }
      provider.loadObject(ofClass: UIImage.self) { image, _ in
        if let uiImage = image as? UIImage {
          DispatchQueue.main.async { self.parent.onPick(uiImage) }
        }
      }
    }
  }
}
