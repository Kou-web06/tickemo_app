import SwiftUI

/// 「2026年を振り返ろう」の本体。年単位のハイライトを縦スクロールで見せる。
/// 集計はすべて `YearRecapData` / `StatisticsData` 経由（この View は描画のみ）。
struct YearRecapView: View {
  let year: Int

  @FetchRequest(sortDescriptors: []) private var records: FetchedResults<CD_ChekiRecord>
  @State private var priceHidden = false

  @Environment(\.appFontChoice) private var appFont

  private var snapshot: YearRecapSnapshot? {
    YearRecapData.snapshot(records: Array(records), year: year, now: Date())
  }

  var body: some View {
    ScrollView {
      if let snapshot {
        VStack(alignment: .leading, spacing: 28) {
          hero(snapshot)
          summaryStrip(snapshot)
          if let artist = snapshot.topArtist {
            highlightCard(
              eyebrow: "TOP ARTIST",
              title: ArtistNicknameStore.shared.displayName(for: artist.name),
              detail: "\(artist.count) lives"
            )
          }
          if let month = snapshot.busiestMonth {
            highlightCard(
              eyebrow: "BUSIEST MONTH",
              title: YearRecapData.japaneseMonthName(for: month),
              detail: "\(month.count) lives"
            )
          }
          if let venue = snapshot.topVenue {
            highlightCard(
              eyebrow: "TOP VENUE",
              title: venue.name,
              detail: "\(venue.count) lives"
            )
          }
          if let song = snapshot.topSong {
            let artistLine = song.artistName.map(ArtistNicknameStore.shared.displayName(for:))
            highlightCard(
              eyebrow: "TOP SONG",
              title: song.name,
              detail: [
                artistLine,
                "\(song.count) times",
              ].compactMap { $0 }.joined(separator: " · ")
            )
          }
          spendingCard(snapshot)
          footerNote
        }
        .padding(20)
        .padding(.bottom, 24)
      } else {
        VStack(spacing: 12) {
          HugeIconView(icon: HugeIcons.ticket01, size: 36)
            .foregroundStyle(.secondary)
          Text("まだ\(year)年のライブがありません")
            .font(appFont.bold(16))
          Text("チケットを追加すると、ここに一年のハイライトが集まります。")
            .font(appFont.regular(13))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(40)
      }
    }
    .background(
      LinearGradient(
        colors: [Color(hex: "#1A122E"), Color(hex: "#121212")],
        startPoint: .top,
        endPoint: .bottom
      )
      .ignoresSafeArea()
    )
    .navigationTitle("\(year) Recap")
    .navigationBarTitleDisplayMode(.inline)
    .toolbarColorScheme(.dark, for: .navigationBar)
    .toolbarBackground(.hidden, for: .navigationBar)
  }

  // MARK: - Sections

  private func hero(_ snapshot: YearRecapSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("YOUR \(snapshot.year)")
        .font(appFont.bold(13))
        .tracking(2)
        .foregroundStyle(Color.white.opacity(0.65))
      Text("\(snapshot.year)年の推し活、\nおつかれさまです")
        .font(appFont.bold(28))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
      Text("登録されたライブから、一年のハイライトをまとめました。")
        .font(appFont.regular(14))
        .foregroundStyle(Color.white.opacity(0.72))
    }
    .padding(.top, 8)
  }

  private func summaryStrip(_ snapshot: YearRecapSnapshot) -> some View {
    HStack(spacing: 0) {
      summaryBlock(value: "\(snapshot.summary.totalLives)", title: "Live")
      summaryBlock(value: "\(snapshot.summary.totalArtists)", title: "Artist")
      summaryBlock(value: "\(snapshot.summary.totalVenues)", title: "Venue")
    }
    .padding(.vertical, 16)
    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
  }

  private func summaryBlock(value: String, title: String) -> some View {
    VStack(spacing: 4) {
      Text(value)
        .font(appFont.bold(22))
        .foregroundStyle(.white)
      Text(title)
        .font(appFont.regular(12))
        .foregroundStyle(Color.white.opacity(0.6))
    }
    .frame(maxWidth: .infinity)
  }

  private func highlightCard(eyebrow: String, title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(eyebrow)
        .font(appFont.bold(11))
        .tracking(1.2)
        .foregroundStyle(Color(hex: "#C6B4FF"))
      Text(title)
        .font(appFont.bold(22))
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
      Text(detail)
        .font(appFont.regular(13))
        .foregroundStyle(Color.white.opacity(0.7))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(18)
    .background(
      LinearGradient(
        colors: [Color(hex: "#2A1F4D"), Color(hex: "#1C1533")],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      ),
      in: RoundedRectangle(cornerRadius: 16)
    )
  }

  private func spendingCard(_ snapshot: YearRecapSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("TOTAL SPENDING")
        .font(appFont.bold(11))
        .tracking(1.2)
        .foregroundStyle(Color(hex: "#C6B4FF"))
      HStack {
        Text(
          priceHidden
            ? "¥ ••••••"
            : snapshot.totalSpending.formatted(.currency(code: "JPY").precision(.fractionLength(0)))
        )
        .font(appFont.bold(24))
        .foregroundStyle(.white)
        Spacer()
        Button {
          priceHidden.toggle()
        } label: {
          HugeIconView(icon: priceHidden ? HugeIcons.viewOffSlash : HugeIcons.view, size: 18)
            .foregroundStyle(.white.opacity(0.85))
        }
        .buttonStyle(.plain)
      }
    }
    .padding(18)
    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
  }

  private var footerNote: some View {
    Text("集計は観戦済みのライブのみ。未来のチケットは含まれません。")
      .font(appFont.regular(11))
      .foregroundStyle(Color.white.opacity(0.45))
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}
