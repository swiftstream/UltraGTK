import XCTest
import Foundation
import UltraCGTK
import UltraGTK
import UltraGTKBridge

// MARK: - Deterministic fixture encoding
//
// Fixtures are encoded here rather than shipped as tracked assets: the package manifest is protected,
// so a test-owned PNG writer keeps the image-foundation rows self-contained. The encoder is
// independent of the code under test, so a decode that agrees with these dimensions is real evidence.

private extension UInt32 {
    var bigEndianBytes: [UInt8] {
        [UInt8((self >> 24) & 0xFF), UInt8((self >> 16) & 0xFF), UInt8((self >> 8) & 0xFF), UInt8(self & 0xFF)]
    }
}

private func pngCRC32(_ bytes: [UInt8]) -> UInt32 {
    var crc: UInt32 = 0xFFFFFFFF
    for byte in bytes {
        crc ^= UInt32(byte)
        for _ in 0..<8 {
            crc = (crc & 1) != 0 ? (0xEDB88320 ^ (crc >> 1)) : (crc >> 1)
        }
    }
    return crc ^ 0xFFFFFFFF
}

private func pngAdler32(_ bytes: [UInt8]) -> UInt32 {
    var a: UInt32 = 1
    var b: UInt32 = 0
    for byte in bytes {
        a = (a + UInt32(byte)) % 65521
        b = (b + a) % 65521
    }
    return (b << 16) | a
}

private func pngChunk(_ type: [UInt8], _ data: [UInt8]) -> [UInt8] {
    var out: [UInt8] = UInt32(data.count).bigEndianBytes
    out.append(contentsOf: type)
    out.append(contentsOf: data)
    out.append(contentsOf: pngCRC32(type + data).bigEndianBytes)
    return out
}

/// RGBA8 PNG using filter type 0 on every scanline and a single stored deflate block.
private func deterministicPNG(width: Int, height: Int) -> [UInt8] {
    var raw: [UInt8] = []
    for y in 0..<height {
        raw.append(0)
        for x in 0..<width {
            raw.append(UInt8((x * 17 + y * 3) & 0xFF))
            raw.append(UInt8((y * 29 + x * 5) & 0xFF))
            raw.append(UInt8((x * 7 + y * 11) & 0xFF))
            raw.append(255)
        }
    }
    precondition(raw.count <= 0xFFFF, "fixture must fit one stored deflate block")

    let length = UInt16(raw.count)
    let complement = length ^ 0xFFFF
    var stored: [UInt8] = [
        0x01,
        UInt8(length & 0xFF), UInt8((length >> 8) & 0xFF),
        UInt8(complement & 0xFF), UInt8((complement >> 8) & 0xFF),
    ]
    stored.append(contentsOf: raw)

    var zlib: [UInt8] = [0x78, 0x01]
    zlib.append(contentsOf: stored)
    zlib.append(contentsOf: pngAdler32(raw).bigEndianBytes)

    var ihdr: [UInt8] = UInt32(width).bigEndianBytes
    ihdr.append(contentsOf: UInt32(height).bigEndianBytes)
    ihdr.append(contentsOf: [8, 6, 0, 0, 0])

    var png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    png.append(contentsOf: pngChunk([0x49, 0x48, 0x44, 0x52], ihdr))
    png.append(contentsOf: pngChunk([0x49, 0x44, 0x41, 0x54], zlib))
    png.append(contentsOf: pngChunk([0x49, 0x45, 0x4E, 0x44], []))
    return png
}

// MARK: - Fixture directory
//
// Fixtures are per-test and remove themselves on release, so a row that fails half-way still leaves
// no residue and no other row can observe another row's files.

private final class PictureFixtures {
    static let widthA = 7
    static let heightA = 3
    static let widthB = 11
    static let heightB = 5

    let directory: String
    let textureAPath: String
    let textureBPath: String
    let missingPath: String

    init?() {
        let base = NSTemporaryDirectory() + "ultragtk-picture-tests-\(UUID().uuidString)"
        directory = base
        guard (try? FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)) != nil else {
            return nil
        }
        textureAPath = base + "/texture-a.png"
        textureBPath = base + "/texture-b.png"
        missingPath = base + "/absent.png"
        let dataA = Data(deterministicPNG(width: Self.widthA, height: Self.heightA))
        let dataB = Data(deterministicPNG(width: Self.widthB, height: Self.heightB))
        guard (try? dataA.write(to: URL(fileURLWithPath: textureAPath))) != nil,
              (try? dataB.write(to: URL(fileURLWithPath: textureBPath))) != nil else {
            return nil
        }
    }

    deinit {
        try? FileManager.default.removeItem(atPath: directory)
    }
}

// MARK: - Finalization observation

private final class TextureFinalizationCounter {
    var count = 0
}

private let textureWeakNotify: UltraGTKWeakNotify = { data, _ in
    guard let data else { return }
    Unmanaged<TextureFinalizationCounter>
        .fromOpaque(data)
        .takeUnretainedValue()
        .count += 1
}

private func observeTextureFinalization(_ texture: GTKTexture, _ counter: TextureFinalizationCounter) {
    texture.withNativeTexture { native in
        ultra_gtk_object_weak_ref(
            UnsafeMutableRawPointer(native).assumingMemoryBound(to: GObject.self),
            textureWeakNotify,
            Unmanaged.passUnretained(counter).toOpaque()
        )
    }
}

private func textureNativeRawAddress(_ texture: GTKTexture) -> UnsafeMutableRawPointer {
    UnsafeMutableRawPointer(texture.withNativeTexture { $0 })
}

// MARK: - Candidate diagnostic capture
//
// Classic route only: `g_log_set_handler` per domain observes direct `g_log()` messages and the
// `g_return_if_fail` criticals GTK raises. This file never installs `g_log_set_writer_func()`; GLib
// permits one writer per process and `GTKBoxLifecycleHookTests` already owns that slot. The
// authoritative structured-route witness is the separate real-Wayland material harness.
//
// `G_LOG_LEVEL_ERROR` is deliberately absent: GLib treats LEVEL_ERROR as fatal, so a handler
// installed without G_LOG_FLAG_FATAL can never observe it.

private let pictureDiagnosticLevelMaskValue =
    G_LOG_LEVEL_CRITICAL.rawValue | G_LOG_LEVEL_WARNING.rawValue

private let pictureDiagnosticLevelMask = GLogLevelFlags(rawValue: pictureDiagnosticLevelMaskValue)

private let pictureDiagnosticDomains: [String?] = [nil, "Gtk", "Gdk", "GLib", "GLib-GObject", "GLib-GIO"]

private struct PictureDiagnosticRecord {
    let domain: String
    let level: Int32
    let message: String

    var isWarning: Bool { level & G_LOG_LEVEL_WARNING.rawValue != 0 }
    var isCritical: Bool { level & G_LOG_LEVEL_CRITICAL.rawValue != 0 }
}

/// Callback writes and test-thread reads are serialized by `lock`: a GLib log handler may run on any
/// thread while the test body observes the same sink. The class is `@unchecked Sendable` only because
/// that lock is the actual synchronization; it stays test-only.
private final class PictureDiagnosticSink: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [PictureDiagnosticRecord] = []

    var records: [PictureDiagnosticRecord] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ record: PictureDiagnosticRecord) {
        lock.lock()
        storage.append(record)
        lock.unlock()
    }

    var warningCount: Int { records.filter(\.isWarning).count }
    var criticalCount: Int { records.filter(\.isCritical).count }
}

private let pictureDiagnosticLogHandler: GLogFunc = { domain, level, message, userData in
    guard let userData else { return }
    guard level.rawValue & pictureDiagnosticLevelMaskValue != 0 else { return }
    let sink = Unmanaged<PictureDiagnosticSink>.fromOpaque(userData).takeUnretainedValue()
    sink.record(
        PictureDiagnosticRecord(
            domain: domain.map { String(cString: $0) } ?? "<default>",
            level: level.rawValue,
            message: message.map { String(cString: $0) } ?? "<nil>"
        )
    )
}

private final class PictureDiagnosticCapture {
    let sink = PictureDiagnosticSink()
    private var handlers: [(domain: String?, id: guint)] = []
    private var closed = false

    init() {
        for domain in pictureDiagnosticDomains {
            handlers.append(
                (
                    domain,
                    g_log_set_handler(
                        domain,
                        pictureDiagnosticLevelMask,
                        pictureDiagnosticLogHandler,
                        Unmanaged.passUnretained(sink).toOpaque()
                    )
                )
            )
        }
    }

    /// Restores handler state even when a row fails half-way through a scenario.
    func finish() {
        guard !closed else { return }
        closed = true
        for entry in handlers {
            g_log_remove_handler(entry.domain, entry.id)
        }
        handlers.removeAll()
    }
}

// MARK: - Native oracles
//
// Property reads go through GObject introspection rather than the candidate bridge, so an oracle
// disagreement cannot be hidden by the same code path the wrapper under test uses.

@MainActor private func pictureWidgetPointer(_ picture: GTKPicture) -> UnsafeMutablePointer<GtkWidget> {
    picture.withNativePicture { UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self) }
}

@MainActor private func pictureObjectPointer(_ picture: GTKPicture) -> UnsafeMutablePointer<GObject> {
    picture.withNativePicture { UnsafeMutableRawPointer($0).assumingMemoryBound(to: GObject.self) }
}

@MainActor private func pictureInstancePointer(_ picture: GTKPicture) -> UnsafeMutablePointer<GTypeInstance> {
    picture.withNativePicture { UnsafeMutableRawPointer($0).assumingMemoryBound(to: GTypeInstance.self) }
}

@MainActor private func pictureNativeTypeName(_ picture: GTKPicture) -> String {
    guard let name = g_type_name_from_instance(pictureInstancePointer(picture)) else { return "<nil>" }
    return String(cString: name)
}

@MainActor private func pictureNativeRawAddress(_ picture: GTKPicture) -> UnsafeMutableRawPointer {
    UnsafeMutableRawPointer(picture.withNativePicture { $0 })
}

/// Independent native read of the paintable installed on GtkPicture.
@MainActor private func nativePaintableRawAddress(_ picture: GTKPicture) -> UnsafeMutableRawPointer? {
    ultra_gtk_picture_get_paintable(pictureWidgetPointer(picture))
}

@MainActor private func nativeEnumProperty(_ picture: GTKPicture, _ name: String) -> Int32 {
    var value = GValue()
    guard g_value_init(&value, g_type_from_name("GEnum")) != nil else { return .min }
    defer { g_value_unset(&value) }
    g_object_get_property(pictureObjectPointer(picture), name, &value)
    return g_value_get_enum(&value)
}

@MainActor private func nativeBooleanProperty(_ picture: GTKPicture, _ name: String) -> Bool {
    var value = GValue()
    guard g_value_init(&value, g_type_from_name("gboolean")) != nil else { return false }
    defer { g_value_unset(&value) }
    g_object_get_property(pictureObjectPointer(picture), name, &value)
    return g_value_get_boolean(&value) != 0
}

/// Out-of-band native writes. A getter that merely echoed the last Swift-side write passes every
/// setter-then-getter row and fails these.
@MainActor private func setNativeEnumProperty(_ picture: GTKPicture, _ name: String, _ value: Int32) {
    var box = GValue()
    guard g_value_init(&box, g_type_from_name("GEnum")) != nil else { XCTFail("GEnum GValue init failed"); return }
    defer { g_value_unset(&box) }
    g_value_set_enum(&box, value)
    g_object_set_property(pictureObjectPointer(picture), name, &box)
}

@MainActor private func setNativeBooleanProperty(_ picture: GTKPicture, _ name: String, _ value: Bool) {
    var box = GValue()
    guard g_value_init(&box, g_type_from_name("gboolean")) != nil else { XCTFail("gboolean GValue init failed"); return }
    defer { g_value_unset(&box) }
    g_value_set_boolean(&box, value ? 1 : 0)
    g_object_set_property(pictureObjectPointer(picture), name, &box)
}

@MainActor private func nativeNaturalSize(_ picture: GTKPicture) -> (width: Int, height: Int) {
    var minimum = Int32(0)
    var natural = Int32(0)
    gtk_widget_measure(pictureWidgetPointer(picture), GTK_ORIENTATION_HORIZONTAL, -1, &minimum, &natural, nil, nil)
    let width = Int(natural)
    gtk_widget_measure(pictureWidgetPointer(picture), GTK_ORIENTATION_VERTICAL, -1, &minimum, &natural, nil, nil)
    return (width, Int(natural))
}

/// Native GtkContentFit ordinals frozen by the GTK 4.8 API.
private let nativeContentFitFill = 0
private let nativeContentFitContain = 1

// MARK: - Background-thread witness

private final class BackgroundLoadResult: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: (width: Int, height: Int, threw: Bool) = (-1, -1, false)

    var snapshot: (width: Int, height: Int, threw: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func complete(_ width: Int, _ height: Int) {
        lock.lock()
        storage = (width, height, false)
        lock.unlock()
    }

    func fail() {
        lock.lock()
        storage.threw = true
        lock.unlock()
    }
}

final class GTKPictureTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    // Test methods are deliberately not `@MainActor`-annotated: the Swift 6.3.3 XCTest enumeration
    // path casts discovered tests to `(Self) -> () -> ()`, and an actor-annotated method reference
    // traps that cast. Each row enters the main actor through `assumeIsolated` and keeps all
    // observation state inside that scope, so no non-Sendable value crosses an isolation boundary.

    // MARK: UGT01 / UGT02 - decode fidelity

    func testUGT01ValidDeterministicPngLocalPathLoads() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            XCTAssertNotNil(try? GTKTexture(contentsOfFile: fixtures.textureAPath),
                            "a valid deterministic PNG local path must load")
            XCTAssertNotNil(try? GTKTexture(contentsOfFile: fixtures.textureBPath),
                            "a valid deterministic PNG local path must load")
        }
    }

    func testUGT02TextureDimensionsEqualExactFixturePixels() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let a = try? GTKTexture(contentsOfFile: fixtures.textureAPath),
                  let b = try? GTKTexture(contentsOfFile: fixtures.textureBPath) else {
                XCTFail("fixture load failed"); return
            }
            XCTAssertEqual(a.width, PictureFixtures.widthA)
            XCTAssertEqual(a.height, PictureFixtures.heightA)
            XCTAssertEqual(b.width, PictureFixtures.widthB)
            XCTAssertEqual(b.height, PictureFixtures.heightB)
        }
    }

    // MARK: UGT03 / UGT04 - recoverable failure surface

    func testUGT03InvalidPathThrowsRecoverableLoadFailed() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            var classified: GTKTextureError?
            var unexpected: Error?
            var succeeded = false
            do {
                _ = try GTKTexture(contentsOfFile: fixtures.missingPath)
                succeeded = true
            } catch let error as GTKTextureError {
                classified = error
            } catch {
                unexpected = error
            }
            XCTAssertFalse(succeeded, "a missing local file must not load")
            XCTAssertNil(unexpected, "failure must be GTKTextureError, got \(String(describing: unexpected))")
            guard case .loadFailed = classified else {
                XCTFail("expected GTKTextureError.loadFailed, got \(String(describing: classified))")
                return
            }
        }
    }

    func testUGT03bEmptyPathFailsRecoverablyThroughThePreDecodeGuard() {
        MainActor.assumeIsolated {
            // No fixture is created on purpose: this row must reach the bridge guard that runs before
            // any GFile exists, so it must not depend on the filesystem at all.
            var classifiedPath: String?
            var classifiedMessage: String?
            var unexpected: Error?
            var succeeded = false
            do {
                _ = try GTKTexture(contentsOfFile: "")
                succeeded = true
            } catch GTKTextureError.loadFailed(let path, let message) {
                classifiedPath = path
                classifiedMessage = message
            } catch {
                unexpected = error
            }
            // This is the bridge's pre-GFile guard: no GFile may be constructed for an empty path.
            XCTAssertFalse(succeeded, "an empty path must not load")
            XCTAssertNil(unexpected, "failure must be GTKTextureError, got \(String(describing: unexpected))")
            XCTAssertEqual(classifiedPath, "")
            XCTAssertFalse((classifiedMessage ?? "").isEmpty, "guard exit must still report a message")
        }
    }

    func testUGT04FailurePreservesRequestedPathAndCopiedNonEmptyNativeMessage() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            var reportedPath: String?
            var reportedMessage: String?
            do {
                _ = try GTKTexture(contentsOfFile: fixtures.missingPath)
                XCTFail("a missing local file must not load")
                return
            } catch GTKTextureError.loadFailed(let path, let message) {
                reportedPath = path
                reportedMessage = message
            } catch {
                XCTFail("expected loadFailed, got \(error)")
                return
            }
            XCTAssertEqual(reportedPath, fixtures.missingPath, "the requested path must be preserved")
            XCTAssertFalse((reportedMessage ?? "").isEmpty, "native decoder message must be copied, not fabricated")
        }
    }

    // MARK: UGT10 / UGT11 / UGT12 - one owned ref, adopted once, finalized once

    func testUGT10UGT11DecoderExportsOneOwnedRefAndWrapperAdoptsItExactlyOnce() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            let counter = TextureFinalizationCounter()
            do {
                guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                    XCTFail("fixture load failed"); return
                }
                observeTextureFinalization(texture, counter)
                XCTAssertEqual(counter.count, 0, "payload must stay alive while the wrapper owns it")
            }
            // The constructor exported one owned reference and the wrapper adopted it exactly once
            // with no extra retain, so releasing the single Swift owner finalizes it exactly once.
            XCTAssertEqual(counter.count, 1, "adopted native reference count must be exactly one")
        }
    }

    func testUGT12WeakFinalizationOccursExactlyOnceAfterFinalOwner() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            let counter = TextureFinalizationCounter()
            do {
                guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureBPath) else {
                    XCTFail("fixture load failed"); return
                }
                observeTextureFinalization(texture, counter)
                var additionalOwners: [GTKTexture] = [texture, texture]
                XCTAssertEqual(counter.count, 0)
                additionalOwners.removeAll()
                XCTAssertEqual(counter.count, 0, "releasing non-final owners must not finalize the payload")
                withExtendedLifetime(texture) {}
            }
            XCTAssertEqual(counter.count, 1, "finalization must occur exactly once after the final owner")
            XCTAssertEqual(counter.count, 1, "finalization must not occur twice")
        }
    }

    // MARK: UGT13 - immutable public surface

    func testUGT13PublicTextureSurfaceExposesNoMutation() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                XCTFail("fixture load failed"); return
            }
            // Repeated read-only access must not swap the payload the wrapper owns.
            let before = textureNativeRawAddress(texture)
            for _ in 0..<8 {
                _ = texture.width
                _ = texture.height
                _ = texture.withNativeTexture { $0 }
            }
            XCTAssertEqual(textureNativeRawAddress(texture), before, "read-only access must not replace the payload")

            // Two loads of the same path are two independent immutable payloads, never a shared mutable
            // cache entry: same decoded geometry, different native objects.
            guard let again = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                XCTFail("second load failed"); return
            }
            XCTAssertEqual(again.width, texture.width)
            XCTAssertEqual(again.height, texture.height)
            XCTAssertNotEqual(textureNativeRawAddress(again), textureNativeRawAddress(texture),
                              "each GTKTexture must own its own GdkTexture payload")

            // The payload pointer the wrapper reports must be the very pointer GTK uses as paintable.
            let picture = GTKPicture(texture)
            XCTAssertEqual(nativePaintableRawAddress(picture), textureNativeRawAddress(texture),
                           "the wrapper must expose the exact object the native widget references")
        }
    }

    // MARK: UGT14 - background-thread load permitted by the wrapper contract

    func testUGT14BackgroundThreadLocalFileLoadIsPermittedByWrapperContract() {
        let path: String
        guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
        path = fixtures.textureAPath
        let expectedWidth = PictureFixtures.widthA
        let expectedHeight = PictureFixtures.heightA
        let result = BackgroundLoadResult()
        let semaphore = DispatchSemaphore(value: 0)

        // GTK is initialized on the calling thread before the payload is dispatched away: only the
        // immutable-texture load may leave the main thread, and that is what the contract promises.
        do {
            let texture = try GTKTexture(contentsOfFile: path)
            XCTAssertEqual(texture.width, expectedWidth, "main-thread load baseline")
        } catch {
            XCTFail("main-thread load failed: \(error)")
        }

        DispatchQueue.global().async {
            // GTKTexture is a non-isolated `@unchecked Sendable` wrapper, so constructing it here
            // type-checks only because no MainActor isolation applies to the load.
            do {
                let texture = try GTKTexture(contentsOfFile: path)
                result.complete(texture.width, texture.height)
            } catch {
                result.fail()
            }
            semaphore.signal()
        }

        XCTAssertEqual(semaphore.wait(timeout: .now() + 60), .success, "background load stalled")
        XCTAssertFalse(result.snapshot.threw, "background local-file load must be permitted")
        XCTAssertEqual(result.snapshot.width, expectedWidth)
        XCTAssertEqual(result.snapshot.height, expectedHeight)
        withExtendedLifetime(fixtures) {}
    }

    // MARK: UGT15 / UGT16 - one exact GtkPicture

    func testUGT15GTKPictureWrapsOneExactGtkPictureNativeObject() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            let picture = GTKPicture()
            XCTAssertEqual(pictureNativeTypeName(picture), "GtkPicture")
            XCTAssertNil(gtk_widget_get_parent(pictureWidgetPointer(picture)))

            // One native object must survive every mutation. A wrapper that rebuilt GtkPicture on a
            // property write would fail here, and no repeated self-comparison would catch it.
            let escape = pictureNativeRawAddress(picture)
            picture.contentFit = .contain
            picture.canShrink = false
            picture.canShrink = true
            XCTAssertEqual(pictureNativeRawAddress(picture), escape, "property writes must not rebuild GtkPicture")
            guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                XCTFail("fixture load failed"); return
            }
            picture.texture = texture
            XCTAssertEqual(pictureNativeRawAddress(picture), escape, "payload assignment must not rebuild GtkPicture")
            picture.texture = nil
            XCTAssertEqual(pictureNativeRawAddress(picture), escape, "clearing must not rebuild GtkPicture")
        }
    }

    func testUGT16EmptyGTKPictureTextureIsNil() {
        MainActor.assumeIsolated {
            let picture = GTKPicture()
            XCTAssertNil(picture.texture)
            XCTAssertNil(nativePaintableRawAddress(picture), "empty picture must not reference any paintable")
        }
    }

    // MARK: UGT17 / UGT18 - wrapper identity and native payload identity

    func testUGT17AssignmentPreservesExactGTKTextureSwiftIdentity() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                XCTFail("fixture load failed"); return
            }
            let picture = GTKPicture(texture)
            guard let assigned = picture.texture else { XCTFail("texture was dropped"); return }
            XCTAssertTrue(assigned === texture, "wrapper identity must be preserved, never re-synthesized")
        }
    }

    func testUGT18NativePaintablePointerEqualsExactTextureNativePointer() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                XCTFail("fixture load failed"); return
            }
            let picture = GTKPicture(texture)
            guard let installed = nativePaintableRawAddress(picture) else {
                XCTFail("GtkPicture must reference the assigned texture's paintable"); return
            }
            XCTAssertEqual(installed, textureNativeRawAddress(texture),
                           "GtkPicture must reference the exact GdkTexture object")
        }
    }

    // MARK: UGT19 / UGT20 - replacement replaces payload only

    func testUGT19ReplacementPreservesExactGtkPicturePointer() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let a = try? GTKTexture(contentsOfFile: fixtures.textureAPath),
                  let b = try? GTKTexture(contentsOfFile: fixtures.textureBPath) else {
                XCTFail("fixture load failed"); return
            }
            let picture = GTKPicture(a)
            let pictureAddress = pictureNativeRawAddress(picture)
            picture.texture = b
            XCTAssertEqual(pictureNativeRawAddress(picture), pictureAddress, "replacement must not rebuild GtkPicture")
            XCTAssertEqual(pictureNativeTypeName(picture), "GtkPicture")
        }
    }

    func testUGT20ReplacementChangesPayloadPointerOnly() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let a = try? GTKTexture(contentsOfFile: fixtures.textureAPath),
                  let b = try? GTKTexture(contentsOfFile: fixtures.textureBPath) else {
                XCTFail("fixture load failed"); return
            }
            let picture = GTKPicture(a)
            let paintableA = nativePaintableRawAddress(picture)
            XCTAssertEqual(paintableA, textureNativeRawAddress(a))

            picture.texture = b

            let paintableB = nativePaintableRawAddress(picture)
            XCTAssertEqual(paintableB, textureNativeRawAddress(b))
            XCTAssertNotEqual(paintableA, paintableB, "payload pointer must be the only change")
        }
    }

    // MARK: UGT21 / UGT22 - ownership handover

    func testUGT21ReplacedTextureFinalizesOnlyWhenNoOwnersRemain() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let b = try? GTKTexture(contentsOfFile: fixtures.textureBPath) else {
                XCTFail("fixture B load failed"); return
            }
            let counter = TextureFinalizationCounter()
            let picture = GTKPicture()

            do {
                guard let a = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                    XCTFail("fixture A load failed"); return
                }
                observeTextureFinalization(a, counter)
                picture.texture = a
            }
            XCTAssertEqual(counter.count, 0, "GtkPicture must keep an assigned payload alive")

            picture.texture = b
            XCTAssertEqual(counter.count, 1, "old payload must finalize once no owner remains")
        }
    }

    func testUGT22NilClearsPaintableAndReleasesOwnership() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            let counter = TextureFinalizationCounter()
            let picture = GTKPicture()
            do {
                guard let a = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                    XCTFail("fixture load failed"); return
                }
                observeTextureFinalization(a, counter)
                picture.texture = a
                XCTAssertNotNil(nativePaintableRawAddress(picture))
            }
            XCTAssertEqual(counter.count, 0, "the native reference alone keeps the payload alive")

            picture.texture = nil
            XCTAssertNil(nativePaintableRawAddress(picture), "clear must remove the native payload")
            XCTAssertNil(picture.texture, "clear must drop Swift ownership")
            XCTAssertEqual(counter.count, 1, "clear must release the last reference")
        }
    }

    // MARK: UGT23 / UGT24 - >=4.8 native content-fit path

    func testUGT23FillMapsToExactNativeFillFit() {
        MainActor.assumeIsolated {
            let picture = GTKPicture()
            picture.contentFit = .contain
            picture.contentFit = .fill
            XCTAssertEqual(picture.contentFit, .fill)
            XCTAssertEqual(nativeEnumProperty(picture, "content-fit"), Int32(nativeContentFitFill))
            XCTAssertFalse(nativeBooleanProperty(picture, "keep-aspect-ratio"))
        }
    }

    func testUGT24ContainMapsToExactNativeContainFit() {
        MainActor.assumeIsolated {
            let picture = GTKPicture()
            picture.contentFit = .fill
            picture.contentFit = .contain
            XCTAssertEqual(picture.contentFit, .contain)
            XCTAssertEqual(nativeEnumProperty(picture, "content-fit"), Int32(nativeContentFitContain))
            XCTAssertTrue(nativeBooleanProperty(picture, "keep-aspect-ratio"))
        }
    }

    // MARK: UGT25 - canShrink

    func testUGT25CanShrinkGetterSetterIsExact() {
        MainActor.assumeIsolated {
            let picture = GTKPicture()
            picture.canShrink = false
            XCTAssertFalse(picture.canShrink)
            XCTAssertFalse(nativeBooleanProperty(picture, "can-shrink"))
            picture.canShrink = true
            XCTAssertTrue(picture.canShrink)
            XCTAssertTrue(nativeBooleanProperty(picture, "can-shrink"))
        }
    }

    // MARK: UGT26 / UGT27 - natural measurement follows the payload

    func testUGT26NaturalMeasurementMatchesTextureDimensions() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let a = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                XCTFail("fixture load failed"); return
            }
            let picture = GTKPicture(a)
            picture.contentFit = .contain
            let natural = nativeNaturalSize(picture)
            XCTAssertEqual(natural.width, PictureFixtures.widthA)
            XCTAssertEqual(natural.height, PictureFixtures.heightA)
        }
    }

    func testUGT27ReplacementWithDifferentDimensionsUpdatesNaturalMeasurement() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            guard let a = try? GTKTexture(contentsOfFile: fixtures.textureAPath),
                  let b = try? GTKTexture(contentsOfFile: fixtures.textureBPath) else {
                XCTFail("fixture load failed"); return
            }
            let picture = GTKPicture(a)
            picture.contentFit = .contain
            XCTAssertEqual(nativeNaturalSize(picture).width, PictureFixtures.widthA)

            picture.texture = b
            let natural = nativeNaturalSize(picture)
            XCTAssertEqual(natural.width, PictureFixtures.widthB)
            XCTAssertEqual(natural.height, PictureFixtures.heightB)
            XCTAssertNotEqual(natural.width, PictureFixtures.widthA)
        }
    }

    // MARK: Native -> wrapper direction (out-of-band writes)
    //
    // Setter-then-getter rows cannot distinguish a wrapper that reads the native object from one that
    // replays its own last write. These rows write the GObject property directly and require the Swift
    // accessor to follow.

    func testUGT23bWrapperGetterReflectsOutOfBandNativeContentFitWrite() {
        MainActor.assumeIsolated {
            let picture = GTKPicture()
            setNativeEnumProperty(picture, "content-fit", Int32(nativeContentFitContain))
            XCTAssertEqual(picture.contentFit, .contain, "contentFit getter must read GtkPicture, not its own last write")
            setNativeEnumProperty(picture, "content-fit", Int32(nativeContentFitFill))
            XCTAssertEqual(picture.contentFit, .fill, "contentFit getter must track an out-of-band native change")
        }
    }

    func testUGT25bWrapperGetterReflectsOutOfBandNativeCanShrinkWrite() {
        MainActor.assumeIsolated {
            let picture = GTKPicture()
            picture.canShrink = true
            setNativeBooleanProperty(picture, "can-shrink", false)
            XCTAssertFalse(picture.canShrink, "canShrink getter must read GtkPicture, not its own last write")
            setNativeBooleanProperty(picture, "can-shrink", true)
            XCTAssertTrue(picture.canShrink)
        }
    }

    func testUGT16bFreshGTKPictureExposesNativeDefaultsAndEmptyPayload() {
        MainActor.assumeIsolated {
            let picture = GTKPicture()
            XCTAssertNil(picture.texture)
            // Defaults are asserted as "the wrapper reports exactly what the fresh native widget holds",
            // not as a remembered constant. Measured on GTK 4.14.5: a new GtkPicture carries
            // content-fit = CONTAIN (the aspect-preserving default that corresponds to the legacy
            // keep-aspect-ratio = TRUE) and can-shrink = TRUE. Encoding the assumption "default = fill"
            // here would have been wrong, and the wrapper does not fabricate it.
            let nativeFit = nativeEnumProperty(picture, "content-fit")
            let nativeShrink = nativeBooleanProperty(picture, "can-shrink")
            XCTAssertEqual(picture.contentFit, nativeFit == Int32(nativeContentFitContain) ? .contain : .fill,
                           "fresh wrapper must agree with the fresh native widget")
            XCTAssertEqual(nativeFit, Int32(nativeContentFitContain))
            XCTAssertEqual(picture.canShrink, nativeShrink)
            XCTAssertTrue(nativeShrink)
        }
    }

    func testUGT21bSwiftTextureStorageIsStrongNotWeak() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            let counter = TextureFinalizationCounter()
            var picture: GTKPicture? = GTKPicture()
            do {
                guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                    XCTFail("fixture load failed"); return
                }
                observeTextureFinalization(texture, counter)
                picture!.texture = texture
            }
            // The only Swift owner of the texture is gone. If GTKPicture stored it weakly, the payload
            // would already be finalized and the getter would read nil.
            XCTAssertEqual(counter.count, 0, "GtkPicture must hold the payload natively")
            do {
                guard let viaGetter = picture?.texture else {
                    XCTFail("GTKPicture.texture must return the assigned wrapper; weak storage would return nil here")
                    return
                }
                XCTAssertEqual(nativePaintableRawAddress(picture!), textureNativeRawAddress(viaGetter))
            }
            // Both Swift references above are gone; only the widget's own native reference remains.
            XCTAssertEqual(counter.count, 0, "the widget must keep the payload alive on its own")
            picture = nil
            XCTAssertEqual(counter.count, 1, "releasing the picture must release the payload exactly once")
        }
    }

    // MARK: UGT28 - repeated invalid loads stay silent and keep the ledger closed

    func testUGT28RepeatedInvalidLoadsStaySilentAndKeepOwnershipContractClosed() {
        MainActor.assumeIsolated {
            guard let fixtures = PictureFixtures() else { XCTFail("fixtures must be writable"); return }
            let capture = PictureDiagnosticCapture()
            let counter = TextureFinalizationCounter()
            var thrown = 0

            for attempt in 0..<64 {
                do {
                    _ = try GTKTexture(contentsOfFile: "\(fixtures.directory)/absent-\(attempt).png")
                    XCTFail("invalid path must not produce a texture")
                } catch is GTKTextureError {
                    thrown += 1
                } catch {
                    XCTFail("unexpected error type \(error)")
                }
            }
            XCTAssertEqual(thrown, 64, "every invalid attempt must fail recoverably")

            // A success after 64 failures proves the per-attempt ledger reset cleanly.
            guard let texture = try? GTKTexture(contentsOfFile: fixtures.textureAPath) else {
                capture.finish()
                XCTFail("load after repeated failures must still succeed")
                return
            }
            observeTextureFinalization(texture, counter)
            XCTAssertEqual(texture.width, PictureFixtures.widthA)

            capture.finish()
            XCTAssertEqual(capture.sink.warningCount, 0, "candidate warnings must be zero: \(capture.sink.records)")
            XCTAssertEqual(capture.sink.criticalCount, 0, "candidate criticals must be zero")
            XCTAssertEqual(counter.count, 0, "a live wrapper must not finalize during the storm")
        }
    }
}
