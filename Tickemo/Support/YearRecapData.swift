import Foundation

/// 「今年参戦したライブ」ページに浮かべるアーティスト1組ぶん。
struct YearRecapArtist: Equatable {
  let name: String
  let imageUrl: String?
  /// `ArtistGrouping.Tile.isSportsOnly` 参照（写真の補完をしない）
  let isSportsOnly: Bool
}

/// 「ホームと呼べる会場」ページの地図に刺すピン1本ぶん。座標は記録に保存済みのものを使い、
/// 無ければ表示側で会場名から検索する。
struct YearRecapVenue: Equatable {
  let name: String
  let count: Int
  let latitude: Double?
  let longitude: Double?
}

/// 年末「◯◯年を振り返ろう」キャンペーン用のスナップショット。
/// Report と同じ集計（`StatisticsData`）を再利用し、Report の数字と食い違わないようにする。
struct YearRecapSnapshot {
  let year: Int
  let summary: StatisticsSummary
  let topArtist: RankedArtist?
  let topVenue: RankedVenue?
  let topSong: RankedSong?
  /// `topSong` が Apple Music のカタログ曲ならその ID（プレビュー再生用）。
  let topSongCatalogId: String?
  let monthlyBuckets: [MonthlyBucket]
  let busiestMonth: MonthlyBucket?
  let firstLive: CD_ChekiRecord?
  let lastLive: CD_ChekiRecord?
  /// カードに飾るチケット。新しい順。
  let featuredRecords: [CD_ChekiRecord]
  /// その年に会いに行ったアーティスト（公演数の多い順）。
  let artists: [YearRecapArtist]
  /// その年に行った会場（回数の多い順）。先頭が TOP VENUE。
  let venues: [YearRecapVenue]
  let totalSpending: Double
}

/// ストーリーの1ページ。データが無いページは `YearRecapData.pages` が落とす。
enum YearRecapPage: Hashable {
  case intro
  case totalLives
  case firstLive
  case topArtist
  case busiestMonth
  case topVenue
  case topSong
  case spending
  case summary
}

/// 2026年振り返りキャンペーンの表示判定とスナップショット組み立て（純粋関数のみ）。
enum YearRecapData {
  /// 今回の年末キャンペーン対象年。
  static let campaignYear = 2026

  private static let japaneseMonths = [
    "1月", "2月", "3月", "4月", "5月", "6月",
    "7月", "8月", "9月", "10月", "11月", "12月",
  ]

  /// キャンペーン期間: 対象年の12/1 〜 翌年2月末（UTC 壁時計）。
  static func isCampaignVisible(now: Date, year: Int = campaignYear) -> Bool {
    let components = DateFormatting.utcCalendar.dateComponents([.year, .month], from: now)
    guard let y = components.year, let m = components.month else { return false }
    if y == year && m >= 12 { return true }
    if y == year + 1 && m <= 2 { return true }
    return false
  }

  /// Home / Report のカード用。期間外、または対象年に観戦済みライブが無ければ nil（カードを出さない）。
  static func cardSnapshot(records: [CD_ChekiRecord], now: Date, year: Int = campaignYear) -> YearRecapSnapshot? {
    guard isCampaignVisible(now: now, year: year) else { return nil }
    return snapshot(records: records, year: year, now: now)
  }

  static func snapshot(records: [CD_ChekiRecord], year: Int = campaignYear, now: Date) -> YearRecapSnapshot? {
    let attended = StatisticsData.attendedRecords(records, now: now)
    let filtered = StatisticsData.yearFiltered(attended, year: year)
    guard !filtered.isEmpty else { return nil }

    let months = StatisticsData.monthlyBuckets(filtered)
    let busiest = months
      .filter { $0.count > 0 }
      .max { lhs, rhs in
        lhs.count != rhs.count ? lhs.count < rhs.count : lhs.id > rhs.id
      }

    let chronological = filtered
      .compactMap { record -> (CD_ChekiRecord, Date)? in
        guard let instant = StatisticsData.recordInstant(record) else { return nil }
        return (record, instant)
      }
      .sorted { $0.1 < $1.1 }
      .map(\.0)

    let topSong = StatisticsData.topSongs(filtered).first

    return YearRecapSnapshot(
      year: year,
      summary: StatisticsData.summary(filtered),
      topArtist: StatisticsData.topArtists(filtered).first,
      topVenue: StatisticsData.topVenues(filtered).first,
      topSong: topSong,
      topSongCatalogId: topSong.flatMap { catalogId(for: $0, in: filtered) },
      monthlyBuckets: months,
      busiestMonth: busiest,
      firstLive: chronological.first,
      lastLive: chronological.count >= 2 ? chronological.last : nil,
      featuredRecords: Array(chronological.reversed().prefix(maxFeaturedRecords)),
      artists: ArtistGrouping.tiles(from: filtered)
        .prefix(maxFloatingArtists)
        .map { YearRecapArtist(name: $0.name, imageUrl: $0.artistImageUrl, isSportsOnly: $0.isSportsOnly) },
      venues: venues(from: filtered),
      totalSpending: StatisticsData.totalSpending(filtered)
    )
  }

  static let maxFeaturedRecords = 2
  static let maxFloatingArtists = 12
  static let maxMapVenues = 20

  /// 会場名ごとに集計。並びは `StatisticsData.topVenues` と同じ（回数降順 → 名前昇順）なので
  /// 先頭は TOP VENUE と一致する。座標は保存済みの記録から最初に見つかったもの。
  static func venues(from records: [CD_ChekiRecord]) -> [YearRecapVenue] {
    var buckets: [String: (count: Int, latitude: Double?, longitude: Double?)] = [:]
    for record in records {
      guard let name = record.venue, !name.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
      var bucket = buckets[name] ?? (0, nil, nil)
      bucket.count += 1
      if bucket.latitude == nil, let coordinate = record.venueCoordinate {
        bucket.latitude = coordinate.latitude
        bucket.longitude = coordinate.longitude
      }
      buckets[name] = bucket
    }
    return buckets
      .sorted { lhs, rhs in
        lhs.value.count == rhs.value.count ? lhs.key < rhs.key : lhs.value.count > rhs.value.count
      }
      .prefix(maxMapVenues)
      .map { YearRecapVenue(name: $0.key, count: $0.value.count, latitude: $0.value.latitude, longitude: $0.value.longitude) }
  }

  /// `topSongs` のキーは songId（無ければ小文字化した曲名）。キーと一致する songId を
  /// 持つ曲があればカタログ曲とみなす。
  static func catalogId(for song: RankedSong, in records: [CD_ChekiRecord]) -> String? {
    for record in records {
      for item in record.sortedSetlistItems where item.kind == "song" {
        if let songId = item.songId, songId == song.id { return songId }
      }
    }
    return nil
  }

  /// 表示するページの並び。該当データが無いページはスキップする。
  static func pages(for snapshot: YearRecapSnapshot) -> [YearRecapPage] {
    var pages: [YearRecapPage] = [.intro, .totalLives]
    if snapshot.firstLive != nil { pages.append(.firstLive) }
    if snapshot.topArtist != nil { pages.append(.topArtist) }
    if snapshot.busiestMonth != nil { pages.append(.busiestMonth) }
    if snapshot.topVenue != nil { pages.append(.topVenue) }
    if snapshot.topSong != nil { pages.append(.topSong) }
    if snapshot.totalSpending > 0 { pages.append(.spending) }
    pages.append(.summary)
    return pages
  }

  static func japaneseMonthName(for bucket: MonthlyBucket) -> String {
    let index = bucket.id - 1
    guard japaneseMonths.indices.contains(index) else { return bucket.label }
    return japaneseMonths[index]
  }

  /// 「月平均 1.5 回」のような一言。12で割る（その年の全月が対象）。
  static func monthlyAverageText(for snapshot: YearRecapSnapshot) -> String {
    let average = Double(snapshot.summary.totalLives) / 12
    return String(format: "月平均 %.1f 回", average)
  }

  /// ライブ数に応じた称号。ストーリーとシェア画像の両方で使う。
  static func title(forLiveCount count: Int) -> String {
    switch count {
    case 30...: "ライブが生活の一部"
    case 15..<30: "現場の常連"
    case 8..<15: "全力の推し活勢"
    case 3..<8: "推しに会いに行く人"
    default: "はじめの一歩"
    }
  }

  /// `yyyy-MM-dd` を「3.14」形式に。パースできなければ元の文字列のまま。
  static func shortDateText(_ raw: String?) -> String {
    guard let raw, let date = DateFormatting.date(from: raw) else { return raw ?? "-" }
    let components = DateFormatting.utcCalendar.dateComponents([.month, .day], from: date)
    guard let month = components.month, let day = components.day else { return raw }
    return "\(month).\(day)"
  }
}
