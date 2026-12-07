import Foundation
import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

@MainActor
private func listNativeWidget(_ view: GTKView) -> OpaquePointer {
    view.withNativeWidget { $0 }
}

@MainActor
private func listWidgetPointer(_ pointer: OpaquePointer) -> UnsafeMutablePointer<GtkWidget> {
    UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
}

@MainActor
private func pumpGTK(until condition: () -> Bool, iterations: Int = 120) -> Bool {
    for _ in 0..<iterations {
        _ = g_main_context_iteration(nil, 0)
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.01)
    }
    return condition()
}

@MainActor
private func listWidgetIsMapped(_ view: GTKView) -> Bool {
    view.withNativeWidget {
        gtk_widget_get_mapped(UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self)) != 0
    }
}

@MainActor
private func listWidgetHeight(_ view: GTKView) -> Int32 {
    view.withNativeWidget {
        gtk_widget_get_height(UnsafeMutableRawPointer($0).assumingMemoryBound(to: GtkWidget.self))
    }
}

@MainActor
private final class GTKListEventRecord {
    enum Kind: Equatable { case bind, unbind }

    let kind: Kind
    let token: GTKListRowToken
    let rootAddress: UInt
    let wasParented: Bool
    let exactListItemChildAtCallback: Bool
    let transactionActiveAtCallback: Bool
    weak var root: GTKView?

    init(
        kind: Kind,
        token: GTKListRowToken,
        root: GTKView,
        exactListItemChildAtCallback: Bool,
        transactionActiveAtCallback: Bool
    ) {
        self.kind = kind
        self.token = token
        self.rootAddress = UInt(bitPattern: listNativeWidget(root))
        self.wasParented = root.withNativeWidget {
            gtk_widget_get_parent(listWidgetPointer($0)) != nil
        }
        self.exactListItemChildAtCallback = exactListItemChildAtCallback
        self.transactionActiveAtCallback = transactionActiveAtCallback
        self.root = root
    }
}

@MainActor
private final class GTKListLifecycleCapture {
    var events: [GTKListEventRecord] = []
}

@MainActor
private enum GTKListLifecycleObserver {
    static var capture: GTKListLifecycleCapture?
}

@MainActor
private final class RecordingGTKListScrollView: GTKListScrollView {
    init(
        rowTokens: [GTKListRowToken],
        capture: GTKListLifecycleCapture,
        rowContent: @escaping @MainActor (GTKListRowToken) -> GTKView
    ) {
        GTKListLifecycleObserver.capture = capture
        super.init(rowTokens: rowTokens, rowContent: rowContent)
    }

    override func didBindRow(_ root: GTKView, token: GTKListRowToken) {
        GTKListLifecycleObserver.capture?.events.append(
            GTKListEventRecord(
                kind: .bind,
                token: token,
                root: root,
                exactListItemChildAtCallback: _hasParentedBoundChildForTesting(root, token: token),
                transactionActiveAtCallback: _modelTransactionActiveForTesting
            )
        )
    }

    override func willUnbindRow(_ root: GTKView, token: GTKListRowToken) {
        GTKListLifecycleObserver.capture?.events.append(
            GTKListEventRecord(
                kind: .unbind,
                token: token,
                root: root,
                exactListItemChildAtCallback: _hasParentedBoundChildForTesting(root, token: token),
                transactionActiveAtCallback: _modelTransactionActiveForTesting
            )
        )
    }
}

@MainActor
private final class GTKListWeakViewSlot {
    weak var view: GTKView?
}

final class GTKListCoreTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testNativeTopologyAndDocumentIdentityRemainFixed() {
        MainActor.assumeIsolated {
            let token = GTKListRowToken()
            let list = GTKListScrollView(rowTokens: [token]) { _ in GTKLabel("row") }
            let root = listNativeWidget(list)
            let initialChild = list.withNativeWidget { gtk_scrolled_window_get_child($0) }
            let storedListView = OpaquePointer(list._listViewPointerForTesting)

            XCTAssertEqual(root, listNativeWidget(list), "the exposed wrapper root remains the same scroller")
            XCTAssertEqual(initialChild.map { OpaquePointer($0) }, storedListView)
            XCTAssertEqual(list.rowCount, 1)
            XCTAssertTrue(list.horizontalAdjustment === list.horizontalAdjustment)
            XCTAssertTrue(list.verticalAdjustment === list.verticalAdjustment)

            XCTAssertEqual(list.rowCount, 1)
            XCTAssertEqual(
                list.withNativeWidget { gtk_scrolled_window_get_child($0).map { OpaquePointer($0) } },
                storedListView,
                "the same internal GtkListView remains the scrolled window child"
            )
        }
    }

    func testEmptySingleAndLargeModelsDoNotEagerlyBuildRowWidgets() {
        MainActor.assumeIsolated {
            var emptyBuilds = 0
            let empty = GTKListScrollView { _ in
                emptyBuilds += 1
                return GTKView()
            }
            XCTAssertEqual(empty.rowCount, 0)
            XCTAssertEqual(empty._boundRowCountForTesting, 0)
            XCTAssertEqual(emptyBuilds, 0)

            var singleBuilds = 0
            let single = GTKListScrollView(rowTokens: [GTKListRowToken()]) { _ in
                singleBuilds += 1
                return GTKView()
            }
            XCTAssertEqual(single.rowCount, 1)
            XCTAssertEqual(single._boundRowCountForTesting, 0)
            XCTAssertEqual(singleBuilds, 0)

            let tokens = (0..<10_000).map { _ in GTKListRowToken() }
            var largeBuilds = 0
            let large = GTKListScrollView(rowTokens: tokens) { _ in
                largeBuilds += 1
                return GTKView()
            }
            XCTAssertEqual(large.rowCount, 10_000)
            XCTAssertEqual(large._boundRowCountForTesting, 0)
            XCTAssertEqual(largeBuilds, 0, "GListStore tokens do not materialize GTK row widgets")
        }
    }

    func testFactoryBindUnbindAndRebindMaintainLifecycleOrderAndReleaseRows() {
        MainActor.assumeIsolated {
            let tokens = (0..<1_000).map { _ in GTKListRowToken() }
            let capture = GTKListLifecycleCapture()
            let slots = Dictionary(uniqueKeysWithValues: tokens.map { ($0, GTKListWeakViewSlot()) })
            var list: RecordingGTKListScrollView? = RecordingGTKListScrollView(
                rowTokens: tokens,
                capture: capture
            ) { token in
                let outer = GTKBox()
                let inner = GTKBox()
                inner.append(GTKLabel("first"))
                inner.append(GTKLabel("nested"))
                outer.append(inner)
                outer.append(GTKLabel("second"))
                slots[token]?.view = outer
                return outer
            }
            let application = GTKApplication(applicationID: "com.swiftstream.ultragtk.list.core")
            _ = application.onActivate { activeApplication in
                let window = activeApplication.makeWindow()
                window.setDefaultSize(width: 360, height: 140)
                window.setChild(list)
                window.present()

                let allocated = pumpGTK(until: {
                    guard let list else { return false }
                    return listWidgetIsMapped(window)
                        && listWidgetHeight(window) > 0
                        && listWidgetHeight(list) > 0
                        && list.verticalAdjustment.upper > list.verticalAdjustment.pageSize
                        && list._boundRowCountForTesting < tokens.count
                })
                XCTAssertTrue(
                    allocated,
                    "the mapped list has a bounded viewport and recycled rows: mapped=\(listWidgetIsMapped(window)) window=\(listWidgetHeight(window)) list=\(list.map(listWidgetHeight) ?? -1) adjustment=\(list?.verticalAdjustment.value ?? -1)/\(list?.verticalAdjustment.upper ?? -1)/\(list?.verticalAdjustment.pageSize ?? -1) bound=\(list?._boundRowCountForTesting ?? -1)"
                )
                XCTAssertGreaterThan(list?._boundRowCountForTesting ?? 0, 0)
                // This GTK lane observed at most 205 bound wrappers initially and 206 after recycling.
                XCTAssertLessThanOrEqual(list?._boundRowCountForTesting ?? tokens.count, 205)
                XCTAssertLessThan(list?._boundRowCountForTesting ?? tokens.count, tokens.count)
                if let list {
                    let scrollableListView = OpaquePointer(
                        UnsafeRawPointer(list._listViewPointerForTesting)
                    )
                    let listViewAdjustment = gtk_scrollable_get_vadjustment(scrollableListView)
                    let scrolledWindowAdjustment = list.withNativeWidget {
                        gtk_scrolled_window_get_vadjustment($0)
                    }
                    XCTAssertEqual(listViewAdjustment, scrolledWindowAdjustment)
                }
                XCTAssertTrue(capture.events.contains {
                    $0.kind == .bind && $0.wasParented && $0.exactListItemChildAtCallback
                })

                let initiallyBoundTokens = Set(
                    capture.events.filter { $0.kind == .bind }.map(\.token)
                )
                let initialBindCounts = Dictionary(uniqueKeysWithValues: tokens.map { token in
                    (token, capture.events.filter { $0.kind == .bind && $0.token == token }.count)
                })
                XCTAssertGreaterThan(initialBindCounts[tokens[0]] ?? 0, 0)
                XCTAssertNotNil(slots[tokens[0]]?.view)

                let adjustment = list!.verticalAdjustment
                adjustment.value = max(adjustment.lower, adjustment.upper - adjustment.pageSize)
                _ = pumpGTK(until: {
                    capture.events.contains { $0.kind == .unbind }
                })

                let recycledToken = tokens.first { token in
                    initiallyBoundTokens.contains(token)
                        && capture.events.contains { $0.kind == .unbind && $0.token == token }
                }
                XCTAssertNotNil(recycledToken, "scrolling away unbinds a previously visible membership token")
                let targetToken = recycledToken ?? tokens[0]
                let unbind = capture.events.first { $0.kind == .unbind && $0.token == targetToken }
                XCTAssertNotNil(unbind)
                XCTAssertTrue(unbind?.wasParented ?? false, "willUnbind runs before native child detach")
                XCTAssertTrue(unbind?.exactListItemChildAtCallback ?? false)
                XCTAssertNil(slots[targetToken]?.view, "the Swift row wrapper is released after unbind")
                XCTAssertLessThanOrEqual(
                    list?._boundRowCountForTesting ?? tokens.count,
                    206,
                    "row wrappers remain bounded after scrolling"
                )

                adjustment.value = adjustment.lower
                _ = pumpGTK(until: {
                    capture.events.filter { $0.kind == .bind && $0.token == targetToken }.count
                        > (initialBindCounts[targetToken] ?? 0)
                })
                XCTAssertGreaterThan(
                    capture.events.filter { $0.kind == .bind && $0.token == targetToken }.count,
                    initialBindCounts[targetToken] ?? 0,
                    "GTK can bind the same native membership token again after recycling"
                )
                XCTAssertLessThanOrEqual(list?._boundRowCountForTesting ?? tokens.count, 206)

                var currentlyBound = Set<GTKListRowToken>()
                for event in capture.events {
                    if event.kind == .bind {
                        currentlyBound.insert(event.token)
                    } else {
                        currentlyBound.remove(event.token)
                    }
                }
                let destructionTargets = currentlyBound
                let unbindCountsBeforeDestroy = Dictionary(uniqueKeysWithValues: tokens.map { token in
                    (token, capture.events.filter { $0.kind == .unbind && $0.token == token }.count)
                })

                window.destroy()
                list = nil
                for token in destructionTargets {
                    XCTAssertEqual(
                        capture.events.filter { $0.kind == .unbind && $0.token == token }.count,
                        (unbindCountsBeforeDestroy[token] ?? 0) + 1,
                        "destroy drains each still-bound row exactly once"
                    )
                }
                XCTAssertTrue(tokens.allSatisfy { slots[$0]?.view == nil })
                GTKListLifecycleObserver.capture = nil
                activeApplication.quit()
            }

            XCTAssertEqual(application.run(), 0)
        }
    }

    func testTransactionsApplyExactSplicesAndFenceNestedOrInvalidOperations() {
        MainActor.assumeIsolated {
            let a = GTKListRowToken()
            let b = GTKListRowToken()
            let c = GTKListRowToken()
            let d = GTKListRowToken()
            let e = GTKListRowToken()
            let f = GTKListRowToken()
            let x = GTKListRowToken()
            let y = GTKListRowToken()
            let z = GTKListRowToken()
            let list = GTKListScrollView(rowTokens: [a, b, c, d, e, f]) { _ in GTKLabel("row") }
            var escapedTransaction: GTKListModelTransaction?
            func assertTransactionError(
                _ expected: GTKListModelTransactionError,
                operation: () throws -> Void
            ) {
                do {
                    try operation()
                    XCTFail("expected transaction error \(expected)")
                } catch {
                    XCTAssertEqual(error as? GTKListModelTransactionError, expected)
                }
            }

            do {
                try list.withModelTransaction { transaction in
                    escapedTransaction = transaction
                    try transaction.remove(at: 1, count: 1)
                    try transaction.remove(at: 3, count: 1)
                    try transaction.insert([x, y], at: 1)

                    assertTransactionError(.nestedTransaction) {
                        try list.withModelTransaction { nested in
                        try nested.insert([z], at: 0)
                        }
                    }

                    try transaction.insert([z], at: 5)
                }
            } catch {
                XCTFail("valid exact splices should commit: \(error)")
            }

            XCTAssertNotNil(escapedTransaction)
            XCTAssertEqual(list.rowCount, 7)
            XCTAssertTrue(list.hasTokenOrder([a]))
            XCTAssertTrue(list.hasTokenOrder([x, y], startingAt: 1))
            XCTAssertTrue(list.hasTokenOrder([c, d], startingAt: 3))
            XCTAssertTrue(list.hasTokenOrder([z, f], startingAt: 5))

            assertTransactionError(.invalidInsertionIndex) {
                try list.withModelTransaction { transaction in
                try transaction.insert([GTKListRowToken()], at: 99)
                }
            }
            assertTransactionError(.invalidRemovalRange) {
                try list.withModelTransaction { transaction in
                    try transaction.remove(at: 6, count: 2)
                }
            }
            assertTransactionError(.duplicateToken) {
                try list.withModelTransaction { transaction in
                    try transaction.insert([a], at: 0)
                }
            }
            XCTAssertEqual(list.rowCount, 7, "a failed transaction body does not mutate GListStore")
            XCTAssertTrue(list.hasTokenOrder([a]))
            XCTAssertTrue(list.hasTokenOrder([z, f], startingAt: 5))

            assertTransactionError(.inactiveTransaction) {
                try escapedTransaction?.insert([GTKListRowToken()], at: 0)
            }
        }
    }

    func testMappedTransactionsReconfigureOnlyBoundRowsExposeBoundsAndScrollNatively() {
        MainActor.assumeIsolated {
            let tokens = (0..<1_000).map { _ in GTKListRowToken() }
            let capture = GTKListLifecycleCapture()
            var buildCounts: [GTKListRowToken: Int] = [:]
            var list: RecordingGTKListScrollView? = RecordingGTKListScrollView(
                rowTokens: tokens,
                capture: capture
            ) { token in
                buildCounts[token, default: 0] += 1
                return GTKLabel("row \(buildCounts[token] ?? 0)")
            }
            var expectedDestroyUnbinds: [GTKListRowToken: Int] = [:]
            let application = GTKApplication(applicationID: "com.swiftstream.ultragtk.list.transaction")
            _ = application.onActivate { activeApplication in
                let window = activeApplication.makeWindow()
                window.setDefaultSize(width: 360, height: 140)
                guard let liveList = list else {
                    XCTFail("mapped list should remain alive")
                    activeApplication.quit()
                    return
                }
                window.setChild(liveList)
                window.present()

                let allocated = pumpGTK(until: {
                    guard let candidate = list else { return false }
                    return listWidgetIsMapped(window)
                        && listWidgetHeight(candidate) > 0
                        && candidate.verticalAdjustment.upper > candidate.verticalAdjustment.pageSize
                        && candidate._boundRowCountForTesting > 0
                })
                XCTAssertTrue(allocated, "the mapped list should allocate its bounded row viewport")
                guard let liveList = list else {
                    XCTFail("mapped list should remain alive")
                    activeApplication.quit()
                    return
                }

                let initiallyBound = capture.events.first { $0.kind == .bind }?.token
                XCTAssertNotNil(initiallyBound)
                guard let initiallyBound else {
                    activeApplication.quit()
                    return
                }
                let visibleIndex = tokens.firstIndex(of: initiallyBound)!
                let initialVisibleEvent = capture.events.first {
                    $0.kind == .bind && $0.token == initiallyBound
                }
                XCTAssertNotNil(initialVisibleEvent)
                XCTAssertNotNil(liveList.rowBounds(for: initiallyBound))
                XCTAssertNil(liveList.rowBounds(for: tokens[tokens.count - 1]))

                let offscreenBuildCount = buildCounts[tokens[tokens.count - 1], default: 0]
                XCTAssertEqual(offscreenBuildCount, 0)
                do {
                    try liveList.withModelTransaction { transaction in
                        try transaction.reconfigure(tokens[tokens.count - 1])
                    }
                } catch {
                    XCTFail("offscreen reconfiguration should commit: \(error)")
                }
                XCTAssertEqual(buildCounts[tokens[tokens.count - 1], default: 0], 0)
                XCTAssertEqual(liveList.rowCount, tokens.count)
                XCTAssertTrue(liveList.hasTokenOrder([tokens[tokens.count - 1]], startingAt: tokens.count - 1))

                do {
                    try liveList.withModelTransaction { transaction in
                        try transaction.reconfigure(initiallyBound)
                    }
                } catch {
                    XCTFail("bound reconfiguration should commit: \(error)")
                }
                let visibleCycle = capture.events.filter { $0.token == initiallyBound }
                XCTAssertGreaterThanOrEqual(visibleCycle.filter { $0.kind == .unbind }.count, 1)
                XCTAssertGreaterThanOrEqual(visibleCycle.filter { $0.kind == .bind }.count, 2)
                XCTAssertTrue(visibleCycle.suffix(2).allSatisfy(\.exactListItemChildAtCallback))
                XCTAssertGreaterThan(buildCounts[initiallyBound, default: 0], 1)
                XCTAssertEqual(liveList.rowCount, tokens.count)
                XCTAssertTrue(liveList.hasTokenOrder([initiallyBound], startingAt: visibleIndex))

                let inserted = GTKListRowToken()
                do {
                    try liveList.withModelTransaction { transaction in
                        try transaction.insert([inserted], at: 0)
                    }
                } catch {
                    XCTFail("inserting an exact token should commit: \(error)")
                }
                XCTAssertTrue(liveList.hasTokenOrder([inserted, tokens[0]], startingAt: 0))
                let insertedBind = pumpGTK(until: {
                    capture.events.contains { $0.kind == .bind && $0.token == inserted }
                })
                XCTAssertTrue(insertedBind, "an inserted row at the visible start eventually binds")
                XCTAssertTrue(
                    capture.events.first { $0.kind == .bind && $0.token == inserted }?.transactionActiveAtCallback ?? false,
                    "a synchronous bind during the splice sees the active transaction fence"
                )

                XCTAssertTrue(liveList.scrollToNearest(position: tokens.count))
                XCTAssertFalse(liveList.scrollToNearest(position: -1))
                XCTAssertFalse(liveList.scrollToNearest(position: liveList.rowCount))
                let finalToken = tokens[tokens.count - 1]
                let scrolled = pumpGTK(until: {
                    capture.events.contains { $0.kind == .bind && $0.token == finalToken }
                })
                XCTAssertTrue(scrolled, "native nearest scroll brings the requested final token into the viewport")
                XCTAssertNotNil(liveList.rowBounds(for: finalToken))

                var currentlyBound = Set<GTKListRowToken>()
                for event in capture.events {
                    if event.kind == .bind {
                        currentlyBound.insert(event.token)
                    } else {
                        currentlyBound.remove(event.token)
                    }
                }
                expectedDestroyUnbinds = Dictionary(uniqueKeysWithValues: currentlyBound.map { token in
                    (token, capture.events.filter { $0.kind == .unbind && $0.token == token }.count)
                })
                window.destroy()
                list = nil
                activeApplication.quit()
            }
            XCTAssertEqual(application.run(), 0)
            for (token, countBeforeDestroy) in expectedDestroyUnbinds {
                XCTAssertEqual(
                    capture.events.filter { $0.kind == .unbind && $0.token == token }.count,
                    countBeforeDestroy + 1,
                    "destroy drains each still-bound row exactly once"
                )
            }
            GTKListLifecycleObserver.capture = nil
        }
    }

    func testPublicAPICannotReplaceInternalListAndPackageHasNoUltraReverseDependency() {
        guard let source = try? listSource(),
              let package = try? packageSource(),
              let declaration = source.range(of: "open class GTKListScrollView: GTKView"),
              let bridge = try? bridgeSource() else {
            return XCTFail("GTK list source, package, and bridge files must be readable")
        }
        let listSurface = String(source[declaration.lowerBound...])

        XCTAssertTrue(source.contains("private let nativeListView"))
        XCTAssertTrue(source.contains("private let nativeStore"))
        XCTAssertTrue(source.contains("open func didBindRow"))
        XCTAssertTrue(source.contains("open func willUnbindRow"))
        XCTAssertFalse(listSurface.contains("public func setChild"))
        XCTAssertFalse(listSurface.contains("public func append"))
        XCTAssertFalse(listSurface.contains("public var body"))
        XCTAssertFalse(listSurface.contains("public var subviews"))
        XCTAssertFalse(listSurface.contains("public var listView"))

        XCTAssertTrue(package.contains(".target(name: \"UltraGTK\", dependencies: [\"UltraCGTK\", \"UltraGTKBridge\"]"))
        XCTAssertFalse(package.contains("dependencies: [\"Ultra\""))

        XCTAssertTrue(bridge.contains("g_list_store_new(G_TYPE_OBJECT)"))
        XCTAssertTrue(bridge.contains("gtk_no_selection_new"))
        XCTAssertTrue(bridge.contains("gtk_list_view_new"))
        XCTAssertTrue(bridge.contains("gtk_scrolled_window_set_child"))

        XCTAssertTrue(source.contains("gtk_widget_compute_bounds(bound.root.widgetPointer, widgetPointer"))
        XCTAssertTrue(bridge.contains("#if GTK_CHECK_VERSION(4, 12, 0)"))
        XCTAssertTrue(bridge.contains("gtk_list_view_scroll_to("))
        XCTAssertTrue(bridge.contains("gtk_widget_activate_action_variant"))
        XCTAssertTrue(bridge.contains("\"list.scroll-to-item\""))
        XCTAssertTrue(bridge.contains("g_variant_new_uint32(position)"))
    }

    private func listSource() throws -> String {
        try source(at: "Sources/UltraGTK/GTKList.swift")
    }

    private func packageSource() throws -> String {
        try source(at: "Package.swift")
    }

    private func bridgeSource() throws -> String {
        try source(at: "Sources/UltraGTKBridge/UltraGTKListBridge.c")
    }

    private func source(at relativePath: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }
}
