import XCTest
import CoreData
@testable import Tickemo

final class YearRecapDataTests: XCTestCase {
  private var persistence: PersistenceController!
  private var context: NSManagedObjectContext!
  private var defaults: UserDefaults!
  private let defaultsSuite = "YearRecapDataTests.\(UUID().uuidString)"

  override func setUp() {
    super.setUp()
    persistence = PersistenceController(inMemory: true)
    context = persistence.container.viewContext
    defaults = UserDefaults(suiteName: defaultsSuite)
    defaults.removePersistentDomain(forName: defaultsSuite)
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: defaultsSuite)
    defaults = nil
    super.tearDown()
  }

  @discardableResult
  private func makeRecord(
    artist: String,
    date: String,
    venue: String? = "Zepp",
    ticketPrice: Double = 0
  ) -> CD_ChekiRecord {
    let record = CD_ChekiRecord(context: context)
    record.id = UUID()
    record.artist = artist
    record.date = date
    record.venue = venue
    record.ticketPrice = ticketPrice
    record.liveName = "Test Live"
    return record
  }

  private func date(_ string: String) -> Date {
    DateFormatting.date(from: string)!
  }

  // MARK: - Campaign window

  func testCampaignVisibleInDecemberOfCampaignYear() {
    XCTAssertTrue(YearRecapData.isCampaignVisible(now: date("2026-12-10"), year: 2026))
  }

  func testCampaignVisibleInJanuaryAndFebruaryAfterCampaignYear() {
    XCTAssertTrue(YearRecapData.isCampaignVisible(now: date("2027-01-15"), year: 2026))
    XCTAssertTrue(YearRecapData.isCampaignVisible(now: date("2027-02-28"), year: 2026))
  }

  func testCampaignHiddenOutsideWindow() {
    XCTAssertFalse(YearRecapData.isCampaignVisible(now: date("2026-11-30"), year: 2026))
    XCTAssertFalse(YearRecapData.isCampaignVisible(now: date("2027-03-01"), year: 2026))
    XCTAssertFalse(YearRecapData.isCampaignVisible(now: date("2025-12-10"), year: 2026))
  }

  // MARK: - Snapshot / visibility

  func testSnapshotNilWhenNoAttendedRecordsInYear() {
    let records = [
      makeRecord(artist: "A", date: "2025-06-01"),
      makeRecord(artist: "B", date: "2027-01-01"),
    ]
    try? context.save()

    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))
    XCTAssertNil(snapshot)
  }

  func testSnapshotUsesOnlyCampaignYearAttendedLives() {
    let records = [
      makeRecord(artist: "Alpha", date: "2026-03-01", venue: "Tokyo Dome", ticketPrice: 10000),
      makeRecord(artist: "Alpha", date: "2026-07-01", venue: "Tokyo Dome", ticketPrice: 8000),
      makeRecord(artist: "Beta", date: "2026-07-15", venue: "Budokan", ticketPrice: 5000),
      makeRecord(artist: "Gamma", date: "2025-12-01", venue: "Other", ticketPrice: 999),
      // 未来のチケットは attended から除外される
      makeRecord(artist: "Future", date: "2026-12-31", venue: "Later", ticketPrice: 1),
    ]
    try? context.save()

    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))

    XCTAssertEqual(snapshot?.summary.totalLives, 3)
    XCTAssertEqual(snapshot?.summary.totalArtists, 2)
    XCTAssertEqual(snapshot?.topArtist?.name, "Alpha")
    XCTAssertEqual(snapshot?.topArtist?.count, 2)
    XCTAssertEqual(snapshot?.topVenue?.name, "Tokyo Dome")
    XCTAssertEqual(snapshot?.busiestMonth?.id, 7)
    XCTAssertEqual(snapshot?.busiestMonth?.count, 2)
    XCTAssertEqual(snapshot?.totalSpending, 23000)
  }

  func testShouldShowCardRequiresWindowDataAndNotDismissed() {
    let records = [makeRecord(artist: "A", date: "2026-05-01")]
    try? context.save()

    XCTAssertTrue(
      YearRecapData.shouldShowCard(
        records: records,
        now: date("2026-12-10"),
        year: 2026,
        dismissed: false,
        defaults: defaults
      )
    )
    XCTAssertFalse(
      YearRecapData.shouldShowCard(
        records: records,
        now: date("2026-12-10"),
        year: 2026,
        dismissed: true,
        defaults: defaults
      )
    )
    XCTAssertFalse(
      YearRecapData.shouldShowCard(
        records: records,
        now: date("2026-06-01"),
        year: 2026,
        dismissed: false,
        defaults: defaults
      )
    )
  }

  func testDismissPersistence() {
    XCTAssertFalse(YearRecapData.isDismissed(year: 2026, defaults: defaults))
    YearRecapData.setDismissed(true, year: 2026, defaults: defaults)
    XCTAssertTrue(YearRecapData.isDismissed(year: 2026, defaults: defaults))
    YearRecapData.setDismissed(false, year: 2026, defaults: defaults)
    XCTAssertFalse(YearRecapData.isDismissed(year: 2026, defaults: defaults))
  }

  func testTeaserTextIncludesLivesAndArtist() {
    let summary = StatisticsSummary(totalLives: 12, totalArtists: 3, totalVenues: 4)
    let artist = RankedArtist(id: "a", rank: 1, name: "Mrs. GREEN APPLE", count: 5, artistImageUrl: nil)
    let snapshot = YearRecapSnapshot(
      year: 2026,
      summary: summary,
      topArtist: artist,
      topVenue: nil,
      topSong: nil,
      busiestMonth: nil,
      totalSpending: 0
    )
    XCTAssertEqual(
      YearRecapData.teaserText(for: snapshot, artistDisplayName: "ミセス"),
      "12 lives · ミセス"
    )
  }

  func testJapaneseMonthName() {
    let bucket = MonthlyBucket(id: 12, label: "Dec", count: 3)
    XCTAssertEqual(YearRecapData.japaneseMonthName(for: bucket), "12月")
  }
}
