import AppKit
import SwiftUI

/// Drag-to-select ("marquee") for the SwiftUI views (grid, gallery filmstrip):
/// drag on empty space to draw a rectangle; everything it touches is
/// selected while you drag. ⌘ or ⇧ adds to the existing selection.
/// (The list view does the same in AppKit, in `FileTableView`.)
///
/// Item frames go into a plain, non-observed store, so scrolling and layout
/// don't cause any extra SwiftUI updates.
@MainActor
final class MarqueeFrames {
    var frames: [URL: CGRect] = [:]
}

extension View {
    /// Reports this item's frame for marquee selection.
    func marqueeItem(_ id: URL, in store: MarqueeFrames, space: String) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { store.frames[id] = $0 }
    }

    /// Makes the empty space of this (scroll content) view a marquee area.
    /// A plain click on empty space clears the selection.
    func marqueeSelection(model: BrowserModel, items: [FileItem], store: MarqueeFrames, space: String) -> some View {
        modifier(MarqueeArea(model: model, items: items, store: store, space: space))
    }
}

private struct MarqueeArea: ViewModifier {
    let model: BrowserModel
    let items: [FileItem]
    let store: MarqueeFrames
    let space: String
    @State private var rect: CGRect?
    @State private var base: Set<URL> = []

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { if !model.selection.isEmpty { model.selection = [] } }
                    .gesture(drag)
            }
            .overlay(alignment: .topLeading) {
                if let rect {
                    MarqueeRectangle()
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(.named(space))
            .onChange(of: items.map(\.id)) { _, _ in store.frames.removeAll() }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(space))
            .onChanged { value in
                if rect == nil {
                    let mods = NSEvent.modifierFlags
                    base = mods.contains(.command) || mods.contains(.shift) ? model.selection : []
                }
                let r = CGRect(x: min(value.startLocation.x, value.location.x),
                               y: min(value.startLocation.y, value.location.y),
                               width: abs(value.location.x - value.startLocation.x),
                               height: abs(value.location.y - value.startLocation.y))
                rect = r
                var selected = base
                for item in items {
                    if let f = store.frames[item.id], f.intersects(r) { selected.insert(item.id) }
                }
                if selected != model.selection { model.selection = selected }
            }
            .onEnded { _ in rect = nil }
    }
}

/// The rectangle itself: translucent grey with a thin border, like Finder.
struct MarqueeRectangle: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .overlay(Rectangle().strokeBorder(Color.primary.opacity(0.45), lineWidth: 1))
    }
}
