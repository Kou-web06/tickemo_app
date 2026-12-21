import Foundation

/// スクショ読み取り中のチェックリスト行。
/// Inspora の crypto transfer ボトムシートのように、項目が揃うたびに
/// 順にチェックが付く表現の状態だけを持つ（描画は View 側）。
struct TicketScreenshotProgressItem: Identifiable, Equatable {
  enum Status: Equatable {
    case pending
    case active
    case done
  }

  enum Step: String, CaseIterable, Identifiable {
    case text
    case artist
    case liveName
    case date
    case time
    case venue
    case seat

    var id: String { rawValue }

    var label: String {
      switch self {
      case .text: return "文字を読み取り"
      case .artist: return "アーティスト"
      case .liveName: return "ライブ名"
      case .date: return "日付"
      case .time: return "開場・開演"
      case .venue: return "会場"
      case .seat: return "座席"
      }
    }
  }

  let step: Step
  var status: Status
  /// 読み取れた値のプレビュー（空文字は出さない）
  var detail: String?

  var id: String { step.id }

  static func initialItems() -> [TicketScreenshotProgressItem] {
    Step.allCases.map { step in
      TicketScreenshotProgressItem(
        step: step,
        status: step == .text ? .active : .pending,
        detail: nil
      )
    }
  }

  /// OCR 完了後: 文字行を done、続けて AI 割当の先頭を active に。
  static func afterTextRecognized(_ items: [TicketScreenshotProgressItem]) -> [TicketScreenshotProgressItem] {
    items.map { item in
      var next = item
      switch item.step {
      case .text:
        next.status = .done
        next.detail = nil
      case .artist:
        next.status = .active
      default:
        break
      }
      return next
    }
  }

  mutating func markDone(detail: String?) {
    status = .done
    let trimmed = detail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    self.detail = trimmed.isEmpty ? nil : trimmed
  }
}

enum TicketScreenshotProgress {
  /// AI の部分結果から、埋まっている項目を done にする。
  /// `artistName` などが non-nil になった時点で「その項目の生成が終わった」とみなす。
  static func applyingPartial(
    _ items: [TicketScreenshotProgressItem],
    artistName: String?,
    liveName: String?,
    dateString: String?,
    openTime: String?,
    startTime: String?,
    venue: String?,
    seat: String?
  ) -> [TicketScreenshotProgressItem] {
    var result = items
    func setDone(_ step: TicketScreenshotProgressItem.Step, detail: String?) {
      guard let index = result.firstIndex(where: { $0.step == step }) else { return }
      guard result[index].status != .done else {
        // 既に done でもプレビューだけ更新してよい
        if let detail, !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          result[index].detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return
      }
      result[index].markDone(detail: detail)
    }

    if let artistName { setDone(.artist, detail: artistName) }
    if let liveName { setDone(.liveName, detail: liveName) }
    if let dateString { setDone(.date, detail: dateString) }
    if openTime != nil || startTime != nil {
      let parts = [openTime, startTime]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      setDone(.time, detail: parts.isEmpty ? nil : parts.joined(separator: " / "))
    }
    if let venue { setDone(.venue, detail: venue) }
    if let seat { setDone(.seat, detail: seat) }

    // まだ終わっていない先頭を active に、それより後ろは pending のまま
    if let activeIndex = result.firstIndex(where: { $0.status != .done }) {
      for i in result.indices {
        if result[i].status == .done { continue }
        result[i].status = (i == activeIndex) ? .active : .pending
      }
    }

    return result
  }

  /// すべて done に揃える（ストリーム終了時の保険）。
  static func finishing(_ items: [TicketScreenshotProgressItem]) -> [TicketScreenshotProgressItem] {
    items.map { item in
      var next = item
      if next.status != .done {
        next.status = .done
      }
      return next
    }
  }
}
