import SwiftUI
import CoreData

private let accentPurple = Color(red: 0.604, green: 0.486, blue: 0.973)
/// Matches CollectionScreen.tsx's FREE_TICKET_LIMIT / RecordListView.
private let freeTicketLimit = 3

struct ContentView: View {
  @State private var selectedTab = 0
  @State private var showingMyPage = false
  @State private var showingAddBubble = false
  @State private var showingScreenshotImport = false
  @State private var showingCreateSheet = false
  @State private var showingPaywall = false
  @State private var createdRecord: CD_ChekiRecord?
  /// Foundation Models の可用性はタップごとに聞くと遅くなるので起動時に一度だけ。
  @State private var screenshotImportAvailable = false
  @Environment(\.openURL) private var openURL

  // タブごとのナビゲーション経路。子ページ（ライブ詳細・アーティスト詳細
  // など）に入っているタブではアバターボタンを隠す判定に使う——子ページ
  // では戻るボタンと同じ位置になり邪魔なため。
  @State private var homePath = NavigationPath()
  @State private var calendarPath = NavigationPath()
  @State private var reportPath = NavigationPath()

  @FetchRequest(
    sortDescriptors: [
      NSSortDescriptor(keyPath: \CD_ChekiRecord.date, ascending: false),
    ]
  ) private var records: FetchedResults<CD_ChekiRecord>

  private var isAtTabRoot: Bool {
    switch selectedTab {
    case 0: homePath.isEmpty
    case 1: calendarPath.isEmpty
    case 2: reportPath.isEmpty
    default: true
    }
  }

  private var isOverFreeTicketLimit: Bool {
    !PurchasesService.shared.isPremium && records.count >= freeTicketLimit
  }

  // アバターボタンに表示するプロフィール画像。SettingsView と同じ
  // CD_UserProfile.avatarImageData を参照する（設定済みならそちらを優先）。
  @FetchRequest(sortDescriptors: []) private var profiles: FetchedResults<CD_UserProfile>
  private var avatarImage: UIImage? {
    profiles.first?.avatarImageData.flatMap(UIImage.init(data:))
  }

  var body: some View {
    // Bound inside `body` rather than stored: `MigrationCoordinator` is
    // main-actor isolated, and a stored-property initializer would run
    // outside that isolation.
    let migration = MigrationCoordinator.shared

    ZStack(alignment: .topLeading) {
      tabs
        .zIndex(0)

      if isAtTabRoot {
        avatarButton
          .zIndex(1)
          .transition(.opacity)
      }

      if showingMyPage {
        SettingsView(onClose: closeMyPage)
          // MyPage grows out of the avatar button's corner rather than
          // sliding in as a sheet — anchoring the scale at .topLeading
          // makes both dimensions expand away from that fixed corner,
          // i.e. diagonally toward the bottom-right.
          .transition(.scale(scale: 0.01, anchor: .topLeading).combined(with: .opacity))
          .zIndex(2)
      }
    }
    .withAppFont()
    .withAppBgColor()
    .overlay {
      if migration.isBusy {
        MigrationOverlayView(phase: migration.phase)
      }
    }
    .animation(.easeInOut(duration: 0.2), value: migration.isBusy)
    .animation(.spring(response: 0.45, dampingFraction: 0.86), value: showingMyPage)
    .animation(.easeInOut(duration: 0.2), value: isAtTabRoot)
    .onAppear {
      screenshotImportAvailable = TicketScreenshotAvailability.isAvailable
    }
    // `initial: true` so a cold launch via the shortcut (flag already set
    // before this view exists) is handled too, not just warm/background
    // taps that flip the flag while the view is already on screen.
    .onChange(of: ShortcutItemService.shared.pendingFeedbackRequest, initial: true) { _, isPending in
      guard isPending else { return }
      openMyPage()
      openURL(feedbackURL)
      ShortcutItemService.shared.clearPendingFeedbackRequest()
    }
    .sheet(isPresented: $showingScreenshotImport, onDismiss: {
      openCreatedRecordIfNeeded()
    }) {
      TicketScreenshotImportView(
        onCreated: { createdRecord = $0 },
        onSwitchToManual: {
          Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            showingCreateSheet = true
          }
        }
      )
    }
    .sheet(isPresented: $showingCreateSheet, onDismiss: {
      openCreatedRecordIfNeeded()
    }) {
      RecordCreateView { createdRecord = $0 }
    }
    .sheet(isPresented: $showingPaywall) {
      PaywallView()
    }
  }

  private func openMyPage() {
    showingAddBubble = false
    showingMyPage = true
  }

  private func closeMyPage() {
    showingMyPage = false
  }

  private func openCreatedRecordIfNeeded() {
    guard let createdRecord else { return }
    self.createdRecord = nil
    selectedTab = 0
    homePath.append(createdRecord)
  }

  // どのタブからでもマイページへ飛べる、左上固定の丸いアバターボタン。
  // 高さはシステムナビの 44pt 行に揃え、セーフエリア上端からの追加
  // パディングは付けない。
  private var avatarButton: some View {
    Button {
      HapticsPreferenceService.shared.impact(.light)
      openMyPage()
    } label: {
      avatarIcon
        .frame(width: 44, height: 44)
    }
    .buttonStyle(.plain)
    .modifier(GlassCircleBackground())
    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
    .padding(.leading, 16)
  }

  @ViewBuilder
  private var avatarIcon: some View {
    if let avatarImage {
      Image(uiImage: avatarImage)
        .resizable()
        .scaledToFill()
        .frame(width: 44, height: 44)
        .clipShape(Circle())
    } else {
      HugeIconView(icon: HugeIcons.user, size: 20)
        .foregroundStyle(.primary)
    }
  }

  private var tabs: some View {
    TabView(selection: $selectedTab) {
      NavigationStack(path: $homePath) {
        RecordListView(
          path: $homePath,
          showingAddBubble: $showingAddBubble,
          onRequestAdd: requestAddTicket,
          onChooseScreenshot: { chooseAddOption { showingScreenshotImport = true } },
          onChooseManual: { chooseAddOption { showingCreateSheet = true } }
        )
      }
      .tag(0)
      .tabItem {
        Label("Home", image: selectedTab == 0 ? "Home Active" : "Home")
      }

      CalendarView(path: $calendarPath)
        .tag(1)
        .tabItem {
          Label("Calendar", image: selectedTab == 1 ? "Calendar Active" : "Calendar")
        }

      StatisticsView(path: $reportPath)
        .tag(2)
        .tabItem {
          Label("Report", image: selectedTab == 2 ? "Chart Active" : "Chart")
        }
    }
    .tint(accentPurple)
    // Ports FloatingTabBar.tsx's medium-impact haptic on tab switches.
    .onChange(of: selectedTab) { _, _ in
      HapticsPreferenceService.shared.impact(.medium)
      withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
        showingAddBubble = false
      }
    }
  }

  // MARK: - Add actions

  private func requestAddTicket() {
    HapticsPreferenceService.shared.impact(.light)
    if isOverFreeTicketLimit {
      showingAddBubble = false
      showingPaywall = true
      return
    }
    guard screenshotImportAvailable else {
      showingAddBubble = false
      showingCreateSheet = true
      return
    }
    withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
      showingAddBubble.toggle()
    }
  }

  private func chooseAddOption(_ present: @escaping () -> Void) {
    HapticsPreferenceService.shared.impact(.light)
    withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
      showingAddBubble = false
    }
    present()
  }
}

/// iOS 26's Liquid Glass (`.glassEffect`) on supported OS versions, falling
/// back to a plain material circle below that — deployment target is 17.6.
private struct GlassCircleBackground: ViewModifier {
  func body(content: Content) -> some View {
    if #available(iOS 26.0, *) {
      content.glassEffect(.regular.interactive(), in: Circle())
    } else {
      content
        .background(.ultraThinMaterial, in: Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
  }
}

#Preview {
  ContentView()
}
