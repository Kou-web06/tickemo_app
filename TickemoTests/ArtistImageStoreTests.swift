import XCTest
import CoreData
@testable import Tickemo

@MainActor
final class ArtistImageStoreTests: XCTestCase {
  private var persistence: PersistenceController!
  private var context: NSManagedObjectContext!
  private var store: ArtistImageStore!

  override func setUp() {
    super.setUp()
    persistence = PersistenceController(inMemory: true)
    context = persistence.container.viewContext
    store = ArtistImageStore()
  }

  private func makeRecord(artist: String, imageUrl: String?, date: String) -> CD_ChekiRecord {
    let record = CD_ChekiRecord(context: context)
    record.id = UUID()
    record.artist = artist
    record.artistImageUrl = imageUrl
    record.date = date
    record.liveName = "Live"
    return record
  }

  func testSeedUsesLatestStoredPhoto() {
    let older = makeRecord(artist: "Artist", imageUrl: "old-url", date: "2020-01-01")
    let newer = makeRecord(artist: "Artist", imageUrl: "new-url", date: "2025-01-01")
    try? context.save()

    store.seed(from: [older, newer])

    XCTAssertEqual(store.imageUrl(for: "Artist"), "new-url")
    XCTAssertEqual(store.imageUrl(for: " artist "), "new-url")
  }

  func testSeedDoesNotOverwriteMusicKitRefresh() {
    store.setImageUrl("catalog-url", for: "Artist")
    let older = makeRecord(artist: "Artist", imageUrl: "old-url", date: "2020-01-01")
    try? context.save()

    store.seed(from: [older])

    XCTAssertEqual(store.imageUrl(for: "Artist"), "catalog-url")
  }

  func testSetImageUrlResolvesTemplateSize() {
    store.setImageUrl("https://example.com/{w}x{h}bb.jpg", for: "Artist")
    XCTAssertEqual(store.imageUrl(for: "Artist"), "https://example.com/800x800bb.jpg")
  }
}
