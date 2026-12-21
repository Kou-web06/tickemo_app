import Foundation

/// 電子チケット読み取りの確認・保存用ドラフト。
/// 項目への割当は Foundation Models（`TicketScreenshotFoundationExtract`）が行い、
/// ここは UI / 保存が扱う形と、日付表記の軽い正規化だけを持つ。
struct TicketScreenshotDraft: Equatable {
  var artistName: String = ""
  var liveName: String = ""
  /// `yyyy-MM-dd`。取れなければ空（UI 側で今日にフォールバック）
  var dateString: String = ""
  /// 開場（CD_ChekiRecord.startTime）
  var openTime: String = ""
  /// 開演（CD_ChekiRecord.endTime）
  var startTime: String = ""
  var venue: String = ""
  var seat: String = ""

  var hasAnyField: Bool {
    [artistName, liveName, dateString, openTime, startTime, venue, seat]
      .contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  }
}

enum TicketScreenshotParse {
  /// モデルが出した日付っぽい文字列を `yyyy-MM-dd` に寄せる。
  /// すでに正規化済みならそのまま、読めなければトリム結果（空もあり）。
  static func normalizeDateString(_ raw: String) -> String {
    let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty else { return "" }
    let patterns: [NSRegularExpression] = [
      try! NSRegularExpression(pattern: #"(\d{4})\s*[./年\-]\s*(\d{1,2})\s*[./月\-]\s*(\d{1,2})"#),
      try! NSRegularExpression(pattern: #"(\d{4})\s+(\d{1,2})\s*[./]\s*(\d{1,2})"#),
    ]
    for pattern in patterns {
      let range = NSRange(line.startIndex..<line.endIndex, in: line)
      guard let match = pattern.firstMatch(in: line, range: range),
            match.numberOfRanges == 4,
            let y = Range(match.range(at: 1), in: line).map({ Int(line[$0]) }),
            let m = Range(match.range(at: 2), in: line).map({ Int(line[$0]) }),
            let d = Range(match.range(at: 3), in: line).map({ Int(line[$0]) }),
            let y, let m, let d,
            (1...12).contains(m), (1...31).contains(d)
      else { continue }
      return String(format: "%04d-%02d-%02d", y, m, d)
    }
    return line
  }

  /// 時刻を `HH:mm` に寄せる。ダメならトリムのみ。
  static func normalizeTimeString(_ raw: String) -> String {
    let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty else { return "" }
    let pattern = try! NSRegularExpression(pattern: #"\b([01]?\d|2[0-3]):([0-5]\d)\b"#)
    let range = NSRange(line.startIndex..<line.endIndex, in: line)
    guard let match = pattern.firstMatch(in: line, range: range),
          let full = Range(match.range, in: line) else { return line }
    let parts = String(line[full]).split(separator: ":")
    guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else {
      return String(line[full])
    }
    return String(format: "%02d:%02d", h, m)
  }

  static func draft(
    artistName: String,
    liveName: String,
    dateString: String,
    openTime: String,
    startTime: String,
    venue: String,
    seat: String
  ) -> TicketScreenshotDraft {
    TicketScreenshotDraft(
      artistName: artistName.trimmingCharacters(in: .whitespacesAndNewlines),
      liveName: liveName.trimmingCharacters(in: .whitespacesAndNewlines),
      dateString: normalizeDateString(dateString),
      openTime: normalizeTimeString(openTime),
      startTime: normalizeTimeString(startTime),
      venue: venue.trimmingCharacters(in: .whitespacesAndNewlines),
      seat: seat.trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }
}
