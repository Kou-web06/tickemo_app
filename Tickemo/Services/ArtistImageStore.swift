import Foundation
import Observation

/// アーティスト公式写真 URL の単一の情報源。
///
/// Collection / Report / アーティスト詳細 / ライブ詳細の `#artist` など、
/// 画面ごとに保存 URL・年フィルター・その場の MusicKit 検索が食い違うと
/// 旧アー写と新アー写が混ざる。ここだけを最新にして、表示は必ず
/// `imageUrl(for:)` から読む。
///
/// - キーは `ArtistNicknames.key`（trim + lowercased）でグルーピングと揃える
/// - 値は 800px に解決済みの URL（DominantColorCache / 詳細ヒーローと同じ）
/// - MusicKit で揃えた結果はセッション内メモリのみ（レコードへは書かない）
@Observable
@MainActor
final class ArtistImageStore {
  static let shared = ArtistImageStore()

  private(set) var urls: [String: String] = [:]

  @ObservationIgnored private var refreshedKeys: Set<String> = []
  @ObservationIgnored private var inFlightKeys: Set<String> = []

  func imageUrl(for artistName: String) -> String? {
    guard let key = ArtistNicknames.key(for: artistName) else { return nil }
    return urls[key]
  }

  /// 記録に保存されている写真から初期値を入れる。
  /// すでに MusicKit で更新済みのキーは上書きしない（古い保存 URL で戻さない）。
  func seed(from records: [CD_ChekiRecord]) {
    let preferred = ArtistGrouping.preferredImageUrls(in: records)
    for (rawKey, url) in preferred {
      guard let key = ArtistNicknames.key(for: rawKey) else { continue }
      if refreshedKeys.contains(key) { continue }
      if urls[key] != url {
        urls[key] = url
      }
    }
  }

  /// 指定名を MusicKit の今のカタログ写真で更新する。スポーツ名は呼び出し側で除く。
  /// 同じキーはセッション中1回だけ引き直す（SearchCache と合わせて負荷を抑える）。
  func refresh(names: [String], using service: AppleMusicService = AppleMusicService()) async {
    for name in names {
      guard let key = ArtistNicknames.key(for: name) else { continue }
      if refreshedKeys.contains(key) || inFlightKeys.contains(key) { continue }
      inFlightKeys.insert(key)
      defer { inFlightKeys.remove(key) }

      if let url = await service.bestMatchArtistImageUrl(for: name) {
        let resolved = AppleMusicService.resolvedArtworkURL(url, size: 800)
        urls[key] = resolved
        DominantColorCache.shared.prewarm(urlString: resolved, mode: .dominant)
      }
      refreshedKeys.insert(key)
    }
  }

  /// テスト用。本番画面は `seed` / `refresh` 経由。
  func setImageUrl(_ url: String?, for artistName: String) {
    guard let key = ArtistNicknames.key(for: artistName) else { return }
    if let url, !url.isEmpty {
      urls[key] = AppleMusicService.resolvedArtworkURL(url, size: 800)
      refreshedKeys.insert(key)
    } else {
      urls.removeValue(forKey: key)
      refreshedKeys.remove(key)
    }
  }

  /// テスト用に状態を空に戻す。
  func resetForTesting() {
    urls = [:]
    refreshedKeys = []
    inFlightKeys = []
  }
}
