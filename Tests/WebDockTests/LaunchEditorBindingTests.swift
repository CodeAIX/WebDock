import SwiftUI
import XCTest
@testable import WebDock

final class LaunchEditorBindingTests: XCTestCase {
    func testDeletingAnArgumentLeavesOtherBindingsAttachedToTheirRows() {
        let first = LaunchArgumentDraft(value: "--first")
        let second = LaunchArgumentDraft(value: "--second")
        var rows = [first, second]
        let binding = Binding(get: { rows }, set: { rows = $0 })
        let removedField = binding.launchField(first, \.value)
        let remainingField = binding.launchField(second, \.value)

        rows.removeFirst()

        XCTAssertEqual(removedField.wrappedValue, "--first")
        removedField.wrappedValue = "--late-focus-update"
        XCTAssertEqual(remainingField.wrappedValue, "--second")
        remainingField.wrappedValue = "--edited-second"
        XCTAssertEqual(rows.map(\.value), ["--edited-second"])
    }

    func testDeletingTheLastVariableAllowsLateReadsAndIgnoresWrites() {
        let entry = LaunchEnvironmentValue(name: "LANG", value: "en_US.UTF-8")
        var rows = [entry]
        let binding = Binding(get: { rows }, set: { rows = $0 })
        let nameField = binding.launchField(entry, \.name)
        let valueField = binding.launchField(entry, \.value)

        rows.removeAll()

        XCTAssertEqual(nameField.wrappedValue, entry.name)
        XCTAssertEqual(valueField.wrappedValue, entry.value)
        nameField.wrappedValue = "PATH"
        valueField.wrappedValue = "/tmp"
        XCTAssertTrue(rows.isEmpty)
    }
}
