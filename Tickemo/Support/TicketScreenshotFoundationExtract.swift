import Foundation
import FoundationModels

/// スクショ自動入力が使えるか（iOS 26 + Apple Intelligence のオンデバイスモデル）。
/// 使えない端末では UI 側で選択肢自体を出さず、手動入力のみにする。
enum TicketScreenshotAvailability {
  static var isAvailable: Bool {
    guard #available(iOS 26.0, *) else { return false }
    return TicketScreenshotFoundationExtract.isModelAvailable
  }
}

enum TicketScreenshotExtractError: Error {
  case modelUnavailable
  case emptyResult
}

/// Vision OCR の生テキストを、Foundation Models の Guided Generation で
/// チケット項目へ割り当てる。ネットワーク不要・端末内完結。
/// ストリーミングの部分結果でチェックリストを進められる。
@available(iOS 26.0, *)
enum TicketScreenshotFoundationExtract {
  static var isModelAvailable: Bool {
    SystemLanguageModel.default.isAvailable
  }

  @Generable(description: "日本の電子チケットのスクリーンショットから OCR したテキストを、ライブ記録の項目に割り当てた結果")
  struct Fields {
    @Guide(description: "出演アーティスト名。複数いる場合はメイン（一番目立つ名前）。チケットホルダの個人名は入れない。不明なら空文字。")
    var artistName: String

    @Guide(description: "公演名・ツアー名・イベント名。アーティスト名の繰り返しは避け、タイトル側を入れる。不明なら空文字。")
    var liveName: String

    @Guide(description: "公演日。可能なら yyyy-MM-dd。例: 2026-04-18。曜日は不要。不明なら空文字。")
    var dateString: String

    @Guide(description: "開場時刻（Open）。HH:mm。不明なら空文字。")
    var openTime: String

    @Guide(description: "開演時刻（Start）。HH:mm。不明なら空文字。")
    var startTime: String

    @Guide(description: "会場名。例: MUFGスタジアム（国立競技場）。住所やゲート番号は含めない。不明なら空文字。")
    var venue: String

    @Guide(description: "座席情報を1つの短い文字列にまとめる。ゲート・ブロック・列・番・エリアなど。チケットホルダ名（〜さま）は入れない。不明なら空文字。")
    var seat: String
  }

  static func extract(
    from ocrText: String,
    onPartial: (@MainActor (Fields.PartiallyGenerated) -> Void)? = nil
  ) async throws -> TicketScreenshotDraft {
    guard isModelAvailable else { throw TicketScreenshotExtractError.modelUnavailable }

    let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw TicketScreenshotExtractError.emptyResult }

    let session = LanguageModelSession(instructions: """
      あなたは日本のライブ／コンサート電子チケットの文字起こしを、アプリの入力欄に割り当てるアシスタントです。
      与えられるテキストは Vision OCR の生出力で、行順やノイズ（ナビ「チケット」「公演詳細」、入場スタンプ、個人名の「〜さま」など）を含みます。
      推測で埋めず、テキストに根拠がある項目だけ埋めてください。無い項目は空文字にします。
      アーティスト名とチケット名義人を混ぜないでください。
      """)

    let promptText = String(trimmed.prefix(6000))
    let prompt = """
      次の OCR テキストからチケット項目を抽出してください。

      ---
      \(promptText)
      ---
      """

    let stream = session.streamResponse(to: prompt, generating: Fields.self)
    var latest: Fields.PartiallyGenerated?
    for try await snapshot in stream {
      latest = snapshot.content
      if let onPartial {
        await onPartial(snapshot.content)
      }
    }

    guard let latest else { throw TicketScreenshotExtractError.emptyResult }
    let draft = draft(from: latest)
    guard draft.hasAnyField else { throw TicketScreenshotExtractError.emptyResult }
    return draft
  }

  static func draft(from partial: Fields.PartiallyGenerated) -> TicketScreenshotDraft {
    TicketScreenshotParse.draft(
      artistName: partial.artistName ?? "",
      liveName: partial.liveName ?? "",
      dateString: partial.dateString ?? "",
      openTime: partial.openTime ?? "",
      startTime: partial.startTime ?? "",
      venue: partial.venue ?? "",
      seat: partial.seat ?? ""
    )
  }
}
