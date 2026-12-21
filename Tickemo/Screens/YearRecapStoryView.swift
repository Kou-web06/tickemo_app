import AVFoundation
import MapKit
import SwiftUI
import UIKit

/// Year Recap 専用の欧文フォント（Fontshare / ITF Free Font License）。和文は従来どおり `appFont`。
/// ライセンス上、ユーザーが選べるフォントとして提供してはいけないので、フォント設定には載せない。
enum RecapFont {
  enum Display: String {
    case medium = "ClashDisplay-Medium"
    case semibold = "ClashDisplay-Semibold"
    case bold = "ClashDisplay-Bold"
  }

  enum Label: String {
    case medium = "Satoshi-Medium"
    case bold = "Satoshi-Bold"
    case black = "Satoshi-Black"
  }

  /// 大きな数字・英字見出し。
  static func display(_ size: CGFloat, _ weight: Display = .semibold) -> Font {
    .custom(weight.rawValue, fixedSize: size)
  }

  /// 小さな英字ラベル。
  static func label(_ size: CGFloat, _ weight: Label = .bold) -> Font {
    .custom(weight.rawValue, fixedSize: size)
  }
}

/// 「2026年を振り返ろう」のストーリー形式の振り返り。全画面・ページごとに配色と演出を変え、
/// 右タップで次へ / 左タップで前へ / 一定時間で自動送り。最後のページでシェア画像を書き出す。
/// 集計はすべて `YearRecapData`（この View は演出だけ）。
struct YearRecapStoryView: View {
  let snapshot: YearRecapSnapshot

  @Environment(\.dismiss) private var dismiss
  @Environment(\.appFontChoice) private var appFont

  @State private var index = 0
  @State private var progress: Double = 0
  @State private var artistImage: UIImage?
  @State private var songArtwork: UIImage?
  @State private var artistBubbles: [UIImage] = []
  @State private var venuePins: [RecapVenuePin] = []
  @State private var activityShareItems: YearRecapShareItems?
  @State private var errorMessage: String?
  @State private var savedToast = false
  @StateObject private var preview = RecapPreviewPlayer()

  private static let tick: Double = 0.05

  /// TOP SONG はプレビューを聴けるよう、TOP VENUE は地図の着地を見られるよう長めにとる。
  private var pageDuration: Double {
    switch page {
    case .topSong: 15
    case .topVenue: 9
    default: 6
    }
  }
  private let timer = Timer.publish(every: tick, on: .main, in: .common).autoconnect()

  private var pages: [YearRecapPage] { YearRecapData.pages(for: snapshot) }
  private var page: YearRecapPage { pages[min(index, pages.count - 1)] }
  private var autoAdvances: Bool { page != .summary && page != .spending }

  private var artistDisplayName: String? {
    snapshot.topArtist.map { ArtistNicknameStore.shared.displayName(for: $0.name) }
  }

  private var songArtistDisplayName: String? {
    snapshot.topSong?.artistName.map(ArtistNicknameStore.shared.displayName(for:))
  }

  var body: some View {
    GeometryReader { proxy in
      ZStack {
        YearRecapBackground(palette: YearRecapPalette.for(page), animated: true)
          .animation(.easeInOut(duration: 0.6), value: index)

        pageContent
          .id(page)
          .transition(.asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 1.04)),
            removal: .opacity.combined(with: .scale(scale: 0.96))
          ))
          .padding(.horizontal, 28)
          .padding(.top, 70)
          .padding(.bottom, 40)
      }
      .contentShape(Rectangle())
      .onTapGesture(coordinateSpace: .local) { location in
        if location.x < proxy.size.width / 3 {
          go(to: index - 1)
        } else {
          go(to: index + 1)
        }
      }
      .overlay(alignment: .top) { topChrome }
      .overlay(alignment: .bottom) {
        if savedToast {
          Label("写真に保存しました", systemImage: "checkmark.circle.fill")
            .font(appFont.bold(14))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.black.opacity(0.6), in: Capsule())
            .padding(.bottom, 30)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
    }
    .ignoresSafeArea(edges: .bottom)
    .statusBarHidden()
    .onReceive(timer) { _ in advanceTimer() }
    .task { await loadImages() }
    .task { await loadPreview() }
    .task { venuePins = await RecapVenuePin.resolve(snapshot.venues) }
    .onChange(of: page) { _, newPage in
      if newPage == .topSong { preview.play() } else { preview.stop() }
    }
    .onDisappear { preview.stop() }
    .sheet(item: $activityShareItems) { wrapper in
      ActivityShareSheet(items: wrapper.items)
    }
    .alert("エラー", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(errorMessage ?? "")
    }
  }

  // MARK: - Chrome (progress bars + close)

  private var topChrome: some View {
    VStack(spacing: 12) {
      HStack(spacing: 4) {
        ForEach(pages.indices, id: \.self) { i in
          GeometryReader { geo in
            Capsule().fill(.white.opacity(0.3))
            Capsule()
              .fill(.white)
              .frame(width: geo.size.width * fill(for: i))
          }
          .frame(height: 3)
        }
      }
      HStack {
        HStack(spacing: 6) {
          Image(systemName: "sparkles")
          Text(verbatim: "\(snapshot.year) RECAP")
            .font(RecapFont.label(13, .black))
            .tracking(2.4)
        }
        .foregroundStyle(.white.opacity(0.9))
        Spacer()
        Button {
          dismiss()
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(.white.opacity(0.18), in: Circle())
        }
        .accessibilityLabel("閉じる")
      }
    }
    .padding(.horizontal, 14)
    .padding(.top, 8)
  }

  private func fill(for i: Int) -> CGFloat {
    if i < index { return 1 }
    if i > index { return 0 }
    return autoAdvances ? progress : 1
  }

  // MARK: - Navigation

  private func go(to newIndex: Int) {
    guard newIndex >= 0 else { progress = 0; return }
    guard newIndex < pages.count else { return }
    HapticsPreferenceService.shared.impact(.light)
    withAnimation(.easeInOut(duration: 0.35)) {
      index = newIndex
    }
    progress = 0
  }

  private func advanceTimer() {
    guard autoAdvances else { return }
    progress += Self.tick / pageDuration
    if progress >= 1 { go(to: index + 1) }
  }

  // MARK: - Pages

  @ViewBuilder
  private var pageContent: some View {
    switch page {
    case .intro: IntroPage(year: snapshot.year)
    case .totalLives: TotalLivesPage(snapshot: snapshot, bubbles: artistBubbles)
    case .firstLive: FirstLivePage(snapshot: snapshot)
    case .topArtist: TopArtistPage(snapshot: snapshot, image: artistImage, displayName: artistDisplayName)
    case .busiestMonth: BusiestMonthPage(snapshot: snapshot)
    case .topVenue: TopVenuePage(snapshot: snapshot, pins: venuePins)
    case .topSong:
      TopSongPage(snapshot: snapshot, artwork: songArtwork, artistDisplayName: songArtistDisplayName, preview: preview)
    case .spending: SpendingPage(snapshot: snapshot)
    case .summary:
      SummaryPage(
        card: shareCard,
        onSave: handleSave,
        onStories: handleStories,
        onShare: handleSystemShare
      )
    }
  }

  private var shareCard: YearRecapShareCardView {
    YearRecapShareCardView(
      snapshot: snapshot,
      artistImage: artistImage,
      songArtwork: songArtwork,
      artistDisplayName: artistDisplayName,
      songArtistDisplayName: songArtistDisplayName
    )
  }

  // MARK: - Share

  private func captureShareImage() -> Data? {
    guard let data = ShareCapture.captureYearRecapPNG(shareCard, font: appFont) else {
      errorMessage = "画像を生成できませんでした。"
      return nil
    }
    return data
  }

  private func handleSave() {
    guard let data = captureShareImage() else { return }
    Task {
      do {
        try await ShareActions.saveToPhotos(pngData: data)
        HapticsPreferenceService.shared.impact(.medium)
        withAnimation { savedToast = true }
        try? await Task.sleep(for: .seconds(2))
        withAnimation { savedToast = false }
      } catch {
        errorMessage = "写真への保存に失敗しました。"
      }
    }
  }

  private func handleStories() {
    guard let data = captureShareImage() else { return }
    if !ShareActions.shareToInstagramStories(pngData: data) {
      errorMessage = "Instagramがインストールされていません。"
    }
  }

  private func handleSystemShare() {
    guard let data = captureShareImage(), let image = UIImage(data: data) else { return }
    activityShareItems = YearRecapShareItems(items: [image, "\(snapshot.year)年の推し活をふりかえりました #Tickemo\(snapshot.year)"])
  }

  // MARK: - Image loading

  private func loadImages() async {
    let service = AppleMusicService()
    let imageStore = ArtistImageStore.shared
    if let artist = snapshot.topArtist {
      if !artist.isSportsOnly {
        await imageStore.refresh(names: [artist.name], using: service)
      }
      let url = imageStore.imageUrl(for: artist.name) ?? artist.artistImageUrl
      artistImage = await Self.downloadImage(url)
    }
    if let song = snapshot.topSong {
      var url = song.artworkUrl
      if url == nil { url = await service.bestMatchSongArtworkUrl(for: song.name) }
      songArtwork = await Self.downloadImage(url.map { AppleMusicService.resolvedArtworkURL($0, size: 600) })
    }
    artistBubbles = await Self.loadBubbles(snapshot.artists, service: service, imageStore: imageStore)
  }

  /// 画像が取れなかったアーティストは飛ばす（並びは公演数順のまま）。
  private static func loadBubbles(
    _ artists: [YearRecapArtist],
    service: AppleMusicService,
    imageStore: ArtistImageStore
  ) async -> [UIImage] {
    let refreshNames = artists.filter { !$0.isSportsOnly }.map(\.name)
    await imageStore.refresh(names: refreshNames, using: service)
    let urls = artists.map { imageStore.imageUrl(for: $0.name) ?? $0.imageUrl }
    return await withTaskGroup(of: (Int, UIImage?).self) { group in
      for (offset, url) in urls.enumerated() {
        group.addTask {
          (offset, await downloadImage(url))
        }
      }
      var results: [(Int, UIImage)] = []
      for await (offset, image) in group {
        if let image { results.append((offset, image)) }
      }
      return results.sorted { $0.0 < $1.0 }.map(\.1)
    }
  }

  private func loadPreview() async {
    guard let song = snapshot.topSong else { return }
    let url = await AppleMusicService().previewURL(
      songId: snapshot.topSongCatalogId,
      name: song.name,
      artistName: song.artistName
    )
    preview.prepare(url: url)
  }

  private static func downloadImage(_ urlString: String?) async -> UIImage? {
    guard let urlString, let url = URL(string: urlString) else { return nil }
    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return UIImage(data: data)
  }
}

/// TOP SONG ページの30秒プレビュー。ページに入ったら再生、離れたら止める。
/// URL の取得が間に合わなかった場合は、取れた時点でページにいれば再生する。
@MainActor
final class RecapPreviewPlayer: ObservableObject {
  @Published private(set) var isAvailable = false
  @Published private(set) var isPlaying = false

  private var player: AVPlayer?
  private var wantsPlay = false
  private var endObserver: NSObjectProtocol?

  func prepare(url: URL?) {
    guard let url else { return }
    let item = AVPlayerItem(url: url)
    player = AVPlayer(playerItem: item)
    isAvailable = true
    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.isPlaying = false
        self?.player?.seek(to: .zero)
      }
    }
    if wantsPlay { play() }
  }

  func play() {
    wantsPlay = true
    guard let player else { return }
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    try? AVAudioSession.sharedInstance().setActive(true)
    player.volume = 0
    player.play()
    isPlaying = true
    fadeVolume(to: 1)
  }

  func stop() {
    wantsPlay = false
    guard let player, isPlaying else { return }
    player.pause()
    player.seek(to: .zero)
    isPlaying = false
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  func toggle() {
    isPlaying ? stop() : play()
  }

  private func fadeVolume(to target: Float) {
    Task { [weak self] in
      for step in 1...10 {
        try? await Task.sleep(for: .milliseconds(80))
        guard let self, self.isPlaying else { return }
        self.player?.volume = target * Float(step) / 10
      }
    }
  }

  deinit {
    if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
  }
}

private struct YearRecapShareItems: Identifiable {
  let id = UUID()
  let items: [Any]
}

// MARK: - Palette & background

/// ページごとの配色。グラデーション2〜3色と、浮遊する光の玉の色。
struct YearRecapPalette: Equatable {
  let colors: [Color]
  let orbs: [Color]

  static let intro = YearRecapPalette(colors: [Color(hex: "#0B0726"), Color(hex: "#2A1460"), Color(hex: "#5B21B6")], orbs: [Color(hex: "#8E5CFF"), Color(hex: "#FF6FB5")])
  static let totalLives = YearRecapPalette(colors: [Color(hex: "#FF5F6D"), Color(hex: "#FF8A5B"), Color(hex: "#FFC371")], orbs: [Color(hex: "#FFE29F"), Color(hex: "#FF3E7F")])
  static let firstLive = YearRecapPalette(colors: [Color(hex: "#0F3D5E"), Color(hex: "#13797A"), Color(hex: "#2BC0A4")], orbs: [Color(hex: "#7CF5D6"), Color(hex: "#3AA8FF")])
  static let topArtist = YearRecapPalette(colors: [Color(hex: "#3A0CA3"), Color(hex: "#7209B7"), Color(hex: "#F72585")], orbs: [Color(hex: "#FF9ECF"), Color(hex: "#4CC9F0")])
  static let busiestMonth = YearRecapPalette(colors: [Color(hex: "#1B0B2E"), Color(hex: "#7A1F3D"), Color(hex: "#FF6B35")], orbs: [Color(hex: "#FFB347"), Color(hex: "#FF3E3E")])
  static let topVenue = YearRecapPalette(colors: [Color(hex: "#0A1A3F"), Color(hex: "#1E3A8A"), Color(hex: "#3B82F6")], orbs: [Color(hex: "#93C5FD"), Color(hex: "#A78BFA")])
  static let topSong = YearRecapPalette(colors: [Color(hex: "#0D0D0D"), Color(hex: "#3A0A1F"), Color(hex: "#B5179E")], orbs: [Color(hex: "#FF4D8D"), Color(hex: "#7B2FF7")])
  static let spending = YearRecapPalette(colors: [Color(hex: "#3D2C00"), Color(hex: "#B8860B"), Color(hex: "#FFD54F")], orbs: [Color(hex: "#FFF3B0"), Color(hex: "#FF9F1C")])
  static let summary = YearRecapPalette(colors: [Color(hex: "#2A1460"), Color(hex: "#7B3FE4"), Color(hex: "#E2589E")], orbs: [Color(hex: "#FF9F5A"), Color(hex: "#5AC8FF")])

  static func `for`(_ page: YearRecapPage) -> YearRecapPalette {
    switch page {
    case .intro: .intro
    case .totalLives: .totalLives
    case .firstLive: .firstLive
    case .topArtist: .topArtist
    case .busiestMonth: .busiestMonth
    case .topVenue: .topVenue
    case .topSong: .topSong
    case .spending: .spending
    case .summary: .summary
    }
  }
}

/// グラデーション + ぼかした光の玉 + 細かい星屑。`animated: false` はシェア画像用（静止）。
struct YearRecapBackground: View {
  let palette: YearRecapPalette
  let animated: Bool

  @State private var drift = false

  var body: some View {
    GeometryReader { geo in
      ZStack {
        LinearGradient(colors: palette.colors, startPoint: .topLeading, endPoint: .bottomTrailing)

        Circle()
          .fill(palette.orbs[0].opacity(0.55))
          .frame(width: geo.size.width * 0.9)
          .blur(radius: geo.size.width * 0.18)
          .offset(x: geo.size.width * (drift ? 0.35 : 0.2), y: -geo.size.height * (drift ? 0.3 : 0.22))
        Circle()
          .fill(palette.orbs[1].opacity(0.45))
          .frame(width: geo.size.width * 0.8)
          .blur(radius: geo.size.width * 0.18)
          .offset(x: -geo.size.width * (drift ? 0.3 : 0.4), y: geo.size.height * (drift ? 0.3 : 0.36))

        StarDust(seed: 7)
          .opacity(0.5)
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .clipped()
    }
    .ignoresSafeArea()
    .onAppear {
      guard animated else { return }
      withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) { drift = true }
    }
  }
}

/// 決定的な位置に散らした小さな点（シェア画像でも毎回同じ見た目になるよう乱数は固定シード）。
private struct StarDust: View {
  let seed: UInt64

  var body: some View {
    Canvas { context, size in
      var generator = SeededGenerator(seed: seed)
      for _ in 0..<60 {
        let x = Double.random(in: 0...1, using: &generator) * size.width
        let y = Double.random(in: 0...1, using: &generator) * size.height
        let r = Double.random(in: 0.6...2.2, using: &generator) * max(size.width / 390, 1)
        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white))
      }
    }
    .allowsHitTesting(false)
  }
}

private struct SeededGenerator: RandomNumberGenerator {
  var state: UInt64
  init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
  mutating func next() -> UInt64 {
    state &+= 0x9E3779B97F4A7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
    z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
    return z ^ (z >> 31)
  }
}

// MARK: - Shared page pieces

/// 0 から目標値まで数え上がる数字。
private struct CountUpText: View, Animatable {
  var value: Double
  let font: Font
  var grouped = false

  var animatableData: Double {
    get { value }
    set { value = newValue }
  }

  var body: some View {
    let number = Int(value.rounded())
    Text(verbatim: grouped ? number.formatted(.number.grouping(.automatic)) : "\(number)")
      .font(font)
      .monospacedDigit()
  }
}

/// ページ内要素を少しずつ時間差で出すための共通モディファイア。
private struct Reveal: ViewModifier {
  let shown: Bool
  let delay: Double

  func body(content: Content) -> some View {
    content
      .opacity(shown ? 1 : 0)
      .offset(y: shown ? 0 : 24)
      .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(delay), value: shown)
  }
}

private extension View {
  func reveal(_ shown: Bool, delay: Double = 0) -> some View {
    modifier(Reveal(shown: shown, delay: delay))
  }
}

private struct Eyebrow: View {
  let text: String
  let symbol: String

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .bold))
      Text(text)
        .font(RecapFont.label(13, .black))
        .tracking(1.6)
    }
    .foregroundStyle(.white.opacity(0.85))
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .background(.white.opacity(0.16), in: Capsule())
  }
}

private let heroGradient = LinearGradient(
  colors: [.white, Color(hex: "#FFE9A8")],
  startPoint: .top,
  endPoint: .bottom
)

// MARK: - Intro

private struct IntroPage: View {
  let year: Int
  @State private var shown = false
  @State private var spin = false
  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    VStack(spacing: 18) {
      Spacer()
      ZStack {
        ForEach(0..<6, id: \.self) { i in
          Image(systemName: i.isMultiple(of: 2) ? "sparkle" : "star.fill")
            .font(.system(size: i.isMultiple(of: 2) ? 22 : 12, weight: .bold))
            .foregroundStyle(i.isMultiple(of: 3) ? Color(hex: "#FFE9A8") : .white)
            .offset(y: -150)
            .rotationEffect(.degrees(Double(i) * 60 + (spin ? 360 : 0)))
        }
        Text(verbatim: "\(year)")
          .font(RecapFont.display(112, .semibold))
          .tracking(-3)
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .fixedSize(horizontal: false, vertical: true)
          .foregroundStyle(
            LinearGradient(colors: [.white, Color(hex: "#FFE9A8"), Color(hex: "#FF9ECF")], startPoint: .top, endPoint: .bottom)
          )
          .shadow(color: Color(hex: "#FF6FB5").opacity(0.8), radius: 24)
          .scaleEffect(shown ? 1 : 0.6)
          .opacity(shown ? 1 : 0)
          .animation(.spring(response: 0.7, dampingFraction: 0.6), value: shown)
      }
      .frame(height: 320)

      Text("今年の推し活を")
        .font(appFont.regular(18))
        .foregroundStyle(.white.opacity(0.8))
        .reveal(shown, delay: 0.3)
      Text("ふりかえろう")
        .font(appFont.bold(38))
        .foregroundStyle(.white)
        .reveal(shown, delay: 0.45)
      Spacer()
      HStack(spacing: 8) {
        Image(systemName: "hand.tap.fill")
          .symbolEffect(.pulse, options: .repeating)
        Text("タップして進む")
      }
      .font(appFont.bold(13))
      .foregroundStyle(.white.opacity(0.7))
      .reveal(shown, delay: 0.8)
    }
    .frame(maxWidth: .infinity)
    .onAppear {
      shown = true
      withAnimation(.linear(duration: 30).repeatForever(autoreverses: false)) { spin = true }
    }
  }
}

// MARK: - Total lives

private struct TotalLivesPage: View {
  let snapshot: YearRecapSnapshot
  let bubbles: [UIImage]
  @State private var shown = false
  @State private var count: Double = 0
  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    ZStack {
      FloatingArtistBubbles(images: bubbles)
      content
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 0) {
      Eyebrow(text: "LIVES", symbol: "music.mic").reveal(shown)
      Text("今年参戦したライブは")
        .font(appFont.bold(24))
        .foregroundStyle(.white)
        .padding(.top, 24)
        .reveal(shown, delay: 0.1)

      Spacer()

      HStack(alignment: .lastTextBaseline, spacing: 6) {
        CountUpText(value: count, font: RecapFont.display(200, .semibold))
          .tracking(-6)
          .foregroundStyle(heroGradient)
          .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
          .minimumScaleFactor(0.5)
          .lineLimit(1)
        Text("本")
          .font(appFont.bold(44))
          .foregroundStyle(.white)
      }

      HStack(spacing: 8) {
        Image(systemName: "crown.fill")
        Text(YearRecapData.title(forLiveCount: snapshot.summary.totalLives))
      }
      .font(appFont.bold(18))
      .foregroundStyle(Color(hex: "#5A1A00"))
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(Capsule().fill(Color(hex: "#FFE9A8")))
      .rotationEffect(.degrees(-3))
      .padding(.top, 8)
      .reveal(shown, delay: 1.2)

      Spacer()

      HStack(spacing: 10) {
        Image(systemName: "calendar")
        Text(YearRecapData.monthlyAverageText(for: snapshot))
        Text("·").opacity(0.5)
        Text("\(snapshot.summary.totalArtists)組のアーティスト")
      }
      .font(appFont.bold(15))
      .foregroundStyle(.white.opacity(0.9))
      .reveal(shown, delay: 1.4)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear {
      shown = true
      withAnimation(.easeOut(duration: 1.2).delay(0.2)) { count = Double(snapshot.summary.totalLives) }
    }
  }
}

/// アーティスト写真をふわふわ浮かべる背景。文字と重ならない位置（ページ内の相対座標）に置く。
/// 組数が少ないときは繰り返して最低限の賑やかさを出す。
private struct FloatingArtistBubbles: View {
  let images: [UIImage]
  @State private var appeared = false

  private struct Slot {
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
    let depth: Double // 0 = 手前, 1 = 奥（小さく・淡く）
  }

  private static let slots: [Slot] = [
    Slot(x: 0.84, y: 0.13, size: 92, depth: 0),
    Slot(x: 0.58, y: 0.25, size: 58, depth: 0.5),
    Slot(x: 0.90, y: 0.33, size: 64, depth: 0.3),
    Slot(x: 0.14, y: 0.27, size: 46, depth: 0.8),
    Slot(x: 0.86, y: 0.55, size: 78, depth: 0.1),
    Slot(x: 0.40, y: 0.30, size: 38, depth: 1),
    Slot(x: 0.14, y: 0.82, size: 80, depth: 0.1),
    Slot(x: 0.46, y: 0.85, size: 56, depth: 0.5),
    Slot(x: 0.80, y: 0.80, size: 96, depth: 0),
    Slot(x: 0.95, y: 0.68, size: 42, depth: 0.9),
    Slot(x: 0.62, y: 0.74, size: 40, depth: 1),
    Slot(x: 0.30, y: 0.72, size: 34, depth: 1),
  ]

  private var displayed: [UIImage] {
    guard !images.isEmpty else { return [] }
    let count = min(Self.slots.count, max(images.count, 8))
    return (0..<count).map { images[$0 % images.count] }
  }

  var body: some View {
    GeometryReader { geo in
      TimelineView(.animation) { timeline in
        let t = timeline.date.timeIntervalSinceReferenceDate
        ZStack {
          ForEach(Array(displayed.enumerated()), id: \.offset) { i, image in
            let slot = Self.slots[i]
            let phase = Double(i) * 1.37
            Image(uiImage: image)
              .resizable()
              .scaledToFill()
              .frame(width: slot.size, height: slot.size)
              .clipShape(Circle())
              .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: slot.size > 60 ? 3 : 2))
              .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
              .blur(radius: slot.depth > 0.7 ? 1.5 : 0)
              .opacity(1 - slot.depth * 0.35)
              .rotationEffect(.degrees(sin(t * 0.5 + phase) * 6))
              .scaleEffect(appeared ? 1 : 0.1)
              .opacity(appeared ? 1 : 0)
              .animation(.spring(response: 0.6, dampingFraction: 0.55).delay(0.4 + Double(i) * 0.07), value: appeared)
              .position(
                x: slot.x * geo.size.width + cos(t * 0.6 + phase) * 7,
                y: slot.y * geo.size.height + sin(t * (0.7 + slot.depth * 0.3) + phase) * 12
              )
          }
        }
      }
    }
    .allowsHitTesting(false)
    .onAppear { appeared = true }
  }
}

// MARK: - First / last live

private struct FirstLivePage: View {
  let snapshot: YearRecapSnapshot
  @State private var shown = false
  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Eyebrow(text: "FIRST & LAST", symbol: "ticket.fill").reveal(shown)
      Text("この1年は、\nここから始まった")
        .font(appFont.bold(30))
        .foregroundStyle(.white)
        .padding(.top, 20)
        .reveal(shown, delay: 0.1)

      Spacer()

      if let first = snapshot.firstLive {
        ticket(label: "FIRST", record: first, accent: Color(hex: "#7CF5D6"))
          .rotationEffect(.degrees(shown ? -4 : -20))
          .offset(x: shown ? 0 : -400)
          .animation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.3), value: shown)
      }
      if let last = snapshot.lastLive {
        ticket(label: "LAST", record: last, accent: Color(hex: "#FFE9A8"))
          .rotationEffect(.degrees(shown ? 3 : 20))
          .offset(x: shown ? 8 : 400)
          .padding(.top, 36)
          .animation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.6), value: shown)
      }

      Spacer()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear { shown = true }
  }

  /// ホームと同じチケット（`RecordRowView`）に FIRST / LAST の札を添える。
  private func ticket(label: String, record: CD_ChekiRecord, accent: Color) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text(label)
          .font(RecapFont.label(12, .black))
          .tracking(2)
          .foregroundStyle(Color(hex: "#0F3D5E"))
          .padding(.horizontal, 10)
          .padding(.vertical, 5)
          .background(Capsule().fill(accent))
        Text(verbatim: YearRecapData.shortDateText(record.date))
          .font(RecapFont.display(26, .semibold))
          .foregroundStyle(.white)
      }
      .padding(.leading, 14)
      RecordRowView(record: record)
        .shadow(color: .black.opacity(0.3), radius: 16, y: 10)
        .padding(.leading, 10)
    }
  }
}

// MARK: - Top artist

private struct TopArtistPage: View {
  let snapshot: YearRecapSnapshot
  let image: UIImage?
  let displayName: String?
  @State private var shown = false
  @State private var spin = false
  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    VStack(spacing: 0) {
      Eyebrow(text: "TOP ARTIST", symbol: "heart.fill").reveal(shown)
      Text("今年いちばん\n会いに行ったのは")
        .font(appFont.bold(26))
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(.top, 18)
        .reveal(shown, delay: 0.1)

      Spacer()

      ZStack {
        Circle()
          .strokeBorder(
            AngularGradient(colors: [Color(hex: "#FFE9A8"), Color(hex: "#FF6FB5"), Color(hex: "#4CC9F0"), Color(hex: "#FFE9A8")], center: .center),
            lineWidth: 6
          )
          .frame(width: 236, height: 236)
          .rotationEffect(.degrees(spin ? 360 : 0))

        Group {
          if let image {
            Image(uiImage: image).resizable().scaledToFill()
          } else {
            ZStack {
              LinearGradient(colors: [Color(hex: "#FF9ECF"), Color(hex: "#7209B7")], startPoint: .topLeading, endPoint: .bottomTrailing)
              Image(systemName: "music.mic")
                .font(.system(size: 70, weight: .bold))
                .foregroundStyle(.white)
            }
          }
        }
        .frame(width: 210, height: 210)
        .clipShape(Circle())

        Image(systemName: "crown.fill")
          .font(.system(size: 44))
          .foregroundStyle(LinearGradient(colors: [Color(hex: "#FFF3B0"), Color(hex: "#FFB800")], startPoint: .top, endPoint: .bottom))
          .shadow(color: .orange.opacity(0.6), radius: 10)
          .rotationEffect(.degrees(-14))
          .offset(x: -78, y: -112)
          .scaleEffect(shown ? 1 : 0.2)
          .animation(.spring(response: 0.5, dampingFraction: 0.5).delay(0.9), value: shown)
      }
      .scaleEffect(shown ? 1 : 0.7)
      .opacity(shown ? 1 : 0)
      .animation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.3), value: shown)

      Text(displayName ?? snapshot.topArtist?.name ?? "")
        .font(appFont.bold(34))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .padding(.top, 28)
        .reveal(shown, delay: 0.6)

      Spacer()

      HStack(alignment: .lastTextBaseline, spacing: 4) {
        Text(verbatim: "\(snapshot.topArtist?.count ?? 0)")
          .font(RecapFont.display(76, .semibold))
          .foregroundStyle(heroGradient)
        Text("回も会いに行きました")
          .font(appFont.bold(18))
          .foregroundStyle(.white)
      }
      .reveal(shown, delay: 1.0)
    }
    .frame(maxWidth: .infinity)
    .onAppear {
      shown = true
      withAnimation(.linear(duration: 8).repeatForever(autoreverses: false)) { spin = true }
    }
  }
}

// MARK: - Busiest month

private struct BusiestMonthPage: View {
  let snapshot: YearRecapSnapshot
  @State private var shown = false
  @Environment(\.appFontChoice) private var appFont

  private var maxCount: Int { max(snapshot.monthlyBuckets.map(\.count).max() ?? 1, 1) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Eyebrow(text: "HOTTEST MONTH", symbol: "flame.fill").reveal(shown)
      Text("いちばん熱かったのは")
        .font(appFont.bold(24))
        .foregroundStyle(.white)
        .padding(.top, 20)
        .reveal(shown, delay: 0.1)

      if let month = snapshot.busiestMonth {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
          Text(verbatim: "\(month.id)")
            .font(RecapFont.display(170, .semibold))
            .tracking(-5)
            .foregroundStyle(LinearGradient(colors: [Color(hex: "#FFF3B0"), Color(hex: "#FF8A3D")], startPoint: .top, endPoint: .bottom))
            .shadow(color: Color(hex: "#FF3E3E").opacity(0.6), radius: 20)
          Text("月")
            .font(appFont.bold(44))
            .foregroundStyle(.white)
        }
        .reveal(shown, delay: 0.25)

        Text("\(month.count)本のライブで燃え尽きた")
          .font(appFont.bold(17))
          .foregroundStyle(.white.opacity(0.9))
          .reveal(shown, delay: 0.4)
      }

      Spacer()

      HStack(alignment: .bottom, spacing: 6) {
        ForEach(Array(snapshot.monthlyBuckets.enumerated()), id: \.element.id) { offset, bucket in
          let isPeak = bucket.id == snapshot.busiestMonth?.id
          VStack(spacing: 6) {
            if isPeak {
              Image(systemName: "flame.fill")
                .font(.system(size: 16))
                .foregroundStyle(Color(hex: "#FFD36E"))
                .symbolEffect(.bounce, value: shown)
            }
            RoundedRectangle(cornerRadius: 5)
              .fill(
                isPeak
                  ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FFF3B0"), Color(hex: "#FF8A3D")], startPoint: .top, endPoint: .bottom))
                  : AnyShapeStyle(Color.white.opacity(0.28))
              )
              .frame(height: shown ? max(CGFloat(bucket.count) / CGFloat(maxCount) * 150, 6) : 6)
              .animation(.spring(response: 0.6, dampingFraction: 0.7).delay(0.5 + Double(offset) * 0.05), value: shown)
            Text(verbatim: "\(bucket.id)")
              .font(RecapFont.label(11, .bold))
              .foregroundStyle(.white.opacity(isPeak ? 1 : 0.6))
          }
          .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 200, alignment: .bottom)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onAppear { shown = true }
  }
}

// MARK: - Top venue

/// 地図に刺す会場ピン。座標が保存されていない会場は会場名で MapKit 検索して補う。
struct RecapVenuePin: Identifiable {
  let id: String
  let name: String
  let count: Int
  let coordinate: CLLocationCoordinate2D

  /// 並び（先頭 = TOP VENUE）は保ったまま、座標が決まらなかった会場は落とす。
  static func resolve(_ venues: [YearRecapVenue]) async -> [RecapVenuePin] {
    var pins: [RecapVenuePin] = []
    for venue in venues {
      var coordinate: CLLocationCoordinate2D?
      if let latitude = venue.latitude, let longitude = venue.longitude {
        coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
      } else {
        coordinate = await search(venue.name)
      }
      if let coordinate {
        pins.append(RecapVenuePin(id: venue.name, name: venue.name, count: venue.count, coordinate: coordinate))
      }
    }
    return pins
  }

  private static func search(_ name: String) async -> CLLocationCoordinate2D? {
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = name
    request.resultTypes = .pointOfInterest
    request.region = MKCoordinateRegion(
      center: CLLocationCoordinate2D(latitude: 36.2048, longitude: 138.2529),
      latitudinalMeters: 2_000_000,
      longitudinalMeters: 2_000_000
    )
    let response = try? await MKLocalSearch(request: request).start()
    return response?.mapItems.first?.placemark.coordinate
  }
}

private struct TopVenuePage: View {
  let snapshot: YearRecapSnapshot
  let pins: [RecapVenuePin]
  @State private var shown = false
  @State private var ripple = false
  @Environment(\.appFontChoice) private var appFont

  /// 先頭ピンが TOP VENUE の座標を取れたときだけ地図を出す。
  private var topPin: RecapVenuePin? {
    pins.first { $0.name == snapshot.topVenue?.name }
  }

  var body: some View {
    VStack(spacing: 0) {
      Eyebrow(text: "TOP VENUE", symbol: "mappin.and.ellipse").reveal(shown)
      Text("ホームと呼べる会場")
        .font(appFont.bold(26))
        .foregroundStyle(.white)
        .padding(.top, 18)
        .reveal(shown, delay: 0.1)

      Spacer(minLength: 20)

      if let topPin {
        RecapVenueMap(top: topPin, pins: pins)
          .frame(height: 360)
          .transition(.opacity.combined(with: .scale(scale: 0.95)))
          .padding(.bottom, 24)
      } else {
        fallbackPin
      }

      Text(snapshot.topVenue?.name ?? "")
        .font(appFont.bold(34))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .reveal(shown, delay: 0.6)

      Spacer(minLength: 12)

      HStack(alignment: .lastTextBaseline, spacing: 4) {
        Text(verbatim: "\(snapshot.topVenue?.count ?? 0)")
          .font(RecapFont.display(76, .semibold))
          .foregroundStyle(heroGradient)
        Text("回 通いました")
          .font(appFont.bold(18))
          .foregroundStyle(.white)
      }
      .reveal(shown, delay: 0.9)

      Text("全部で\(snapshot.summary.totalVenues)か所の会場へ")
        .font(appFont.regular(14))
        .foregroundStyle(.white.opacity(0.75))
        .padding(.top, 6)
        .reveal(shown, delay: 1.0)
    }
    .frame(maxWidth: .infinity)
    .animation(.easeInOut(duration: 0.4), value: topPin?.id)
    .onAppear {
      shown = true
      ripple = true
    }
  }

  /// 座標が取れない会場（手入力のみ・検索失敗）のときの従来演出。
  private var fallbackPin: some View {
    VStack(spacing: 0) {
      ZStack {
        ForEach(0..<3, id: \.self) { i in
          Circle()
            .stroke(Color(hex: "#93C5FD").opacity(ripple ? 0 : 0.7), lineWidth: 2)
            .frame(width: 80, height: 80)
            .scaleEffect(ripple ? 3 : 0.6)
            .animation(.easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(i) * 0.8), value: ripple)
        }
        Image(systemName: "mappin.circle.fill")
          .font(.system(size: 96))
          .foregroundStyle(.white, Color(hex: "#F72585"))
          .shadow(color: Color(hex: "#F72585").opacity(0.6), radius: 18)
          .offset(y: shown ? 0 : -200)
          .animation(.spring(response: 0.6, dampingFraction: 0.55).delay(0.2), value: shown)
      }
      .frame(height: 260)
    }
  }
}

/// 今年行った会場を全部刺した地図。日本全体の俯瞰から TOP VENUE へ 3D で寄っていき、
/// 着いたところでピンが落ちる。ストーリーのタップ送りを邪魔しないよう地図は操作不可。
private struct RecapVenueMap: View {
  let top: RecapVenuePin
  let pins: [RecapVenuePin]

  @State private var fly = false
  @State private var arrived = false
  @State private var ripple = false

  private static let flightDuration = 2.8

  /// 全ピンの重心（日本全体を見せる俯瞰の中心）。
  private static func overviewCenter(_ pins: [RecapVenuePin]) -> CLLocationCoordinate2D {
    guard !pins.isEmpty else { return CLLocationCoordinate2D(latitude: 36.2048, longitude: 138.2529) }
    let latitude = pins.map(\.coordinate.latitude).reduce(0, +) / Double(pins.count)
    let longitude = pins.map(\.coordinate.longitude).reduce(0, +) / Double(pins.count)
    return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
  }

  var body: some View {
    Map(
      initialPosition: .camera(MapCamera(centerCoordinate: Self.overviewCenter(pins), distance: 2_400_000)),
      interactionModes: []
    ) {
      ForEach(pins.filter { $0.id != top.id }) { pin in
        Annotation(pin.name, coordinate: pin.coordinate, anchor: .center) {
          Circle()
            .fill(Color(hex: "#A78BFA"))
            .frame(width: 12, height: 12)
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .shadow(color: Color(hex: "#A78BFA").opacity(0.8), radius: 6)
        }
        .annotationTitles(.hidden)
      }
      Annotation(top.name, coordinate: top.coordinate, anchor: .bottom) {
        topMarker
      }
      .annotationTitles(.hidden)
    }
    .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
    // 位置を直接書き換えると遠距離では瞬間移動になるので、キーフレームで「引き → 寄り → 傾け」を描く
    .mapCameraKeyframeAnimator(trigger: fly) { _ in
      KeyframeTrack(\MapCamera.centerCoordinate) {
        CubicKeyframe(top.coordinate, duration: Self.flightDuration)
      }
      KeyframeTrack(\MapCamera.distance) {
        CubicKeyframe(80_000, duration: Self.flightDuration * 0.55)
        CubicKeyframe(1_100, duration: Self.flightDuration * 0.45)
      }
      KeyframeTrack(\MapCamera.pitch) {
        LinearKeyframe(0, duration: Self.flightDuration * 0.5)
        CubicKeyframe(62, duration: Self.flightDuration * 0.5)
      }
      KeyframeTrack(\MapCamera.heading) {
        CubicKeyframe(24, duration: Self.flightDuration)
      }
    }
    .mapControls {
      MapCompass().mapControlVisibility(.hidden)
    }
    .environment(\.colorScheme, .dark)
    .allowsHitTesting(false)
    .clipShape(RoundedRectangle(cornerRadius: 28))
    .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
    .shadow(color: Color(hex: "#3B82F6").opacity(0.5), radius: 24, y: 10)
    .overlay(alignment: .topLeading) {
      HStack(spacing: 6) {
        Image(systemName: "mappin.and.ellipse")
        Text(verbatim: "\(pins.count) VENUES")
          .font(RecapFont.label(12, .black))
          .tracking(1.6)
      }
      .font(.system(size: 11, weight: .bold))
      .foregroundStyle(.white)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background(.black.opacity(0.45), in: Capsule())
      .padding(14)
    }
    .task {
      try? await Task.sleep(for: .milliseconds(600))
      fly = true
      try? await Task.sleep(for: .seconds(Self.flightDuration))
      HapticsPreferenceService.shared.impact(.medium)
      arrived = true
      ripple = true
    }
  }

  private var topMarker: some View {
    ZStack(alignment: .bottom) {
      ForEach(0..<2, id: \.self) { i in
        Ellipse()
          .stroke(Color(hex: "#F72585").opacity(ripple ? 0 : 0.8), lineWidth: 2)
          .frame(width: 40, height: 16)
          .scaleEffect(ripple ? 3 : 0.5)
          .animation(.easeOut(duration: 2).repeatForever(autoreverses: false).delay(Double(i) * 1), value: ripple)
          .offset(y: 8)
      }
      Image(systemName: "mappin.circle.fill")
        .font(.system(size: 54))
        .foregroundStyle(.white, Color(hex: "#F72585"))
        .shadow(color: Color(hex: "#F72585").opacity(0.7), radius: 14)
        .background(alignment: .bottom) {
          Capsule().fill(.white).frame(width: 4, height: 20).offset(y: 18)
        }
        .offset(y: arrived ? -16 : -260)
        .opacity(arrived ? 1 : 0)
        .animation(.spring(response: 0.55, dampingFraction: 0.5), value: arrived)
    }
    .frame(width: 140, height: 120, alignment: .bottom)
  }
}

// MARK: - Top song

private struct TopSongPage: View {
  let snapshot: YearRecapSnapshot
  let artwork: UIImage?
  let artistDisplayName: String?
  @ObservedObject var preview: RecapPreviewPlayer
  @State private var shown = false
  @State private var spin = false
  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    VStack(spacing: 0) {
      Eyebrow(text: "TOP SONG", symbol: "music.note").reveal(shown)
      Text("今年いちばん\n生で聴いた曲")
        .font(appFont.bold(26))
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(.top, 18)
        .reveal(shown, delay: 0.1)

      Spacer()

      ZStack {
        // 回転する CD（ジャケ写をレーベル面に）
        Circle()
          .fill(
            AngularGradient(
              colors: [Color(hex: "#E0E0E0"), Color(hex: "#9E9E9E"), Color(hex: "#F5F5F5"), Color(hex: "#BDBDBD"), Color(hex: "#E0E0E0")],
              center: .center
            )
          )
          .frame(width: 250, height: 250)
          .shadow(color: Color(hex: "#FF4D8D").opacity(0.5), radius: 30)
        ForEach(1..<5, id: \.self) { i in
          Circle()
            .stroke(.black.opacity(0.06), lineWidth: 1)
            .frame(width: 250 - CGFloat(i) * 22)
        }
        Group {
          if let artwork {
            Image(uiImage: artwork).resizable().scaledToFill()
          } else {
            ZStack {
              LinearGradient(colors: [Color(hex: "#FF4D8D"), Color(hex: "#7B2FF7")], startPoint: .topLeading, endPoint: .bottomTrailing)
              Image(systemName: "music.note")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
            }
          }
        }
        .frame(width: 120, height: 120)
        .clipShape(Circle())
        Circle()
          .fill(Color(hex: "#0D0D0D"))
          .frame(width: 20, height: 20)
      }
      .rotationEffect(.degrees(spin ? 360 : 0))
      .scaleEffect(shown ? 1 : 0.5)
      .opacity(shown ? 1 : 0)
      .animation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.2), value: shown)
      .overlay(alignment: .topTrailing) {
        Image(systemName: "music.quarternote.3")
          .font(.system(size: 30, weight: .bold))
          .foregroundStyle(.white)
          .offset(x: 20, y: shown ? -20 : 20)
          .opacity(shown ? 1 : 0)
          .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true).delay(0.8), value: shown)
      }

      Text(snapshot.topSong?.name ?? "")
        .font(appFont.bold(32))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .padding(.top, 32)
        .reveal(shown, delay: 0.6)
      if let artistDisplayName {
        Text(artistDisplayName)
          .font(appFont.regular(16))
          .foregroundStyle(.white.opacity(0.75))
          .padding(.top, 6)
          .reveal(shown, delay: 0.7)
      }

      if preview.isAvailable {
        previewButton
          .padding(.top, 18)
          .transition(.scale.combined(with: .opacity))
      }

      Spacer()

      HStack(alignment: .lastTextBaseline, spacing: 4) {
        Text(verbatim: "\(snapshot.topSong?.count ?? 0)")
          .font(RecapFont.display(76, .semibold))
          .foregroundStyle(heroGradient)
        Text("回 セトリで出会った")
          .font(appFont.bold(18))
          .foregroundStyle(.white)
      }
      .reveal(shown, delay: 0.9)
    }
    .frame(maxWidth: .infinity)
    .animation(.spring(response: 0.5, dampingFraction: 0.7), value: preview.isAvailable)
    .onAppear {
      shown = true
      withAnimation(.linear(duration: 6).repeatForever(autoreverses: false)) { spin = true }
    }
  }

  private var previewButton: some View {
    Button {
      HapticsPreferenceService.shared.impact(.light)
      preview.toggle()
    } label: {
      HStack(spacing: 10) {
        Image(systemName: preview.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(Color(hex: "#3A0A1F"))
          .frame(width: 30, height: 30)
          .background(Circle().fill(.white))
        EqualizerBars(active: preview.isPlaying)
        Text(preview.isPlaying ? "NOW PLAYING" : "PREVIEW")
          .font(RecapFont.label(12, .black))
          .tracking(1.6)
          .foregroundStyle(.white)
      }
      .padding(.leading, 6)
      .padding(.trailing, 16)
      .padding(.vertical, 6)
      .background(Capsule().fill(.white.opacity(0.16)))
      .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(preview.isPlaying ? "プレビューを停止" : "プレビューを再生")
  }
}

/// 再生中だけ揺れるイコライザー。
private struct EqualizerBars: View {
  let active: Bool

  var body: some View {
    TimelineView(.animation(paused: !active)) { timeline in
      let t = timeline.date.timeIntervalSinceReferenceDate
      HStack(alignment: .center, spacing: 3) {
        ForEach(0..<4, id: \.self) { i in
          let level = active ? 0.35 + 0.65 * abs(sin(t * (3.1 + Double(i) * 0.9) + Double(i))) : 0.3
          Capsule()
            .fill(Color(hex: "#FF4D8D"))
            .frame(width: 3, height: 16 * level)
        }
      }
      .frame(height: 16)
    }
  }
}

// MARK: - Spending

private struct SpendingPage: View {
  let snapshot: YearRecapSnapshot
  @State private var shown = false
  @State private var revealed = false
  @State private var amount: Double = 0
  @State private var floatUp = false
  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    VStack(spacing: 0) {
      Eyebrow(text: "INVESTMENT", symbol: "yensign.circle.fill").reveal(shown)
      Text("推しへの投資額は…")
        .font(appFont.bold(26))
        .foregroundStyle(.white)
        .padding(.top, 18)
        .reveal(shown, delay: 0.1)

      Spacer()

      ZStack {
        ForEach(0..<7, id: \.self) { i in
          Image(systemName: i.isMultiple(of: 2) ? "yensign.circle.fill" : "heart.fill")
            .font(.system(size: CGFloat(18 + (i % 3) * 8)))
            .foregroundStyle(i.isMultiple(of: 2) ? Color(hex: "#FFF3B0") : Color(hex: "#FF6FB5"))
            .offset(x: CGFloat(i - 3) * 46, y: floatUp ? -150 - CGFloat(i % 3) * 30 : -60)
            .opacity(revealed ? 1 : 0)
            .animation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true).delay(Double(i) * 0.15), value: floatUp)
        }

        if revealed {
          HStack(alignment: .lastTextBaseline, spacing: 4) {
            Text(verbatim: "¥")
              .font(RecapFont.display(44, .medium))
            CountUpText(value: amount, font: RecapFont.display(82, .semibold), grouped: true)
              .minimumScaleFactor(0.4)
              .lineLimit(1)
          }
          .foregroundStyle(LinearGradient(colors: [.white, Color(hex: "#FFF3B0")], startPoint: .top, endPoint: .bottom))
          .shadow(color: Color(hex: "#FF9F1C").opacity(0.8), radius: 20)
          .transition(.scale.combined(with: .opacity))
        } else {
          Button {
            HapticsPreferenceService.shared.impact(.heavy)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { revealed = true }
            withAnimation(.easeOut(duration: 1.4)) { amount = snapshot.totalSpending }
            floatUp = true
          } label: {
            VStack(spacing: 12) {
              Image(systemName: "gift.fill")
                .font(.system(size: 64))
                .symbolEffect(.pulse, options: .repeating)
              Text("タップしてひらく")
                .font(appFont.bold(16))
            }
            .foregroundStyle(.white)
            .padding(36)
            .background(Circle().fill(.white.opacity(0.18)))
          }
          .buttonStyle(.plain)
          .reveal(shown, delay: 0.3)
        }
      }
      .frame(height: 260)

      Spacer()

      Text(revealed ? "ぜんぶ、最高の思い出への投資。" : "金額は自分だけに見えます")
        .font(appFont.bold(16))
        .foregroundStyle(.white.opacity(0.9))
        .reveal(shown, delay: 0.5)
      Text("右をタップして次へ")
        .font(appFont.regular(12))
        .foregroundStyle(.white.opacity(0.6))
        .padding(.top, 8)
        .opacity(revealed ? 1 : 0)
    }
    .frame(maxWidth: .infinity)
    .onAppear { shown = true }
  }
}

// MARK: - Summary + share

private struct SummaryPage: View {
  let card: YearRecapShareCardView
  let onSave: () -> Void
  let onStories: () -> Void
  let onShare: () -> Void

  @State private var shown = false
  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    VStack(spacing: 18) {
      Text("今年もおつかれさまでした")
        .font(appFont.bold(22))
        .foregroundStyle(.white)
        .reveal(shown)

      GeometryReader { geo in
        let scale = min(geo.size.width / YearRecapShareCardView.canvasSize.width, geo.size.height / YearRecapShareCardView.canvasSize.height)
        card
          .scaleEffect(scale)
          .frame(width: YearRecapShareCardView.canvasSize.width * scale, height: YearRecapShareCardView.canvasSize.height * scale)
          .clipShape(RoundedRectangle(cornerRadius: 20))
          .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .rotation3DEffect(.degrees(shown ? 0 : 25), axis: (x: 1, y: 0, z: 0))
      .opacity(shown ? 1 : 0)
      .animation(.spring(response: 0.8, dampingFraction: 0.75).delay(0.15), value: shown)

      HStack(spacing: 12) {
        shareButton(title: "保存", symbol: "arrow.down.to.line", action: onSave)
        shareButton(title: "ストーリーズ", symbol: "camera.circle.fill", action: onStories)
        shareButton(title: "その他", symbol: "square.and.arrow.up", action: onShare)
      }
      .reveal(shown, delay: 0.4)
    }
    .onAppear { shown = true }
  }

  private func shareButton(title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 6) {
        Image(systemName: symbol)
          .font(.system(size: 20, weight: .bold))
        Text(title)
          .font(appFont.bold(12))
      }
      .foregroundStyle(Color(hex: "#2A1460"))
      .frame(maxWidth: .infinity)
      .padding(.vertical, 14)
      .background(RoundedRectangle(cornerRadius: 16).fill(.white))
    }
    .buttonStyle(.plain)
  }
}
