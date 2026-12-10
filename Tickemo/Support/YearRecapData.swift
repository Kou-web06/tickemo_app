import Foundation

/// 年末「◯◯年を振り返ろう」キャンペーン用のスナップショット。
/// Report と同じ集計（`StatisticsData`）を再利用し、カードのティーザーと
/// 振り返り画面の本文が同じ数字を指すようにする。
struct YearRecapSnapshot: Equatable {
  let year: Int
  let summary: StatisticsSummary
  let topArtist: RankedArtist?
  let topVenue: RankedVenue?
  let topSong: RankedSong?
  let busiestMonth: MonthlyBucket?
  let totalSpending: Double

  static func == (lhs: YearRecapSnapshot, rhs: YearRecapSnapshot) -> Bool {
    lhs.year == rhs.year
      && lhs.summary.totalLives == rhs.summary.totalLives
      && lhs.summary.totalArtists == rhs.summary.totalArtists
      && lhs.summary.totalVenues == rhs.summary.totalVenues
      && lhs.topArtist?.id == rhs.topArtist?.id
      && lhs.topArtist?.count == rhs.topArtist?.count
      && lhs.topVenue?.id == rhs.topVenue?.id
      && lhs.topVenue?.count == rhs.topVenue?.count
      && lhs.topSong?.id == rhs.topSong?.id
      && lhs.topSong?.count == rhs.topSong?.count
      && lhs.busiestMonth?.id == rhs.busiestMonth?.id
      && lhs.busiestMonth?.count == rhs.busiestMonth?.count
      && lhs.totalSpending == rhs.totalSpending
  }
}

/// Navigation value — `ArtistRoute` と同じく専用ラッパにして、
/// 同じスタック上の他の Int / String 遷移と衝突しないようにする。
struct YearRecapRoute: Hashable {
  let year: Int
}

/// 2026年振り返りキャンペーンの表示判定とスナップショット組み立て。
/// 純粋関数のみ（UserDefaults の読み書きは呼び出し側 / `dismissal` API）。
enum YearRecapData {
  /// 今回の年末キャンペーン対象年。
  static let campaignYear = 2026

  private static let japaneseMonths = [
    "1月", "2月", "3月", "4月", "5月", "6月",
    "7月", "8月", "9月", "10月", "11月", "12月",
  ]

  /// `@AppStorage` 用。キャンペーン年が変わったらキーも年に合わせて更新する。
  static var dismissedStorageKey: String { dismissedKey(year: campaignYear) }

  static func dismissedKey(year: Int) -> String {
    "yearRecapCardDismissed.\(year)"
  }

  /// キャンペーン期間: 対象年の12/1 〜 翌年2月末（UTC 壁時計）。
  /// `DateFormatting.utcCalendar` 固定 — 端末ロケールで「今月」がずれないようにする。
  static func isCampaignVisible(now: Date, year: Int = campaignYear) -> Bool {
    let cal = DateFormatting.utcCalendar
    let components = cal.dateComponents([.year, .month], from: now)
    guard let y = components.year, let m = components.month else { return false }
    if y == year && m >= 12 { return true }
    if y == year + 1 && m <= 2 { return true }
    return false
  }

  static func isDismissed(year: Int, defaults: UserDefaults = .standard) -> Bool {
    defaults.bool(forKey: dismissedKey(year: year))
  }

  static func setDismissed(_ dismissed: Bool, year: Int, defaults: UserDefaults = .standard) {
    defaults.set(dismissed, forKey: dismissedKey(year: year))
  }

  /// Home / Report にカードを出すか。期間内・未dismiss・対象年に観戦済みライブがあること。
  static func shouldShowCard(
    records: [CD_ChekiRecord],
    now: Date,
    year: Int = campaignYear,
    dismissed: Bool? = nil,
    defaults: UserDefaults = .standard
  ) -> Bool {
    let wasDismissed = dismissed ?? isDismissed(year: year, defaults: defaults)
    guard isCampaignVisible(now: now, year: year), !wasDismissed else { return false }
    return snapshot(records: records, year: year, now: now) != nil
  }

  static func snapshot(
    records: [CD_ChekiRecord],
    year: Int = campaignYear,
    now: Date
  ) -> YearRecapSnapshot? {
    let attended = StatisticsData.attendedRecords(records, now: now)
    let filtered = StatisticsData.yearFiltered(attended, year: year)
    guard !filtered.isEmpty else { return nil }

    let months = StatisticsData.monthlyBuckets(filtered)
    let busiest = months
      .filter { $0.count > 0 }
      .max { lhs, rhs in
        if lhs.count != rhs.count { return lhs.count < rhs.count }
        return lhs.id > rhs.id
      }

    return YearRecapSnapshot(
      year: year,
      summary: StatisticsData.summary(filtered),
      topArtist: StatisticsData.topArtists(filtered).first,
      topVenue: StatisticsData.topVenues(filtered).first,
      topSong: StatisticsData.topSongs(filtered).first,
      busiestMonth: busiest,
      totalSpending: StatisticsData.totalSpending(filtered)
    )
  }

  /// 振り返り画面用の日本語月名。`MonthlyBucket.label` は英語略称のままなので変換する。
  static func japaneseMonthName(for bucket: MonthlyBucket) -> String {
    let index = bucket.id - 1
    guard japaneseMonths.indices.contains(index) else { return bucket.label }
    return japaneseMonths[index]
  }

  /// カードのサブコピー。ライブ数と（あれば）トップアーティスト表示名を1行に。
  /// `artistDisplayName` は呼び出し側であだ名解決済みの名前を渡す。
  static func teaserText(for snapshot: YearRecapSnapshot, artistDisplayName: String? = nil) -> String {
    var parts: [String] = ["\(snapshot.summary.totalLives) lives"]
    if let name = artistDisplayName, !name.isEmpty {
      parts.append(name)
    } else if let artist = snapshot.topArtist {
      parts.append(artist.name)
    }
    return parts.joined(separator: " · ")
  }
}
