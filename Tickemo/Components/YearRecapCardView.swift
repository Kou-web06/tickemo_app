import SwiftUI

/// Home / Report に置く「2026年を振り返ろう」セクションカード。
/// `PaywallBannerView` と同じく呼び出し側が表示条件を判定する（ここでは
/// 期間・dismiss・データ有無を見ない）。見た目は推し活の年末イベント向けに
/// Tickemo アクセント紫のグラデーション。
struct YearRecapCardView: View {
  let snapshot: YearRecapSnapshot

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("YEAR RECAP")
        .font(appFont.bold(15))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 10)

      cardBody
    }
  }

  private var cardBody: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        Text("\(snapshot.year)")
          .font(appFont.bold(12))
          .tracking(1.2)
          .foregroundStyle(Color.white.opacity(0.72))

        Text("\(snapshot.year)年を振り返ろう")
          .font(appFont.bold(18))
          .foregroundStyle(.white)
          .padding(.top, 6)
          .lineLimit(2)
          .minimumScaleFactor(0.85)

        Text(
          YearRecapData.teaserText(
            for: snapshot,
            artistDisplayName: snapshot.topArtist.map {
              ArtistNicknameStore.shared.displayName(for: $0.name)
            }
          )
        )
          .font(appFont.regular(12))
          .foregroundStyle(Color.white.opacity(0.82))
          .padding(.top, 6)
          .lineLimit(1)

        HStack(spacing: 6) {
          Text("思い出を見る")
            .font(appFont.bold(12))
          HugeIconView(icon: HugeIcons.arrowRight01, size: 12)
        }
        .foregroundStyle(Color(hex: "#3c3c3d"))
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white)
        .clipShape(Capsule())
        .padding(.top, 12)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      VStack(spacing: 8) {
        ZStack {
          Circle()
            .fill(Color.white.opacity(0.16))
            .frame(width: 64, height: 64)
          HugeIconView(icon: HugeIcons.starCircle, size: 30)
            .foregroundStyle(.white)
        }

        Text("\(snapshot.summary.totalLives)")
          .font(appFont.bold(22))
          .foregroundStyle(.white)
        Text("LIVES")
          .font(appFont.bold(9))
          .tracking(1)
          .foregroundStyle(Color.white.opacity(0.7))
      }
      .padding(.leading, 8)
    }
    .padding(.leading, 18)
    .padding(.trailing, 16)
    .padding(.vertical, 16)
    .frame(maxWidth: .infinity, minHeight: 132)
    .background(cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 16))
  }

  private var cardBackground: some View {
    LinearGradient(
      colors: [
        Color(hex: "#7B5CFF"),
        Color(hex: "#9A7CF8"),
        Color(hex: "#F07AD8"),
      ],
      startPoint: .topLeading,
      endPoint: .bottomTrailing
    )
  }
}
