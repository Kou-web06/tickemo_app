import Foundation

/// チケットの基本情報（新規追加シートと「基本情報」の編集）の保存可否。
/// 必須はアーティストとライブ名だけ（日付は DatePicker なので常に値がある）。
/// 会場は RN の LiveEditScreen.tsx では必須だったが、「あとから足す」項目に
/// 移したのでここでは見ない — 足すときは項目の編集画面で必須にしている。
///
/// アーティストは `sports` だけ自由入力の名前でよく（既存のスポーツ記録の
/// 編集用。新規の選択肢からは外してある）、それ以外は名前の入っている行が
/// 1つ以上あり、その全員が imageUrl を持つ（＝Apple Music の候補から選んだ）
/// こと。空のまま残った追加行は無視する — RN の `.every()` が空行まで
/// 見ていたのは見落としと判断して直している。
///
/// 例外として、編集前から記録に入っている名前（`isAlreadySaved`）は写真が
/// 無くても通す。Apple Music で見つからなかった古い記録で、ライブ名や日付
/// だけ直したいのにアーティストを選び直させられるのを避けるため（RN では
/// 一画面の編集で同じく止まっていた）。
enum RecordFormValidation {
  struct ArtistInput {
    let name: String
    let imageUrl: String?
    let isAlreadySaved: Bool

    init(name: String, imageUrl: String? = nil, isAlreadySaved: Bool = false) {
      self.name = name
      self.imageUrl = imageUrl
      self.isAlreadySaved = isAlreadySaved
    }
  }

  enum Field: Equatable {
    case artist
    case liveName

    var label: String {
      switch self {
      case .artist: "アーティスト"
      case .liveName: "ライブ名"
      }
    }
  }

  /// 足りない項目を画面の並び順（アーティスト → ライブ名）で返す。
  static func missingFields(liveName: String, liveType: LiveType, artistEntries: [ArtistInput]) -> [Field] {
    var missing: [Field] = []
    if !isArtistFulfilled(liveType: liveType, artistEntries: artistEntries) {
      missing.append(.artist)
    }
    if liveName.trimmingCharacters(in: .whitespaces).isEmpty {
      missing.append(.liveName)
    }
    return missing
  }

  static func isValid(liveName: String, liveType: LiveType, artistEntries: [ArtistInput]) -> Bool {
    missingFields(liveName: liveName, liveType: liveType, artistEntries: artistEntries).isEmpty
  }

  static func isArtistFulfilled(liveType: LiveType, artistEntries: [ArtistInput]) -> Bool {
    if liveType == .sports {
      let name = artistEntries.first?.name.trimmingCharacters(in: .whitespaces) ?? ""
      return !name.isEmpty
    }
    let named = artistEntries.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
    guard !named.isEmpty else { return false }
    return named.allSatisfy { $0.isAlreadySaved || !($0.imageUrl ?? "").isEmpty }
  }

  /// 「保存するには〜を入力してください」の案内文。足りない項目が無ければ nil。
  static func missingMessage(_ missing: [Field]) -> String? {
    guard !missing.isEmpty else { return nil }
    let names = missing.map { "「\($0.label)」" }.joined()
    return "保存するには\(names)を入力してください"
  }
}
