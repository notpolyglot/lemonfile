import AppKit
import SwiftUI

/// Details list: Name · Date modified · Type · Size. The table itself is
/// AppKit (`FileTable`) for speed; see there.
struct FileListView: View {
    @ObservedObject var model: BrowserModel
    let items: [FileItem]
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // The table extends under the header bar (files scroll beneath its
        // glass), with the header's height as the scroll view's top inset.
        GeometryReader { geo in
            FileTable(model: model, items: items, topInset: geo.safeAreaInsets.top, openWindow: openWindow)
                .ignoresSafeArea(.container, edges: .top)
        }
    }
}

/// Lets a folder accept dropped files (moves; ⌥ copies; other disks copy),
/// with a highlight while something is dragged over it.
struct FolderDropTarget: ViewModifier {
    @ObservedObject var model: BrowserModel
    let item: FileItem
    @State private var targeted = false

    func body(content: Content) -> some View {
        if item.isFolder {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color.accentColor.opacity(targeted ? 0.25 : 0))
                        .padding(.horizontal, -4)
                )
                .dropDestination(for: URL.self) { urls, _ in
                    model.drop(urls, into: item.url)
                } isTargeted: { targeted = $0 }
        } else {
            content
        }
    }
}

/// Keeps a scroll view on overlay scroll bars with no horizontal scroller.
///
/// Why: with a mouse connected macOS uses classic (legacy) scroll bars. The
/// vertical one takes 17pt, but only in folders long enough to scroll, so the
/// list's stripes changed width from folder to folder. The horizontal one
/// showed up as an empty grey bar, because the columns always fill the width.
///
/// Why KVO: AppKit resets every scroll view's style when the system style
/// changes (mouse plugged in or out), and SwiftUI's old `Table` re-applied
/// its own settings on every update. Observing the two properties and
/// undoing any change synchronously means it's corrected before anything is
/// drawn.
@MainActor
final class ScrollerPin: NSObject {
    private var observations: [NSKeyValueObservation] = []
    nonisolated(unsafe) private static var key: UInt8 = 0

    static func pin(_ scrollView: NSScrollView) {
        enforce(scrollView)
        guard objc_getAssociatedObject(scrollView, &key) == nil else { return }
        let pin = ScrollerPin()
        pin.observations = [
            scrollView.observe(\.scrollerStyle) { sv, _ in
                MainActor.assumeIsolated { enforce(sv) }
            },
            scrollView.observe(\.hasHorizontalScroller) { sv, _ in
                MainActor.assumeIsolated { enforce(sv) }
            },
        ]
        // Lives as long as the scroll view does.
        objc_setAssociatedObject(scrollView, &key, pin, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private static func enforce(_ sv: NSScrollView) {
        if sv.hasHorizontalScroller { sv.hasHorizontalScroller = false }
        if sv.scrollerStyle != .overlay { sv.scrollerStyle = .overlay }
    }
}

extension NSView {
    /// First descendant of the given type (depth-first).
    func firstDescendant<T: NSView>() -> T? {
        for sub in subviews {
            if let match = sub as? T { return match }
            if let match: T = sub.firstDescendant() { return match }
        }
        return nil
    }
}
