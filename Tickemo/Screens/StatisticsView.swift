import SwiftUI
import Charts
import MusicKit
import UIKit

private let accentPurple = Color(red: 0.604, green: 0.486, blue: 0.973)

/// Ports screens/StatisticsScreen.tsx: a year-chip filter row, a stats strip,
/// TOP ARTISTS/ALL ARTISTS/MONTHLY LIVES/TOP VENUES/TOP SONGS/TOTAL SPENDING
/// sections. All grouping/sorting/tie-expansion logic lives in
/// StatisticsData (pure, unit-tested); this view only lays it out. The
/// monthly bar chart uses Swift Charts rather than RN's
/// react-native-gifted-charts dependency — a single flat bar series needs
/// nothing gifted-charts-specific. Total-spending hide/reveal is a plain
/// non-persisted @State, matching RN's own (non-persisted) toggle exactly.
/// Root of the "Report" tab (see ContentView), so it self-wraps a
/// NavigationStack for its own title bar but has no dismiss chrome — it's a
/// permanent tab page, not a sheet.
struct StatisticsView: View {
  // ContentView が「タブのルートにいるか」を判定してアバターボタンの
  // 表示を切り替えるための、外部から渡されるナビゲーション経路。
  @Binding var path: NavigationPath

  @FetchRequest(sortDescriptors: []) private var records: FetchedResults<CD_ChekiRecord>

  @State private var selectedYear: Int?
  @State private var priceHidden = false
  @State private var showingPaywall = false

  // TOP SONGS artwork: keyed by lowercased song name, top-1 MusicKit
  // search per missing name, never persisted back to the record.
  // アーティスト写真は ArtistImageStore（全画面共通）を使う。
  @State private var songImageBackfill: [String: String] = [:]
  // Refreshed after every backfill attempt (see backfillArtistImages) so a
  // denied/restricted Apple Music permission — which otherwise makes every
  // backfill search silently return nothing — is visible here too. Someone
  // who never opens the record screens' ArtistSearchField (where this same
  // check also lives) would otherwise have no way to learn why TOP/ALL
  // ARTISTS never show photos.
  @State private var musicAuthorizationStatus = MusicAuthorization.currentStatus
  private let appleMusicService = AppleMusicService()
  private let artistImageStore = ArtistImageStore.shared

  private var attendedRecords: [CD_ChekiRecord] {
    StatisticsData.attendedRecords(Array(records), now: Date())
  }

  private var availableYears: [Int] {
    StatisticsData.availableYears(attendedRecords)
  }

  private var filteredRecords: [CD_ChekiRecord] {
    StatisticsData.yearFiltered(attendedRecords, year: selectedYear)
  }

  /// 全画面共通ストア。seed 前の初回フレーム用に `stored` へフォールバック。
  private func displayArtistImageUrl(name: String, stored: String?) -> String? {
    artistImageStore.imageUrl(for: name) ?? stored
  }

  // Tickemo Plus: free users only get the current year's report — every
  // other year chip and All-Time are blurred behind a paywall. Matches
  // availableYears' own year derivation (DateFormatting.utcCalendar), never
  // Calendar.current, so "this year" can't drift a day off from how those
  // years were computed in the first place.
  private var isPremium: Bool { PurchasesService.shared.isPremium }
  private var currentYear: Int { DateFormatting.utcCalendar.component(.year, from: Date()) }
  private var isLocked: Bool { !isPremium && selectedYear != currentYear }

  @Environment(\.appFontChoice) private var appFont
  @Environment(\.appBgColor) private var bgColor
  @Environment(\.colorScheme) private var systemColorScheme

  private var isDarkMode: Bool {
    ThemePreferenceService.shared.effectiveIsDark(systemIsDark: systemColorScheme == .dark)
  }

  // Home/MyPage タブと揃えたデフォルト背景（#F3F2F8）。ダークモードは
  // 既存どおり systemBackground のまま変更しない。
  private var defaultScreenBackground: Color {
    isDarkMode ? Color(.systemBackground) : Color(hex: "#F3F2F8")
  }

  private var yearRecapSnapshot: YearRecapSnapshot? {
    YearRecapData.cardSnapshot(records: Array(records), now: Date())
  }

  var body: some View {
    NavigationStack(path: $path) {
      ScrollView {
        VStack(alignment: .leading, spacing: 36) {
          if let yearRecapSnapshot {
            YearRecapCardView(snapshot: yearRecapSnapshot)
          }

          yearChips
          authorizationWarning

          ZStack {
            VStack(alignment: .leading, spacing: 36) {
              summarySection
              topArtistsSection
              allArtistsSection
              monthlyChartSection
              topVenuesSection
              topSongsSection
              spendingSection
            }
            .blur(radius: isLocked ? 14 : 0)
            .allowsHitTesting(!isLocked)

            if isLocked {
              lockOverlay
            }
          }
        }
        .padding(16)
      }
      .navigationTitle("Report")
      .navigationBarTitleDisplayMode(.inline)
      .navigationDestination(for: ArtistRoute.self) { route in
        ArtistDetailView(artistName: route.name)
      }
      // ArtistDetailView 内の各ライブ行（NavigationLink(value: record)）の
      // 遷移先。Collection タブと違いこのスタックには未登録だったため、
      // Report 経由で開いたアーティスト画面から詳細に飛べなかった。
      .navigationDestination(for: CD_ChekiRecord.self) { record in
        RecordDetailView(record: record)
      }
      .onChange(of: availableYears) { _, years in
        if let year = selectedYear, !years.contains(year) {
          selectedYear = nil
        }
      }
      .sheet(isPresented: $showingPaywall) {
        PaywallView()
      }
      .background((bgColor ?? defaultScreenBackground).ignoresSafeArea())
      .onAppear {
        artistImageStore.seed(from: attendedRecords)
      }
      .onChange(of: records.count) { _, _ in
        artistImageStore.seed(from: attendedRecords)
      }
    }
  }

  // MARK: - Plus lock overlay

  private var lockOverlay: some View {
    Button {
      showingPaywall = true
    } label: {
      VStack(spacing: 8) {
        HugeIconView(icon: HugeIcons.squareLock02, size: 28)
        Text("Upgrade to Plus")
          .font(appFont.bold(15))
        Text("過去の年やAll-TimeのレポートはPlus限定です")
          .font(appFont.regular(12))
          .multilineTextAlignment(.center)
      }
      .foregroundStyle(Color.primary)
      .padding(.horizontal, 22)
      .padding(.vertical, 14)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
    .buttonStyle(.plain)
  }

  // MARK: - Year chips

  private var yearChips: some View {
    EdgeFadingScrollView {
      HStack(spacing: 10) {
        yearChip(title: "All-Time", isActive: selectedYear == nil) { selectedYear = nil }
        ForEach(availableYears, id: \.self) { year in
          yearChip(title: "\(year)", isActive: selectedYear == year) { selectedYear = year }
        }
      }
    }
  }

  @ViewBuilder
  private var authorizationWarning: some View {
    if musicAuthorizationStatus == .denied || musicAuthorizationStatus == .restricted {
      HStack(spacing: 8) {
        HugeIconView(icon: HugeIcons.alert01, size: 17)
          .foregroundStyle(.orange)
        VStack(alignment: .leading, spacing: 2) {
          Text("Apple Music access is off")
            .font(appFont.bold(13))
          Text("Turn it on in Settings to show official artist photos.")
            .font(appFont.regular(12))
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 8)
        Button("Settings") {
          guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
          UIApplication.shared.open(url)
        }
        .font(appFont.bold(13))
        .buttonStyle(.plain)
        .foregroundStyle(.blue)
      }
      .padding(12)
      .background(Color(.secondarySystemBackground))
      .clipShape(RoundedRectangle(cornerRadius: 12))
    }
  }

  private func yearChip(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(appFont.bold(13))
        .foregroundStyle(isActive ? .white : Color.primary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(isActive ? accentPurple : Color(.secondarySystemBackground))
        .clipShape(Capsule())
    }
    .buttonStyle(.plain)
  }

  // MARK: - Stats strip

  private var summarySection: some View {
    let summary = StatisticsData.summary(filteredRecords)
    return HStack(spacing: 0) {
      statBlock(iconName: "microphone", value: "\(summary.totalLives)", title: "Live")
      statBlock(iconName: "arthist", value: "\(summary.totalArtists)", title: "Artist")
      statBlock(iconName: "map-pinned", value: "\(summary.totalVenues)", title: "Venue")
    }
    .padding(.horizontal, 12)
  }

  private func statBlock(iconName: String, value: String, title: String) -> some View {
    VStack(spacing: 4) {
      HStack(spacing: 6) {
        Image(iconName)
          .renderingMode(.template)
          .resizable()
          .scaledToFit()
          .frame(width: 22, height: 22)
          .foregroundStyle(Color.primary)
        Text(value)
          .font(appFont.bold(18))
          .foregroundStyle(Color.primary)
      }
      Text(title)
        .font(appFont.regular(12))
        .foregroundStyle(Color.secondary)
    }
    .frame(maxWidth: .infinity)
  }

  // MARK: - Sections

  private var topArtistsSection: some View {
    let items = StatisticsData.topArtists(filteredRecords)
    // 写真が保存済みでも MusicKit の今のアー写へ揃え直す（スポーツ名は除外）
    let refreshNames = items.filter { !$0.isSportsOnly }.map(\.name)
    return sectionContainer(title: "TOP ARTISTS") {
      if items.isEmpty {
        emptyRow
      } else {
        VStack(spacing: 12) {
          ForEach(items) { item in
            let url = displayArtistImageUrl(name: item.name, stored: item.artistImageUrl)
            StatisticsRankingRow(
              rank: item.rank,
              name: ArtistNicknameStore.shared.displayName(for: item.name),
              detail: "\(item.count) lives",
              thumbnail: .artworkUrl(url),
              imageShape: .circle
            )
          }
        }
      }
    }
    .task(id: refreshNames) {
      for item in items {
        DominantColorCache.shared.prewarm(
          urlString: displayArtistImageUrl(name: item.name, stored: item.artistImageUrl),
          mode: .dominant
        )
      }
      await backfillArtistImages(names: refreshNames)
    }
  }

  private var allArtistsSection: some View {
    let items = StatisticsData.allArtists(filteredRecords)
    let sportsOnlyKeys = ArtistGrouping.sportsOnlyKeys(in: attendedRecords)
    let refreshNames = items
      .filter { !sportsOnlyKeys.contains($0.id) }
      .map(\.name)
    return sectionContainer(title: "ALL ARTISTS") {
      if items.isEmpty {
        emptyRow
      } else {
        EdgeFadingScrollView {
          HStack(spacing: 12) {
            ForEach(items) { entry in
              NavigationLink(value: ArtistRoute(name: entry.name)) {
                ArtistArchiveCardView(entry: resolved(entry))
              }
              .buttonStyle(.plain)
            }
          }
        }
      }
    }
    .task(id: refreshNames) {
      for entry in items {
        DominantColorCache.shared.prewarm(
          urlString: displayArtistImageUrl(name: entry.name, stored: entry.artistImageUrl),
          mode: .dominant
        )
      }
      await backfillArtistImages(names: refreshNames)
    }
  }

  private func resolved(_ entry: ArtistArchiveEntry) -> ArtistArchiveEntry {
    let url = displayArtistImageUrl(name: entry.name, stored: entry.artistImageUrl)
    guard url != entry.artistImageUrl else { return entry }
    return ArtistArchiveEntry(
      id: entry.id,
      name: entry.name,
      lastLiveDateText: entry.lastLiveDateText,
      artistImageUrl: url
    )
  }

  /// TOP / ALL ARTISTS のアー写を共通ストア経由で MusicKit の今のカタログに揃える。
  private func backfillArtistImages(names: [String]) async {
    // Locked (blurred, Plus-gated) sections aren't legible anyway — skip
    // the network search rather than spending it on content the free user
    // can't read.
    guard !isLocked else { return }
    await artistImageStore.refresh(names: names, using: appleMusicService)
    musicAuthorizationStatus = MusicAuthorization.currentStatus
  }

  /// Mirrors backfillArtistImages for TOP SONGS artwork. No
  /// DominantColorCache prewarm here — unlike artist photos, song artwork
  /// has no detail screen that consumes a prewarmed dominant color.
  private func backfillSongImages(names: [String]) async {
    guard !isLocked else { return }
    for name in names {
      let key = name.lowercased()
      if songImageBackfill[key] != nil { continue }
      if let url = await appleMusicService.bestMatchSongArtworkUrl(for: name) {
        songImageBackfill[key] = url
      }
    }
    musicAuthorizationStatus = MusicAuthorization.currentStatus
  }

  private var monthlyChartSection: some View {
    let buckets = StatisticsData.monthlyBuckets(filteredRecords)
    return sectionContainer(title: "MONTHLY LIVES") {
      Chart(buckets) { bucket in
        BarMark(x: .value("Month", bucket.label), y: .value("Lives", bucket.count))
          .foregroundStyle(accentPurple)
          .cornerRadius(4)
      }
      .frame(height: 140)
      .chartYAxis(.hidden)
    }
  }

  private var topVenuesSection: some View {
    let items = StatisticsData.topVenues(filteredRecords)
    return sectionContainer(title: "TOP VENUES") {
      if items.isEmpty {
        emptyRow
      } else {
        VStack(spacing: 12) {
          ForEach(items) { item in
            StatisticsRankingRow(rank: item.rank, name: item.name, detail: "\(item.count) lives", thumbnail: .none)
          }
        }
      }
    }
  }

  private var topSongsSection: some View {
    let items = StatisticsData.topSongs(filteredRecords)
    let missingNames = items.filter { $0.artworkUrl == nil }.map(\.name)
    return sectionContainer(title: "TOP SONGS") {
      if items.isEmpty {
        emptyRow
      } else {
        EdgeFadingScrollView {
          HStack(alignment: .top, spacing: 24) {
            ForEach(items) { item in
              TopSongCardView(
                song: item,
                artworkUrl: item.artworkUrl ?? songImageBackfill[item.name.lowercased()]
              )
            }
          }
        }
      }
    }
    .task(id: missingNames) { await backfillSongImages(names: missingNames) }
  }

  private var spendingSection: some View {
    let total = StatisticsData.totalSpending(filteredRecords)
    return sectionContainer(title: "TOTAL SPENDING") {
      HStack {
        Text(priceHidden ? "¥ ••••••" : total.formatted(.currency(code: "JPY").precision(.fractionLength(0))))
          .font(appFont.bold(22))
          .foregroundStyle(Color.primary)
        Spacer()
        Button {
          priceHidden.toggle()
        } label: {
          HugeIconView(icon: priceHidden ? HugeIcons.viewOffSlash : HugeIcons.view, size: 18)
        }
      }
    }
  }

  // MARK: - Shared section chrome

  private func sectionContainer<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title)
        .font(appFont.bold(13))
        .foregroundStyle(Color.secondary)
        .tracking(1)
      content()
    }
  }

  private var emptyRow: some View {
    Text("No data yet")
      .font(appFont.regular(13))
      .foregroundStyle(.secondary)
  }
}
