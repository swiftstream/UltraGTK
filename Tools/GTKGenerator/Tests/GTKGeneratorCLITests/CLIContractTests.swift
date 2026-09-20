import Foundation
import XCTest
@testable import UltraGTKGeneratorCore

final class CLIContractTests: XCTestCase {
    private var fixtureRoot: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures") }

    func testSmokeSelectionAndOverrideFixturesAreDecodableAndCanonical() throws {
        let selection = try JSONDecoder().decode(SelectionSpec.self, from: Data(contentsOf: fixtureRoot.appendingPathComponent("m2-smoke-selection.json")))
        let overrides = try JSONDecoder().decode(OverrideSpec.self, from: Data(contentsOf: fixtureRoot.appendingPathComponent("empty-overrides.json")))
        XCTAssertGreaterThanOrEqual(selection.roots.count, 8)
        XCTAssertTrue(overrides.rules.isEmpty)
        XCTAssertEqual(selection.canonicalBytes().last, 0x0a)
        XCTAssertEqual(overrides.canonicalBytes().last, 0x0a)
    }

    func testSyntheticCLIOverrideFixtureIsNarrowAndVisible() throws {
        let selection = try JSONDecoder().decode(SelectionSpec.self, from: Data(contentsOf: fixtureRoot.appendingPathComponent("synthetic-unsupported-selection.json")))
        let overrides = try JSONDecoder().decode(OverrideSpec.self, from: Data(contentsOf: fixtureRoot.appendingPathComponent("synthetic-unsupported-override.json")))
        XCTAssertEqual(selection.roots.first?.typeName, "Gtk.Button")
        XCTAssertEqual(overrides.rules.first?.target, "Gtk.Button.method:unsupported")
        XCTAssertFalse(overrides.canonicalBytes().contains(Data("suppressAllDiagnostics".utf8)))
    }
}
