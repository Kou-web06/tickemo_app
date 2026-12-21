import Foundation

/// カレンダー画面の「これからの予定」用ロジック。
/// グリッドの下に出すアジェンダ（今後のライブ）と、チケット締切の緊急度を
/// 画面から切り離して単体テストできるようにする。
enum CalendarAgenda {
  /// 締切の緊急度。グリッドのオレンジ印の色分けにも使う。
  enum DeadlineUrgency: Equatable, Comparable {
    case upcoming
    case soon
    case today
    case overdue

    /// overdue > today > soon > upcoming（より緊急な方が大きい）
    private var rank: Int {
      switch self {
      case .upcoming: return 0
      case .soon: return 1
      case .today: return 2
      case .overdue: return 3
      }
    }

    static func < (lhs: DeadlineUrgency, rhs: DeadlineUrgency) -> Bool {
      lhs.rank < rhs.rank
    }
  }

  struct UpcomingLive: Identifiable {
    let record: CD_ChekiRecord
    let dateString: String
    /// 今日起点の日数（0 = 今日）
    let daysUntil: Int

    var id: String { record.objectID.uriRepresentation().absoluteString }
  }

  struct UpcomingDeadline: Identifiable {
    let item: TicketSchedule.CalendarItem
    let urgency: DeadlineUrgency
    /// 今日起点の日数（負なら期限切れ）
    let daysUntil: Int

    var id: String { item.id }
  }

  /// 「あとN日」表示。`daysUntil` は今日起点。
  static func relativeDayLabel(daysUntil: Int) -> String {
    switch daysUntil {
    case ..<0: return "期限切れ"
    case 0: return "今日"
    case 1: return "明日"
    default: return "あと\(daysUntil)日"
    }
  }

  /// `dateString`（yyyy-MM-dd）と `today` の日差。壊れた日付は nil。
  static func dayOffset(dateString: String, from today: Date) -> Int? {
    guard let date = DateFormatting.date(from: dateString) else { return nil }
    let cal = DateFormatting.utcCalendar
    let startToday = cal.startOfDay(for: today)
    let startDate = cal.startOfDay(for: date)
    return cal.dateComponents([.day], from: startToday, to: startDate).day
  }

  static func urgency(daysUntil: Int) -> DeadlineUrgency {
    switch daysUntil {
    case ..<0: return .overdue
    case 0: return .today
    case 1...3: return .soon
    default: return .upcoming
    }
  }

  /// 今日以降のライブを日付・開演時刻順。`limit` 件まで。
  static func upcomingLives(
    records: [CD_ChekiRecord],
    today: Date,
    limit: Int = 5
  ) -> [UpcomingLive] {
    let dated: [(record: CD_ChekiRecord, dateString: String, days: Int, sort: Date)] = records.compactMap { record in
      guard let dateString = record.date,
            let days = dayOffset(dateString: dateString, from: today),
            days >= 0
      else { return nil }
      let sort = NextLiveCardData.instant(for: record)
        ?? DateFormatting.date(from: dateString)
        ?? today
      return (record, dateString, days, sort)
    }
    return dated
      .sorted { $0.sort < $1.sort }
      .prefix(limit)
      .map { UpcomingLive(record: $0.record, dateString: $0.dateString, daysUntil: $0.days) }
  }

  /// 直近のチケット予定。期限切れは直近 `overdueGraceDays` 日まで残し、
  /// 未来は `horizonDays` 日先まで。時刻順。
  static func upcomingDeadlines(
    records: [CD_ChekiRecord],
    today: Date,
    horizonDays: Int = 14,
    overdueGraceDays: Int = 7,
    limit: Int = 8
  ) -> [UpcomingDeadline] {
    let items = TicketSchedule.itemsByDate(records: records).values.flatMap { $0 }
    let filtered: [UpcomingDeadline] = items.compactMap { item in
      guard let days = dayOffset(dateString: item.entry.dateString, from: today) else { return nil }
      if days < -overdueGraceDays { return nil }
      if days > horizonDays { return nil }
      return UpcomingDeadline(item: item, urgency: urgency(daysUntil: days), daysUntil: days)
    }
    return filtered
      .sorted { $0.item.entry.instant < $1.item.entry.instant }
      .prefix(limit)
      .map { $0 }
  }

  /// その日の予定のうち最も高い緊急度（グリッド印の色用）。予定が無ければ nil。
  static func maxUrgency(
    on dateString: String,
    scheduleItemsByDate: [String: [TicketSchedule.CalendarItem]],
    today: Date
  ) -> DeadlineUrgency? {
    guard let items = scheduleItemsByDate[dateString], !items.isEmpty else { return nil }
    guard let days = dayOffset(dateString: dateString, from: today) else { return .upcoming }
    return urgency(daysUntil: days)
  }
}
