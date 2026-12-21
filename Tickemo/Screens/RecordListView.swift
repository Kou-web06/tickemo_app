import SwiftUI
import CoreData

enum RecordFilter: String, CaseIterable {
  case all
  case upcoming
  case past

  var label: String {
    switch self {
    case .all: "All"
    case .upcoming: "Upcoming"
    case .past: "Past"
    }
  }
}

enum RecordViewMode {
  case list
  case grid
}

private let addFABAccent = Color(red: 0.604, green: 0.486, blue: 0.973)

struct RecordListView: View {
  /// ホームタブの NavigationStack の経路。新規追加したチケットの詳細を開くのに使う。
  @Binding var path: NavigationPath
  /// 右下 FAB から出るスクショ／手動のバブル。
  @Binding var showingAddBubble: Bool
  /// 右下 FAB / 空状態 CTA → ContentView 側のバブル／シート。
  var onRequestAdd: () -> Void
  var onChooseScreenshot: () -> Void
  var onChooseManual: () -> Void

  @Environment(\.managedObjectContext) private var viewContext
  @Environment(\.colorScheme) private var systemColorScheme

  @FetchRequest(
    sortDescriptors: [
      NSSortDescriptor(keyPath: \CD_ChekiRecord.date, ascending: false),
      NSSortDescriptor(keyPath: \CD_ChekiRecord.createdAt, ascending: false),
    ]
  ) private var records: FetchedResults<CD_ChekiRecord>

  @State private var filter: RecordFilter = .all
  @State private var viewMode: RecordViewMode = .list

  private let filterAccent = Color(red: 0.604, green: 0.486, blue: 0.973)

  private var isDarkMode: Bool {
    ThemePreferenceService.shared.effectiveIsDark(systemIsDark: systemColorScheme == .dark)
  }

  private var palette: CollectionPalette { CollectionPalette(isDarkMode: isDarkMode) }

  private let gridColumns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible())]

  private var artistTiles: [ArtistGrouping.Tile] {
    ArtistGrouping.tiles(from: filteredRecords)
  }

  private static let jstCalendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return cal
  }()

  private var todayJST: Date { Self.jstCalendar.startOfDay(for: Date()) }

  private var filteredRecords: [CD_ChekiRecord] {
    let today = todayJST
    let source: [CD_ChekiRecord]
    switch filter {
    case .all:
      source = Array(records)
    case .upcoming:
      source = records.filter {
        guard let d = DateFormatting.date(from: $0.date) else { return false }
        return d >= today
      }
    case .past:
      source = records.filter {
        guard let d = DateFormatting.date(from: $0.date) else { return false }
        return d < today
      }
    }
    var upcoming: [CD_ChekiRecord] = []
    var past: [CD_ChekiRecord] = []
    for r in source {
      if let d = DateFormatting.date(from: r.date), d >= today {
        upcoming.append(r)
      } else {
        past.append(r)
      }
    }
    upcoming.sort {
      (DateFormatting.date(from: $0.date) ?? .distantPast) < (DateFormatting.date(from: $1.date) ?? .distantPast)
    }
    past.sort {
      (DateFormatting.date(from: $0.date) ?? .distantPast) > (DateFormatting.date(from: $1.date) ?? .distantPast)
    }
    return upcoming + past
  }

  private var nextLiveRecord: CD_ChekiRecord? {
    guard viewMode == .list else { return nil }
    return NextLiveCardData.nextLiveRecord(from: Array(records))
  }

  private var firstUpNextRecordID: NSManagedObjectID? {
    let today = todayJST
    return filteredRecords.first { record in
      guard let date = DateFormatting.date(from: record.date) else { return false }
      return date >= today
    }?.objectID
  }

  private var firstPastEventsRecordID: NSManagedObjectID? {
    let today = todayJST
    return filteredRecords.first { record in
      guard let date = DateFormatting.date(from: record.date) else { return false }
      return date < today
    }?.objectID
  }

  private var ticketWord: String { records.count == 1 ? "Ticket" : "Tickets" }

  private var yearRecapSnapshot: YearRecapSnapshot? {
    YearRecapData.cardSnapshot(records: Array(records), now: Date())
  }

  @Environment(\.appFontChoice) private var appFont
  @Environment(\.appBgColor) private var bgColor

  var body: some View {
    Group {
      switch viewMode {
      case .list:
        if filteredRecords.isEmpty {
          // フィルタータブは常に表示 — 空状態でもここに置くことで、
          // Upcoming/Past が0件でもタブが消えて戻れなくなるのを防ぐ。
          // スクロールする中身が無いのでリストに入れず素の VStack でよい。
          VStack(alignment: .leading, spacing: 0) {
            filterTabBar
              .padding(.horizontal, 16)
              .padding(.top, 12)
              .padding(.bottom, 8)
            if let yearRecapSnapshot {
              YearRecapCardView(snapshot: yearRecapSnapshot)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            emptyState
          }
        } else {
          // フィルタータブはリストの先頭行として、他のコンテンツと
          // 一緒にスクロールする（固定・コンパクト化はしない）。
          listContent
        }
      case .grid:
        if artistTiles.isEmpty {
          HugeIconUnavailableView(
            title: "アーティストがまだいません",
            icon: HugeIcons.userMultiple02,
            description: Text("アーティスト名を登録したチケットがここに表示されます")
          )
        } else {
          ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 16) {
              ForEach(artistTiles) { tile in
                NavigationLink(value: ArtistRoute(name: tile.name)) {
                  ArtistGridItemView(tile: tile)
                }
                .buttonStyle(.plain)
              }
            }
            .padding(16)
          }
        }
      }
    }
    // 大タイトル → スクロールで自動的にナビバー中央へコンパクト収縮。
    // 追加は右下 FAB（システム TabBar の直上）＋バブル。
    .navigationTitle("\(records.count) \(ticketWord)")
    .navigationBarTitleDisplayMode(.large)
    .navigationDestination(for: CD_ChekiRecord.self) { record in
      RecordDetailView(record: record)
    }
    .navigationDestination(for: ArtistRoute.self) { route in
      ArtistDetailView(artistName: route.name)
    }
    .background(bgColor ?? palette.screenBackground)
    .overlay {
      if showingAddBubble && path.isEmpty {
        Color.black.opacity(0.18)
          .ignoresSafeArea()
          .contentShape(Rectangle())
          .onTapGesture {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.9)) {
              showingAddBubble = false
            }
          }
      }
    }
    // alignment 付き overlay にしないと FAB が中央に寄る
    .overlay(alignment: .bottomTrailing) {
      if path.isEmpty {
        addFABChrome
          .padding(.trailing, 20)
          .padding(.bottom, 12)
      }
    }
    .onAppear {
      WidgetReloaderService.sync(records: Array(records))
      ArtistImageStore.shared.seed(from: Array(records))
    }
    .onChange(of: records.count) { _, _ in
      WidgetReloaderService.sync(records: Array(records))
      ArtistImageStore.shared.seed(from: Array(records))
    }
    .onChange(of: path.count) { _, _ in
      if !path.isEmpty {
        showingAddBubble = false
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave, object: viewContext)) { _ in
      WidgetReloaderService.sync(records: Array(records))
    }
  }

  // MARK: - Add FAB + bubble（システム TabBar 直上・右下）

  private var addFABChrome: some View {
    VStack(alignment: .trailing, spacing: 10) {
      if showingAddBubble {
        addBubbleMenu
          .transition(
            .asymmetric(
              insertion: .scale(scale: 0.82, anchor: .bottomTrailing).combined(with: .opacity),
              removal: .opacity
            )
          )
      }

      Button {
        onRequestAdd()
      } label: {
        HugeIconView(icon: showingAddBubble ? HugeIcons.cancel01 : HugeIcons.add01, size: 22)
          .foregroundStyle(showingAddBubble ? Color.primary : Color.white)
          .frame(width: 56, height: 56)
          .contentShape(Circle())
          .rotationEffect(.degrees(showingAddBubble ? 90 : 0))
      }
      .buttonStyle(.plain)
      .background {
        if showingAddBubble {
          Circle()
            .fill(.ultraThinMaterial)
            .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        } else {
          Circle().fill(addFABAccent)
        }
      }
      .shadow(color: addFABAccent.opacity(showingAddBubble ? 0.12 : 0.35), radius: 10, y: 4)
      .accessibilityLabel(showingAddBubble ? "閉じる" : "チケットを追加")
    }
  }

  private var addBubbleMenu: some View {
    VStack(alignment: .trailing, spacing: 8) {
      addBubbleOption(title: "スクショから自動入力", action: onChooseScreenshot)
      addBubbleOption(title: "手動で入力", action: onChooseManual)
    }
  }

  private func addBubbleOption(title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.primary)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }
    .buttonStyle(.plain)
  }

  // MARK: - List mode

  private var filterTabBar: some View {
    HStack(spacing: 8) {
      ForEach(RecordFilter.allCases, id: \.self) { f in
        Button {
          filter = f
        } label: {
          Text(f.label)
            .font(appFont.bold(13))
            .foregroundStyle(filter == f ? .white : palette.primaryText)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background {
              Capsule()
                .fill(filter == f ? filterAccent : .clear)
                .overlay {
                  if filter != f {
                    Capsule()
                      .stroke(palette.primaryText.opacity(isDarkMode ? 0.3 : 0.2), lineWidth: 1)
                  }
                }
            }
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.15), value: filter)
      }
    }
  }

  private var listContent: some View {
    List {
      // ── フィルタータブ ── 他の行と同じく普通にスクロールする
      filterTabBar
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)

      // ── NextLiveCard ──
      if let nextLiveRecord {
        NextLiveCardView(record: nextLiveRecord)
          .listRowInsets(EdgeInsets())
          .listRowSeparator(.hidden)
          .listRowBackground(Color.clear)

        if !PurchasesService.shared.isPremium {
          PaywallBannerView()
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 12, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
      }

      // ── 2026 Year Recap ──
      if let yearRecapSnapshot {
        YearRecapCardView(snapshot: yearRecapSnapshot)
          .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 12, trailing: 20))
          .listRowSeparator(.hidden)
          .listRowBackground(Color.clear)
      }

      // ── レコード一覧 ──
      ForEach(filteredRecords, id: \.objectID) { record in
        VStack(alignment: .leading, spacing: 8) {
          if record.objectID == firstUpNextRecordID {
            sectionLeadLabel("Up Next")
          } else if record.objectID == firstPastEventsRecordID {
            sectionLeadLabel("Past Events")
          }
          ZStack(alignment: .leading) {
            NavigationLink(value: record) { EmptyView() }.opacity(0)
            RecordRowView(record: record)
          }
        }
        .listRowSeparator(.hidden)
        // チケットは幅からアスペクト比で高さが決まるので、左右インセットを
        // 広げるだけで比率を保ったままひと回り小さく表示される
        .listRowInsets(EdgeInsets(top: 6, leading: 24, bottom: 6, trailing: 24))
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing) {
          Button(role: .destructive) {
            delete(record)
          } label: {
            HugeIconLabel(icon: HugeIcons.delete02) { Text("削除") }
          }
        }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .scrollIndicators(.hidden)
  }

  private func sectionLeadLabel(_ text: String) -> some View {
    Text(text)
      .font(appFont.bold(14))
      .tracking(0.4)
      .foregroundStyle(palette.primaryText)
  }
  // MARK: - Empty state

  // レコードは存在するが選択中のフィルターに0件、というケース
  // （records.isEmpty ではなく filteredRecords.isEmpty）で "Your collection
  // is empty" と出すのは誤解を招くため、フィルター別の文言に分ける。
  private var emptyStateTitle: String {
    guard records.isEmpty else {
      switch filter {
      case .all: return "コレクションは\nまだ空です"
      case .upcoming: return "開催予定の\nチケットはありません"
      case .past: return "過去の\nチケットはありません"
      }
    }
    return "コレクションは\nまだ空です"
  }

  private var emptyStateDescription: String {
    guard records.isEmpty else {
      switch filter {
      case .all: return "右下のボタンから追加しよう"
      case .upcoming: return "今後のライブのチケットがここに表示されます"
      case .past: return "過去のライブのチケットがここに表示されます"
      }
    }
    return "右下のボタンから追加しよう"
  }

  private var emptyStateButtonTitle: String {
    records.isEmpty ? "最初のライブを追加" : "チケットを追加"
  }

  @ViewBuilder
  private var emptyState: some View {
    VStack(spacing: 0) {
      Image("TicketEmpty")
        .resizable()
        .scaledToFit()
        .frame(width: 120, height: 120)
        .padding(.bottom, 24)

      Text(emptyStateTitle)
        .font(appFont.bold(22))
        .foregroundStyle(palette.primaryText)
        .multilineTextAlignment(.center)
        .padding(.bottom, 10)

      Text(emptyStateDescription)
        .font(appFont.regular(15))
        .foregroundStyle(palette.emptyText)
        .multilineTextAlignment(.center)
        .padding(.bottom, 24)

      Button {
        onRequestAdd()
      } label: {
        Text(emptyStateButtonTitle)
          .font(appFont.bold(14))
          .foregroundStyle(.white)
          .padding(.vertical, 14)
          .padding(.horizontal, 24)
          .frame(minWidth: 172)
          .background(Color(hex: "#A328DD"))
          .clipShape(Capsule())
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, 32)
    .padding(.bottom, 120)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func delete(_ record: CD_ChekiRecord) {
    viewContext.delete(record)
    try? viewContext.save()
  }
}
