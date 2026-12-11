import SwiftUI
import UIKit

/// 振り返りの最後に書き出す縦長（ストーリーズサイズ 1080x1920）のシェア画像。
/// `ImageRenderer` は `AsyncImage` を描けないため、画像は事前に読み込んだ `UIImage` で受け取る。
/// 出費は個人的な数字なので載せない。
struct YearRecapShareCardView: View {
  static let canvasSize = CGSize(width: 1080, height: 1920)

  let snapshot: YearRecapSnapshot
  let artistImage: UIImage?
  let songArtwork: UIImage?
  let artistDisplayName: String?
  let songArtistDisplayName: String?

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    ZStack {
      YearRecapBackground(palette: .summary, animated: false)

      VStack(alignment: .leading, spacing: 0) {
        header
          .padding(.top, 120)

        Text(YearRecapData.title(forLiveCount: snapshot.summary.totalLives))
          .font(appFont.bold(46))
          .foregroundStyle(Color(hex: "#2A1460"))
          .padding(.horizontal, 36)
          .padding(.vertical, 18)
          .background(
            Capsule().fill(LinearGradient(colors: [Color(hex: "#FFE9A8"), Color(hex: "#FFB86B")], startPoint: .leading, endPoint: .trailing))
          )
          .padding(.top, 36)

        statsRow
          .padding(.top, 70)

        monthlyChart
          .padding(.top, 60)

        VStack(spacing: 28) {
          if let artist = snapshot.topArtist {
            highlightRow(
              eyebrow: "TOP ARTIST",
              title: artistDisplayName ?? artist.name,
              detail: "\(artist.count) lives",
              image: artistImage,
              circular: true,
              fallbackSymbol: "person.fill"
            )
          }
          if let song = snapshot.topSong {
            highlightRow(
              eyebrow: "TOP SONG",
              title: song.name,
              detail: songArtistDisplayName ?? "\(song.count) times",
              image: songArtwork,
              circular: false,
              fallbackSymbol: "music.note"
            )
          }
        }
        .padding(.top, 60)

        Spacer(minLength: 0)

        footer
          .padding(.bottom, 110)
      }
      .padding(.horizontal, 90)
    }
    .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
    .clipped()
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 14) {
        Image(systemName: "sparkles")
          .font(.system(size: 40, weight: .bold))
        Text("MY LIVE RECAP")
          .font(RecapFont.label(38, .black))
          .tracking(7)
      }
      .foregroundStyle(.white.opacity(0.85))

      Text(verbatim: "\(snapshot.year)")
        .font(RecapFont.display(280, .semibold))
        .tracking(-8)
        .foregroundStyle(
          LinearGradient(colors: [.white, Color(hex: "#FFE9A8"), Color(hex: "#FF9ECF")], startPoint: .top, endPoint: .bottom)
        )
        .shadow(color: Color(hex: "#FF6FB5").opacity(0.6), radius: 30)
        .padding(.leading, -10)
    }
  }

  private var statsRow: some View {
    HStack(spacing: 24) {
      statTile(value: snapshot.summary.totalLives, label: "LIVES", symbol: "music.mic")
      statTile(value: snapshot.summary.totalArtists, label: "ARTISTS", symbol: "person.2.fill")
      statTile(value: snapshot.summary.totalVenues, label: "VENUES", symbol: "mappin.and.ellipse")
    }
  }

  private var monthlyChart: some View {
    let maxCount = max(snapshot.monthlyBuckets.map(\.count).max() ?? 1, 1)
    return HStack(alignment: .bottom, spacing: 14) {
      ForEach(snapshot.monthlyBuckets) { bucket in
        let isPeak = bucket.id == snapshot.busiestMonth?.id
        VStack(spacing: 10) {
          RoundedRectangle(cornerRadius: 10)
            .fill(
              isPeak
                ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FFF3B0"), Color(hex: "#FF8A3D")], startPoint: .top, endPoint: .bottom))
                : AnyShapeStyle(Color.white.opacity(0.3))
            )
            .frame(height: max(CGFloat(bucket.count) / CGFloat(maxCount) * 170, 12))
          Text(verbatim: "\(bucket.id)")
            .font(RecapFont.label(24, .bold))
            .foregroundStyle(.white.opacity(isPeak ? 1 : 0.6))
        }
        .frame(maxWidth: .infinity)
      }
    }
    .frame(height: 220, alignment: .bottom)
  }

  private func statTile(value: Int, label: String, symbol: String) -> some View {
    VStack(spacing: 10) {
      Image(systemName: symbol)
        .font(.system(size: 36, weight: .bold))
        .foregroundStyle(Color(hex: "#FFE9A8"))
      Text(verbatim: "\(value)")
        .font(RecapFont.display(120, .semibold))
        .foregroundStyle(.white)
        .minimumScaleFactor(0.5)
        .lineLimit(1)
      Text(label)
        .font(RecapFont.label(28, .black))
        .tracking(4)
        .foregroundStyle(.white.opacity(0.7))
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 36)
    .background(RoundedRectangle(cornerRadius: 40).fill(.white.opacity(0.12)))
    .overlay(RoundedRectangle(cornerRadius: 40).strokeBorder(.white.opacity(0.25), lineWidth: 2))
  }

  private func highlightRow(
    eyebrow: String,
    title: String,
    detail: String,
    image: UIImage?,
    circular: Bool,
    fallbackSymbol: String
  ) -> some View {
    HStack(spacing: 36) {
      Group {
        if let image {
          Image(uiImage: image).resizable().scaledToFill()
        } else {
          ZStack {
            LinearGradient(colors: [Color(hex: "#FF9ECF"), Color(hex: "#8E5CFF")], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: fallbackSymbol)
              .font(.system(size: 64, weight: .bold))
              .foregroundStyle(.white)
          }
        }
      }
      .frame(width: 150, height: 150)
      .clipShape(RoundedRectangle(cornerRadius: circular ? 75 : 28))
      .overlay(RoundedRectangle(cornerRadius: circular ? 75 : 28).strokeBorder(.white.opacity(0.6), lineWidth: 4))

      VStack(alignment: .leading, spacing: 8) {
        Text(eyebrow)
          .font(RecapFont.label(28, .black))
          .tracking(4)
          .foregroundStyle(Color(hex: "#FFE9A8"))
        Text(title)
          .font(appFont.bold(58))
          .foregroundStyle(.white)
          .lineLimit(1)
          .minimumScaleFactor(0.5)
        Text(detail)
          .font(appFont.regular(32))
          .foregroundStyle(.white.opacity(0.75))
          .lineLimit(1)
      }
      Spacer(minLength: 0)
    }
  }

  private var footer: some View {
    HStack {
      Image(systemName: "ticket.fill")
        .font(.system(size: 40, weight: .bold))
      Text("Tickemo")
        .font(RecapFont.display(46, .semibold))
      Spacer()
      Text(verbatim: "#Tickemo\(snapshot.year)")
        .font(RecapFont.label(34, .bold))
    }
    .foregroundStyle(.white.opacity(0.8))
  }
}

extension ShareCapture {
  @MainActor
  static func captureYearRecapPNG(_ card: YearRecapShareCardView, font: AppFontChoice) -> Data? {
    let renderer = ImageRenderer(
      content: card
        .environment(\.appFontChoice, font)
        .frame(width: YearRecapShareCardView.canvasSize.width, height: YearRecapShareCardView.canvasSize.height)
    )
    renderer.scale = 1
    return renderer.uiImage?.pngData()
  }
}
