import SwiftUI

/// Ports the "Ticket" shareable card from `EditableTicketPreviewCard.tsx`,
/// stripped of everything the share flow never actually exposes: RN always
/// calls this with `selectedSticker: 'none'`, `backgroundColor: '#FFFFFF'`,
/// `selectedFilterId: 'normal'` (stickers are fully stubbed on the RN side
/// too — `STICKER_IMAGES = {}` — and the color-filter picker UI is never
/// shown in the share modal), so this view has no customization surface:
/// always a white ticket, always dark text, no filter, no sticker. Fixed
/// 1480x1200 canvas, matching `ShareCapture.ticketCanvasSize`.
struct ShareTicketCardView: View {
  let record: CD_ChekiRecord
  let showsBlurredBackground: Bool
  /// シェア画面で選んだ写真（ライブ写真の1枚など）。nil なら従来どおり表紙
  var photoData: Data? = nil

  private var jacketImageData: Data? { photoData ?? record.coverImageData }

  private let width: CGFloat = 1480
  private let height: CGFloat = 1200

  private var imageSize: CGFloat { height * 0.32 }
  private var qrSize: CGFloat { imageSize * 0.3 }
  private var qrPadding: CGFloat { qrSize * 0.1 }
  private var qrContainerSize: CGFloat { qrSize + qrPadding * 2 }
  private var textLeft: CGFloat { width * 0.1 + imageSize + width * 0.08 }

  private var liveName: String { record.liveName?.isEmpty == false ? record.liveName! : "-" }
  private var isShortLiveName: Bool { liveName.count <= 8 }

  private var artistText: String {
    let names = ArtistGrouping.names(for: record).map(ArtistNicknameStore.shared.displayName(for:))
    return names.isEmpty ? "-" : names.joined(separator: " / ")
  }

  /// 開演（endTime）優先、無ければ開場（startTime）。以前はどちらも無いと
  /// "18:00" を印字していたが、入力していない時刻が画像に載ってしまうので、
  /// 時刻・会場は値があるときだけ行を出し、下の行を詰める。
  private var detailRows: [(label: String, value: String)] {
    var rows = [(label: "DATE", value: RecordText.nonBlank(record.date) ?? "-")]
    if let time = RecordText.nonBlank(record.endTime) ?? RecordText.nonBlank(record.startTime) {
      rows.append((label: "START", value: time))
    }
    if let venue = RecordText.nonBlank(record.venue) {
      rows.append((label: "VENUE", value: venue))
    }
    return rows
  }

  @Environment(\.appFontChoice) private var appFont

  var body: some View {
    ZStack(alignment: .topLeading) {
      if showsBlurredBackground {
        blurredBackground
      }

      ShareTicketShape()
        .fill(Color.white)
        .shadow(color: .black.opacity(0.3), radius: 7.5, x: 0, y: 0)
        .frame(width: width, height: height)

      coverPhoto
        .offset(x: width * 0.07, y: height * 0.5 - imageSize / 2)

      // ライブ名のすぐ下にアーティストをぶら下げて詰める。高さは DATE 行
      // (y = height * 0.5) の手前までにクリップしておくので、長いタイトル
      // ＋多数のアーティストでも下の行に食い込まない（その場合は
      // minimumScaleFactor で縮小 → 収まらない分だけ切れる）。
      VStack(alignment: .leading, spacing: height * 0.018) {
        liveNameText
          .fixedSize(horizontal: false, vertical: true)
          .layoutPriority(1)
        Text(artistText)
          .font(appFont.bold(height * 0.03))
          .foregroundStyle(Color.black.opacity(0.62))
          .lineLimit(3)
          .minimumScaleFactor(0.6)
      }
      .frame(
        width: width - textLeft - width * 0.13,
        height: height * 0.5 - height * 0.33 - height * 0.02,
        alignment: .topLeading
      )
      .clipped()
      .offset(x: textLeft, y: height * 0.33)

      ForEach(Array(detailRows.enumerated()), id: \.offset) { index, row in
        labelValueRow(label: row.label, value: row.value)
          .frame(width: width - textLeft - width * 0.25, alignment: .leading)
          .offset(x: textLeft, y: height * (0.5 + 0.05 * CGFloat(index)))
      }

      qrCode
        .offset(x: width - width * 0.09 - qrContainerSize, y: height - height * 0.31 - qrContainerSize)

      Text("TICKEMO")
        .font(appFont.bold(height * 0.02))
        .foregroundStyle(Color.black.opacity(0.3))
        .offset(x: width * 0.08, y: height - height * 0.3 - height * 0.024)
    }
    .frame(width: width, height: height)
    .clipped()
  }

  @ViewBuilder
  private var liveNameText: some View {
    if isShortLiveName {
      Text(liveName)
        .font(appFont.bold(height * 0.06))
        .foregroundStyle(Color.black.opacity(0.87))
        .lineLimit(1)
    } else {
      Text(liveName)
        .font(appFont.bold(height * 0.04))
        .foregroundStyle(Color.black.opacity(0.87))
        .lineLimit(2)
        .lineSpacing(height * 0.015)
    }
  }

  private func labelValueRow(label: String, value: String, lineLimit: Int = 1) -> some View {
    HStack(spacing: width * 0.02) {
      Text(label)
        .font(appFont.bold(height * 0.04))
        .foregroundStyle(Color.black.opacity(0.46))
      Text(value)
        .font(appFont.bold(height * 0.04))
        .foregroundStyle(Color.black.opacity(0.87))
        .lineLimit(lineLimit)
    }
  }

  @ViewBuilder
  private var coverPhoto: some View {
    Group {
      if let data = jacketImageData, let uiImage = UIImage(data: data) {
        Image(uiImage: uiImage)
          .resizable()
          .scaledToFill()
      } else {
        placeholderJacket
      }
    }
    .frame(width: imageSize, height: imageSize)
    .clipShape(RoundedRectangle(cornerRadius: 40))
    .shadow(color: .black.opacity(0.3), radius: 12, x: 10, y: 10)
  }

  /// RN's `DummyJacket` placeholder — a distinct violet 2-color convention
  /// (not this app's other gray/person.fill placeholder used elsewhere).
  private var placeholderJacket: some View {
    ZStack {
      Color(red: 0.953, green: 0.851, blue: 1.0)
      HugeIconView(icon: HugeIcons.image01, size: imageSize * 0.34)
        .foregroundStyle(Color(red: 0.718, green: 0.557, blue: 0.812))
    }
  }

  @ViewBuilder
  private var qrCode: some View {
    Group {
      if let value = record.qrCode, !value.isEmpty, let uiImage = QRCodeImage.image(for: value) {
        Image(uiImage: uiImage)
          .interpolation(.none)
          .resizable()
          .scaledToFit()
          .frame(width: qrSize, height: qrSize)
      } else {
        HugeIconView(icon: HugeIcons.qrCode, size: qrSize)
          .foregroundStyle(.tertiary)
      }
    }
    .padding(qrPadding)
    .frame(width: qrContainerSize, height: qrContainerSize)
    .background(Color.white)
    .clipShape(RoundedRectangle(cornerRadius: 10))
  }

  @ViewBuilder
  private var blurredBackground: some View {
    Group {
      if let data = jacketImageData, let uiImage = UIImage(data: data) {
        Image(uiImage: uiImage)
          .resizable()
          .scaledToFill()
      } else {
        placeholderJacket
      }
    }
    .frame(width: width, height: height)
    .clipped()
    .blur(radius: 60)
  }
}
