import Foundation

/// Shared "which artist name(s) does this record belong to" logic, used by
/// both the artist grid builder (RecordListView) and ArtistDetailView's
/// filter, so the "prefer the multi-artist array, trim, drop empties" rule
/// isn't duplicated. Matches the case-insensitive convention already used
/// by ArtistDisplay/DataMigrationImporter elsewhere in this codebase — not
/// the RN Statistics screen's case-sensitive grouping, which the migration
/// research concluded looks like an RN-side inconsistency, not a deliberate
/// design choice worth replicating.
enum ArtistGrouping {
  /// One (name, officialImageUrl) pair per non-empty artist on `record`,
  /// index-aligned with `artistsArray`/`artist` the same way RN's
  /// `getRecordArtistEntries` aligns `artists[]` with `artistImageUrls[]` —
  /// `artistImageUrls[index]`, falling back to the single `artistImageUrl`
  /// only for index 0 (the single-artist-field case).
  static func entries(for record: CD_ChekiRecord) -> [(name: String, imageUrl: String?)] {
    let rawNames = (record.artistsArray?.isEmpty == false) ? record.artistsArray! : [record.artist ?? ""]
    // artistImageUrls is stored as NSArray (via StringArrayTransformer); mirror
    // artistsArray's two-step cast to handle both the native-Swift and
    // NSSecureUnarchiveFromData runtime representations.
    let urls = (record.artistImageUrls as? [String])
      ?? record.artistImageUrls?.compactMap { $0 as? String }
      ?? []
    return rawNames.enumerated().compactMap { index, rawName in
      let name = rawName.trimmingCharacters(in: .whitespaces)
      guard !name.isEmpty else { return nil }
      let rawUrl = index < urls.count ? urls[index] : (index == 0 ? record.artistImageUrl : nil)
      let trimmedUrl = rawUrl?.trimmingCharacters(in: .whitespaces)
      guard let trimmedUrl, !trimmedUrl.isEmpty else { return (name, nil) }
      // MusicKit artwork is stored as a template URL (e.g. …/{w}x{h}bb.jpg),
      // same as RN — resolved here to 800px, matching RN's Statistics/grid
      // sizing, so AsyncImage can load it.
      return (name, AppleMusicService.resolvedArtworkURL(trimmedUrl, size: 800))
    }
  }

  static func names(for record: CD_ChekiRecord) -> [String] {
    entries(for: record).map(\.name)
  }

  static func matches(_ record: CD_ChekiRecord, artistName: String) -> Bool {
    let target = artistName.lowercased()
    return names(for: record).contains { $0.lowercased() == target }
  }

  /// `StatisticsData.recordInstant` と同じ。日付 + 開演時刻を UTC の壁時計
  /// として1つの瞬間にする（開演が無ければその日の 0:00）。
  /// アーティスト写真の新旧判定でも使うので、ここへ置いて StatisticsData
  /// から参照する（循環参照を避けるため）。
  static func recordInstant(_ record: CD_ChekiRecord) -> Date? {
    guard let day = DateFormatting.date(from: record.date) else { return nil }
    guard let startTime = record.startTime, !startTime.isEmpty else { return day }
    let parts = startTime.split(separator: ":").compactMap { Int($0) }
    guard parts.count == 2 else { return day }
    return DateFormatting.utcCalendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day) ?? day
  }

  /// アーティスト写真の選定状態。画面ごとに「先に見つかった URL」と
  /// 「最新公演の URL」が食い違って旧アー写と新アー写が混ざるのを防ぐため、
  /// Collection / Report / 詳細ヒーローはすべてこのマージ規則を使う。
  struct PreferredPhoto {
    var displayName: String
    var latestInstant: Date
    var imageUrl: String?
  }

  /// いちばん新しい公演の写真を優先する。最新公演に写真が無ければ、
  /// それより前の公演の写真を残す。
  static func mergingPreferredPhoto(
    existing: PreferredPhoto?,
    name: String,
    instant: Date,
    imageUrl: String?
  ) -> PreferredPhoto {
    guard let existing else {
      return PreferredPhoto(displayName: name, latestInstant: instant, imageUrl: imageUrl)
    }
    if instant > existing.latestInstant {
      return PreferredPhoto(
        displayName: existing.displayName,
        latestInstant: instant,
        imageUrl: imageUrl ?? existing.imageUrl
      )
    }
    if existing.imageUrl == nil, let imageUrl {
      return PreferredPhoto(
        displayName: existing.displayName,
        latestInstant: existing.latestInstant,
        imageUrl: imageUrl
      )
    }
    return existing
  }

  /// 指定アーティストについて、持っている記録の中から preferred な写真 URL
  /// を1つ返す（詳細ヒーロー用）。
  static func preferredImageUrl(for artistName: String, in records: [CD_ChekiRecord]) -> String? {
    preferredImageUrls(in: records)[artistName.trimmingCharacters(in: .whitespaces).lowercased()]
  }

  /// アーティスト名（小文字キー）→ preferred な写真 URL。
  /// Report の年フィルター用リストでも、写真だけは全期間から選ぶときに使う。
  static func preferredImageUrls(in records: [CD_ChekiRecord]) -> [String: String] {
    var photos: [String: PreferredPhoto] = [:]
    for record in records {
      guard let instant = recordInstant(record) else { continue }
      for entry in entries(for: record) {
        let key = entry.name.lowercased()
        photos[key] = mergingPreferredPhoto(
          existing: photos[key],
          name: entry.name,
          instant: instant,
          imageUrl: entry.imageUrl
        )
      }
    }
    var result: [String: String] = [:]
    for (key, photo) in photos {
      if let url = photo.imageUrl {
        result[key] = url
      }
    }
    return result
  }

  struct Tile: Identifiable {
    let id: String // lowercased grouping key
    let name: String // first-seen display casing
    let showCount: Int
    let latestPastDateText: String // "-" if no past show
    let coverImageData: Data?
    let artistImageUrl: String?
    /// スポーツ観戦の記録にしか出てこない名前（チーム・選手）。Apple Music
    /// の名前検索で写真を補うと別人の写真が当たるので、補完の対象外にする。
    let isSportsOnly: Bool
  }

  static func isSportsRecord(_ record: CD_ChekiRecord) -> Bool {
    LiveType.normalized(record.liveType) == .sports
  }

  /// スポーツ観戦の記録にしか出てこない名前の集合（小文字のキー）。
  static func sportsOnlyKeys(in records: [CD_ChekiRecord]) -> Set<String> {
    var sports = Set<String>()
    var other = Set<String>()
    for record in records {
      let isSports = isSportsRecord(record)
      for name in names(for: record) {
        if isSports {
          sports.insert(name.lowercased())
        } else {
          other.insert(name.lowercased())
        }
      }
    }
    return sports.subtracting(other)
  }

  /// Groups `records` by artist name (case-insensitive/trimmed), sorted by
  /// show count descending, tie-broken by name ascending for a
  /// deterministic order (RN only sorts by count, leaving ties unspecified).
  /// 写真は入力順ではなく、いちばん新しい公演のものを使う。
  static func tiles(from records: [CD_ChekiRecord]) -> [Tile] {
    var order: [String] = []
    var buckets: [String: (records: [CD_ChekiRecord], photo: PreferredPhoto?)] = [:]

    for record in records {
      let instant = recordInstant(record)
      for entry in entries(for: record) {
        let key = entry.name.lowercased()
        if buckets[key] == nil {
          buckets[key] = ([], nil)
          order.append(key)
        }
        buckets[key]!.records.append(record)
        if let instant {
          buckets[key]!.photo = mergingPreferredPhoto(
            existing: buckets[key]!.photo,
            name: entry.name,
            instant: instant,
            imageUrl: entry.imageUrl
          )
        } else if buckets[key]!.photo == nil, let url = entry.imageUrl {
          // 日付が無い記録は新旧比較できないので、まだ写真が無いときだけ採用
          buckets[key]!.photo = PreferredPhoto(
            displayName: entry.name,
            latestInstant: .distantPast,
            imageUrl: url
          )
        }
      }
    }

    return order
      .map { key -> Tile in
        let bucket = buckets[key]!
        return Tile(
          id: key,
          name: bucket.photo?.displayName ?? bucket.records.first.flatMap { names(for: $0).first } ?? key,
          showCount: bucket.records.count,
          latestPastDateText: latestPastDate(in: bucket.records),
          coverImageData: bucket.records.first(where: { $0.coverImageData != nil })?.coverImageData,
          artistImageUrl: bucket.photo?.imageUrl,
          isSportsOnly: bucket.records.allSatisfy(isSportsRecord)
        )
      }
      .sorted {
        $0.showCount == $1.showCount ? $0.name < $1.name : $0.showCount > $1.showCount
      }
  }

  static func latestPastDate(in records: [CD_ChekiRecord]) -> String {
    let today = utcCalendar.startOfDay(for: Date())
    let past = records.compactMap { record -> (String, Date)? in
      guard let dateString = record.date, let date = DateFormatting.date(from: dateString), date < today else {
        return nil
      }
      return (dateString, date)
    }
    return past.max { $0.1 < $1.1 }?.0 ?? "-"
  }

  static var utcCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = DateFormatting.timeZone
    return calendar
  }
}

/// Navigation value for pushing into ArtistDetailView from a grid tile — a
/// dedicated Hashable wrapper rather than a raw String, so it can't collide
/// with any other String-valued navigationDestination in the same stack.
struct ArtistRoute: Hashable {
  let name: String
}
