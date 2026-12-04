import SwiftUI

struct TableInsertionRequest: Identifiable {
    let id = UUID()
    let range: NSRange
}

struct TableSize: Equatable {
    static let rowLimit = 30
    static let columnLimit = 20
    var rows: Int
    var columns: Int
}

struct TableInsertionPicker: View {
    let insert: (TableSize) -> Void
    let cancel: () -> Void

    @State private var size = TableSize(rows: 3, columns: 3)
    @State private var preview: TableSize?
    private let gridSize = 6

    private var displaySize: TableSize { preview ?? size }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("插入表格").font(.headline)
            HStack(alignment: .center, spacing: 18) {
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    ForEach(1...gridSize, id: \.self) { row in
                        GridRow {
                            ForEach(1...gridSize, id: \.self) { column in
                                gridCell(row: row, column: column)
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Stepper("\(size.rows) 行", value: $size.rows, in: 1...TableSize.rowLimit)
                        .accessibilityLabel("行数")
                        .accessibilityValue("\(size.rows)")
                    Stepper("\(size.columns) 列", value: $size.columns, in: 1...TableSize.columnLimit)
                        .accessibilityLabel("列数")
                        .accessibilityValue("\(size.columns)")
                    Text("\(displaySize.rows) 行 × \(displaySize.columns) 列")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.colors.accent.color)
                }
                .frame(width: 98)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("取消", action: cancel)
                    .buttonStyle(PrismButtonStyle(height: 30, horizontalPadding: 13, fontSize: 12))
                    .keyboardShortcut(.cancelAction)
                Button("插入") { insert(size) }
                    .buttonStyle(PrismButtonStyle(prominent: true, height: 30, horizontalPadding: 15, fontSize: 12))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .background(Theme.colors.canvas.color)
    }

    private func gridCell(row: Int, column: Int) -> some View {
        let target = TableSize(rows: row, columns: column)
        let highlighted = row <= displaySize.rows && column <= displaySize.columns
        return Button {
            insert(target)
        } label: {
            RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous)
                .fill(highlighted ? (row == 1 ? Theme.colors.accent.color.opacity(0.35) : Theme.colors.accentSoft.color) : Theme.colors.raised.color)
                .overlay {
                    RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous)
                        .strokeBorder(highlighted ? Theme.colors.accent.color : Theme.colors.hairline.color)
                }
                .frame(width: 19, height: 19)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { preview = target }
            else if preview == target { preview = nil }
        }
        .accessibilityLabel("插入 \(row) 行 \(column) 列")
    }
}
