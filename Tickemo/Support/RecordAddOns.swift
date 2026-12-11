import Foundation

/// チケットを作ったあとで「あとから足す」項目。
///
/// RN の LiveEditScreen.tsx は全項目を1枚の長いフォームに並べていたが、
/// ライブ前に登録する人には書けない欄（セトリ・写真・感想）が、ライブ後に
/// 開く人には要らない欄（料金・チケットの予定）が半分を占めていた。
/// 新規追加ではアーティスト・ライブ名・日付だけを聞き、残りはライブ詳細の
/// 下から1項目ずつ足す形にしている。
///
/// 足していない項目は値なし（nil）のまま保存し、表示側はその行ごと出さない。
/// 足すときは項目の編集画面で入力必須にして、空文字が保存されないようにする。
enum RecordAddOnItem: String, CaseIterable, Identifiable {
  case venue
  case time
  case seat
  case ticketPrice
  case ticketSchedule
  case qrCode
  case setlist
  case photos
  case memo

  var id: String { rawValue }

  var label: String {
    switch self {
    case .venue: "会場"
    case .time: "開場・開演時間"
    case .seat: "座席"
    case .ticketPrice: "チケット料金"
    case .ticketSchedule: "チケットの予定"
    case .qrCode: "QRコード"
    case .setlist: "セットリスト"
    case .photos: "写真"
    case .memo: "感想"
    }
  }

  /// Plus 限定の項目（未加入なら追加ボタンから購入画面へ案内する）
  var requiresPlus: Bool { self == .ticketSchedule }

  /// ライブ前は当日までに必要になるもの、ライブ後は思い出を残すものを先に出す。
  static func displayOrder(isPast: Bool) -> [RecordAddOnItem] {
    if isPast {
      return [.setlist, .photos, .memo, .venue, .time, .seat, .ticketPrice, .qrCode, .ticketSchedule]
    }
    return [.venue, .time, .seat, .ticketPrice, .ticketSchedule, .qrCode, .photos, .setlist, .memo]
  }

  /// スポーツ観戦（既存の記録だけ）にはセトリが無い（RN と同じ）。
  static func applicable(to liveType: LiveType) -> [RecordAddOnItem] {
    allCases.filter { $0 != .setlist || liveType != .sports }
  }

  /// まだ足していない項目を、表示順で返す。
  static func addable(for record: CD_ChekiRecord, isPast: Bool) -> [RecordAddOnItem] {
    let liveType = LiveType.normalized(record.liveType)
    let applicable = Set(applicable(to: liveType))
    return displayOrder(isPast: isPast).filter { applicable.contains($0) && !$0.isFilled(in: record) }
  }

  /// 編集画面の一覧に出す、いま入っている値の要約。足していなければ nil。
  func summary(in record: CD_ChekiRecord) -> String? {
    guard isFilled(in: record) else { return nil }
    switch self {
    case .venue:
      return RecordText.nonBlank(record.venue)
    case .time:
      return [
        RecordText.nonBlank(record.startTime).map { "開場 \($0)" },
        RecordText.nonBlank(record.endTime).map { "開演 \($0)" },
      ]
      .compactMap { $0 }
      .joined(separator: " / ")
    case .seat:
      return RecordText.nonBlank(record.seat)
    case .ticketPrice:
      return "¥\(Int(record.ticketPrice).formatted(.number.locale(Locale(identifier: "ja_JP"))))"
    case .ticketSchedule:
      return "\(TicketSchedule.entries(for: record).count)件"
    case .qrCode:
      return "登録済み"
    case .setlist:
      let songs = record.sortedSetlistItems.filter { $0.kind == "song" }.count
      return "\(songs)曲"
    case .photos:
      let count = (record.storedCoverImage == nil ? 0 : 1) + record.galleryImages.count
      return "\(count)枚"
    case .memo:
      return RecordText.nonBlank(record.memo)?
        .split(separator: "\n", omittingEmptySubsequences: true)
        .first
        .map(String.init)
    }
  }

  func isFilled(in record: CD_ChekiRecord) -> Bool {
    switch self {
    case .venue:
      return RecordText.nonBlank(record.venue) != nil
    case .time:
      return RecordText.nonBlank(record.startTime) != nil || RecordText.nonBlank(record.endTime) != nil
    case .seat:
      return RecordText.nonBlank(record.seat) != nil
    case .ticketPrice:
      return record.isTicketPriceEntered
    case .ticketSchedule:
      return !TicketSchedule.entries(for: record).isEmpty
    case .qrCode:
      return RecordText.nonBlank(record.qrCode) != nil
    case .setlist:
      return !record.sortedSetlistItems.isEmpty
    case .photos:
      return record.storedCoverImage != nil || !record.galleryImages.isEmpty
    case .memo:
      return RecordText.nonBlank(record.memo) != nil
    }
  }
}

enum RecordText {
  /// 前後の空白を落として、空なら nil。保存時も表示時もこれを通して、
  /// 空文字を「値あり」として扱わないようにする。
  static func nonBlank(_ value: String?) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
      return nil
    }
    return trimmed
  }
}

extension CD_ChekiRecord {
  /// 料金を入力したか。`ticketPrice` は「値なし」を持てない数値なので、
  /// 0 円（無料ライブ）と未入力を `hasTicketPrice` で見分ける。
  /// `hasTicketPrice` を足す前の記録は、以前のフォームが未入力でも 0 を
  /// 保存していたため、1 円以上なら入力済み・0 円なら未入力とみなす。
  var isTicketPriceEntered: Bool {
    hasTicketPrice || ticketPrice > 0
  }

  func setTicketPrice(_ price: Double?) {
    ticketPrice = price ?? 0
    hasTicketPrice = price != nil
  }
}

enum TicketPriceInput {
  /// 数字だけの入力を金額にする。空や数字以外は nil（＝確定できない）。
  static func parse(_ text: String) -> Double? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, trimmed.allSatisfy(\.isASCIIDigit), let value = Double(trimmed) else { return nil }
    return value
  }
}

private extension Character {
  var isASCIIDigit: Bool { isASCII && isNumber }
}
