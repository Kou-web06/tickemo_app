import SwiftUI

/// ライブ詳細の `#artist` カード。見た目はレポート画面の ALL ARTISTS
/// （`ArtistArchiveCardView`）をそのまま使い、公式写真は
/// `ArtistImageStore`（Report / Collection / 詳細と共通）から読む。
struct ArtistArchiveBackfillCardView: View {
  let entry: ArtistArchiveEntry
  /// スポーツ観戦名など MusicKit 検索を避けるとき false。
  var allowsMusicKitRefresh: Bool = true

  private let artistImageStore = ArtistImageStore.shared

  private var resolvedEntry: ArtistArchiveEntry {
    let url = artistImageStore.imageUrl(for: entry.name) ?? entry.artistImageUrl
    guard url != entry.artistImageUrl else { return entry }
    return ArtistArchiveEntry(
      id: entry.id,
      name: entry.name,
      lastLiveDateText: entry.lastLiveDateText,
      artistImageUrl: url
    )
  }

  var body: some View {
    ArtistArchiveCardView(entry: resolvedEntry)
      .task(id: entry.name) {
        if let urlString = resolvedEntry.artistImageUrl {
          DominantColorCache.shared.prewarm(urlString: urlString, mode: .dominant)
        }
        guard allowsMusicKitRefresh else { return }
        await artistImageStore.refresh(names: [entry.name])
      }
  }
}
