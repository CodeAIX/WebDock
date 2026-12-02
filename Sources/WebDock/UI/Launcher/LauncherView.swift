import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct ShortcutTileView: View {
    @ObservedObject private var language = AppLanguage.shared
    let shortcut: WebShortcut
    let resolution: ShortcutResolution
    let iconService: ShortcutIconService
    let iconSize: CGFloat
    let disambiguate: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("WebDock.subtitleMode") private var subtitleMode = "account"
    @AppStorage("WebDock.showBrowserBadge") private var showBrowserBadge = true
    @AppStorage("WebDock.showWarningBadge") private var showWarningBadge = true
    @State private var isHovered = false

    var body: some View {
        let browser = WebsiteBrowserPresentation(shortcut: shortcut, resolution: resolution)
        let subtitle = shortcut.launcherSubtitle(browser: browser.name, disambiguate: disambiguate,
                                                showDomain: subtitleMode == "domain")
        let account = resolution.profile?.accountEmail ?? shortcut.targetAccountEmail
        let route = [browser.name, account].compactMap { $0 }.joined(separator: " · ")
        let tooltip = [resolution.warningMessage.map(L10n.message), route, shortcut.normalizedURLString]
            .compactMap { $0 }.joined(separator: "\n")

        Button(action: action) {
            VStack(spacing: 8) {
                WebsiteIconView(shortcut: shortcut, resolution: resolution, service: iconService,
                                size: iconSize, showBrowser: showBrowserBadge, showWarning: showWarningBadge,
                                browser: browser)
                Text(shortcut.displayName).font(.caption).lineLimit(1).truncationMode(.tail)
                if subtitleMode != "hidden" {
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        .minimumScaleFactor(disambiguate ? 0.85 : 1)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isHovered ? Color.primary.opacity(0.06) : .clear,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered && !reduceMotion ? 1.025 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
        .onHover { isHovered = $0 }
        .help(tooltip)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.tr("%@, %@, account %@", shortcut.displayName, resolution.summary,
                                      shortcut.accountDisplayUsername ?? L10n.tr("default")))
        .accessibilityHint(resolution.warningMessage.map(L10n.message) ?? L10n.tr("Open website"))
        .accessibilityAddTraits(.isButton)
    }
}

enum LauncherItem: Identifiable {
    case website(WebShortcut)
    case app(LocalAppShortcut)
    case script(LocalScriptShortcut)

    var id: UUID {
        switch self {
        case .website(let shortcut): shortcut.id
        case .app(let shortcut): shortcut.id
        case .script(let shortcut): shortcut.id
        }
    }

    var name: String {
        switch self {
        case .website(let shortcut): shortcut.displayName
        case .app(let shortcut): shortcut.name
        case .script(let shortcut): shortcut.name
        }
    }

    var nameKey: String {
        name.folding(options: .caseInsensitive, locale: .current)
    }

}

enum LauncherScope: Hashable {
    case all, websites, apps, scripts, group(UUID)

    var icon: String {
        switch self {
        case .all: "square.grid.2x2"
        case .websites: "globe"
        case .apps: "app"
        case .scripts: "terminal"
        case .group: "folder"
        }
    }

    func includes(_ item: LauncherItem) -> Bool {
        switch (self, item) {
        case (.all, _), (.websites, .website), (.apps, .app), (.scripts, .script):
            return true
        case (.group(let id), .website(let shortcut)):
            return shortcut.groupID == id
        default:
            return false
        }
    }
}

struct LocalAppIcon: View {
    let shortcut: LocalAppShortcut
    let size: CGFloat

    var body: some View {
        Group {
            if FileManager.default.fileExists(atPath: shortcut.appPath) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: shortcut.appPath)).resizable()
            } else {
                Image(systemName: "app").resizable().foregroundStyle(.secondary)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private let shortcutDragType = UTType.text

private final class LauncherDragState: ObservableObject {
    var sourceID: UUID?
    var token: String?
    var generation = 0
    var requestSequence = 0
    var lastTargetID: UUID?
}

private struct ShortcutReorderDropDelegate: DropDelegate {
    let targetID: UUID
    let canReorder: Bool
    let dragState: LauncherDragState
    let performMove: (UUID, UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        canReorder && info.hasItemsConforming(to: [shortcutDragType])
    }

    func dropEntered(info: DropInfo) {
        guard validateDrop(info: info), let sourceID = dragState.sourceID,
              let token = dragState.token, sourceID != targetID, dragState.lastTargetID != targetID,
              let provider = info.itemProviders(for: [shortcutDragType]).first,
              provider.canLoadObject(ofClass: NSString.self) else { return }
        dragState.lastTargetID = targetID
        dragState.requestSequence += 1
        let sequence = dragState.requestSequence
        let generation = dragState.generation
        provider.loadObject(ofClass: NSString.self) { value, _ in
            guard let text = value as? String else { return }
            DispatchQueue.main.async {
                guard text == token, dragState.generation == generation,
                      dragState.requestSequence == sequence else { return }
                performMove(sourceID, targetID)
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        dropEntered(info: info)
        return DropProposal(operation: validateDrop(info: info) ? .copy : .cancel)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard validateDrop(info: info) else { return false }
        dragState.sourceID = nil
        dragState.token = nil
        dragState.lastTargetID = nil
        return true
    }
}

struct LauncherView: View {
    @ObservedObject private var language = AppLanguage.shared
    let environment: AppEnvironment
    let onOpenManager: () -> Void
    let onPrepareSettings: () -> Void

    @ObservedObject private var dataStore: WebDockDataStore
    @AppStorage("WebDock.browserAccessOnboardingShown") private var onboardingShown = false
    @AppStorage("WebDock.launcherSidebarVisible") private var sidebarVisible = true
    @State private var scope = LauncherScope.all
    @AppStorage("WebDock.gridDensity") private var densityRaw = GridDensity.standard.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedShortcutID: UUID?
    @ObservedObject private var localLaunchStore: LocalLaunchStore
    @State private var pendingDelete: LauncherItem?
    @State private var appDraft: LocalAppShortcut?
    @State private var scriptDraft: LocalScriptShortcut?
    @State private var scriptReport: LocalScriptShortcut?
    @ObservedObject private var scriptLauncher: LocalScriptLauncher
    @FocusState private var searchFocused: Bool
    @State private var searchText = ""
    @State private var errorMessage: String?
    @StateObject private var dragState = LauncherDragState()
    @ObservedObject private var newShortcut: NewShortcutPresentation
    @State private var showBrowserAccessOnboarding = false

    init(environment: AppEnvironment, newShortcut: NewShortcutPresentation, onOpenManager: @escaping () -> Void, onPrepareSettings: @escaping () -> Void) {
        self.environment = environment
        self.newShortcut = newShortcut
        self.onOpenManager = onOpenManager
        self.onPrepareSettings = onPrepareSettings
        _dataStore = ObservedObject(wrappedValue: environment.dataStore)
        _localLaunchStore = ObservedObject(wrappedValue: environment.localLaunchStore)
        _scriptLauncher = ObservedObject(wrappedValue: environment.localScriptLauncher)
    }

    private var libraryItems: [LauncherItem] {
        let websites = dataStore.activeShortcuts.map(LauncherItem.website)
        let apps = localLaunchStore.apps.map(LauncherItem.app)
        let scripts = localLaunchStore.scripts.map(LauncherItem.script)
        return websites + apps + scripts
    }

    private var items: [LauncherItem] {
        let scoped = libraryItems.filter(scope.includes)
        guard !searchText.isEmpty else { return scoped }
        return scoped.filter { item in
            if item.name.localizedCaseInsensitiveContains(searchText) { return true }
            switch item {
            case .website(let shortcut):
                return shortcut.normalizedURLString.localizedCaseInsensitiveContains(searchText)
                    || (shortcut.targetAccountEmail?.localizedCaseInsensitiveContains(searchText) ?? false)
                    || (shortcut.preferredBrowserFamily?.displayName.localizedCaseInsensitiveContains(searchText) ?? false)
                    || dataStore.activeGroups.contains {
                        $0.id == shortcut.groupID && $0.name.localizedCaseInsensitiveContains(searchText)
                    }
            case .app(let shortcut):
                return shortcut.appName.localizedCaseInsensitiveContains(searchText)
            case .script(let shortcut):
                return shortcut.fileName.localizedCaseInsensitiveContains(searchText)
            }
        }
    }

    private var canReorder: Bool { searchText.isEmpty && scope == .all }

    private var searchPlaceholder: String {
        switch scope {
        case .websites: L10n.tr("Search websites")
        case .apps: L10n.tr("Search applications")
        case .scripts: L10n.tr("Search scripts")
        default: L10n.tr("Search shortcuts")
        }
    }

    private var emptyMessage: String {
        if !searchText.isEmpty { return L10n.tr("No shortcuts match your search.") }
        switch scope {
        case .all: return L10n.tr("Click + to create a shortcut.")
        case .websites: return L10n.tr("Click + → Website to add a website.")
        case .apps: return L10n.tr("Click + → Application to add an application.")
        case .scripts: return L10n.tr("Click + → Script to add a script.")
        case .group: return L10n.tr("Use a website’s shortcut menu to move it to this group.")
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { sidebarVisible.toggle() } label: {
                Image(systemName: "sidebar.left")
            }
            .help(L10n.tr("Toggle sidebar"))
            .accessibilityLabel(L10n.tr("Toggle sidebar"))
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(searchPlaceholder, text: $searchText)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .accessibilityIdentifier("launcher.search")
                    .onSubmit {
                        if items.count == 1, let item = items.first { open(item) }
                        else { searchFocused = false; focusedShortcutID = items.first?.id }
                    }
            }
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            NewLaunchItemMenu(
                newWebsite: { newShortcut.isPresented = true },
                newApp: { appDraft = LocalAppShortcut() },
                newScript: { scriptDraft = LocalScriptShortcut() }
            )
            Button(action: onOpenManager) { Image(systemName: "bookmark") }
                .help(L10n.tr("Manage shortcuts (⌘2)"))
                .accessibilityLabel(L10n.tr("Manage shortcuts"))
            settingsButton
            Button { searchFocused = true } label: { EmptyView() }
                .keyboardShortcut("f")
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .buttonStyle(.borderless)
        .font(.system(size: 16))
        .padding(.horizontal, 20)
        .frame(height: 68)
    }

    @ViewBuilder private var settingsButton: some View {
        if #available(macOS 14.0, *) {
            LauncherSettingsButton(onPrepareSettings: onPrepareSettings)
                .keyboardShortcut(",")
                .help(L10n.tr("Settings (⌘,)"))
                .accessibilityLabel(L10n.tr("Settings"))
        } else {
            Button {
                onPrepareSettings()
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            } label: { Image(systemName: "gearshape") }
            .keyboardShortcut(",")
            .help(L10n.tr("Settings (⌘,)"))
            .accessibilityLabel(L10n.tr("Settings"))
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("Library")).font(.caption).foregroundStyle(.secondary).padding(8)
                sidebarRow(L10n.tr("All"), for: .all)
                sidebarRow(L10n.tr("Websites"), for: .websites)
                sidebarRow(L10n.tr("Applications"), for: .apps)
                sidebarRow(L10n.tr("Scripts"), for: .scripts)
                if !dataStore.activeGroups.isEmpty {
                    Text(L10n.tr("Groups")).font(.caption).foregroundStyle(.secondary).padding(8)
                    ForEach(dataStore.activeGroups) { group in
                        sidebarRow(group.name, for: .group(group.id))
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 200)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.025))
    }

    private func sidebarRow(_ title: String, for destination: LauncherScope) -> some View {
        Button { scope = destination } label: {
            Label(title, systemImage: destination.icon)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .contentShape(Rectangle())
                .background(scope == destination ? Color.accentColor.opacity(0.16) : .clear,
                            in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(scope == destination ? .isSelected : [])
    }

    var body: some View {
        ZStack {
            VisualEffectView()
            VStack(spacing: 0) {
                topBar
                Divider()
                HStack(spacing: 0) {
                    if sidebarVisible {
                        sidebar
                        Divider()
                    }
                    grid
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(20)
                }
            }
        }
        .background(LauncherReturnKey {
            guard !searchFocused, let focusedShortcutID,
                  let item = items.first(where: { $0.id == focusedShortcutID }) else { return false }
            open(item)
            return true
        })
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onChange(of: scope) { _ in
            focusedShortcutID = nil
        }
        .onChange(of: dataStore.activeGroups) { groups in
            if case .group(let id) = scope, !groups.contains(where: { $0.id == id }) {
                scope = .all
            }
        }
        .sheet(isPresented: $newShortcut.isPresented) {
            NewShortcutSheet(environment: environment)
        }
        .sheet(item: $appDraft) { draft in
            LocalAppShortcutSheet(store: localLaunchStore, launcher: environment.localAppLauncher, draft: draft)
        }
        .sheet(item: $scriptDraft) { draft in
            LocalScriptShortcutSheet(store: localLaunchStore, launcher: scriptLauncher, draft: draft)
        }
        .sheet(item: $scriptReport) { shortcut in
            ScriptRunSheet(name: shortcut.name, id: shortcut.id, launcher: scriptLauncher)
        }
        .sheet(isPresented: $showBrowserAccessOnboarding) {
            BrowserAccessOnboardingView(browserCatalog: environment.browserCatalog)
        }
        .onAppear {
            if !onboardingShown {
                showBrowserAccessOnboarding = !environment.isValidation
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            dragState.generation += 1
            dragState.sourceID = nil
            dragState.token = nil
            dragState.lastTargetID = nil
        }
        .onDeleteCommand {
            guard let focusedShortcutID, scriptLauncher.runs[focusedShortcutID]?.isRunning != true else { return }
            pendingDelete = items.first { $0.id == focusedShortcutID }
        }
        .onExitCommand { NSApp.keyWindow?.orderOut(nil) }
        .confirmationDialog(L10n.tr("Delete “%@”?", pendingDelete?.name ?? L10n.tr("Shortcut")), isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
        ), titleVisibility: .visible) {
            Button(L10n.tr("Delete Shortcut"), role: .destructive) {
                switch pendingDelete {
                case .website(let shortcut): perform { try environment.shortcutStore.delete(shortcut) }
                case .app(let shortcut): perform { try localLaunchStore.delete(shortcut) }
                case .script(let shortcut):
                    perform {
                        try localLaunchStore.delete(shortcut)
                        scriptLauncher.forget(shortcut.id)
                    }
                case nil: break
                }
                pendingDelete = nil
            }
            Button(L10n.tr("Cancel"), role: .cancel) { pendingDelete = nil }
        }
        .alert(
            "QuickDock",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button(L10n.tr("OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? L10n.tr("Unknown error"))
        }
    }

    @ViewBuilder private var grid: some View {
        if items.isEmpty {
            WebDockEmptyStateView(
                title: L10n.tr("No Shortcuts"),
                systemImage: scope.icon,
                message: emptyMessage
            )
        } else {
            let names = Dictionary(grouping: libraryItems, by: \.nameKey)
            GeometryReader { geometry in
                let density = GridDensity(rawValue: densityRaw) ?? .standard
                let columnCount = max(1, Int((geometry.size.width + 12) / (density.minimumWidth + 12)))
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount), spacing: 16) {
                            ForEach(items) { item in
                                tile(item, iconSize: density.iconSize, disambiguate: (names[item.nameKey]?.count ?? 0) > 1)
                                    .id(item.id)
                                    .focusable()
                                    .focused($focusedShortcutID, equals: item.id)
                                    .onMoveCommand { direction in moveFocus(from: item.id, direction: direction, columns: columnCount) }
                            }
                        }
                        .padding(4)
                    }
                    .onChange(of: focusedShortcutID) { id in
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func tile(_ item: LauncherItem, iconSize: CGFloat, disambiguate: Bool) -> some View {
        switch item {
        case .website(let shortcut):
            ShortcutTileView(shortcut: shortcut,
                resolution: environment.deviceBindingResolver.resolution(for: shortcut),
                iconService: environment.iconService, iconSize: iconSize, disambiguate: disambiguate
            ) { launch(shortcut) }
            .contextMenu { shortcutMenu(shortcut) }
            .onDrag {
                guard canReorder else { return NSItemProvider() }
                dragState.generation += 1
                dragState.requestSequence = 0
                dragState.sourceID = shortcut.id
                dragState.lastTargetID = nil
                let token = "WebDock:" + shortcut.id.uuidString + ":" + UUID().uuidString
                dragState.token = token
                return NSItemProvider(object: token as NSString)
            }
            .onDrop(of: [shortcutDragType], delegate: ShortcutReorderDropDelegate(
                targetID: shortcut.id, canReorder: canReorder,
                dragState: dragState, performMove: moveShortcut))
        case .app(let shortcut):
            let preset = localLaunchStore.proxies.first { $0.id == shortcut.proxyPresetID }?.name
            let route = [shortcut.appName, preset].compactMap { $0 }.joined(separator: " · ")
            LocalLaunchTile(name: shortcut.name, subtitle: disambiguate ? route : L10n.tr("Application"),
                            details: [shortcut.name, route, shortcut.appPath].joined(separator: "\n")) {
                LauncherIconSurface(size: iconSize) {
                    LocalAppIcon(shortcut: shortcut, size: iconSize)
                }
            } action: {
                open(item)
            }
            .contextMenu {
                Button(L10n.tr("Open")) { open(item) }
                Button(L10n.tr("Edit")) { appDraft = shortcut }
                Button(L10n.tr("Duplicate")) {
                    var copy = shortcut
                    copy.id = UUID()
                    appDraft = copy
                }
                Button(L10n.tr("Delete…"), role: .destructive) { pendingDelete = item }
            }
        case .script(let shortcut):
            let isRunning = scriptLauncher.runs[shortcut.id]?.isRunning == true
            let subtitle = isRunning ? L10n.tr("Running script…") : (disambiguate ? shortcut.fileName : L10n.tr("Script"))
            LocalLaunchTile(name: shortcut.name, subtitle: subtitle, details: shortcut.name + "\n" + shortcut.scriptPath) {
                LauncherIconSurface(size: iconSize) {
                    ScriptShortcutIcon(size: iconSize * 0.54)
                }
            } action: {
                open(item)
            }
            .contextMenu {
                Button(L10n.tr("Run Script")) { open(item) }.disabled(isRunning)
                Button(L10n.tr("Last Run…")) { scriptReport = shortcut }
                    .disabled(scriptLauncher.runs[shortcut.id] == nil)
                Button(L10n.tr("Edit")) { scriptDraft = shortcut }
                Button(L10n.tr("Duplicate")) {
                    var copy = shortcut
                    copy.id = UUID()
                    scriptDraft = copy
                }
                Button(L10n.tr("Delete…"), role: .destructive) { pendingDelete = item }.disabled(isRunning)
            }
        }
    }

    private func open(_ item: LauncherItem) {
        switch item {
        case .website(let shortcut): launch(shortcut)
        case .app(let shortcut):
            focusedShortcutID = nil
            searchFocused = false
            Task {
                do { try await environment.localAppLauncher.launch(shortcut, presets: localLaunchStore.proxies) }
                catch { errorMessage = L10n.errorDescription(error) }
            }
        case .script(let shortcut):
            focusedShortcutID = nil
            searchFocused = false
            if shortcut.appAfterSuccessID == nil || scriptLauncher.runs[shortcut.id]?.isRunning == true {
                scriptReport = shortcut
            }
            Task {
                await scriptLauncher.run(shortcut, apps: localLaunchStore.apps, presets: localLaunchStore.proxies)
                if shortcut.appAfterSuccessID != nil, let state = scriptLauncher.runs[shortcut.id] {
                    switch state {
                    case .failed, .exited: errorMessage = state.summary
                    default: break
                    }
                }
            }
        }
    }

    private func moveFocus(from id: UUID, direction: MoveCommandDirection, columns: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let offset: Int
        switch direction { case .left: offset = -1; case .right: offset = 1; case .up: offset = -columns; case .down: offset = columns; @unknown default: return }
        let next = min(max(0, index + offset), items.count - 1)
        focusedShortcutID = items[next].id
    }

    @ViewBuilder private func shortcutMenu(_ shortcut: WebShortcut) -> some View {
        Button(L10n.tr("Open")) { launch(shortcut) }
        Button(L10n.tr("Edit")) {
            environment.libraryNavigation.shortcutID = shortcut.id
            onOpenManager()
        }
        Button(L10n.tr("Duplicate")) { perform { _ = try environment.shortcutStore.duplicate(shortcut) } }
        Divider()
        Button(L10n.tr("Change Icon…")) { perform { try environment.iconService.chooseIcon(for: shortcut) } }
        Button(L10n.tr("Reset Icon")) { perform { try environment.iconService.reset(shortcut) } }
        Button(L10n.tr("Retry Automatic Icon")) { Task { await environment.iconService.loadIfNeeded(shortcut, force: true) } }
            .disabled(shortcut.iconMode == "custom")
        Menu(L10n.tr("Move to Group")) {
            Button(L10n.tr("None")) { perform { try environment.shortcutStore.setGroup(nil, for: shortcut) } }
            ForEach(dataStore.activeGroups) { group in
                Button(group.name) { perform { try environment.shortcutStore.setGroup(group.id, for: shortcut) } }
            }
        }
        Divider()
        Button(L10n.tr("Delete…"), role: .destructive) { pendingDelete = .website(shortcut) }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { errorMessage = L10n.errorDescription(error) }
    }

    private func launch(_ shortcut: WebShortcut) {
        // Launcher tiles invoke an action; they are not persistent selections.
        focusedShortcutID = nil
        searchFocused = false
        do {
            let resolution = try environment.deviceBindingResolver.refreshBinding(for: shortcut)
            try environment.shortcutLauncher.launch(
                shortcut,
                resolution: resolution,
                storageRoot: environment.runtimeStorage.rootURL
            )
        } catch {
            errorMessage = L10n.errorDescription(error)
        }
    }

    private func moveShortcut(_ sourceID: UUID, onto targetID: UUID) {
        do {
            try withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                try environment.shortcutStore.moveForDrop(shortcutID: sourceID, onto: targetID)
            }
        } catch {
            errorMessage = L10n.errorDescription(error)
        }
    }
}

@available(macOS 14.0, *)
private struct LauncherSettingsButton: View {
    @ObservedObject private var language = AppLanguage.shared
    @Environment(\.openSettings) private var openSettings
    let onPrepareSettings: () -> Void

    var body: some View {
        Button {
            onPrepareSettings()
            openSettings()
        } label: { Image(systemName: "gearshape") }
    }
}

private struct LocalLaunchTile<Icon: View>: View {
    let name: String
    let subtitle: String
    let details: String
    @ViewBuilder let icon: () -> Icon
    let action: () -> Void

    @AppStorage("WebDock.subtitleMode") private var subtitleMode = "account"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                icon()
                Text(name).font(.caption).lineLimit(1)
                if subtitleMode != "hidden" {
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isHovered ? Color.primary.opacity(0.06) : .clear,
                        in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered && !reduceMotion ? 1.025 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
        .onHover { isHovered = $0 }
        .help(details)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(name)
        .accessibilityHint(subtitle)
        .accessibilityAddTraits(.isButton)
    }
}
