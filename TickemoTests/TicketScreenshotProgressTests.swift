import XCTest
@testable import Tickemo

final class TicketScreenshotProgressTests: XCTestCase {
  func testInitialStartsWithTextActive() {
    let items = TicketScreenshotProgressItem.initialItems()
    XCTAssertEqual(items.first?.step, .text)
    XCTAssertEqual(items.first?.status, .active)
    XCTAssertTrue(items.dropFirst().allSatisfy { $0.status == .pending })
  }

  func testAfterTextRecognizedActivatesArtist() {
    let items = TicketScreenshotProgressItem.afterTextRecognized(
      TicketScreenshotProgressItem.initialItems()
    )
    XCTAssertEqual(items.first { $0.step == .text }?.status, .done)
    XCTAssertEqual(items.first { $0.step == .artist }?.status, .active)
  }

  func testApplyingPartialMarksFieldsAndAdvancesActive() {
    var items = TicketScreenshotProgressItem.afterTextRecognized(
      TicketScreenshotProgressItem.initialItems()
    )
    items = TicketScreenshotProgress.applyingPartial(
      items,
      artistName: "Mrs. GREEN APPLE",
      liveName: nil,
      dateString: nil,
      openTime: nil,
      startTime: nil,
      venue: nil,
      seat: nil
    )
    XCTAssertEqual(items.first { $0.step == .artist }?.status, .done)
    XCTAssertEqual(items.first { $0.step == .artist }?.detail, "Mrs. GREEN APPLE")
    XCTAssertEqual(items.first { $0.step == .liveName }?.status, .active)

    items = TicketScreenshotProgress.applyingPartial(
      items,
      artistName: "Mrs. GREEN APPLE",
      liveName: "ZENJIN",
      dateString: "2026-04-18",
      openTime: "16:30",
      startTime: "18:30",
      venue: "国立競技場",
      seat: "339ブロック"
    )
    XCTAssertTrue(items.filter { $0.step != .text }.allSatisfy { $0.status == .done })
    XCTAssertEqual(items.first { $0.step == .time }?.detail, "16:30 / 18:30")
  }
}
