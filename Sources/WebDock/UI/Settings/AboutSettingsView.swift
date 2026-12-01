import AppKit
import SwiftUI

struct AboutSettingsView: View {
    private var version: String? {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else {
            return nil
        }
        return L10n.tr("Version %@ · Build %@", version, build)
    }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("QuickDock").font(.title3.weight(.semibold))
                    if let version {
                        Text(version).foregroundStyle(.secondary)
                    }
                }
            }
        }

        Section(L10n.tr("Quick Start")) {
            Label(L10n.tr("Click the Dock icon to open Launcher. Search by name and press Return to launch."),
                  systemImage: "magnifyingglass")
            Label(L10n.tr("Click ＋ in Launcher to add a website, app, or script shortcut."),
                  systemImage: "plus.circle")
            Label(L10n.tr("Edit an app or script shortcut and open Advanced to set arguments and environment variables."),
                  systemImage: "slider.horizontal.3")
        }
    }
}
