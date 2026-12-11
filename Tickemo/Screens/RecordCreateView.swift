import SwiftUI

/// チケットの新規追加シート。アーティスト・ライブ名・日付（とライブの
/// 種類）だけを聞く。会場・時間・セトリなどは保存後のライブ詳細から1項目ずつ足す
/// （RecordAddOnItem 参照）。RN の LiveEditScreen.tsx は全項目を1枚の
/// フォームで聞いていたが、ライブ前後どちらで登録しても半分が「今は
/// 書けない欄」になっていたため分けた。
struct RecordCreateView: View {
  /// 保存できたら呼ぶ。呼び出し側はシートが閉じたあとでライブ詳細を開く。
  let onCreated: (CD_ChekiRecord) -> Void

  @Environment(\.managedObjectContext) private var viewContext
  @Environment(\.dismiss) private var dismiss
  @Environment(\.requestReview) private var requestReview
  @Environment(\.appFontChoice) private var appFont
  @Environment(\.appBgColor) private var bgColor
  @Environment(\.appCardBgColor) private var cardBgColor

  @State private var artistEntries = [RecordEditing.ArtistEntry(name: "", imageUrl: nil)]
  @State private var liveName = ""
  @State private var date = RecordEditing.defaultLiveDate(now: Date())
  @State private var liveType: LiveType = .oneMan
  @State private var showingDiscardConfirmation = false

  private var rowBg: Color { cardBgColor ?? Color(.secondarySystemGroupedBackground) }

  private var missingFields: [RecordFormValidation.Field] {
    RecordFormValidation.missingFields(
      liveName: liveName,
      liveType: liveType,
      artistEntries: RecordEditing.validationInputs(artistEntries)
    )
  }

  /// 何か入力したか。何も触っていなければ閉じるときに確認を出さない。
  private var hasInput: Bool {
    artistEntries.contains { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
      || !liveName.trimmingCharacters(in: .whitespaces).isEmpty
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          RecordArtistFieldsView(entries: $artistEntries, liveType: liveType)
        } header: {
          sectionHeader("アーティスト", isFulfilled: !missingFields.contains(.artist))
        }
        .listRowBackground(rowBg)

        Section {
          TextField("例: 〇〇 TOUR 2026", text: $liveName)
        } header: {
          sectionHeader("ライブ名", isFulfilled: !missingFields.contains(.liveName))
        }
        .listRowBackground(rowBg)

        Section {
          DatePicker("日付", selection: $date, displayedComponents: .date)
        }
        .listRowBackground(rowBg)

        Section {
          LiveTypeChipsView(selection: $liveType, choices: LiveType.selectableCases(current: nil))
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        } header: {
          Text("ライブの種類").textCase(nil)
        } footer: {
          footerText
        }
        .listRowBackground(rowBg)
      }
      .animation(.recordFormResize, value: missingFields)
      .scrollContentBackground(.hidden)
      .background((bgColor ?? Color(.systemGroupedBackground)).ignoresSafeArea())
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle("チケットを追加")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            if hasInput {
              showingDiscardConfirmation = true
            } else {
              dismiss()
            }
          } label: {
            HugeIconView(icon: HugeIcons.cancel01, size: 17)
          }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("保存") { save() }
            .disabled(!missingFields.isEmpty)
        }
      }
      .alert("入力内容を破棄しますか？", isPresented: $showingDiscardConfirmation) {
        Button("入力を続ける", role: .cancel) {}
        Button("破棄", role: .destructive) { dismiss() }
      }
      .onChange(of: liveType) { _, newValue in
        withAnimation(.recordFormResize) {
          artistEntries = RecordEditing.trimmedArtistEntries(artistEntries, for: newValue)
        }
      }
    }
    .interactiveDismissDisabled(hasInput)
    // CD_ChekiRecord.date は UTC 固定の壁時計文字列（DateFormatting 参照）。
    // DatePicker を端末のタイムゾーンで動かすと、日本時間で選んだ日付が
    // UTC では前日になって1日ずれて保存されるので、シートごと UTC に固定する。
    .environment(\.timeZone, DateFormatting.timeZone)
  }

  @ViewBuilder
  private var footerText: some View {
    if let message = RecordFormValidation.missingMessage(missingFields) {
      Text(message)
    } else {
      Text("会場や時間、セットリスト、写真などは、保存したあとにチケットの画面から追加できます。")
    }
  }

  private func sectionHeader(_ title: String, isFulfilled: Bool) -> some View {
    HStack(spacing: 6) {
      Text(title)
      if !isFulfilled {
        Text("必須")
          .font(.system(size: 9, weight: .bold))
          .foregroundStyle(.white)
          .padding(.horizontal, 5)
          .padding(.vertical, 2)
          .background(Color.purple.opacity(0.85))
          .clipShape(Capsule())
      }
    }
    .textCase(nil)
  }

  private func save() {
    guard missingFields.isEmpty else { return }
    let record = CD_ChekiRecord(context: viewContext)
    record.id = UUID()
    record.createdAt = DateFormatting.isoNow()
    record.liveName = RecordText.nonBlank(liveName)
    record.liveType = liveType.rawValue
    record.date = DateFormatting.string(from: date)
    RecordEditing.applyArtists(artistEntries, liveType: liveType, to: record)
    try? viewContext.save()

    HapticsPreferenceService.shared.notify(.success)
    // utils/appReview.ts の trackTicketSaveForReview と同じ間隔。シートの
    // 遷移中に requestReview() を呼ぶと StoreKit に黙って捨てられることが
    // あるので、閉じるアニメーションが終わってから呼ぶ。
    let shouldPromptForReview = AppReviewTracker.shouldPromptAfterSave()
    onCreated(record)
    dismiss()
    if shouldPromptForReview {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        requestReview()
      }
    }
  }
}
