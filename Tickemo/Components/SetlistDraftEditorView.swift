import SwiftUI

struct SetlistDraftEditorView: View {
  @Binding var items: [SetlistDraftItem]
  var showsOcrButton: Bool = false
  /// 登録済みの出演者名。1組でも入っていれば各曲行に出演者ピッカーを出す
  /// — ワンマンでも「原曲は別アーティストだがこの人が歌った」カバー曲を
  /// タグ付けできるようにするため。
  var performerChoices: [String] = []
  /// OCR 一括登録フローとの受け渡し口。`showsOcrButton` が true のとき必須。
  /// 呈示系（カメラ／アルバム／レビュー）は Form セル内に置くと親シートごと
  /// 閉じてしまうため、`SetlistEditorView` の List に付けた `.setlistOcrImport(...)` が持つ。
  /// 詳細は SetlistOcrImport.swift のコメント参照。
  var ocr: SetlistOcrBridge? = nil

  @State private var searchText = ""
  @State private var searchResults: [AppleMusicService.SongResult] = []
  @State private var isSearching = false
  @State private var searchTask: Task<Void, Never>?
  /// 「曲を探し直す」で開く行。検索欄に曲名を入れて候補を出す。
  @State private var rematchItemID: UUID?

  private let appleMusicService = AppleMusicService()

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    Group {
      if showsOcrButton, let ocr {
        ocrEntrySection(ocr)
      }
      searchSection
      if let ocr, ocr.backfillTotal > 0, ocr.backfillCompleted < ocr.backfillTotal {
        backfillProgressRow(ocr)
      }
      songRows
    }
    .onChange(of: searchText) { _, newValue in
      scheduleSearch(term: newValue)
    }
  }

  // MARK: - OCR entry（検索欄の外・先頭。ラベル付きで「まとめて追加」と分かる）

  private func ocrEntrySection(_ ocr: SetlistOcrBridge) -> some View {
    Button {
      guard !ocr.isRecognizing else { return }
      ocr.showingSourceDialog = true
    } label: {
      HStack(spacing: 12) {
        ZStack {
          Circle()
            .fill(Color(red: 0.604, green: 0.486, blue: 0.973).opacity(0.15))
            .frame(width: 36, height: 36)
          if ocr.isRecognizing {
            ProgressView()
          } else {
            HugeIconView(icon: HugeIcons.magicWand04, size: 18)
              .foregroundStyle(Color(red: 0.604, green: 0.486, blue: 0.973))
          }
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(ocr.isRecognizing ? "読み取り中…" : "まとめて追加")
            .font(appFont.bold(15))
            .foregroundStyle(.primary)
          Text(ocr.isRecognizing ? "写真から曲名を読み取っています" : "セットリストの写真から読み取ります")
            .font(appFont.regular(12))
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if !ocr.isRecognizing {
          Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.tertiary)
        }
      }
      .padding(.vertical, 6)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(ocr.isRecognizing)
  }

  private func backfillProgressRow(_ ocr: SetlistOcrBridge) -> some View {
    HStack(spacing: 10) {
      ProgressView()
      Text("ジャケットを探しています（\(ocr.backfillCompleted)/\(ocr.backfillTotal)）")
        .font(appFont.regular(13))
        .foregroundStyle(.secondary)
      Spacer(minLength: 0)
    }
    .padding(.vertical, 4)
  }

  // MARK: - Search

  private var searchSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        HugeIconView(icon: HugeIcons.search01, size: 18)
          .foregroundStyle(Color(white: 0.6))

        TextField(rematchItemID == nil ? "曲名を検索" : "曲を探し直す", text: $searchText)
          .autocorrectionDisabled()

        if isSearching {
          ProgressView()
        }

        if rematchItemID != nil {
          Button("やめる") {
            rematchItemID = nil
            searchText = ""
            searchResults = []
          }
          .font(appFont.regular(13))
        }

        Menu {
          Button("📣 アンコール区切りを追加") { addEncore() }
          Button("🎙️ MC / トークを追加") { addMC() }
        } label: {
          HugeIconView(icon: HugeIcons.plusSignCircle, size: 22)
        }
      }

      if !isSearching && !searchResults.isEmpty {
        ScrollView {
          VStack(spacing: 0) {
            ForEach(searchResults, id: \.id) { result in
              Button {
                if let rematchItemID {
                  applyRematch(result, to: rematchItemID)
                } else {
                  addSong(result)
                }
              } label: {
                searchResultRow(result)
              }
              .buttonStyle(.plain)
              Divider()
            }
          }
        }
        .frame(maxHeight: 220)
      }
    }
  }

  private func searchResultRow(_ result: AppleMusicService.SongResult) -> some View {
    HStack(spacing: 10) {
      AsyncImage(url: URL(string: result.artworkUrl)) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        Color(.tertiarySystemBackground)
      }
      .frame(width: 40, height: 40)
      .clipShape(RoundedRectangle(cornerRadius: 6))

      VStack(alignment: .leading, spacing: 2) {
        Text(result.title).font(.subheadline).lineLimit(1)
        Text(result.artistName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
      if rematchItemID != nil {
        Text("これに差し替え")
          .font(.caption.weight(.semibold))
          .foregroundStyle(Color.accentColor)
      }
    }
    .padding(.vertical, 6)
    .contentShape(Rectangle())
  }

  private func scheduleSearch(term: String) {
    searchTask?.cancel()
    let trimmed = term.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else {
      searchResults = []
      isSearching = false
      return
    }
    searchTask = Task {
      try? await Task.sleep(nanoseconds: 300_000_000)
      guard !Task.isCancelled else { return }
      isSearching = true
      let results = (try? await appleMusicService.searchSongs(term: trimmed)) ?? []
      guard !Task.isCancelled else { return }
      searchResults = results
      isSearching = false
    }
  }

  // MARK: - Adding rows

  private func addSong(_ result: AppleMusicService.SongResult) {
    items.append(SetlistDraftItem(
      id: UUID(),
      kind: .song,
      songId: result.id,
      songName: result.title,
      artistName: result.artistName,
      albumName: result.albumName,
      artworkUrl: result.artworkUrl,
      performerName: performerForNewSong(songArtist: result.artistName)
    ))
    searchText = ""
    searchResults = []
  }

  private func applyRematch(_ result: AppleMusicService.SongResult, to id: UUID) {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return }
    items[index].songId = result.id
    // 表示名はユーザーが OCR で確定したまま残し、紐付けだけ差し替える
    items[index].artistName = result.artistName
    items[index].albumName = result.albumName
    items[index].artworkUrl = result.artworkUrl
    rematchItemID = nil
    searchText = ""
    searchResults = []
  }

  private func beginRematch(for item: SetlistDraftItem) {
    rematchItemID = item.id
    searchText = item.songName ?? ""
    scheduleSearch(term: searchText)
  }

  // MARK: - Performers

  private var namedPerformerChoices: [String] {
    performerChoices.compactMap(SetlistPerformers.normalized)
  }

  private var showsPerformerPicker: Bool { !namedPerformerChoices.isEmpty }

  /// 新しく追加する曲の出演者のデフォルト値。以前はここが常に直前の曲の
  /// 出演者をそのまま引き継いでいたため、カバー曲の次に別アーティスト
  /// 本来の曲を足しても出演者欄がカバー曲のまま残ってしまっていた。
  /// ロジックは SetlistPerformers.defaultForNewSong 参照。
  private func performerForNewSong(songArtist: String?) -> String? {
    SetlistPerformers.defaultForNewSong(
      songArtist: songArtist,
      priorPerformers: items.map(\.performerName),
      artistNames: performerChoices
    )
  }

  /// 入力済みのセトリに後から出演者を割り当てるとき、1行ずつ選び直すのは
  /// 現実的でないので「ここから下をまとめて」を用意する。対象は曲行のみ
  /// （MC / アンコールは直前のブロックに従うので触らない）。
  private func applyPerformer(_ name: String, from itemID: UUID) {
    guard let start = items.firstIndex(where: { $0.id == itemID }) else { return }
    for index in start..<items.count where items[index].kind == .song {
      items[index].performerName = name
    }
  }

  /// 出演者の選択肢に出す名前。保存する値は正式名のまま、ラベルだけ
  /// あだ名にする（ArtistNicknames）。
  private func performerLabel(_ name: String) -> String {
    ArtistNicknameStore.shared.displayName(for: name)
  }

  private func performerMenu(_ item: Binding<SetlistDraftItem>) -> some View {
    let current = SetlistPerformers.normalized(item.wrappedValue.performerName)
    return Menu {
      ForEach(namedPerformerChoices, id: \.self) { choice in
        Button {
          item.wrappedValue.performerName = choice
        } label: {
          if choice.caseInsensitiveCompare(current ?? "") == .orderedSame {
            Label(performerLabel(choice), systemImage: "checkmark")
          } else {
            Text(performerLabel(choice))
          }
        }
      }
      if current != nil {
        Button("指定しない", role: .destructive) {
          item.wrappedValue.performerName = nil
        }
      }
      Divider()
      Menu("ここから下をまとめて変更") {
        ForEach(namedPerformerChoices, id: \.self) { choice in
          Button(performerLabel(choice)) {
            applyPerformer(choice, from: item.wrappedValue.id)
          }
        }
      }
    } label: {
      HStack(spacing: 4) {
        HugeIconView(icon: HugeIcons.userGroup03, size: 11)
        Text(current.map(performerLabel) ?? "出演者を選択")
          .lineLimit(1)
        Image(systemName: "chevron.down")
          .font(.system(size: 8, weight: .bold))
      }
      .font(.caption2.weight(.semibold))
      .foregroundStyle(current == nil ? Color.accentColor : Color(white: 0.35))
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(Capsule().fill(Color(white: 0.94)))
    }
    .buttonStyle(.plain)
  }

  private func addEncore() {
    items.append(SetlistDraftItem(id: UUID(), kind: .encore, title: "ENCORE"))
  }

  private func addMC() {
    items.append(SetlistDraftItem(id: UUID(), kind: .mc, title: ""))
  }

  // MARK: - Rows

  private var songRows: some View {
    ForEach($items) { $item in
      row(for: $item)
    }
    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
  }

  private func row(for item: Binding<SetlistDraftItem>) -> some View {
    HStack(spacing: 8) {
      rowContent(for: item)
      Spacer(minLength: 8)
      Button(role: .destructive) {
        let id = item.wrappedValue.id
        items.removeAll { $0.id == id }
      } label: {
        HugeIconView(icon: HugeIcons.delete02, size: 14)
          .foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private func rowContent(for item: Binding<SetlistDraftItem>) -> some View {
    switch item.wrappedValue.kind {
    case .song:
      songRow(item)
    case .encore:
      SetlistMarkerDivider(text: item.wrappedValue.title)
    case .mc:
      mcRow(item)
    }
  }

  private func songRow(_ item: Binding<SetlistDraftItem>) -> some View {
    let draft = item.wrappedValue
    let needsMatch = draft.songId == nil || (draft.artworkUrl ?? "").isEmpty
    return HStack(spacing: 10) {
      Text("\((songIndex(of: draft) ?? 0) + 1)")
        .font(appFont.bold(13))
        .foregroundStyle(Color(white: 0.4))
        .frame(width: 28, height: 28)
        .background(Color(white: 0.94))
        .clipShape(Circle())

      AsyncImage(url: URL(string: draft.artworkUrl ?? "")) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        Color(.tertiarySystemBackground)
      }
      .frame(width: 50, height: 50)
      .clipShape(RoundedRectangle(cornerRadius: 8))

      VStack(alignment: .leading, spacing: 2) {
        Text(draft.songName ?? "-").font(.subheadline.weight(.semibold)).lineLimit(1)
        if let artistName = draft.artistName, !artistName.isEmpty {
          Text(artistName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        } else if needsMatch {
          Text("Apple Music未連携")
            .font(.caption)
            .foregroundStyle(.orange)
        }
        HStack(spacing: 8) {
          if showsPerformerPicker {
            performerMenu(item)
          }
          Button {
            beginRematch(for: draft)
          } label: {
            Text(needsMatch ? "曲を探す" : "差し替え")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(Color.accentColor)
          }
          .buttonStyle(.plain)
        }
        .padding(.top, 2)
      }
    }
  }

  private func songIndex(of item: SetlistDraftItem) -> Int? {
    items.filter { $0.kind == .song }.firstIndex(where: { $0.id == item.id })
  }

  private func mcRow(_ item: Binding<SetlistDraftItem>) -> some View {
    HStack(spacing: 10) {
      HugeIconView(icon: HugeIcons.mic01, size: 17)
        .foregroundStyle(Color(white: 0.5))
      TextField("MCの内容を入力", text: item.title)
    }
  }
}
