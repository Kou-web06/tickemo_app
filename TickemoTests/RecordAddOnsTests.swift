import XCTest
import CoreData
@testable import Tickemo

final class RecordAddOnsTests: XCTestCase {
  private var persistence: PersistenceController!
  private var context: NSManagedObjectContext!

  override func setUp() {
    super.setUp()
    persistence = PersistenceController(inMemory: true)
    context = persistence.container.viewContext
  }

  private func makeRecord(liveType: LiveType = .oneMan, artists: [String] = ["Artist"]) -> CD_ChekiRecord {
    let record = CD_ChekiRecord(context: context)
    record.id = UUID()
    record.liveName = "Live"
    record.date = "2026-08-15"
    record.liveType = liveType.rawValue
    record.artists = NSArray(array: artists)
    record.artist = artists.first
    return record
  }

  // MARK: - Addable items

  func testNewRecordCanAddEveryItemInUpcomingOrder() {
    let record = makeRecord()
    XCTAssertEqual(
      RecordAddOnItem.addable(for: record, isPast: false),
      [.venue, .time, .seat, .ticketPrice, .ticketSchedule, .qrCode, .photos, .setlist, .memo]
    )
  }

  func testPastLivePutsMemoriesFirst() {
    let record = makeRecord()
    XCTAssertEqual(
      Array(RecordAddOnItem.addable(for: record, isPast: true).prefix(3)),
      [.setlist, .photos, .memo]
    )
  }

  func testFilledItemsAreNotOfferedAgain() {
    let record = makeRecord()
    record.venue = "Zepp Haneda"
    record.endTime = "18:00"
    record.memo = "最高だった"
    let addable = RecordAddOnItem.addable(for: record, isPast: true)
    XCTAssertFalse(addable.contains(.venue))
    XCTAssertFalse(addable.contains(.time))
    XCTAssertFalse(addable.contains(.memo))
    XCTAssertTrue(addable.contains(.seat))
  }

  func testBlankStringsCountAsNotFilled() {
    let record = makeRecord()
    record.venue = ""
    record.seat = "   "
    record.memo = "\n"
    XCTAssertFalse(RecordAddOnItem.venue.isFilled(in: record))
    XCTAssertFalse(RecordAddOnItem.seat.isFilled(in: record))
    XCTAssertFalse(RecordAddOnItem.memo.isFilled(in: record))
  }

  func testSportsRecordsHaveNoSetlistItem() {
    let record = makeRecord(liveType: .sports)
    XCTAssertFalse(RecordAddOnItem.addable(for: record, isPast: true).contains(.setlist))
  }

  func testTimeSummaryShowsOnlyTheTimesThatWereEntered() {
    let record = makeRecord()
    record.endTime = "18:30"
    XCTAssertEqual(RecordAddOnItem.time.summary(in: record), "開演 18:30")
    record.startTime = "17:30"
    XCTAssertEqual(RecordAddOnItem.time.summary(in: record), "開場 17:30 / 開演 18:30")
  }

  // MARK: - Ticket price

  func testZeroPriceWithoutTheFlagIsNotEntered() {
    let record = makeRecord()
    XCTAssertFalse(record.isTicketPriceEntered)
    XCTAssertNil(RecordAddOnItem.ticketPrice.summary(in: record))
  }

  func testFreeLiveIsRecordedAsZeroYen() {
    let record = makeRecord()
    record.setTicketPrice(0)
    XCTAssertTrue(record.isTicketPriceEntered)
    XCTAssertEqual(RecordAddOnItem.ticketPrice.summary(in: record), "¥0")
  }

  func testLegacyRecordsWithAPriceCountAsEntered() {
    let record = makeRecord()
    record.ticketPrice = 8800
    XCTAssertTrue(record.isTicketPriceEntered)
    XCTAssertEqual(RecordAddOnItem.ticketPrice.summary(in: record), "¥8,800")
  }

  func testClearingThePriceDropsTheFlag() {
    let record = makeRecord()
    record.setTicketPrice(5000)
    record.setTicketPrice(nil)
    XCTAssertFalse(record.isTicketPriceEntered)
    XCTAssertEqual(record.ticketPrice, 0)
  }

  func testPriceInputAcceptsDigitsOnly() {
    XCTAssertEqual(TicketPriceInput.parse("0"), 0)
    XCTAssertEqual(TicketPriceInput.parse(" 5000 "), 5000)
    XCTAssertNil(TicketPriceInput.parse(""))
    XCTAssertNil(TicketPriceInput.parse("5,000"))
    XCTAssertNil(TicketPriceInput.parse("-1"))
    XCTAssertNil(TicketPriceInput.parse("abc"))
  }

  // MARK: - Live type choices

  func testSportsIsHiddenFromNewRecords() {
    XCTAssertFalse(LiveType.selectableCases(current: nil).contains(.sports))
    XCTAssertFalse(LiveType.selectableCases(current: .oneMan).contains(.sports))
  }

  func testSportsStaysSelectableForExistingSportsRecords() {
    XCTAssertTrue(LiveType.selectableCases(current: .sports).contains(.sports))
  }

  // MARK: - Editing helpers

  func testDefaultLiveDateIsTodayInJapanEvenBeforeUTCMidnight() {
    // 2026-12-10 23:30 UTC = 2026-12-11 08:30 JST
    let now = Date(timeIntervalSince1970: 1_796_945_400)
    XCTAssertEqual(DateFormatting.string(from: RecordEditing.defaultLiveDate(now: now)), "2026-12-11")
  }

  func testSwitchingToASingleArtistTypeKeepsTheFirstNamedArtist() {
    let entries = [
      RecordEditing.ArtistEntry(name: "", imageUrl: nil),
      RecordEditing.ArtistEntry(name: "B", imageUrl: "b"),
      RecordEditing.ArtistEntry(name: "C", imageUrl: "c"),
    ]
    let trimmed = RecordEditing.trimmedArtistEntries(entries, for: .oneMan)
    XCTAssertEqual(trimmed.map(\.name), ["B"])
    XCTAssertEqual(RecordEditing.trimmedArtistEntries(entries, for: .festival).count, 3)
  }

  func testApplyArtistsDropsBlankRowsAndKeepsIndexAlignment() {
    let record = makeRecord()
    RecordEditing.applyArtists(
      [
        RecordEditing.ArtistEntry(name: "A", imageUrl: "a"),
        RecordEditing.ArtistEntry(name: " ", imageUrl: nil),
        RecordEditing.ArtistEntry(name: "B", imageUrl: "b"),
      ],
      liveType: .twoMan,
      to: record
    )
    XCTAssertEqual(record.artistsArray, ["A", "B"])
    XCTAssertEqual(record.artistImageUrlsArray, ["a", "b"])
    XCTAssertEqual(record.artist, "A")
    XCTAssertEqual(record.artistImageUrl, "a")
  }

  // MARK: - Sports-only artist names

  func testSportsOnlyKeysExcludeNamesAlsoSeenAtConcerts() {
    let team = makeRecord(liveType: .sports, artists: ["Giants"])
    let shared = makeRecord(liveType: .sports, artists: ["Anthem Singer"])
    let concert = makeRecord(liveType: .oneMan, artists: ["Anthem Singer"])
    let keys = ArtistGrouping.sportsOnlyKeys(in: [team, shared, concert])
    XCTAssertEqual(keys, ["giants"])

    let tiles = ArtistGrouping.tiles(from: [team, shared, concert])
    XCTAssertEqual(tiles.first { $0.id == "giants" }?.isSportsOnly, true)
    XCTAssertEqual(tiles.first { $0.id == "anthem singer" }?.isSportsOnly, false)
  }
}
