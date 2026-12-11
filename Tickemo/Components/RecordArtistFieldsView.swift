import SwiftUI

extension Animation {
  /// チケットの追加・編集画面で、欄が伸び縮みするときの共通の動き。
  static let recordFormResize = Animation.smooth(duration: 0.35)
}

/// チケットのアーティスト欄（新規追加シートと「基本情報」の編集で共有）。
/// RN の ArtistInput / `performances` の作りに合わせている:
/// - `sports`（既存記録の編集だけ）は Apple Music を引かず、チーム名の自由入力
/// - 対バン / フェスはアーティストごとに検索欄を並べ、「アーティストを追加」で増やす
/// - それ以外は検索欄1つ
struct RecordArtistFieldsView: View {
  @Binding var entries: [RecordEditing.ArtistEntry]
  let liveType: LiveType

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    if liveType == .sports {
      TextField("選手 / チーム", text: nameBinding(0))
    } else if liveType.isMultiArtist {
      ForEach(Array(entries.enumerated()), id: \.element.id) { index, _ in
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text("アーティスト\(index + 1)")
              .font(appFont.bold(12))
              .foregroundStyle(.secondary)
            Spacer()
            if entries.count > 1 {
              Button(role: .destructive) {
                withAnimation(.recordFormResize) {
                  _ = entries.remove(at: index)
                }
              } label: {
                HugeIconView(icon: HugeIcons.delete02, size: 16)
              }
              .buttonStyle(.plain)
            }
          }
          ArtistSearchField(name: nameBinding(index), imageUrl: imageUrlBinding(index))
        }
        .padding(.vertical, 4)
      }
      Button {
        withAnimation(.recordFormResize) {
          entries.append(RecordEditing.ArtistEntry(name: "", imageUrl: nil))
        }
      } label: {
        HugeIconLabel(icon: HugeIcons.add01) { Text("アーティストを追加") }
      }
    } else {
      ArtistSearchField(name: nameBinding(0), imageUrl: imageUrlBinding(0))
    }
  }

  private func nameBinding(_ index: Int) -> Binding<String> {
    Binding(
      get: { entries.indices.contains(index) ? entries[index].name : "" },
      set: { newValue in
        guard entries.indices.contains(index) else { return }
        entries[index].name = newValue
      }
    )
  }

  private func imageUrlBinding(_ index: Int) -> Binding<String?> {
    Binding(
      get: { entries.indices.contains(index) ? entries[index].imageUrl : nil },
      set: { newValue in
        guard entries.indices.contains(index) else { return }
        entries[index].imageUrl = newValue
      }
    )
  }
}

extension RecordEditing {
  /// 対バン / フェス以外に切り替えたら、名前の入った先頭の1組だけ残す。
  static func trimmedArtistEntries(_ entries: [ArtistEntry], for liveType: LiveType) -> [ArtistEntry] {
    guard !liveType.isMultiArtist, entries.count > 1 else { return entries }
    let keep = entries.first { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty } ?? entries[0]
    return [keep]
  }
}

/// ライブの種類をタップ1回で選べる横並びのボタン。
struct LiveTypeChipsView: View {
  @Binding var selection: LiveType
  let choices: [LiveType]

  private let accent = Color(red: 0.604, green: 0.486, blue: 0.973)

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    EdgeFadingScrollView {
      HStack(spacing: 8) {
        ForEach(choices) { type in
          let isSelected = type == selection
          Button {
            HapticsPreferenceService.shared.impact(.light)
            withAnimation(.recordFormResize) {
              selection = type
            }
          } label: {
            HStack(spacing: 6) {
              Image(type.imageName)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
              Text(type.label)
                .font(appFont.bold(13))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
              Capsule()
                .fill(isSelected ? accent : Color(.tertiarySystemFill))
            }
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
      .padding(.vertical, 2)
    }
  }
}
