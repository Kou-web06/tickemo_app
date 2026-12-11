import SwiftUI

/// ライブ詳細の編集ボタンから開く、チケットの項目一覧。全項目を1枚の
/// フォームで編集する代わりに、項目をタップしてその項目だけを編集する。
/// 足していない項目は「追加」として並べ、ここからも足せるようにしている。
struct RecordEditHubView: View {
  @ObservedObject var record: CD_ChekiRecord

  @Environment(\.dismiss) private var dismiss
  @Environment(\.appBgColor) private var bgColor
  @Environment(\.appCardBgColor) private var cardBgColor

  @State private var showingPaywall = false

  private var rowBg: Color { cardBgColor ?? Color(.secondarySystemGroupedBackground) }

  private var liveType: LiveType { LiveType.normalized(record.liveType) }

  private var items: [RecordAddOnItem] {
    let applicable = Set(RecordAddOnItem.applicable(to: liveType))
    let isPast = NextLiveCardData.isPast(record, now: Date())
    return RecordAddOnItem.displayOrder(isPast: isPast).filter(applicable.contains)
  }

  private var basicInfoSummary: String {
    let artists = ArtistGrouping.names(for: record)
      .map(ArtistNicknameStore.shared.displayName(for:))
      .joined(separator: " / ")
    let date = DateFormatting.date(from: record.date).map(DateFormatting.dottedString(from:)) ?? "-"
    return [RecordText.nonBlank(record.liveName), RecordText.nonBlank(artists), date]
      .compactMap { $0 }
      .joined(separator: "・")
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          NavigationLink(value: RecordEditTarget.basicInfo) {
            row(label: "基本情報", icon: AnyView(HugeIconView(icon: HugeIcons.pencilEdit01, size: 18)), summary: basicInfoSummary)
          }
        } footer: {
          Text("アーティスト・ライブ名・日付・ライブの種類")
        }
        .listRowBackground(rowBg)

        Section("項目") {
          ForEach(items) { item in
            itemRow(item)
          }
        }
        .listRowBackground(rowBg)
      }
      .scrollContentBackground(.hidden)
      .background((bgColor ?? Color(.systemGroupedBackground)).ignoresSafeArea())
      .navigationTitle("チケットを編集")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("完了") { dismiss() }
        }
      }
      .navigationDestination(for: RecordEditTarget.self) { target in
        if case .item(.setlist) = target {
          SetlistEditorView(record: record)
        } else {
          RecordItemEditorView(record: record, target: target)
        }
      }
      .sheet(isPresented: $showingPaywall) {
        PaywallView()
      }
    }
  }

  @ViewBuilder
  private func itemRow(_ item: RecordAddOnItem) -> some View {
    let summary = item.summary(in: record)
    if item.requiresPlus && !PurchasesService.shared.isPremium && summary == nil {
      Button {
        showingPaywall = true
      } label: {
        row(label: item.label, icon: AnyView(RecordAddOnIcon(item: item)), summary: nil, isPlusLocked: true)
      }
      .buttonStyle(.plain)
    } else {
      NavigationLink(value: RecordEditTarget.item(item)) {
        row(label: item.label, icon: AnyView(RecordAddOnIcon(item: item)), summary: summary)
      }
    }
  }

  private func row(label: String, icon: AnyView, summary: String?, isPlusLocked: Bool = false) -> some View {
    HStack(spacing: 12) {
      icon
        .foregroundStyle(.secondary)
        .frame(width: 24)
      Text(label)
      Spacer(minLength: 12)
      if let summary {
        Text(summary)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      } else if isPlusLocked {
        PlusBadge()
      } else {
        Text("追加")
          .foregroundStyle(Color.accentColor)
      }
    }
    .contentShape(Rectangle())
  }
}

/// 「あとから足す」項目のアイコン。HugeIcons に無いものは SF Symbols で補う。
struct RecordAddOnIcon: View {
  let item: RecordAddOnItem
  var size: CGFloat = 18

  var body: some View {
    switch item {
    case .venue:
      Image(systemName: "mappin.and.ellipse").font(.system(size: size * 0.9))
    case .time:
      Image(systemName: "clock").font(.system(size: size * 0.9))
    case .seat:
      HugeIconView(icon: HugeIcons.ticket01, size: size)
    case .ticketPrice:
      HugeIconView(icon: HugeIcons.wallet01, size: size)
    case .ticketSchedule:
      HugeIconView(icon: HugeIcons.calendar03, size: size)
    case .qrCode:
      HugeIconView(icon: HugeIcons.qrCode, size: size)
    case .setlist:
      HugeIconView(icon: HugeIcons.musicNote01, size: size)
    case .photos:
      HugeIconView(icon: HugeIcons.image01, size: size)
    case .memo:
      HugeIconView(icon: HugeIcons.quoteUp, size: size)
    }
  }
}

struct PlusBadge: View {
  var body: some View {
    Text("Plus")
      .font(.caption2.weight(.bold))
      .foregroundStyle(.white)
      .padding(.horizontal, 6)
      .padding(.vertical, 1)
      .background(Capsule().fill(Color(red: 0.604, green: 0.486, blue: 0.973)))
  }
}
