import SwiftUI

/// The strip across the top of the file area, level with the traffic lights:
/// just the folder name, centred. All of it drags the window (double-click
/// zooms), so there's always a clear place to grab, unlike the header bar
/// below, which is mostly controls.
struct TitleStrip: View {
    let title: String
    /// Matches the macOS titlebar height with `.hiddenTitleBar` and no toolbar,
    /// so the traffic lights sit centred in this strip.
    static let height: CGFloat = 32

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            // Keep clear of the traffic lights on either side.
            .padding(.horizontal, 80)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .onTapGesture(count: 2) { NSApp.keyWindow?.zoom(nil) }
    }
}

/// The window's header bar, below `TitleStrip`. The window's titlebar is
/// hidden (`.windowStyle(.hiddenTitleBar)`); the strip and this bar are drawn
/// at the top of the file area instead. It's laid out entirely by SwiftUI, so
/// there's no NSToolbar overflow menu and nothing to prioritise.
///
///   [‹ ›]  [ ⌂ Home / code / project            ]  [🔍 ≡ ▦ ▣ ⋯]
///
/// - Empty parts of the bar also drag the window; double-click zooms it.
///
/// - The path bar takes whatever width is left and shows fewer folders as it
///   narrows (see PathBar).
/// - Below `compactWidth`, the view-mode buttons move into
///   the ⋯ menu. The bar's width comes from the window, never from its own
///   content, so switching layouts can't feed back into the layout.
/// - Search: the 🔍 button (⌘F) turns the path bar into a
///   search field; Esc closes it and clears the filter.
struct HeaderBar: View {
    @ObservedObject var model: BrowserModel
    @State private var width: CGFloat = 1000
    @FocusState private var searchFocused: Bool

    static let compactWidth: CGFloat = 520
    static let height: CGFloat = 52
    private var compact: Bool { width < Self.compactWidth }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                navigation
                center
                    .frame(maxWidth: .infinity)
                trailing
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        // Clicks that land on the bar itself (not a control) move the window,
        // like a real titlebar.
        .background(
            Color.clear
                .contentShape(Rectangle())
                .gesture(WindowDragGesture())
                .onTapGesture(count: 2) { NSApp.keyWindow?.zoom(nil) }
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: model.isSearching) { _, searching in
            searchFocused = searching
        }
    }

    // MARK: Groups

    private var navigation: some View {
        HStack(spacing: 0) {
            HeaderButton("Back", symbol: "chevron.left") { model.goBack() }
                .disabled(!model.canGoBack)
            HeaderButton("Forward", symbol: "chevron.right") { model.goForward() }
                .disabled(!model.canGoForward)
        }
        .glassEffect(.regular, in: .capsule)
    }

    @ViewBuilder private var center: some View {
        if model.isSearching {
            searchField
        } else {
            PathBar(model: model)
                .padding(.horizontal, 4)
                .frame(height: 32)
                .glassEffect(.regular, in: .capsule)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search \(model.title)", text: $model.searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { model.endSearch() }
                .onAppear { searchFocused = true }
            if !model.searchText.isEmpty {
                Button { model.searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .glassEffect(.regular, in: .capsule)
    }

    private var trailing: some View {
        HStack(spacing: 0) {
            HeaderButton("Search", symbol: "magnifyingglass", isOn: model.isSearching) {
                model.isSearching ? model.endSearch() : model.beginSearch()
            }
            if !compact {
                ForEach(BrowserModel.ViewMode.allCases) { mode in
                    HeaderButton(mode.title, symbol: mode.symbol, isOn: model.viewMode == mode) {
                        model.viewMode = mode
                    }
                }
            }
            moreMenu
        }
        .glassEffect(.regular, in: .capsule)
    }

    private var moreMenu: some View {
        Menu {
            if compact {
                Picker("View As", selection: $model.viewMode) {
                    ForEach(BrowserModel.ViewMode.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
                Divider()
            }
            Button("New Folder") { model.newFolder() }
            Button("New File") { model.newFile() }
            Divider()
            if let term = AppCatalog.shared.defaultTerminal {
                Button("Open in \(term.name)") { model.openInDefaultTerminal() }
            }
            if let editor = AppCatalog.shared.defaultEditor {
                Button("Open in \(editor.name)") { model.openInDefaultEditor() }
            }
            Divider()
            Toggle("Show Hidden Files", isOn: $model.showHidden)
            Button("Reload") { model.reload() }
            Divider()
            SettingsLink { Text("Settings…") }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }
}

/// Icon button used throughout the header bar: fixed hit area, hover and
/// "on" highlight, tooltip.
struct HeaderButton: View {
    let title: String
    let symbol: String
    var isOn = false
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, symbol: String, isOn: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? Color.accentColor : .primary)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(width: 32, height: 32)
                .background(
                    Circle()
                        .fill(Color.primary.opacity(isOn ? 0.12 : hovering && isEnabled ? 0.07 : 0))
                        .padding(2)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}
