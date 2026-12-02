import Foundation
import XCTest
@testable import WebDock

final class LauncherScopeTests: XCTestCase {
    func testDefaultAndCategoryScopesFilterMixedShortcutsByType() {
        let items: [LauncherItem] = [
            .website(WebShortcut(displayName: "Workspace", normalizedURLString: "https://example.com")),
            .app(LocalAppShortcut(name: "Workspace")),
            .script(LocalScriptShortcut(name: "Workspace"))
        ]
        XCTAssertEqual(items.filter(LauncherScope.all.includes).map(\.id), items.map(\.id))
        for (index, scope) in [LauncherScope.websites, .apps, .scripts].enumerated() {
            XCTAssertEqual(items.filter(scope.includes).map(\.id), [items[index].id])
        }
    }

    func testWebsiteGroupsCanOverlapWebsiteCategoryWithoutIncludingLocalItems() {
        let groupID = UUID()
        let assigned = WebShortcut(displayName: "Docs", normalizedURLString: "https://example.com", groupID: groupID)
        let unassigned = WebShortcut(displayName: "Mail", normalizedURLString: "https://example.org")
        let items: [LauncherItem] = [.website(assigned), .website(unassigned), .app(LocalAppShortcut(id: groupID))]
        XCTAssertEqual(items.filter(LauncherScope.group(groupID).includes).map(\.id), [assigned.id])
        XCTAssertEqual(items.filter(LauncherScope.websites.includes).map(\.id), [assigned.id, unassigned.id])
        XCTAssertTrue(items.filter(LauncherScope.group(UUID()).includes).isEmpty)
    }

    func testSameNamedWebsiteShortcutsShowTheirAccountAndBrowser() {
        let first = WebShortcut(displayName: "Google", normalizedURLString: "https://www.google.com/",
                                targetAccountEmail: "work@example.com")
        let second = WebShortcut(displayName: "google", normalizedURLString: "https://www.google.com/")
        XCTAssertEqual(LauncherItem.website(first).nameKey, LauncherItem.website(second).nameKey)
        XCTAssertEqual(first.launcherSubtitle(browser: "Google Chrome", disambiguate: true, showDomain: false),
                       "work · Chrome")
        XCTAssertEqual(second.launcherSubtitle(browser: "Safari", disambiguate: true, showDomain: false),
                       "Safari · google.com")
        XCTAssertEqual(first.launcherSubtitle(browser: "Microsoft Edge", disambiguate: true, showDomain: true),
                       "Edge · google.com")
        XCTAssertEqual(first.launcherSubtitle(browser: "Google Chrome", disambiguate: false, showDomain: false),
                       "work")
    }
}
