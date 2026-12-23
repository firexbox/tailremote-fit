import CoreGraphics
import XCTest
@testable import TailRemote

final class PlatformDisplaysTests: XCTestCase {
    @MainActor
    func testLiveCoreGraphicsDisplayEnumerationAndStableIDFallback() throws {
        let displays = PlatformDisplays()
        let rows = displays.list()
        XCTAssertFalse(rows.isEmpty)

        let mainID = CGMainDisplayID()
        XCTAssertEqual(displays.resolve("main"), mainID)
        XCTAssertEqual(rows.first?["primary"] as? Bool, true)

        for row in rows {
            let id = try XCTUnwrap(row["id"] as? String)
            XCTAssertFalse(id.isEmpty)
            let name = try XCTUnwrap(row["name"] as? String)
            XCTAssertFalse(name.isEmpty)
            XCTAssertGreaterThan(row["width"] as? Int ?? 0, 0)
            XCTAssertGreaterThan(row["height"] as? Int ?? 0, 0)
            XCTAssertGreaterThan(row["pixelWidth"] as? Int ?? 0, 0)
            XCTAssertGreaterThan(row["pixelHeight"] as? Int ?? 0, 0)
            XCTAssertNotNil(displays.resolve(id))
        }

        let unmappedID: CGDirectDisplayID = 0x7FFF_FFFE
        let unmappedStable = displays.stableID(unmappedID)
        XCTAssertFalse(unmappedStable.isEmpty)
        XCTAssertEqual(displays.stableID(unmappedID), unmappedStable)
        XCTAssertNil(displays.resolve(unmappedStable))
    }

    @MainActor
    func testManualWindowVirtualSizePersistsAndExplicitMatchReturnsToAutomatic() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tailremote-display-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let settingsURL = dir.appendingPathComponent("settings.json")
        try Data("{}".utf8).write(to: settingsURL)

        let displays = PlatformDisplays(settingsURL: settingsURL)
        let fakeID: CGDirectDisplayID = 0x7FFF_FF01
        var current = PlatformDisplayMode(id: 1, width: 1600, height: 900, pixelWidth: 1600, pixelHeight: 900, refreshRate: 60)
        var applied: [(width: Int, height: Int, hiDPI: Bool, rate: Double)] = []
        displays.virtualDisplayIDProvider = { fakeID }
        displays.displayModeProvider = { id in id == fakeID ? current : nil }
        displays.applyVirtualHook = { width, height, hiDPI, rate in
            applied.append((width, height, hiDPI, rate))
            let scale = hiDPI ? 2 : 1
            current = PlatformDisplayMode(
                id: current.id + 1,
                width: width,
                height: height,
                pixelWidth: width * scale,
                pixelHeight: height * scale,
                refreshRate: rate
            )
            return rate
        }

        try await displays.setVirtual(width: 798, height: 824, hiDPI: false, manualSize: true)
        var row = try XCTUnwrap(displays.row(fakeID))
        XCTAssertEqual(row["width"] as? Int, 798)
        XCTAssertEqual(row["height"] as? Int, 824)
        XCTAssertEqual(row["manualSize"] as? Bool, true)

        let persisted = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let virtualSpec = try XCTUnwrap(persisted["virtualDisplay"] as? [String: Any])
        XCTAssertEqual(virtualSpec["manualSize"] as? Bool, true)

        // A fresh instance restores the saved 798x824 manual display without losing its policy.
        let reloaded = PlatformDisplays(settingsURL: settingsURL)
        var restoredMode = PlatformDisplayMode(id: 10, width: 1600, height: 900, pixelWidth: 1600, pixelHeight: 900, refreshRate: 60)
        reloaded.virtualDisplayIDProvider = { fakeID }
        reloaded.displayModeProvider = { id in id == fakeID ? restoredMode : nil }
        reloaded.applyVirtualHook = { width, height, hiDPI, rate in
            let scale = hiDPI ? 2 : 1
            restoredMode = PlatformDisplayMode(
                id: restoredMode.id + 1,
                width: width,
                height: height,
                pixelWidth: width * scale,
                pixelHeight: height * scale,
                refreshRate: rate
            )
            return rate
        }
        try await reloaded.restoreVirtual()
        XCTAssertEqual(restoredMode.width, 798)
        XCTAssertEqual(restoredMode.height, 824)
        XCTAssertEqual(reloaded.row(fakeID)?["manualSize"] as? Bool, true)

        // An explicit mode request (e.g. Match my screen) clears the manual-size marker.
        try await reloaded.match(fakeID, width: 1600, height: 900, hiDPI: false, refreshRate: 60)
        XCTAssertEqual(restoredMode.width, 1600)
        XCTAssertEqual(restoredMode.height, 900)
        XCTAssertEqual(reloaded.row(fakeID)?["manualSize"] as? Bool, false)
        let afterMatch = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let matchedSpec = try XCTUnwrap(afterMatch["virtualDisplay"] as? [String: Any])
        XCTAssertNotEqual(matchedSpec["manualSize"] as? Bool, true)
    }

    @MainActor
    func testLegacySetVirtualWithoutManualFlagClearsManualPolicy() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tailremote-display-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let settingsURL = dir.appendingPathComponent("settings.json")
        try Data("{}".utf8).write(to: settingsURL)

        let displays = PlatformDisplays(settingsURL: settingsURL)
        let fakeID: CGDirectDisplayID = 0x7FFF_FF02
        var current = PlatformDisplayMode(id: 1, width: 800, height: 900, pixelWidth: 800, pixelHeight: 900, refreshRate: 60)
        displays.virtualDisplayIDProvider = { fakeID }
        displays.displayModeProvider = { id in id == fakeID ? current : nil }
        displays.applyVirtualHook = { width, height, hiDPI, rate in
            let scale = hiDPI ? 2 : 1
            current = PlatformDisplayMode(id: current.id + 1, width: width, height: height,
                                          pixelWidth: width * scale, pixelHeight: height * scale, refreshRate: rate)
            return rate
        }

        try await displays.setVirtual(width: 800, height: 900, hiDPI: false, manualSize: true)
        XCTAssertEqual(displays.row(fakeID)?["manualSize"] as? Bool, true)
        try await displays.setVirtual(width: 800, height: 900, hiDPI: false)
        XCTAssertEqual(displays.row(fakeID)?["manualSize"] as? Bool, false)
    }
}
