import CoreData
import Foundation

/// 新規追加シートと項目ごとの編集画面で共有する、`CD_ChekiRecord` への
/// 書き込み。
enum RecordEditing {
  struct ArtistEntry: Identifiable {
    let id = UUID()
    var name: String
    var imageUrl: String?
  }

  static func artistEntries(for record: CD_ChekiRecord?) -> [ArtistEntry] {
    guard let record else { return [ArtistEntry(name: "", imageUrl: nil)] }
    let names = record.artistsArray?.isEmpty == false ? record.artistsArray! : [record.artist ?? ""]
    let urls = record.artistImageUrlsArray ?? []
    let entries = names.enumerated().map { index, name in
      ArtistEntry(name: name, imageUrl: index < urls.count ? urls[index] : (index == 0 ? record.artistImageUrl : nil))
    }
    return entries.isEmpty ? [ArtistEntry(name: "", imageUrl: nil)] : entries
  }

  /// 新規追加の日付の初期値。フォームの DatePicker は UTC 固定で動くので、
  /// 日本時間の今日を UTC の壁時計として返す。`Date()` のままだと、日本時間
  /// 0:00〜8:59 は UTC ではまだ前日なので、昨日の日付が入ってしまう。
  static func defaultLiveDate(now: Date) -> Date {
    let components = TicketSchedule.jstCalendar.dateComponents([.year, .month, .day], from: now)
    return DateFormatting.utcCalendar.date(from: components) ?? now
  }

  /// `savedNames` は編集前の記録に入っていたアーティスト名。
  static func validationInputs(
    _ entries: [ArtistEntry],
    savedNames: [ArtistEntry] = []
  ) -> [RecordFormValidation.ArtistInput] {
    let saved = Set(savedNames.map { $0.name.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    return entries.map {
      RecordFormValidation.ArtistInput(
        name: $0.name,
        imageUrl: $0.imageUrl,
        isAlreadySaved: saved.contains($0.name.trimmingCharacters(in: .whitespaces))
      )
    }
  }

  /// 単数の `artist`/`artistImageUrl` は複数形の配列の先頭から作る — RN の
  /// LiveEditScreen の保存処理（`filteredArtists[0]`）と同じ。スポーツは
  /// Apple Music を引かないので写真を持たない。
  static func applyArtists(_ entries: [ArtistEntry], liveType: LiveType, to record: CD_ChekiRecord) {
    if liveType == .sports {
      let trimmed = entries.first?.name.trimmingCharacters(in: .whitespaces) ?? ""
      record.artist = trimmed.isEmpty ? nil : trimmed
      record.artists = trimmed.isEmpty ? nil : NSArray(array: [trimmed])
      record.artistImageUrl = nil
      record.artistImageUrls = nil
      return
    }

    let named = entries
      .map { (name: $0.name.trimmingCharacters(in: .whitespaces), url: $0.imageUrl ?? "") }
      .filter { !$0.name.isEmpty }

    record.artists = named.isEmpty ? nil : NSArray(array: named.map(\.name))
    record.artist = named.first?.name
    record.artistImageUrls = named.isEmpty ? nil : NSArray(array: named.map(\.url))
    record.artistImageUrl = (named.first?.url.isEmpty == false) ? named.first?.url : nil
  }

  /// 出演者を入れ替えたあと、セトリの出演者タグを付け直す。もういない
  /// 出演者の名前が曲に残ると、その見出しがセトリに出続けてしまう。
  static func renormalizeSetlistPerformers(of record: CD_ChekiRecord, in context: NSManagedObjectContext) {
    guard !record.sortedSetlistItems.isEmpty else { return }
    let artistNames = ArtistGrouping.names(for: record)
    let drafts = SetlistDraftItem.drafts(from: record, artistNames: artistNames)
    let normalized = SetlistDraftItem.normalizingPerformers(drafts, artistNames: artistNames)
    SetlistDraftItem.apply(normalized, to: record, in: context)
  }

  /// 表紙（`orderIndex == 0`）。nil を渡すと既存の表紙を消す。
  static func applyCoverImage(_ data: Data?, to record: CD_ChekiRecord, in context: NSManagedObjectContext) {
    guard let data else {
      if let existing = record.storedCoverImage {
        context.delete(existing)
      }
      return
    }
    let image = record.storedCoverImage ?? CD_LiveImage(context: context)
    if image.id == nil {
      image.id = UUID()
    }
    image.orderIndex = 0
    image.data = data
    image.record = record
  }

  /// ライブ写真（`orderIndex >= 1`）を丸ごと作り直す。orderIndex は常に
  /// この配列の並びから振るので、差分を取るより単純で正しい。
  static func replaceGalleryImages(_ photos: [Data], of record: CD_ChekiRecord, in context: NSManagedObjectContext) {
    for existing in record.galleryImages {
      context.delete(existing)
    }
    for (index, data) in photos.enumerated() {
      let image = CD_LiveImage(context: context)
      image.id = UUID()
      image.orderIndex = Int16(index + 1)
      image.data = data
      image.record = record
    }
  }
}
