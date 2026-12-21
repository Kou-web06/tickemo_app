import XCTest
import CoreData
@testable import Tickemo

final class CalendarAgendaTests: XCTestCase {
  private var persistence: PersistenceController!
  private var context: NSManagedObjectContext!

  override func setUp() {
    super.setUp()
    persistence = PersistenceController(inMemory: true)
    context = persistence.container.viewContext
  }

  private var today: Date {
    DateFormatting.date(from: "2026-06-15")!
  }

  private func makeLive(date: String, liveName: String = "Live", startTime: String? = nil) -> CD_ChekiRecord {
    let record = CD_ChekiRecord(context: context)
    record.id = UUID()
    record.date = date
    record.liveName = liveName
    record.startTime = startTime
    record.endTime = startTime
    return record
  }

  private func makeWithSchedule(
    liveName: String,
    payment: String? = nil,
    apply: String? = nil,
    seat: String? = nil
  ) -> CD_ChekiRecord {
    let record = makeLive(date: "2026-12-24", liveName: liveName)
    record.paymentDueAt = payment
    record.ticketApplyAt = apply
    record.seatAnnounceAt = seat
    return record
  }

  func testRelativeDayLabel() {
    XCTAssertEqual(CalendarAgenda.relativeDayLabel(daysUntil: -2), "期限切れ")
    XCTAssertEqual(CalendarAgenda.relativeDayLabel(daysUntil: 0), "今日")
    XCTAssertEqual(CalendarAgenda.relativeDayLabel(daysUntil: 1), "明日")
    XCTAssertEqual(CalendarAgenda.relativeDayLabel(daysUntil: 5), "あと5日")
  }

  func testUrgencyBuckets() {
    XCTAssertEqual(CalendarAgenda.urgency(daysUntil: -1), .overdue)
    XCTAssertEqual(CalendarAgenda.urgency(daysUntil: 0), .today)
    XCTAssertEqual(CalendarAgenda.urgency(daysUntil: 3), .soon)
    XCTAssertEqual(CalendarAgenda.urgency(daysUntil: 4), .upcoming)
  }

  func testUpcomingLivesSkipsPastAndSortsByInstant() {
    let past = makeLive(date: "2026-06-14", liveName: "Past")
    let later = makeLive(date: "2026-06-20", liveName: "Later", startTime: "18:00")
    let sooner = makeLive(date: "2026-06-16", liveName: "Sooner", startTime: "19:00")
    let todayLive = makeLive(date: "2026-06-15", liveName: "Today", startTime: "12:00")
    try? context.save()

    let lives = CalendarAgenda.upcomingLives(
      records: [past, later, sooner, todayLive],
      today: today,
      limit: 5
    )

    XCTAssertEqual(lives.map(\.record.liveName), ["Today", "Sooner", "Later"])
    XCTAssertEqual(lives.map(\.daysUntil), [0, 1, 5])
  }

  func testUpcomingLivesRespectsLimit() {
    let records = (0..<6).map { makeLive(date: String(format: "2026-06-%02d", 16 + $0), liveName: "\($0)") }
    try? context.save()

    let lives = CalendarAgenda.upcomingLives(records: records, today: today, limit: 3)
    XCTAssertEqual(lives.count, 3)
  }

  func testUpcomingDeadlinesFiltersHorizonAndOverdueGrace() {
    let overdueRecent = makeWithSchedule(liveName: "RecentDue", payment: "2026-06-10 23:59")
    let overdueOld = makeWithSchedule(liveName: "OldDue", payment: "2026-05-01 23:59")
    let soon = makeWithSchedule(liveName: "Soon", apply: "2026-06-17 10:00")
    let far = makeWithSchedule(liveName: "Far", seat: "2026-07-20 12:00")
    try? context.save()

    let deadlines = CalendarAgenda.upcomingDeadlines(
      records: [overdueRecent, overdueOld, soon, far],
      today: today,
      horizonDays: 14,
      overdueGraceDays: 7,
      limit: 8
    )

    XCTAssertEqual(Set(deadlines.map(\.item.record.liveName)), ["RecentDue", "Soon"])
    XCTAssertEqual(deadlines.first { $0.item.record.liveName == "RecentDue" }?.urgency, .overdue)
    XCTAssertEqual(deadlines.first { $0.item.record.liveName == "Soon" }?.urgency, .soon)
  }

  func testMaxUrgencyForDay() {
    let record = makeWithSchedule(liveName: "A", payment: "2026-06-15 23:59")
    try? context.save()
    let map = TicketSchedule.itemsByDate(records: [record])

    XCTAssertEqual(
      CalendarAgenda.maxUrgency(on: "2026-06-15", scheduleItemsByDate: map, today: today),
      .today
    )
    XCTAssertNil(
      CalendarAgenda.maxUrgency(on: "2026-06-16", scheduleItemsByDate: map, today: today)
    )
  }
}
