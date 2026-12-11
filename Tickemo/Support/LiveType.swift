import Foundation

/// Ports the 6-key live-type taxonomy from `utils/liveType.ts`
/// (`LIVE_TYPE_KEYS`/`LIVE_TYPE_ICON_MAP`). `CD_ChekiRecord.liveType` stores
/// the raw key string; this enum is a display-layer convenience only.
enum LiveType: String, CaseIterable, Identifiable {
  case oneMan = "one-man"
  case twoMan = "two-man"
  case festival
  case fcOnly = "fc-only"
  case streaming
  case sports

  var id: String { rawValue }

  var label: String {
    switch self {
    case .oneMan: "ワンマン"
    case .twoMan: "対バン"
    case .festival: "フェス"
    case .fcOnly: "FC限定"
    case .streaming: "配信"
    case .sports: "スポーツ観戦"
    }
  }

  /// Images.xcassets 内の SVG アイコン名（テンプレートレンダリングで着色する）
  var imageName: String {
    switch self {
    case .oneMan: "one-man"
    case .twoMan: "two-man"
    case .festival: "festival"
    case .fcOnly: "fc"
    case .streaming: "streaming"
    case .sports: "Baseball"
    }
  }

  static func normalized(_ raw: String?) -> LiveType {
    guard let raw else { return .oneMan }
    return LiveType(rawValue: raw) ?? .oneMan
  }

  /// 種類の選択肢。スポーツ観戦は新規には選べないようにしたが、既存の
  /// スポーツ記録を編集するときは、その記録の種類として残しておく
  /// （外すと編集のたびにワンマン扱いへ変わり、チーム名で保存できなくなる）。
  static func selectableCases(current: LiveType?) -> [LiveType] {
    allCases.filter { $0 != .sports || current == .sports }
  }

  var isMultiArtist: Bool { self == .twoMan || self == .festival }
}
