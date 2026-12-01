import AppKit
import SwiftUI

struct LauncherIconSurface<Content: View>: View {
    let size: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
        content()
            .frame(width: size, height: size)
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .clipShape(shape)
    }
}

struct WebsiteBrowserPresentation {
    let url: URL?
    let name: String

    init(shortcut: WebShortcut, resolution: ShortcutResolution) {
        if let browser = resolution.browser {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.bundleIdentifier)
            name = browser.displayName
        } else {
            url = URL(string: shortcut.normalizedURLString).flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
            name = url?.deletingPathExtension().lastPathComponent ?? L10n.tr("System default browser")
        }
    }
}

struct WebsiteIconView: View {
    @ObservedObject private var language = AppLanguage.shared
    let shortcut: WebShortcut
    let resolution: ShortcutResolution
    @ObservedObject var service: ShortcutIconService
    var size: CGFloat = 60
    var showBrowser = true
    var showWarning = true

    var browser: WebsiteBrowserPresentation?

    var body: some View {
        let browser = browser ?? WebsiteBrowserPresentation(shortcut: shortcut, resolution: resolution)
        LauncherIconSurface(size: size) {
            if let image = service.image(for: shortcut) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(size * 0.08)
            } else if service.loading.contains(shortcut.id) {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "globe").font(.system(size: size * 0.46)).foregroundStyle(.secondary)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if showBrowser, let browserURL = browser.url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: browserURL.path))
                    .resizable().frame(width: size * 0.36, height: size * 0.36)
                    .padding(2).background(.regularMaterial, in: Circle())
                    .offset(x: 4, y: 4)
                    .accessibilityLabel(L10n.tr("Opens with %@", browser.name))
            }
        }
        .overlay(alignment: .topTrailing) {
            if showWarning, resolution.hasWarning {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: max(10, size * 0.22)))
                    .foregroundStyle(.yellow).offset(x: 4, y: -3)
                    .help(resolution.warningMessage.map(L10n.message) ?? L10n.tr("Launch fallback"))
            }
        }
        .help(service.failed.contains(shortcut.id) ? L10n.tr("Website icon unavailable. Right-click to retry.") : browser.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.tr("Website icon, %@", browser.name))
        .task(id: shortcut.normalizedURLString + (shortcut.iconAssetID ?? "")) {
            await service.loadIfNeeded(shortcut)
        }
    }
}
