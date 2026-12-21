import SwiftUI
import UIKit

/// OCR後の確認・編集画面。認識済み曲名を1行1曲のプレーンテキストで表示し、
/// ユーザーが自由に編集・並び替え・ENCORE/MC挿入できる。
/// MusicKit検索は行わず、テキストをそのまま SetlistDraftItem に変換して返す。
struct SetlistOcrReviewView: View {
  /// `(lines, insertAtStart)` — insertAtStart は既存セトリの先頭に入れるとき true。
  var onConfirm: ([String], Bool) -> Void
  var onCancel: () -> Void
  var existingItemCount: Int

  @State private var text: String
  @State private var insertAtStart = false
  @State private var showingEmptyAlert = false
  @State private var editor = SetlistTextEditorController()
  @Environment(\.dismiss) private var dismiss

  init(
    lines: [String],
    existingItemCount: Int = 0,
    onConfirm: @escaping ([String], Bool) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onConfirm = onConfirm
    self.onCancel = onCancel
    self.existingItemCount = existingItemCount
    _text = State(initialValue: lines.joined(separator: "\n"))
  }

  @Environment(\.appFontChoice) private var appFont

  private var suspiciousCount: Int {
    text
      .components(separatedBy: "\n")
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty && SetlistOcrCleanup.isSuspicious($0) }
      .count
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        if suspiciousCount > 0 {
          HStack(alignment: .top, spacing: 8) {
            HugeIconView(icon: HugeIcons.alert01, size: 16)
              .foregroundStyle(.orange)
            Text("オレンジの\(suspiciousCount)行は読み取りにくいかもしれません。タップして直してください。")
              .font(appFont.regular(13))
              .foregroundStyle(.secondary)
            Spacer(minLength: 0)
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(Color.orange.opacity(0.08))
        }

        // SwiftUI の TextEditor(text:selection:) は日本語入力の変換中にも
        // 選択範囲を書き戻して未確定文字を確定させてしまい、変換できなかった。
        // UITextView を直接包み、変換中は SwiftUI 側から一切書き戻さない。
        SetlistPlainTextEditor(text: $text, font: appFont.uiFont(15), controller: editor)
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
      }
      .navigationTitle("セットリストを確認")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            onCancel()
            dismiss()
          } label: {
            HugeIconView(icon: HugeIcons.cancel01, size: 17)
          }
        }
      }
      // ENCORE / MC チップは CTA の直上（キーボード非表示時）。
      // キーボード表示中は inputAccessoryView 側にも同じ操作を置く。
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 0) {
          MarkerInsertionBar { editor.insertMarker($0) }

          if existingItemCount > 0 {
            Toggle(isOn: $insertAtStart) {
              Text("既存の\(existingItemCount)曲より前に入れる")
                .font(appFont.regular(13))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
          }

          Button(action: confirm) {
            Text("この内容で追加")
              .font(appFont.bold(16))
              .foregroundStyle(.white)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 14)
              .background(Color(hex: "#A226D9"))
              .clipShape(Capsule())
          }
          .padding(.horizontal, 16)
          .padding(.top, 6)
          .padding(.bottom, 10)
        }
        .background(.regularMaterial)
      }
      .alert("追加できる曲名がありません。", isPresented: $showingEmptyAlert) {
        Button("OK", role: .cancel) {}
      }
    }
  }

  private func confirm() {
    // 変換中の文字があれば確定させてから読む
    editor.commitComposition()
    let lines = text
      .components(separatedBy: "\n")
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    guard !lines.isEmpty else {
      showingEmptyAlert = true
      return
    }
    onConfirm(lines, insertAtStart)
    dismiss()
  }
}

// MARK: - 挿入バー（ENCORE / MC）

private struct MarkerInsertionBar: View {
  var onInsert: (String) -> Void

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    HStack(spacing: 10) {
      Text("挿入：")
        .font(appFont.regular(13))
        .foregroundStyle(.secondary)
      Button("ENCORE") { onInsert("ENCORE") }
        .buttonStyle(.bordered)
        .font(appFont.bold(13))
      Button("MC") { onInsert("MC") }
        .buttonStyle(.bordered)
        .font(appFont.bold(13))
      Spacer()
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
  }
}

/// 確認画面の UITextView への操作口（ENCORE / MC の挿入、変換の確定）。
final class SetlistTextEditorController {
  fileprivate weak var textView: UITextView?

  /// カーソルのある行の直後にマーカーを独立した行として挿入する
  /// （位置の計算は SetlistMarkerInsertion）。変換中なら先に確定させる。
  /// フォーカスが無いときは末尾ではなく「最後の非空行の直後」に入れる。
  func insertMarker(_ marker: String) {
    guard let textView else { return }
    textView.unmarkText()
    let current = textView.text ?? ""
    let cursor: Int
    if textView.isFirstResponder {
      cursor = textView.selectedRange.upperBound
    } else {
      cursor = SetlistMarkerInsertion.defaultCursorUTF16(in: current)
    }
    let result = SetlistMarkerInsertion.inserting(marker, into: current, cursorUTF16: cursor)
    applyHighlightedText(result.text, to: textView, cursorUTF16: result.cursorUTF16)
    textView.scrollRangeToVisible(textView.selectedRange)
    textView.delegate?.textViewDidChange?(textView)
  }

  func commitComposition() {
    guard let textView, textView.markedTextRange != nil else { return }
    textView.unmarkText()
    textView.delegate?.textViewDidChange?(textView)
  }
}

/// 日本語入力の変換を壊さない複数行テキスト入力。
/// - UITextView → SwiftUI へは `textViewDidChange` で毎回伝える
/// - SwiftUI → UITextView へは、内容が違い、かつ変換中（markedTextRange
///   あり）でないときだけ反映する。変換中に書き戻すと未確定文字が確定されて
///   しまうため
/// - 怪しい行（`SetlistOcrCleanup.isSuspicious`）はオレンジ背景で示す
private struct SetlistPlainTextEditor: UIViewRepresentable {
  @Binding var text: String
  var font: UIFont
  let controller: SetlistTextEditorController

  func makeCoordinator() -> Coordinator {
    Coordinator(text: $text, font: font, controller: controller)
  }

  func makeUIView(context: Context) -> UITextView {
    let textView = UITextView()
    textView.delegate = context.coordinator
    textView.font = font
    textView.backgroundColor = .clear
    textView.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 4)
    textView.keyboardDismissMode = .interactive
    textView.alwaysBounceVertical = true
    textView.inputAccessoryView = context.coordinator.makeAccessoryToolbar(for: textView)
    applyHighlightedText(text, to: textView, cursorUTF16: (text as NSString).length)
    controller.textView = textView
    return textView
  }

  func updateUIView(_ textView: UITextView, context: Context) {
    context.coordinator.text = $text
    context.coordinator.font = font
    controller.textView = textView
    if textView.font != font {
      textView.font = font
    }
    guard textView.markedTextRange == nil, textView.text != text else { return }
    let selection = textView.selectedRange
    applyHighlightedText(text, to: textView, cursorUTF16: min(selection.location, (text as NSString).length))
  }

  final class Coordinator: NSObject, UITextViewDelegate {
    var text: Binding<String>
    var font: UIFont
    let controller: SetlistTextEditorController
    private var isApplyingHighlight = false

    init(text: Binding<String>, font: UIFont, controller: SetlistTextEditorController) {
      self.text = text
      self.font = font
      self.controller = controller
    }

    func makeAccessoryToolbar(for textView: UITextView) -> UIToolbar {
      let toolbar = UIToolbar()
      let encore = UIBarButtonItem(title: "ENCORE", primaryAction: UIAction { [weak self] _ in
        self?.controller.insertMarker("ENCORE")
      })
      let mc = UIBarButtonItem(title: "MC", primaryAction: UIAction { [weak self] _ in
        self?.controller.insertMarker("MC")
      })
      let flex = UIBarButtonItem(systemItem: .flexibleSpace)
      let done = UIBarButtonItem(title: "完了", primaryAction: UIAction { [weak textView] _ in
        textView?.resignFirstResponder()
      })
      toolbar.items = [encore, mc, flex, done]
      toolbar.sizeToFit()
      return toolbar
    }

    func textViewDidChange(_ textView: UITextView) {
      guard !isApplyingHighlight else { return }
      let value = textView.text ?? ""
      if text.wrappedValue != value {
        text.wrappedValue = value
      }
      // 変換中は attributed を触らない（未確定文字が消える）
      guard textView.markedTextRange == nil else { return }
      let selection = textView.selectedRange
      isApplyingHighlight = true
      applyHighlightedText(value, to: textView, cursorUTF16: selection.location, font: font)
      isApplyingHighlight = false
    }
  }
}

private func applyHighlightedText(
  _ string: String,
  to textView: UITextView,
  cursorUTF16: Int,
  font: UIFont? = nil
) {
  let resolvedFont = font ?? textView.font ?? .systemFont(ofSize: 15)
  let attributed = SetlistOcrCleanup.highlightedText(string, font: resolvedFont)
  textView.attributedText = attributed
  let length = (string as NSString).length
  textView.selectedRange = NSRange(location: min(max(0, cursorUTF16), length), length: 0)
}
