import XCTest
@testable import Tickemo

final class TicketScreenshotParseTests: XCTestCase {
  func testNormalizeDateStringAcceptsCommonFormats() {
    XCTAssertEqual(TicketScreenshotParse.normalizeDateString("2026 04.18 (土)"), "2026-04-18")
    XCTAssertEqual(TicketScreenshotParse.normalizeDateString("2026年12月3日"), "2026-12-03")
    XCTAssertEqual(TicketScreenshotParse.normalizeDateString("2026-04-18"), "2026-04-18")
  }

  func testNormalizeTimeStringPadsHour() {
    XCTAssertEqual(TicketScreenshotParse.normalizeTimeString("9:05"), "09:05")
    XCTAssertEqual(TicketScreenshotParse.normalizeTimeString("開場 16:30"), "16:30")
  }

  func testDraftTrimsAndNormalizes() {
    let draft = TicketScreenshotParse.draft(
      artistName: "  Mrs. GREEN APPLE ",
      liveName: "ZENJIN MITO TO IM/MUTABLE",
      dateString: "2026 04.18 (土)",
      openTime: "16:30",
      startTime: "18:30",
      venue: " MUFGスタジアム ",
      seat: " E2ゲート 339ブロック "
    )
    XCTAssertEqual(draft.artistName, "Mrs. GREEN APPLE")
    XCTAssertEqual(draft.dateString, "2026-04-18")
    XCTAssertEqual(draft.venue, "MUFGスタジアム")
    XCTAssertTrue(draft.hasAnyField)
  }

  func testEmptyDraftHasNoFields() {
    XCTAssertFalse(TicketScreenshotDraft().hasAnyField)
  }
}
