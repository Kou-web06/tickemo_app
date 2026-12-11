import SwiftUI

/// Home / Report に置く「2026年を振り返ろう」カード。文言はこの一文だけにし、
/// 楽しさはグラデーション・その年の実際のチケット・きらめきの装飾で出す。表示条件の判定は呼び出し側。
/// タップでストーリー形式の振り返り（`YearRecapStoryView`）を全画面で開く。
struct YearRecapCardView: View {
  let snapshot: YearRecapSnapshot

  @State private var showingStory = false
  @State private var shimmer = false

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    Button {
      HapticsPreferenceService.shared.impact(.medium)
      showingStory = true
    } label: {
      ZStack(alignment: .leading) {
        background
        decorations
        title
          .padding(.leading, 22)
      }
      .frame(height: 112)
      .clipShape(RoundedRectangle(cornerRadius: 20))
      .overlay(
        RoundedRectangle(cornerRadius: 20)
          .strokeBorder(
            LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 1
          )
      )
      .shadow(color: Color(hex: "#8E5CFF").opacity(0.35), radius: 14, y: 6)
    }
    .buttonStyle(YearRecapCardButtonStyle())
    .accessibilityLabel(Text(verbatim: "\(snapshot.year)年を振り返ろう"))
    .onAppear {
      withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
        shimmer = true
      }
    }
    .fullScreenCover(isPresented: $showingStory) {
      YearRecapStoryView(snapshot: snapshot)
    }
  }

  // MARK: - Title (the only copy on the card)

  private var title: some View {
    VStack(alignment: .leading, spacing: -2) {
      Text(verbatim: "\(snapshot.year)")
        .font(RecapFont.display(48, .semibold))
        .tracking(-1)
        .foregroundStyle(
          LinearGradient(colors: [.white, Color(hex: "#FFE9A8")], startPoint: .top, endPoint: .bottom)
        )
        .shadow(color: Color(hex: "#FFB86B").opacity(0.6), radius: 8)
      Text("年を振り返ろう")
        .font(appFont.bold(18))
        .foregroundStyle(.white)
        .padding(.leading, 2)
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
  }

  // MARK: - Background

  private var background: some View {
    ZStack {
      LinearGradient(
        colors: [Color(hex: "#3B1D8F"), Color(hex: "#7B3FE4"), Color(hex: "#E2589E")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
      Circle()
        .fill(Color(hex: "#FF9F5A").opacity(0.7))
        .frame(width: 160, height: 160)
        .blur(radius: 40)
        .offset(x: shimmer ? 150 : 110, y: shimmer ? -30 : 10)
      Circle()
        .fill(Color(hex: "#5AC8FF").opacity(0.45))
        .frame(width: 120, height: 120)
        .blur(radius: 36)
        .offset(x: shimmer ? -120 : -150, y: shimmer ? 40 : 20)
    }
  }

  // MARK: - Decorations (the user's own tickets + sparkles, right side)

  private var decorations: some View {
    ZStack {
      // 奥 = ひとつ前のライブ、手前 = 最新のライブ
      if snapshot.featuredRecords.count > 1 {
        ticket(snapshot.featuredRecords[1])
          .rotationEffect(.degrees(-12))
          .offset(x: 112, y: -26)
      }
      if let latest = snapshot.featuredRecords.first {
        ticket(latest)
          .rotationEffect(.degrees(shimmer ? 8 : 5))
          .offset(x: 100, y: 24)
      }

      sparkle(size: 16).offset(x: -10, y: -36).opacity(shimmer ? 1 : 0.4)
      sparkle(size: 10).offset(x: 172, y: -46).opacity(shimmer ? 0.5 : 1)
      sparkle(size: 12).offset(x: -4, y: 38).opacity(shimmer ? 0.8 : 0.3)
    }
    .frame(maxWidth: .infinity, alignment: .center)
    .allowsHitTesting(false)
  }

  private func ticket(_ record: CD_ChekiRecord) -> some View {
    TicketSkeletonView(coverImageData: record.coverImageData)
      .frame(width: 168)
  }

  private func sparkle(size: CGFloat) -> some View {
    Image(systemName: "sparkle")
      .font(.system(size: size, weight: .bold))
      .foregroundStyle(.white)
  }
}

/// カードに飾る小さなチケット。この大きさだと文字が潰れるので、`RecordRowView` と同じ
/// 322x118 の配置でジャケ写だけ本物にし、文字はスケルトンのバーで雰囲気だけ出す。
private struct TicketSkeletonView: View {
  let coverImageData: Data?

  private static let baseSize = TicketStubShape.baseSize
  private static let qrSize: CGFloat = 88
  private static let jacketSize: CGFloat = 95
  private static let infoX: CGFloat = 16 + qrSize + 24

  var body: some View {
    GeometryReader { proxy in
      let scale = proxy.size.width / Self.baseSize.width
      let height = proxy.size.height

      ZStack(alignment: .topLeading) {
        TicketStubShape()
          .fill(Color.white, style: FillStyle(eoFill: true))

        RoundedRectangle(cornerRadius: 6 * scale)
          .fill(Color(hex: "#F3F1F7"))
          .frame(width: Self.qrSize * scale, height: Self.qrSize * scale)
          .position(x: (16 + Self.qrSize / 2) * scale, y: height / 2)

        jacket
          .frame(width: Self.jacketSize * scale, height: Self.jacketSize * scale)
          .clipShape(RoundedRectangle(cornerRadius: 10 * scale))
          .shadow(color: .black.opacity(0.18), radius: 4, x: 5 * scale, y: 5 * scale)
          .position(x: (-10 + Self.jacketSize / 2) * scale, y: (8 + Self.jacketSize / 2) * scale)

        VStack(alignment: .leading, spacing: 0) {
          bar(width: 150, height: 14, scale: scale, color: "#D9D5E3")
          bar(width: 92, height: 9, scale: scale, color: "#E6E3EE")
            .padding(.top, 8 * scale)
          ForEach([96, 120, 78], id: \.self) { valueWidth in
            HStack(spacing: 8 * scale) {
              bar(width: 34, height: 7, scale: scale, color: "#EEECF3")
              bar(width: CGFloat(valueWidth), height: 7, scale: scale, color: "#E2DFEA")
            }
            .padding(.top, 9 * scale)
          }
        }
        .padding(.top, 20 * scale)
        .padding(.leading, Self.infoX * scale)
      }
    }
    .aspectRatio(Self.baseSize.width / Self.baseSize.height, contentMode: .fit)
  }

  @ViewBuilder
  private var jacket: some View {
    if let coverImageData, let image = UIImage(data: coverImageData) {
      Image(uiImage: image).resizable().scaledToFill()
    } else {
      LinearGradient(colors: [Color(hex: "#FFB86B"), Color(hex: "#E2589E")], startPoint: .topLeading, endPoint: .bottomTrailing)
        .overlay(
          Image(systemName: "music.note")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(.white.opacity(0.9))
        )
    }
  }

  private func bar(width: CGFloat, height: CGFloat, scale: CGFloat, color: String) -> some View {
    Capsule()
      .fill(Color(hex: color))
      .frame(width: width * scale, height: height * scale)
  }
}

private struct YearRecapCardButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.97 : 1)
      .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
  }
}
