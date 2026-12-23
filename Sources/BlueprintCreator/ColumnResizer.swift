import SwiftUI
import AppKit

/// A divider between two columns that can be dragged to change the width of the column on its left.
/// Double-click it to go back to the default width.
struct ColumnResizer: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let defaultWidth: Double
    @State private var startWidth: Double?
    @State private var hovering = false

    var body: some View {
        Divider()
            .overlay(Color.accentColor.opacity(hovering || startWidth != nil ? 0.6 : 0).frame(width: 2))
            .overlay(
                Color.clear.frame(width: 9).contentShape(Rectangle())
                    .onHover { inside in
                        guard inside != hovering else { return }
                        hovering = inside
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .onTapGesture(count: 2) { width = defaultWidth }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let start = startWidth ?? width
                            startWidth = start
                            width = min(max(start + drag.translation.width, range.lowerBound), range.upperBound)
                        }
                        .onEnded { _ in startWidth = nil })
            )
            .onDisappear { if hovering { NSCursor.pop(); hovering = false } }
            .help("Drag to resize this column. Double-click to reset it.")
            .accessibilityLabel("Column divider")
    }
}
