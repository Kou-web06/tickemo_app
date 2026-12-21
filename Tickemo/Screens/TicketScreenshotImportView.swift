import SwiftUI
import PhotosUI
import StoreKit
import DistortionWavesKit

private let screenshotAccent = Color(red: 0.604, green: 0.486, blue: 0.973)

/// 電子チケットのスクショからチケットを作るハーフシート。
/// アルバム選択 → Vision OCR → Foundation Models → 確認 →
/// 保存ボタンで Distortion Wave（シート全体）→ 完了チェック → 閉じる。
/// この画面は `TicketScreenshotAvailability.isAvailable` のときだけ開く。
struct TicketScreenshotImportView: View {
  let onCreated: (CD_ChekiRecord) -> Void
  let onSwitchToManual: () -> Void

  @Environment(\.managedObjectContext) private var viewContext
  @Environment(\.dismiss) private var dismiss
  @Environment(\.requestReview) private var requestReview
  @Environment(\.appFontChoice) private var appFont
  @Environment(\.colorScheme) private var colorScheme

  private enum Phase {
    case pick
    case recognizing
    case review
  }

  private let checkGreen = Color(red: 0.22, green: 0.72, blue: 0.45)

  @State private var phase: Phase = .pick
  @State private var draft = TicketScreenshotDraft()
  @State private var date = RecordEditing.defaultLiveDate(now: Date())
  @State private var photoItem: PhotosPickerItem?
  @State private var showingError = false
  @State private var errorMessage = ""
  @State private var isSaving = false
  @State private var progressItems: [TicketScreenshotProgressItem] = TicketScreenshotProgressItem.initialItems()
  /// 保存ボタン → 完了チェックの Distortion Wave
  /// 確認画面は通常表示し、保存後だけ Wave レイヤーを載せる（常時ラップすると中身が消える）
  @State private var isWavePlaying = false
  @State private var waveRevealed = false
  @State private var saveButtonFrame = CGRect(x: 0, y: 0, width: 120, height: 48)
  @State private var createdRecord: CD_ChekiRecord?

  private var canSave: Bool {
    !draft.artistName.trimmingCharacters(in: .whitespaces).isEmpty
      && !draft.liveName.trimmingCharacters(in: .whitespaces).isEmpty
  }

  private var opaqueBackground: Color {
    colorScheme == .dark ? Color(white: 0.11) : Color.white
  }

  /// ボトムシート全体を覆う縦ウェーブ（保存ボタンから上へ）
  private var saveWaveStyle: DistortionWaveStyle {
    var style = DistortionWaveStyle.vertical
    style.anticipation = 0.32
    style.travel = 2.1
    // シートの角に色が回るよう、システムシートに近い半径
    style.cornerRadius = 38
    style.palette = .single(DistortionWaveColor(154, 124, 248))
    return style
  }

  var body: some View {
    NavigationStack {
      Group {
        switch phase {
        case .pick:
          pickContent
        case .recognizing:
          recognizingContent
        case .review:
          reviewWaveStage
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(opaqueBackground)
      .navigationTitle(isWavePlaying ? "完了" : "スクショから追加")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          if !isWavePlaying {
            Button("閉じる") { dismiss() }
          }
        }
      }
      .alert("読み取れませんでした", isPresented: $showingError) {
        Button("もう一度") {
          isWavePlaying = false
          waveRevealed = false
          phase = .pick
        }
        Button("手動で入力") {
          dismiss()
          onSwitchToManual()
        }
        Button("閉じる", role: .cancel) {}
      } message: {
        Text(errorMessage)
      }
    }
    .environment(\.timeZone, DateFormatting.timeZone)
    .tint(screenshotAccent)
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
    .onChange(of: photoItem) { _, newItem in
      guard let newItem else { return }
      Task { await loadAndRecognize(newItem) }
    }
  }

  // MARK: - Review + save wave (full sheet)

  private var reviewWaveStage: some View {
    ZStack {
      // 確認画面は常に下に残す。Wave は上に重ねるだけなので、
      // 切り替え瞬間の白フラッシュが出ない。
      reviewContent
        .padding(.bottom, 88)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(opaqueBackground)
        .allowsHitTesting(!isWavePlaying)

      VStack {
        Spacer(minLength: 0)
        saveButton
          .padding(.horizontal, 20)
          .padding(.bottom, 16)
          .opacity(isWavePlaying ? 0 : 1)
          .allowsHitTesting(!isWavePlaying)
          .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
          } action: { frame in
            saveButtonFrame = frame
          }
      }

      if isWavePlaying {
        DistortionWave(
          isRevealed: waveRevealed,
          source: saveButtonFrame,
          style: saveWaveStyle,
          onFinish: {
            guard waveRevealed else { return }
            HapticsPreferenceService.shared.notify(.success)
            Task { @MainActor in
              // persist 完了を待ってから閉じる（通常はすでに終わっている）
              for _ in 0..<30 where createdRecord == nil {
                try? await Task.sleep(nanoseconds: 16_000_000)
              }
              try? await Task.sleep(nanoseconds: 650_000_000)
              finishAfterWave()
            }
          }
        ) {
          // 波が曲げる「直前」側（下の確認画面と同色・同レイアウト）
          reviewContent
            .padding(.bottom, 88)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(opaqueBackground)
        } revealed: {
          successContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(opaqueBackground)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(opaqueBackground)
  }

  private var saveButton: some View {
    Button {
      beginSaveWithWave()
    } label: {
      Text("保存")
        .font(appFont.bold(16))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(canSave ? screenshotAccent : Color.secondary.opacity(0.35))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
    .buttonStyle(.plain)
    .disabled(!canSave || isSaving)
  }

  private var successContent: some View {
    VStack(spacing: 18) {
      Spacer(minLength: 0)
      ZStack {
        Circle()
          .fill(checkGreen)
          .frame(width: 88, height: 88)
        HugeIconView(icon: HugeIcons.tick02, size: 40)
          .foregroundStyle(.white)
      }
      Text("追加しました")
        .font(appFont.bold(20))
      Text("チケットをコレクションに保存しました")
        .font(appFont.regular(14))
        .foregroundStyle(.secondary)
      Spacer(minLength: 0)
    }
    .padding(24)
  }

  // MARK: - Pick

  private var pickContent: some View {
    VStack(spacing: 16) {
      Text("電子チケットのスクリーンショットを選ぶと、オンデバイスの Apple Intelligence がアーティスト・日時・会場などを割り当てます。")
        .font(appFont.regular(13))
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 8)

      PhotosPicker(selection: $photoItem, matching: .images) {
        Label("アルバムから選ぶ", systemImage: "photo.on.rectangle")
          .font(appFont.bold(15))
          .frame(maxWidth: .infinity)
          .padding(.vertical, 14)
          .background(screenshotAccent)
          .foregroundStyle(.white)
          .clipShape(RoundedRectangle(cornerRadius: 14))
      }
      .tint(screenshotAccent)

      Button("手動で入力する") {
        dismiss()
        onSwitchToManual()
      }
      .font(appFont.regular(14))
      .foregroundStyle(.secondary)

      Spacer(minLength: 0)
    }
    .padding(20)
  }

  // MARK: - Recognizing (progressive checklist)

  private var recognizingContent: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("チケットを解析しています")
        .font(appFont.bold(15))
        .padding(.bottom, 14)

      VStack(alignment: .leading, spacing: 10) {
        ForEach(progressItems) { item in
          progressRow(item)
            .animation(.spring(response: 0.38, dampingFraction: 0.78), value: item.status)
        }
      }

      Spacer(minLength: 0)
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func progressRow(_ item: TicketScreenshotProgressItem) -> some View {
    HStack(spacing: 12) {
      progressIcon(item.status)
        .frame(width: 22, height: 22)

      Text(item.step.label)
        .font(appFont.bold(14))
        .foregroundStyle(item.status == .pending ? Color.secondary.opacity(0.55) : Color.primary)

      if let detail = item.detail, item.status == .done {
        Text(detail)
          .font(appFont.regular(12))
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .trailing)
      } else {
        Spacer(minLength: 0)
      }
    }
    .opacity(item.status == .pending ? 0.55 : 1)
  }

  @ViewBuilder
  private func progressIcon(_ status: TicketScreenshotProgressItem.Status) -> some View {
    switch status {
    case .pending:
      Circle()
        .stroke(Color.secondary.opacity(0.35), lineWidth: 1.5)
    case .active:
      ProgressView()
        .controlSize(.small)
        .tint(screenshotAccent)
    case .done:
      ZStack {
        Circle()
          .fill(checkGreen)
        HugeIconView(icon: HugeIcons.tick02, size: 11)
          .foregroundStyle(.white)
      }
      .transition(.scale.combined(with: .opacity))
    }
  }

  // MARK: - Review
  // Form/List は UIKit バックで DistortionWave のシェーダーに乗せると
  // 禁止マークが出るため、確認画面も SwiftUI のみの ScrollView で組む。

  private var reviewContent: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        reviewField(title: "アーティスト", text: $draft.artistName)
        reviewField(title: "ライブ名", text: $draft.liveName)

        VStack(alignment: .leading, spacing: 6) {
          Text("日付")
            .font(appFont.bold(12))
            .foregroundStyle(.secondary)
          DatePicker("", selection: $date, displayedComponents: .date)
            .labelsHidden()
            .environment(\.timeZone, DateFormatting.timeZone)
        }

        HStack(spacing: 12) {
          reviewField(title: "開場", text: $draft.openTime)
            .keyboardType(.numbersAndPunctuation)
          reviewField(title: "開演", text: $draft.startTime)
            .keyboardType(.numbersAndPunctuation)
        }

        reviewField(title: "会場", text: $draft.venue)
        reviewField(title: "座席", text: $draft.seat, axis: .vertical)

        Text("内容を確認してから保存してください。あとからチケット画面でも直せます。")
          .font(appFont.regular(12))
          .foregroundStyle(.secondary)
          .padding(.top, 4)
      }
      .padding(20)
    }
    .scrollDismissesKeyboard(.interactively)
  }

  private func reviewField(
    title: String,
    text: Binding<String>,
    axis: Axis = .horizontal
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(appFont.bold(12))
        .foregroundStyle(.secondary)
      Group {
        if axis == .vertical {
          TextField(title, text: text, axis: .vertical)
            .lineLimit(2...4)
        } else {
          TextField(title, text: text)
        }
      }
      .font(appFont.regular(16))
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(
        RoundedRectangle(cornerRadius: 12)
          .fill(colorScheme == .dark ? Color(white: 0.18) : Color(white: 0.96))
      )
    }
  }

  // MARK: - OCR + Foundation Models

  private func loadAndRecognize(_ item: PhotosPickerItem) async {
    isWavePlaying = false
    waveRevealed = false
    createdRecord = nil
    phase = .recognizing
    photoItem = nil
    progressItems = TicketScreenshotProgressItem.initialItems()

    do {
      guard TicketScreenshotAvailability.isAvailable else {
        fail("この端末ではスクショ自動入力を使えません。手動で入力してください。")
        return
      }
      guard let data = try await item.loadTransferable(type: Data.self) else {
        fail("画像を読み込めませんでした。別のスクショを試してください。")
        return
      }
      let rawText = try await SetlistOcrRecognizer.recognizeText(in: data)
      guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        fail("チケットの文字を検出できませんでした。明るいスクショでもう一度どうぞ。")
        return
      }

      withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
        progressItems = TicketScreenshotProgressItem.afterTextRecognized(progressItems)
      }
      HapticsPreferenceService.shared.impact(.light)

      try? await Task.sleep(nanoseconds: 280_000_000)

      let parsed = try await extractDraft(from: rawText)
      draft = parsed
      if let dateString = RecordText.nonBlank(parsed.dateString),
         let parsedDate = DateFormatting.date(from: dateString) {
        date = parsedDate
      } else {
        date = RecordEditing.defaultLiveDate(now: Date())
      }

      withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
        progressItems = TicketScreenshotProgress.finishing(progressItems)
      }
      try? await Task.sleep(nanoseconds: 320_000_000)
      phase = .review
    } catch {
      fail("チケットの内容を割り当てられませんでした。別のスクショか、手動入力を試してください。")
    }
  }

  private func extractDraft(from ocrText: String) async throws -> TicketScreenshotDraft {
    guard #available(iOS 26.0, *) else {
      throw TicketScreenshotExtractError.modelUnavailable
    }
    return try await TicketScreenshotFoundationExtract.extract(from: ocrText) { partial in
      let previousDone = Set(progressItems.filter { $0.status == .done }.map(\.step))
      let next = TicketScreenshotProgress.applyingPartial(
        progressItems,
        artistName: partial.artistName,
        liveName: partial.liveName,
        dateString: partial.dateString,
        openTime: partial.openTime,
        startTime: partial.startTime,
        venue: partial.venue,
        seat: partial.seat
      )
      let newlyDone = next.filter { $0.status == .done && !previousDone.contains($0.step) }
      withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
        progressItems = next
      }
      if !newlyDone.isEmpty {
        HapticsPreferenceService.shared.impact(.light)
      }
    }
  }

  private func fail(_ message: String) {
    errorMessage = message
    showingError = true
    isWavePlaying = false
    waveRevealed = false
    phase = .pick
  }

  // MARK: - Save + wave

  private func beginSaveWithWave() {
    guard canSave, !isSaving else { return }
    isSaving = true
    // タップ瞬間に触覚＋Wave を出し、保存は次フレーム以降（UI を止めない）
    HapticsPreferenceService.shared.impact(.heavy)
    isWavePlaying = true

    // DistortionWave は isRevealed=false でマウントしてから true にしないと波が走らない
    Task { @MainActor in
      await Task.yield()
      waveRevealed = true
    }
    Task { @MainActor in
      createdRecord = persistRecord()
    }
  }

  private func persistRecord() -> CD_ChekiRecord {
    let record = CD_ChekiRecord(context: viewContext)
    record.id = UUID()
    record.createdAt = DateFormatting.isoNow()
    record.liveName = RecordText.nonBlank(draft.liveName)
    record.liveType = LiveType.oneMan.rawValue
    record.date = DateFormatting.string(from: date)
    record.venue = RecordText.nonBlank(draft.venue)
    record.startTime = RecordText.nonBlank(draft.openTime)
    record.endTime = RecordText.nonBlank(draft.startTime)
    record.seat = RecordText.nonBlank(draft.seat)

    let artistName = draft.artistName.trimmingCharacters(in: .whitespaces)
    RecordEditing.applyArtists(
      [RecordEditing.ArtistEntry(name: artistName, imageUrl: nil)],
      liveType: .oneMan,
      to: record
    )
    try? viewContext.save()

    // アー写は裏で取ってストア／レコードに載せる（波とは独立）
    Task { @MainActor in
      if let found = await AppleMusicService().bestMatchArtistImageUrl(for: artistName) {
        let imageUrl = AppleMusicService.resolvedArtworkURL(found, size: 800)
        ArtistImageStore.shared.setImageUrl(imageUrl, for: artistName)
        RecordEditing.applyArtists(
          [RecordEditing.ArtistEntry(name: artistName, imageUrl: imageUrl)],
          liveType: .oneMan,
          to: record
        )
        try? viewContext.save()
      }
    }

    return record
  }

  private func finishAfterWave() {
    let shouldPromptForReview = AppReviewTracker.shouldPromptAfterSave()
    if let createdRecord {
      onCreated(createdRecord)
    }
    dismiss()
    if shouldPromptForReview {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
        requestReview()
      }
    }
  }
}
