import SwiftUI
import PhotosUI
import CoreLocation

private let ticketPricePresets: [Int] = [3000, 5000, 8000, 10000, 15000]

/// 編集する対象。基本情報（アーティスト・ライブ名・日付・種類）か、
/// 「あとから足す」項目の1つ。セットリストだけは SetlistEditorView で編集する。
enum RecordEditTarget: Hashable, Identifiable {
  case basicInfo
  case item(RecordAddOnItem)

  var id: String {
    switch self {
    case .basicInfo: "basicInfo"
    case .item(let item): item.rawValue
    }
  }
}

/// チケットの1項目ぶんの編集画面。ライブ詳細の「あとから足す」から
/// シートで開くのと、編集一覧（RecordEditHubView）から push するのの両方で
/// 使う。足す項目は入力するまで確定できず、入っている項目は
/// 「この項目を削除」で値なし（nil）に戻せる — 空文字は保存しない。
struct RecordItemEditorView: View {
  @ObservedObject var record: CD_ChekiRecord
  let target: RecordEditTarget

  @Environment(\.managedObjectContext) private var viewContext
  @Environment(\.dismiss) private var dismiss
  @Environment(\.appBgColor) private var bgColor
  @Environment(\.appCardBgColor) private var cardBgColor

  private struct Draft: Equatable {
    var liveName: String
    var date: Date
    var liveType: LiveType
    var venue: String
    var venueLatitude: Double?
    var venueLongitude: Double?
    var venueAddress: String?
    var openTime: String
    var startTime: String
    var seat: String
    var priceText: String
    var qrCode: String
    var memo: String
    // チケットの予定（Plus）。DatePicker は画面全体の UTC 固定の上で動くので、
    // 日本時間の壁時計を UTC として持つ
    var ticketSchedules: [TicketScheduleKind: Date]
  }

  private let original: Draft
  private let originalArtists: [RecordEditing.ArtistEntry]
  @State private var draft: Draft
  @State private var artistEntries: [RecordEditing.ArtistEntry]

  @State private var selectedPhotoItem: PhotosPickerItem?
  @State private var coverImageData: Data?
  @State private var coverChanged = false
  @State private var selectedGalleryItems: [PhotosPickerItem] = []
  @State private var galleryPhotosData: [Data]
  // 保存のたびに全写真を作り直して iCloud に再アップロードしないよう、
  // 写真を触ったときだけ書き直す
  @State private var galleryPhotosChanged = false

  @State private var showingDeleteConfirmation = false
  @State private var showingDiscardConfirmation = false
  @State private var showingPaywall = false

  init(record: CD_ChekiRecord, target: RecordEditTarget) {
    self.record = record
    self.target = target

    var schedules: [TicketScheduleKind: Date] = [:]
    for kind in TicketScheduleKind.allCases {
      if let value = DateFormatting.dateTime(from: TicketSchedule.rawValue(kind, of: record)) {
        schedules[kind] = value
      }
    }
    let draft = Draft(
      liveName: record.liveName ?? "",
      date: DateFormatting.date(from: record.date) ?? RecordEditing.defaultLiveDate(now: Date()),
      liveType: LiveType.normalized(record.liveType),
      venue: record.venue ?? "",
      venueLatitude: record.venueLatitude?.doubleValue,
      venueLongitude: record.venueLongitude?.doubleValue,
      venueAddress: record.venueAddress,
      openTime: RecordText.nonBlank(record.startTime) ?? "",
      startTime: RecordText.nonBlank(record.endTime) ?? "",
      seat: record.seat ?? "",
      priceText: record.isTicketPriceEntered ? String(Int(record.ticketPrice)) : "",
      qrCode: record.qrCode ?? "",
      memo: record.memo ?? "",
      ticketSchedules: schedules
    )
    original = draft
    _draft = State(initialValue: draft)
    let artists = RecordEditing.artistEntries(for: record)
    originalArtists = artists
    _artistEntries = State(initialValue: artists)
    _coverImageData = State(initialValue: record.storedCoverImage?.data)
    _galleryPhotosData = State(initialValue: record.galleryImages.compactMap(\.data))
  }

  private var rowBg: Color { cardBgColor ?? Color(.secondarySystemGroupedBackground) }

  private var addOnItem: RecordAddOnItem? {
    if case .item(let item) = target { return item }
    return nil
  }

  private var isFilled: Bool { addOnItem?.isFilled(in: record) ?? true }

  private var title: String {
    switch target {
    case .basicInfo: "基本情報を編集"
    case .item(let item): isFilled ? "\(item.label)を編集" : "\(item.label)を追加"
    }
  }

  private var artistsChanged: Bool {
    artistEntries.map(\.name) != originalArtists.map(\.name)
      || artistEntries.map(\.imageUrl) != originalArtists.map(\.imageUrl)
  }

  private var hasChanges: Bool {
    draft != original || artistsChanged || coverChanged || galleryPhotosChanged
  }

  private var basicInfoMissingFields: [RecordFormValidation.Field] {
    guard target == .basicInfo else { return [] }
    return RecordFormValidation.missingFields(
      liveName: draft.liveName,
      liveType: draft.liveType,
      artistEntries: RecordEditing.validationInputs(artistEntries, savedNames: originalArtists)
    )
  }

  private var isValid: Bool {
    switch target {
    case .basicInfo:
      return basicInfoMissingFields.isEmpty
    case .item(let item):
      switch item {
      case .venue: return RecordText.nonBlank(draft.venue) != nil
      case .time: return RecordText.nonBlank(draft.openTime) != nil || RecordText.nonBlank(draft.startTime) != nil
      case .seat: return RecordText.nonBlank(draft.seat) != nil
      case .ticketPrice: return TicketPriceInput.parse(draft.priceText) != nil
      case .ticketSchedule: return PurchasesService.shared.isPremium && !draft.ticketSchedules.isEmpty
      case .qrCode: return RecordText.nonBlank(draft.qrCode) != nil
      case .memo: return RecordText.nonBlank(draft.memo) != nil
      // 全部消して保存した場合は「写真を削除」と同じ扱いにする
      case .photos: return hasChanges
      case .setlist: return false
      }
    }
  }

  var body: some View {
    Form {
      content

      if isFilled, addOnItem != nil {
        Section {
          Button("この項目を削除", role: .destructive) {
            showingDeleteConfirmation = true
          }
        }
        .listRowBackground(rowBg)
      }
    }
    .animation(.recordFormResize, value: basicInfoMissingFields)
    .scrollContentBackground(.hidden)
    .background((bgColor ?? Color(.systemGroupedBackground)).ignoresSafeArea())
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(true)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button {
          if hasChanges {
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
          .disabled(!isValid)
      }
    }
    .interactiveDismissDisabled(hasChanges)
    .alert("変更を破棄しますか？", isPresented: $showingDiscardConfirmation) {
      Button("編集を続ける", role: .cancel) {}
      Button("破棄", role: .destructive) { dismiss() }
    }
    .alert("\(addOnItem?.label ?? "")を削除しますか？", isPresented: $showingDeleteConfirmation) {
      Button("キャンセル", role: .cancel) {}
      Button("削除", role: .destructive) { clearItem() }
    }
    .sheet(isPresented: $showingPaywall) {
      PaywallView()
    }
    .onChange(of: draft.liveType) { _, newValue in
      withAnimation(.recordFormResize) {
        artistEntries = RecordEditing.trimmedArtistEntries(artistEntries, for: newValue)
      }
    }
    .onChange(of: selectedPhotoItem) { _, newItem in
      Task {
        guard let newItem, let data = try? await newItem.loadTransferable(type: Data.self) else { return }
        withAnimation(.recordFormResize) {
          coverImageData = ImageCropping.squareCroppedJPEGData(from: data) ?? data
        }
        coverChanged = true
      }
    }
    .onChange(of: selectedGalleryItems) { _, newItems in
      guard !newItems.isEmpty else { return }
      Task {
        for item in newItems {
          guard galleryRemaining > 0,
                let data = try? await item.loadTransferable(type: Data.self)
          else { continue }
          withAnimation(.recordFormResize) {
            galleryPhotosData.append(ImageCropping.downsizedJPEGData(from: data) ?? data)
          }
          galleryPhotosChanged = true
        }
        selectedGalleryItems = []
      }
    }
    // CD_ChekiRecord.date / チケットの予定は UTC 固定の壁時計文字列
    // （DateFormatting 参照）。DatePicker を端末のタイムゾーンで動かすと
    // 日本時間で選んだ日付が1日ずれて保存されるので、画面ごと UTC に固定する。
    .environment(\.timeZone, DateFormatting.timeZone)
  }

  // MARK: - Content

  @ViewBuilder
  private var content: some View {
    switch target {
    case .basicInfo:
      basicInfoSections
    case .item(let item):
      switch item {
      case .venue:
        Section {
          VenueSearchField(
            name: $draft.venue,
            coordinate: venueCoordinateBinding,
            address: $draft.venueAddress,
            placeholder: draft.liveType == .streaming ? "プラットフォーム / URL" : "会場名"
          )
        } footer: {
          Text("候補から選ぶと、チケットの画面に地図が表示されます。")
        }
        .listRowBackground(rowBg)
      case .time:
        Section {
          TimeWheelPickerField(label: "開場", value: $draft.openTime)
          TimeWheelPickerField(label: "開演", value: $draft.startTime)
        } footer: {
          Text("どちらか一方だけでも保存できます。")
        }
        .listRowBackground(rowBg)
      case .seat:
        Section {
          TextField("例: アリーナ A3ブロック 12列 34番", text: $draft.seat)
        }
        .listRowBackground(rowBg)
      case .ticketPrice:
        priceSection
      case .ticketSchedule:
        ticketScheduleSection
      case .qrCode:
        Section {
          TextField("https://...", text: $draft.qrCode)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        } footer: {
          Text("電子チケットのURLを入れると、チケットの画面にQRコードが表示されます。")
        }
        .listRowBackground(rowBg)
      case .photos:
        photoSections
      case .memo:
        Section {
          TextField("ライブの感想", text: $draft.memo, axis: .vertical)
            .lineLimit(5...12)
        }
        .listRowBackground(rowBg)
      case .setlist:
        EmptyView()
      }
    }
  }

  @ViewBuilder
  private var basicInfoSections: some View {
    Section("アーティスト") {
      RecordArtistFieldsView(entries: $artistEntries, liveType: draft.liveType)
    }
    .listRowBackground(rowBg)

    Section {
      LabeledContent {
        TextField("入力してください", text: $draft.liveName)
          .multilineTextAlignment(.trailing)
      } label: {
        Text("ライブ名")
      }
      DatePicker("日付", selection: $draft.date, displayedComponents: .date)
    }
    .listRowBackground(rowBg)

    Section {
      LiveTypeChipsView(
        selection: $draft.liveType,
        choices: LiveType.selectableCases(current: original.liveType)
      )
      .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
    } header: {
      Text("ライブの種類")
    } footer: {
      if let message = RecordFormValidation.missingMessage(basicInfoMissingFields) {
        Text(message)
      }
    }
    .listRowBackground(rowBg)
  }

  private var venueCoordinateBinding: Binding<CLLocationCoordinate2D?> {
    Binding(
      get: {
        guard let latitude = draft.venueLatitude, let longitude = draft.venueLongitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
      },
      set: { coordinate in
        draft.venueLatitude = coordinate?.latitude
        draft.venueLongitude = coordinate?.longitude
      }
    )
  }

  private var priceSection: some View {
    Section {
      HStack {
        Text("¥").foregroundStyle(.secondary)
        TextField("金額", text: $draft.priceText)
          .keyboardType(.numberPad)
      }
      EdgeFadingScrollView {
        HStack {
          Button("無料") { draft.priceText = "0" }
            .buttonStyle(.bordered)
          ForEach(ticketPricePresets, id: \.self) { preset in
            Button("¥\(preset)") { draft.priceText = String(preset) }
              .buttonStyle(.bordered)
          }
        }
      }
    } footer: {
      Text("無料のライブは 0 円で記録できます。")
    }
    .listRowBackground(rowBg)
  }

  // MARK: - Ticket schedule (Plus)

  @ViewBuilder
  private var ticketScheduleSection: some View {
    Section {
      if PurchasesService.shared.isPremium {
        ForEach(TicketScheduleKind.allCases) { kind in
          Toggle(kind.label, isOn: scheduleEnabledBinding(kind))
          if let value = draft.ticketSchedules[kind] {
            // ラベルが長いと「チケット申込の日時」だけ2行に折り返して
            // 崩れるので、直上のスイッチで種類が分かる前提で短くしている
            DatePicker(
              "日時",
              selection: Binding(get: { value }, set: { draft.ticketSchedules[kind] = $0 }),
              displayedComponents: [.date, .hourAndMinute]
            )
          }
        }
      } else {
        // Plus を解約した後も、入力済みの値は見えるようにしておく（編集と
        // 通知だけ止める）
        ForEach(TicketScheduleKind.allCases) { kind in
          if let value = draft.ticketSchedules[kind] {
            LabeledContent(kind.label, value: "\(DateFormatting.dottedString(from: value)) \(DateFormatting.timeString(from: value))")
          }
        }
        Button {
          showingPaywall = true
        } label: {
          HugeIconLabel(icon: HugeIcons.squareLock02, size: 15) {
            Text("Plusで座席発表・チケット申込・支払い期限を登録")
          }
        }
      }
    } footer: {
      Text("入力した日時はカレンダーに表示され、通知でお知らせします。")
    }
    .listRowBackground(rowBg)
  }

  private func scheduleEnabledBinding(_ kind: TicketScheduleKind) -> Binding<Bool> {
    Binding(
      get: { draft.ticketSchedules[kind] != nil },
      set: { enabled in
        withAnimation(.recordFormResize) {
          draft.ticketSchedules[kind] = enabled ? TicketSchedule.defaultWallClock(now: Date()) : nil
        }
      }
    )
  }

  // MARK: - Photos (LivePhotoGallery: 無料3枚 / スポーツ無料6枚 / Plus 20枚)

  private var galleryRemaining: Int {
    LivePhotoGallery.remaining(
      currentCount: galleryPhotosData.count,
      isPremium: PurchasesService.shared.isPremium,
      liveType: draft.liveType
    )
  }

  @ViewBuilder
  private var photoSections: some View {
    Section {
      if let coverImageData, let uiImage = UIImage(data: coverImageData) {
        Image(uiImage: uiImage)
          .resizable()
          .scaledToFill()
          .frame(width: 100, height: 100)
          .clipShape(RoundedRectangle(cornerRadius: 8))
      }
      PhotosPicker("写真を選択", selection: $selectedPhotoItem, matching: .images)
      if coverImageData != nil {
        Button("写真を削除", role: .destructive) {
          withAnimation(.recordFormResize) {
            coverImageData = nil
          }
          coverChanged = true
        }
      }
    } header: {
      Text(draft.liveType == .sports ? "選手 / 球団の写真" : "表紙")
    } footer: {
      Text("チケットの券面とライブ詳細の上部に表示されます。")
    }
    .listRowBackground(rowBg)

    Section {
      galleryPhotosGrid
    } header: {
      Text(draft.liveType == .sports ? "観戦写真" : "ライブ写真")
    } footer: {
      galleryFooter
    }
    .listRowBackground(rowBg)
  }

  private var galleryPhotosGrid: some View {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 96), spacing: 8)], spacing: 8) {
      ForEach(Array(galleryPhotosData.enumerated()), id: \.offset) { index, data in
        if let uiImage = UIImage(data: data) {
          ZStack(alignment: .topTrailing) {
            Image(uiImage: uiImage)
              .resizable()
              .scaledToFill()
              .frame(width: 88, height: 88)
              .clipShape(RoundedRectangle(cornerRadius: 8))
            Button {
              withAnimation(.recordFormResize) {
                _ = galleryPhotosData.remove(at: index)
              }
              galleryPhotosChanged = true
            } label: {
              HugeIconView(icon: HugeIcons.cancelCircle, size: 20)
                .foregroundStyle(.red)
                .background(Circle().fill(.white))
            }
            .buttonStyle(.plain)
            .offset(x: 6, y: -6)
          }
        }
      }

      if galleryRemaining > 0 {
        PhotosPicker(
          selection: $selectedGalleryItems,
          maxSelectionCount: galleryRemaining,
          matching: .images
        ) {
          RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
            .frame(width: 88, height: 88)
            .overlay {
              HugeIconView(icon: HugeIcons.add01, size: 22)
                .foregroundStyle(.secondary)
            }
        }
      }
    }
    .padding(.vertical, 4)
  }

  @ViewBuilder
  private var galleryFooter: some View {
    let limit = LivePhotoGallery.limit(isPremium: PurchasesService.shared.isPremium, liveType: draft.liveType)
    if PurchasesService.shared.isPremium {
      Text("\(limit)枚まで追加できます。ライブ詳細に表示されます。")
    } else {
      VStack(alignment: .leading, spacing: 6) {
        Text("無料プランは\(limit)枚まで追加できます。ライブ詳細に表示されます。")
        Button("Plusなら\(LivePhotoGallery.plusLimit)枚まで追加できます") {
          showingPaywall = true
        }
        .font(.footnote.weight(.semibold))
      }
    }
  }

  // MARK: - Save / clear

  private func save() {
    guard isValid else { return }
    switch target {
    case .basicInfo:
      record.liveName = RecordText.nonBlank(draft.liveName)
      record.date = DateFormatting.string(from: draft.date)
      record.liveType = draft.liveType.rawValue
      if artistsChanged || draft.liveType != original.liveType {
        RecordEditing.applyArtists(artistEntries, liveType: draft.liveType, to: record)
        RecordEditing.renormalizeSetlistPerformers(of: record, in: viewContext)
      }
    case .item(let item):
      switch item {
      case .venue:
        record.venue = RecordText.nonBlank(draft.venue)
        record.venueAddress = draft.venueAddress
        record.venueLatitude = draft.venueLatitude.map { NSNumber(value: $0) }
        record.venueLongitude = draft.venueLongitude.map { NSNumber(value: $0) }
      case .time:
        record.startTime = RecordText.nonBlank(draft.openTime)
        record.endTime = RecordText.nonBlank(draft.startTime)
      case .seat:
        record.seat = RecordText.nonBlank(draft.seat)
      case .ticketPrice:
        record.setTicketPrice(TicketPriceInput.parse(draft.priceText))
      case .ticketSchedule:
        for kind in TicketScheduleKind.allCases {
          TicketSchedule.setRawValue(draft.ticketSchedules[kind].map(DateFormatting.dateTimeString(from:)), kind, of: record)
        }
      case .qrCode:
        record.qrCode = RecordText.nonBlank(draft.qrCode)
      case .memo:
        record.memo = RecordText.nonBlank(draft.memo)
      case .photos:
        if coverChanged {
          RecordEditing.applyCoverImage(coverImageData, to: record, in: viewContext)
        }
        if galleryPhotosChanged {
          RecordEditing.replaceGalleryImages(galleryPhotosData, of: record, in: viewContext)
        }
      case .setlist:
        return
      }
    }
    try? viewContext.save()
    HapticsPreferenceService.shared.notify(.success)
    dismiss()
  }

  private func clearItem() {
    guard let item = addOnItem else { return }
    switch item {
    case .venue:
      record.venue = nil
      record.venueAddress = nil
      record.venueLatitude = nil
      record.venueLongitude = nil
    case .time:
      record.startTime = nil
      record.endTime = nil
    case .seat:
      record.seat = nil
    case .ticketPrice:
      record.setTicketPrice(nil)
    case .ticketSchedule:
      for kind in TicketScheduleKind.allCases {
        TicketSchedule.setRawValue(nil, kind, of: record)
      }
    case .qrCode:
      record.qrCode = nil
    case .memo:
      record.memo = nil
    case .photos:
      RecordEditing.applyCoverImage(nil, to: record, in: viewContext)
      RecordEditing.replaceGalleryImages([], of: record, in: viewContext)
    case .setlist:
      SetlistDraftItem.apply([], to: record, in: viewContext)
    }
    try? viewContext.save()
    HapticsPreferenceService.shared.notify(.warning)
    dismiss()
  }
}
