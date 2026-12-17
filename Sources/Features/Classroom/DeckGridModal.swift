import SwiftUI

struct DeckGridModal: View {
    let deck: SlideDeck
    @Binding var currentPage: Int

    @Environment(\.dismiss) private var dismiss

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: 14) {
                    ForEach(Array(deck.pages.enumerated()), id: \.offset) { idx, frame in
                        let isSelected = idx == currentPage
                        Button {
                            currentPage = idx
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                DeckSlideImage(url: frame.imageURL)
                                    .frame(height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(isSelected ? StudioTheme.accent : Color.clear, lineWidth: 2.5)
                                    )

                                Text("\(idx + 1)")
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? StudioTheme.accent : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .navigationTitle("讲义目录 (\(deck.pages.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
