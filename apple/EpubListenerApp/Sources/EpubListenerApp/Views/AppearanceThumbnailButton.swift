import EpubCoreBindings
import SwiftUI

/// Mini iOS-style appearance preview card (System / Light / Dark)
struct AppearanceThumbnailButton: View {
    let mode: AppearanceMode
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                previewCanvas
                    .frame(height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                selected ? LGToken.accent : LGToken.cardSubtleBorder,
                                lineWidth: selected ? 2 : 1
                            )
                    )

                HStack(spacing: 4) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(LGToken.accent)
                    }
                    Text(title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? LGToken.inkPrimary : LGToken.inkSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var previewCanvas: some View {
        switch mode {
        case .light:
            miniPage(
                bg: Color(red: 242/255, green: 242/255, blue: 247/255),
                card: .white,
                linePrimary: Color(red: 28/255, green: 28/255, blue: 30/255),
                lineSecondary: Color(red: 28/255, green: 28/255, blue: 30/255).opacity(0.28)
            )
        case .dark:
            miniPage(
                bg: Color(red: 19/255, green: 19/255, blue: 20/255),
                card: Color(red: 36/255, green: 37/255, blue: 39/255),
                linePrimary: Color(red: 245/255, green: 245/255, blue: 247/255),
                lineSecondary: Color(red: 245/255, green: 245/255, blue: 247/255).opacity(0.28)
            )
        case .system:
            HStack(spacing: 0) {
                miniPage(
                    bg: Color(red: 242/255, green: 242/255, blue: 247/255),
                    card: .white,
                    linePrimary: Color(red: 28/255, green: 28/255, blue: 30/255),
                    lineSecondary: Color(red: 28/255, green: 28/255, blue: 30/255).opacity(0.28)
                )
                miniPage(
                    bg: Color(red: 19/255, green: 19/255, blue: 20/255),
                    card: Color(red: 36/255, green: 37/255, blue: 39/255),
                    linePrimary: Color(red: 245/255, green: 245/255, blue: 247/255),
                    lineSecondary: Color(red: 245/255, green: 245/255, blue: 247/255).opacity(0.28)
                )
            }
        }
    }

    private func miniPage(bg: Color, card: Color, linePrimary: Color, lineSecondary: Color) -> some View {
        ZStack(alignment: .topLeading) {
            bg
            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(linePrimary.opacity(0.75))
                    .frame(width: 20, height: 4)
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(linePrimary.opacity(0.55))
                        .frame(height: 3)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(lineSecondary)
                        .frame(width: 28, height: 3)
                }
                .padding(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(card))
            }
            .padding(6)
        }
    }
}
