import XCTest
import CoreData
@testable import Tickemo

final class YearRecapDataTests: XCTestCase {
  private var persistence: PersistenceController!
  private var context: NSManagedObjectContext!

  override func setUp() {
    super.setUp()
    persistence = PersistenceController(inMemory: true)
    context = persistence.container.viewContext
  }

  @discardableResult
  private func makeRecord(
    artist: String,
    date: String,
    liveName: String = "Test Live",
    venue: String? = "Zepp",
    ticketPrice: Double = 0
  ) -> CD_ChekiRecord {
    let record = CD_ChekiRecord(context: context)
    record.id = UUID()
    record.artist = artist
    record.date = date
    record.venue = venue
    record.ticketPrice = ticketPrice
    record.liveName = liveName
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

  // MARK: - Snapshot

  func testSnapshotNilWhenNoAttendedRecordsInYear() {
    let records = [
      makeRecord(artist: "A", date: "2025-06-01"),
      makeRecord(artist: "B", date: "2027-01-01"),
    ]
    XCTAssertNil(YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10")))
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

    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))

    XCTAssertEqual(snapshot?.summary.totalLives, 3)
    XCTAssertEqual(snapshot?.summary.totalArtists, 2)
    XCTAssertEqual(snapshot?.topArtist?.name, "Alpha")
    XCTAssertEqual(snapshot?.topArtist?.count, 2)
    XCTAssertEqual(snapshot?.topVenue?.name, "Tokyo Dome")
    XCTAssertEqual(snapshot?.busiestMonth?.id, 7)
    XCTAssertEqual(snapshot?.busiestMonth?.count, 2)
    XCTAssertEqual(snapshot?.monthlyBuckets.count, 12)
    XCTAssertEqual(snapshot?.totalSpending, 23000)
  }

  func testFirstAndLastLiveAreChronological() {
    let records = [
      makeRecord(artist: "B", date: "2026-08-20", liveName: "Summer"),
      makeRecord(artist: "A", date: "2026-01-05", liveName: "New Year"),
      makeRecord(artist: "C", date: "2026-11-30", liveName: "Final"),
    ]
    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))

    XCTAssertEqual(snapshot?.firstLive?.liveName, "New Year")
    XCTAssertEqual(snapshot?.lastLive?.liveName, "Final")
    XCTAssertEqual(snapshot?.featuredRecords.map(\.liveName), ["Final", "Summer"])
  }

  func testArtistsOrderedByShowCount() {
    let records = [
      makeRecord(artist: "Beta", date: "2026-02-01"),
      makeRecord(artist: "Alpha", date: "2026-03-01"),
      makeRecord(artist: "Alpha", date: "2026-04-01"),
    ]
    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))
    XCTAssertEqual(snapshot?.artists.map(\.name), ["Alpha", "Beta"])
  }

  func testVenuesOrderedByCountWithSavedCoordinate() {
    let records = [
      makeRecord(artist: "A", date: "2026-03-01", venue: "Tokyo Dome"),
      makeRecord(artist: "A", date: "2026-04-01", venue: "Tokyo Dome"),
      makeRecord(artist: "B", date: "2026-05-01", venue: "Budokan"),
    ]
    records[1].venueLatitude = NSNumber(value: 35.7056)
    records[1].venueLongitude = NSNumber(value: 139.7519)

    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))

    XCTAssertEqual(snapshot?.venues.map(\.name), ["Tokyo Dome", "Budokan"])
    XCTAssertEqual(snapshot?.venues.first?.count, 2)
    XCTAssertEqual(snapshot?.venues.first?.latitude, 35.7056)
    XCTAssertNil(snapshot?.venues.last?.latitude)
    XCTAssertEqual(snapshot?.venues.first?.name, snapshot?.topVenue?.name)
  }

  // MARK: - Top song catalog id

  private func addSong(_ name: String, songId: String?, to record: CD_ChekiRecord, order: Int32 = 0) {
    let item = CD_SetlistItem(context: context)
    item.id = UUID()
    item.kind = "song"
    item.songId = songId
    item.songName = name
    item.orderIndex = order
    item.record = record
  }

  func testTopSongCatalogIdWhenSongHasCatalogId() {
    let record = makeRecord(artist: "A", date: "2026-05-01")
    addSong("Song", songId: "123", to: record)
    let snapshot = YearRecapData.snapshot(records: [record], year: 2026, now: date("2026-12-10"))
    XCTAssertEqual(snapshot?.topSongCatalogId, "123")
  }

  func testTopSongCatalogIdNilForManuallyTypedSong() {
    let record = makeRecord(artist: "A", date: "2026-05-01")
    addSong("Song", songId: nil, to: record)
    let snapshot = YearRecapData.snapshot(records: [record], year: 2026, now: date("2026-12-10"))
    XCTAssertNotNil(snapshot?.topSong)
    XCTAssertNil(snapshot?.topSongCatalogId)
  }

  func testLastLiveNilWhenOnlyOneLive() {
    let records = [makeRecord(artist: "A", date: "2026-05-01")]
    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))
    XCTAssertNotNil(snapshot?.firstLive)
    XCTAssertNil(snapshot?.lastLive)
  }

  // MARK: - Card visibility

  func testCardSnapshotRequiresCampaignWindowAndData() {
    let records = [makeRecord(artist: "A", date: "2026-05-01")]

    XCTAssertNotNil(YearRecapData.cardSnapshot(records: records, now: date("2026-12-10"), year: 2026))
    XCTAssertNil(YearRecapData.cardSnapshot(records: records, now: date("2026-06-01"), year: 2026))
    XCTAssertNil(YearRecapData.cardSnapshot(records: [], now: date("2026-12-10"), year: 2026))
  }

  // MARK: - Pages

  func testPagesSkipSectionsWithoutData() {
    // セトリなし・出費0 → TOP SONG と出費ページは出ない
    let records = [makeRecord(artist: "A", date: "2026-05-01", ticketPrice: 0)]
    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))!

    let pages = YearRecapData.pages(for: snapshot)
    XCTAssertEqual(pages.first, .intro)
    XCTAssertEqual(pages.last, .summary)
    XCTAssertFalse(pages.contains(.topSong))
    XCTAssertFalse(pages.contains(.spending))
    XCTAssertTrue(pages.contains(.topArtist))
  }

  func testPagesIncludeSpendingWhenPositive() {
    let records = [makeRecord(artist: "A", date: "2026-05-01", ticketPrice: 8800)]
    let snapshot = YearRecapData.snapshot(records: records, year: 2026, now: date("2026-12-10"))!
    XCTAssertTrue(YearRecapData.pages(for: snapshot).contains(.spending))
  }

  // MARK: - Copy helpers

  func testTitleTiers() {
    XCTAssertEqual(YearRecapData.title(forLiveCount: 1), "はじめの一歩")
    XCTAssertEqual(YearRecapData.title(forLiveCount: 5), "推しに会いに行く人")
    XCTAssertEqual(YearRecapData.title(forLiveCount: 10), "全力の推し活勢")
    XCTAssertEqual(YearRecapData.title(forLiveCount: 20), "現場の常連")
    XCTAssertEqual(YearRecapData.title(forLiveCount: 40), "ライブが生活の一部")
  }

  func testShortDateText() {
    XCTAssertEqual(YearRecapData.shortDateText("2026-03-14"), "3.14")
    XCTAssertEqual(YearRecapData.shortDateText(nil), "-")
  }

  func testJapaneseMonthName() {
    XCTAssertEqual(YearRecapData.japaneseMonthName(for: MonthlyBucket(id: 12, label: "Dec", count: 3)), "12月")
  }
}
