#if os(Linux)

import Foundation
import UltraCGTK
import UltraGTKBridge

private final class GTKListFactoryContext: @unchecked Sendable {
    weak var owner: GTKListScrollView?
}

private struct GTKNativeListItem: @unchecked Sendable {
    let raw: UnsafeMutableRawPointer
}

private let gtkListFactoryBindCallback: UltraGTKListItemCallback = { rawContext, rawItem in
    guard let rawContext, let rawItem else { return }
    let context = Unmanaged<GTKListFactoryContext>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    let item = GTKNativeListItem(raw: rawItem)
    MainActor.preconditionIsolated()
    MainActor.assumeIsolated {
        context.owner?.bind(item.raw)
    }
}

private let gtkListFactoryUnbindCallback: UltraGTKListItemCallback = { rawContext, rawItem in
    guard let rawContext, let rawItem else { return }
    let context = Unmanaged<GTKListFactoryContext>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    let item = GTKNativeListItem(raw: rawItem)
    MainActor.preconditionIsolated()
    MainActor.assumeIsolated {
        context.owner?.unbind(item.raw)
    }
}

private let gtkListFactoryContextDestroy: UltraGTKListContextDestroy = { rawContext in
    guard let rawContext else { return }
    Unmanaged<GTKListFactoryContext>
        .fromOpaque(rawContext)
        .release()
}

@_spi(Ultra)
public struct GTKListNavigationPresentationState: Equatable, Sendable {
    public let mapGeneration: UInt64
    public let scrollerMapped: Bool
    public let listMapped: Bool
    public let scrollerWidth: Int32
    public let scrollerHeight: Int32
    public let listWidth: Int32
    public let listHeight: Int32
    public let verticalPageSize: Double
    public let frameClockIdentity: UInt?
    public let frameCounter: Int64

    package init(
        mapGeneration: UInt64,
        scrollerMapped: Bool,
        listMapped: Bool,
        scrollerWidth: Int32,
        scrollerHeight: Int32,
        listWidth: Int32,
        listHeight: Int32,
        verticalPageSize: Double,
        frameClockIdentity: UInt?,
        frameCounter: Int64
    ) {
        self.mapGeneration = mapGeneration
        self.scrollerMapped = scrollerMapped
        self.listMapped = listMapped
        self.scrollerWidth = scrollerWidth
        self.scrollerHeight = scrollerHeight
        self.listWidth = listWidth
        self.listHeight = listHeight
        self.verticalPageSize = verticalPageSize
        self.frameClockIdentity = frameClockIdentity
        self.frameCounter = frameCounter
    }
}

@MainActor
private final class GTKListNavigationMapSignalContext: @unchecked Sendable {
    weak var owner: GTKListScrollView?
    let isScroller: Bool
    let didMap: Bool

    init(owner: GTKListScrollView, isScroller: Bool, didMap: Bool) {
        self.owner = owner
        self.isScroller = isScroller
        self.didMap = didMap
    }
}

private let gtkListNavigationMapSignalCallback: UltraGTKListNavigationMapCallback = {
    rawContext,
    isScroller,
    didMap in
    guard let rawContext else { return }
    let context = Unmanaged<GTKListNavigationMapSignalContext>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    MainActor.preconditionIsolated()
    MainActor.assumeIsolated {
        context.owner?._navigationPresentationWidgetChanged(
            isScroller: isScroller != 0,
            didMap: didMap != 0
        )
    }
}

private let gtkListNavigationMapSignalContextDestroy: UltraGTKListContextDestroy = { rawContext in
    guard let rawContext else { return }
    Unmanaged<GTKListNavigationMapSignalContext>
        .fromOpaque(rawContext)
        .release()
}

/// An opaque identity for one native GTK list-model membership item.
///
/// Equality and hashing use the identity of the private GObject stored by `GListStore`.
/// Tokens carry no application value or domain identifier.
public final class GTKListRowToken: Hashable {
    private let reference: GTKNativeReference

    public init() {
        guard let nativeToken = ultra_gtk_list_row_token_new() else {
            fatalError("GTK list row token construction returned nil")
        }
        reference = GTKNativeReference(
            nativeObject: UnsafeMutableRawPointer(nativeToken),
            adoption: .adoptExactlyOneOwnedNativeRef
        )
    }

    fileprivate init(retainingBorrowedNativeObject nativeObject: UnsafeMutableRawPointer) {
        reference = GTKNativeReference(
            nativeObject: nativeObject,
            adoption: .gObjectRefExactlyOnce
        )
    }

    fileprivate var nativeObject: UnsafeMutableRawPointer { reference.rawPointer }

    public static func == (lhs: GTKListRowToken, rhs: GTKListRowToken) -> Bool {
        lhs.nativeObject == rhs.nativeObject
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(UInt(bitPattern: nativeObject))
    }
}

private struct GTKListBoundRow {
    let item: UnsafeMutableRawPointer
    let token: GTKListRowToken
    let root: GTKView
}

/// A point-in-time row rectangle in the list's authoritative scrolled-window coordinate space.
public struct GTKListRowBounds: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    fileprivate init(_ rectangle: graphene_rect_t) {
        x = Double(rectangle.origin.x)
        y = Double(rectangle.origin.y)
        width = Double(rectangle.size.width)
        height = Double(rectangle.size.height)
    }
}

public enum GTKListModelTransactionError: Error, Equatable {
    case nestedTransaction
    case inactiveTransaction
    case invalidInsertionIndex
    case invalidRemovalRange
    case duplicateToken
    case tokenNotInModel
    case nativeModelMismatch
}

/// A bounded description of exact list-model mutations.
///
/// Mutations are validated while they are described and applied together by
/// `GTKListScrollView.withModelTransaction(_:)`. An instance is valid only during that call.
@MainActor
public final class GTKListModelTransaction {
    fileprivate enum Mutation {
        case insert(index: Int, tokens: [GTKListRowToken])
        case remove(index: Int, count: Int)
    }

    private weak var list: GTKListScrollView?
    fileprivate private(set) var finalTokens: [GTKListRowToken]
    fileprivate private(set) var mutations: [Mutation] = []
    fileprivate private(set) var reconfiguredTokens: Set<GTKListRowToken> = []
    fileprivate var isActive = true

    fileprivate init(list: GTKListScrollView, currentTokens: [GTKListRowToken]) {
        self.list = list
        finalTokens = currentTokens
    }

    /// Inserts exact pre-created membership tokens at a current transaction coordinate.
    public func insert(_ tokens: [GTKListRowToken], at index: Int) throws {
        try requireActive()
        guard index >= 0, index <= finalTokens.count,
              UInt32(exactly: index) != nil,
              tokens.count <= Int(UInt32.max) - finalTokens.count else {
            throw GTKListModelTransactionError.invalidInsertionIndex
        }
        guard !tokens.isEmpty else { return }
        guard Set(tokens).count == tokens.count,
              tokens.allSatisfy({ !finalTokens.contains($0) }) else {
            throw GTKListModelTransactionError.duplicateToken
        }

        finalTokens.insert(contentsOf: tokens, at: index)
        mutations.append(.insert(index: index, tokens: tokens))
    }

    /// Removes an exact non-empty contiguous range at a current transaction coordinate.
    public func remove(at index: Int, count: Int) throws {
        try requireActive()
        guard index >= 0, count > 0, index <= finalTokens.count,
              count <= finalTokens.count - index,
              UInt32(exactly: index) != nil,
              UInt32(exactly: count) != nil else {
            throw GTKListModelTransactionError.invalidRemovalRange
        }

        let removedTokens = Array(finalTokens[index..<(index + count)])
        finalTokens.removeSubrange(index..<(index + count))
        for token in removedTokens {
            reconfiguredTokens.remove(token)
        }
        mutations.append(.remove(index: index, count: count))
    }

    /// Defers rebuilding a bound row until every structural splice in this transaction completes.
    /// An offscreen token remains unmaterialized.
    public func reconfigure(_ token: GTKListRowToken) throws {
        try requireActive()
        guard finalTokens.contains(token) else {
            throw GTKListModelTransactionError.tokenNotInModel
        }
        reconfiguredTokens.insert(token)
    }

    fileprivate func deactivate() {
        isActive = false
    }

    private func requireActive() throws {
        guard isActive, let list, list.ownsActiveModelTransaction(self) else {
            throw GTKListModelTransactionError.inactiveTransaction
        }
    }
}

/// A native virtualized list rooted in one immutable `GtkListView` document.
///
/// The exposed GTK widget is the authoritative top-level `GtkScrolledWindow`. Its private child is
/// permanently one `GtkListView` backed by `GtkNoSelection` and `GListStore`; callers cannot replace
/// that child through the public Swift API.
@MainActor
open class GTKListScrollView: GTKView {
    private let nativeStore: GTKNativeReference
    private let nativeListView: UnsafeMutableRawPointer
    private let factoryContext: GTKListFactoryContext
    private let rowContent: @MainActor (GTKListRowToken) -> GTKView
    private var boundRows: [GTKListRowToken: GTKListBoundRow] = [:]
    private var modelTokens: [GTKListRowToken] = []
    private var activeModelTransaction: GTKListModelTransaction?
    private var cachedHorizontalAdjustment: GTKAdjustment?
    private var cachedVerticalAdjustment: GTKAdjustment?
    private var navigationMapGeneration: UInt64 = 0
    private var navigationPresentationChangeHandler:
        (@MainActor @Sendable (GTKListNavigationPresentationState) -> Void)?

    private var scrolledPointer: OpaquePointer {
        ultra_gtk_cast_scrolled_window(widgetPointer)!
    }

    /// Creates a native virtualized list with exact immutable membership tokens and one provider
    /// that constructs a row root only when GTK binds that token to a recycled list item.
    public init(
        rowTokens: [GTKListRowToken] = [],
        rowContent: @escaping @MainActor (GTKListRowToken) -> GTKView
    ) {
        precondition(
            Set(rowTokens).count == rowTokens.count,
            "A GTK list cannot contain the same membership token more than once"
        )
        precondition(
            rowTokens.count <= Int(UInt32.max),
            "GTK GListStore cannot contain more than UInt32.max rows"
        )

        let context = GTKListFactoryContext()
        var store: UnsafeMutableRawPointer?
        var listView: UnsafeMutableRawPointer?
        guard let root = ultra_gtk_list_scroll_root_new(
            gtkListFactoryBindCallback,
            gtkListFactoryUnbindCallback,
            Unmanaged.passRetained(context).toOpaque(),
            gtkListFactoryContextDestroy,
            &store,
            &listView
        ), let store, let listView else {
            fatalError("GTK list topology construction returned nil")
        }

        nativeStore = GTKNativeReference(
            nativeObject: store,
            adoption: .adoptExactlyOneOwnedNativeRef
        )
        nativeListView = listView
        factoryContext = context
        self.rowContent = rowContent
        modelTokens = rowTokens

        super.init(
            validatedNativeObject: UnsafeMutableRawPointer(root),
            adoption: .gObjectRefSinkExactlyOnce
        )

        context.owner = self
        connectNavigationMapSignals()
        if !rowTokens.isEmpty {
            var additions = rowTokens.map { Optional($0.nativeObject) }
            let additionCount = guint(additions.count)
            additions.withUnsafeMutableBufferPointer { buffer in
                ultra_gtk_list_store_splice(
                    nativeStore.rawPointer,
                    0,
                    0,
                    buffer.baseAddress,
                    additionCount
                )
            }
        }
    }

    /// Number of lightweight membership tokens held by the native `GListStore`.
    public var rowCount: Int {
        Int(ultra_gtk_list_store_count(nativeStore.rawPointer))
    }

    /// Applies exact token insertions, removals, and deferred visible-row reconfiguration.
    /// Nested transactions are rejected. If the body throws, no native mutation is applied.
    public func withModelTransaction(
        _ body: (GTKListModelTransaction) throws -> Void
    ) throws {
        guard activeModelTransaction == nil else {
            throw GTKListModelTransactionError.nestedTransaction
        }

        let transaction = GTKListModelTransaction(list: self, currentTokens: modelTokens)
        activeModelTransaction = transaction
        do {
            try body(transaction)
            try apply(transaction)
            transaction.deactivate()
            activeModelTransaction = nil
        } catch {
            transaction.deactivate()
            activeModelTransaction = nil
            throw error
        }
    }

    /// Verifies an exact native token subsequence without exposing the internal list model.
    public func hasTokenOrder(
        _ tokens: [GTKListRowToken],
        startingAt index: Int = 0
    ) -> Bool {
        guard index >= 0, index <= rowCount,
              tokens.count <= rowCount - index,
              let nativeIndex = UInt32(exactly: index),
              let nativeCount = UInt32(exactly: tokens.count) else {
            return false
        }
        return nativeStoreMatches(tokens, startingAt: nativeIndex, count: nativeCount)
    }

    /// Returns public GTK geometry for a currently bound token, measured relative to this list's
    /// top-level `GtkScrolledWindow`. Unbound tokens and unavailable geometry return `nil`.
    public func rowBounds(for token: GTKListRowToken) -> GTKListRowBounds? {
        guard let bound = boundRows[token] else { return nil }
        var rectangle = graphene_rect_t()
        guard gtk_widget_compute_bounds(bound.root.widgetPointer, widgetPointer, &rectangle) != 0 else {
            return nil
        }
        return GTKListRowBounds(rectangle)
    }

    /// Requests GTK's native nearest alignment for a row position in the current model.
    /// Returns `false` for an invalid position or when GTK declines the public action.
    public func scrollToNearest(position: Int) -> Bool {
        guard position >= 0, position < rowCount,
              let nativePosition = UInt32(exactly: position) else {
            return false
        }
        return ultra_gtk_list_view_scroll_to_nearest(nativeListView, guint(nativePosition)) != 0
    }

    /// The authoritative horizontal GTK adjustment for this list's scrolled-window root.
    public var horizontalAdjustment: GTKAdjustment {
        if let cachedHorizontalAdjustment { return cachedHorizontalAdjustment }
        guard let native = gtk_scrolled_window_get_hadjustment(scrolledPointer) else {
            fatalError("GTK list scrolled window has no horizontal adjustment")
        }
        let adjustment = GTKAdjustment(borrowedNativeAdjustment: UnsafeMutableRawPointer(native))
        cachedHorizontalAdjustment = adjustment
        return adjustment
    }

    /// The authoritative vertical GTK adjustment for this list's scrolled-window root.
    public var verticalAdjustment: GTKAdjustment {
        if let cachedVerticalAdjustment { return cachedVerticalAdjustment }
        guard let native = gtk_scrolled_window_get_vadjustment(scrolledPointer) else {
            fatalError("GTK list scrolled window has no vertical adjustment")
        }
        let adjustment = GTKAdjustment(borrowedNativeAdjustment: UnsafeMutableRawPointer(native))
        cachedVerticalAdjustment = adjustment
        return adjustment
    }

    @_spi(Ultra)
    public func _navigationPresentationState() -> GTKListNavigationPresentationState {
        let scrollerMapped = gtk_widget_get_mapped(widgetPointer) != 0
        let listWidget = nativeListView.assumingMemoryBound(to: GtkWidget.self)
        let listMapped = gtk_widget_get_mapped(listWidget) != 0
        let frameClock = gtk_widget_get_frame_clock(widgetPointer)
        let frameClockIdentity = frameClock.map {
            UInt(bitPattern: UnsafeMutableRawPointer($0))
        }
        let frameCounter = frameClock.map {
            Int64(gdk_frame_clock_get_frame_counter($0))
        } ?? 0
        return GTKListNavigationPresentationState(
            mapGeneration: navigationMapGeneration,
            scrollerMapped: scrollerMapped,
            listMapped: listMapped,
            scrollerWidth: gtk_widget_get_width(widgetPointer),
            scrollerHeight: gtk_widget_get_height(widgetPointer),
            listWidth: gtk_widget_get_width(listWidget),
            listHeight: gtk_widget_get_height(listWidget),
            verticalPageSize: verticalAdjustment.pageSize,
            frameClockIdentity: frameClockIdentity,
            frameCounter: frameCounter
        )
    }

    @_spi(Ultra)
    public func _setNavigationPresentationChangeHandler(
        _ handler: (@MainActor @Sendable (GTKListNavigationPresentationState) -> Void)?
    ) {
        navigationPresentationChangeHandler = handler
        handler?(_navigationPresentationState())
    }

    fileprivate func _navigationPresentationWidgetChanged(isScroller: Bool, didMap: Bool) {
        if isScroller || !didMap {
            navigationMapGeneration &+= 1
        }
        navigationPresentationChangeHandler?(_navigationPresentationState())
    }

    private func connectNavigationMapSignals() {
        let signalContexts = [
            GTKListNavigationMapSignalContext(owner: self, isScroller: true, didMap: true),
            GTKListNavigationMapSignalContext(owner: self, isScroller: true, didMap: false),
            GTKListNavigationMapSignalContext(owner: self, isScroller: false, didMap: true),
            GTKListNavigationMapSignalContext(owner: self, isScroller: false, didMap: false),
        ]
        let contexts = signalContexts.map { Unmanaged.passRetained($0).toOpaque() }
        guard ultra_gtk_list_connect_navigation_map_signals(
            widgetPointer,
            nativeListView.assumingMemoryBound(to: GtkWidget.self),
            gtkListNavigationMapSignalCallback,
            contexts[0],
            contexts[1],
            contexts[2],
            contexts[3],
            gtkListNavigationMapSignalContextDestroy
        ) != 0 else {
            preconditionFailure("GTK list map/unmap signal registration failed")
        }
    }

/// Called after GTK confirms the row root occupies its bound native list item's child slot.
    open func didBindRow(_ root: GTKView, token: GTKListRowToken) {}

/// Called while the row root remains in its bound native list item's child slot, immediately before GTK detaches it.
    open func willUnbindRow(_ root: GTKView, token: GTKListRowToken) {}

    private var listViewPointer: UnsafeMutableRawPointer { nativeListView }

    fileprivate func bind(_ item: UnsafeMutableRawPointer) {
        guard let nativeItem = ultra_gtk_list_item_get_item(item) else { return }
        let token = GTKListRowToken(retainingBorrowedNativeObject: nativeItem)
        if let existing = boundRows[token] {
            guard existing.item == item else { return }
            unbind(item)
        }

        guard ultra_gtk_list_item_get_child(item) == nil else { return }
        let root = rowContent(token)
        let rootWidget = root.widgetPointer
        guard rootWidget != widgetPointer,
              gtk_widget_get_parent(rootWidget) == nil else {
            return
        }

        ultra_gtk_list_item_set_child(item, rootWidget)
        guard ultra_gtk_list_item_has_parented_child(item, rootWidget) != 0 else {
            ultra_gtk_list_item_set_child(item, nil)
            return
        }

        boundRows[token] = GTKListBoundRow(item: item, token: token, root: root)
        didBindRow(root, token: token)
    }

    fileprivate func unbind(_ item: UnsafeMutableRawPointer) {
        guard let entry = boundRows.first(where: { $0.value.item == item }) else { return }
        let bound = entry.value
        let rootWidget = bound.root.widgetPointer

        if ultra_gtk_list_item_has_parented_child(item, rootWidget) != 0 {
            willUnbindRow(bound.root, token: bound.token)
            ultra_gtk_list_item_set_child(item, nil)
        }

        boundRows.removeValue(forKey: entry.key)
    }

    // Internal source-test seams do not escape the UltraGTK module's public API.
    var _listViewPointerForTesting: UnsafeMutableRawPointer { listViewPointer }
    var _boundRowCountForTesting: Int { boundRows.count }
    func _hasParentedBoundChildForTesting(_ root: GTKView, token: GTKListRowToken) -> Bool {
        guard let bound = boundRows[token], bound.root === root else { return false }
        return ultra_gtk_list_item_has_parented_child(bound.item, root.widgetPointer) != 0
    }
    var _modelTransactionActiveForTesting: Bool { activeModelTransaction != nil }

    fileprivate func ownsActiveModelTransaction(_ transaction: GTKListModelTransaction) -> Bool {
        activeModelTransaction === transaction
    }

    private func apply(_ transaction: GTKListModelTransaction) throws {
        for mutation in transaction.mutations {
            switch mutation {
            case let .insert(index, tokens):
                var additions = tokens.map { Optional($0.nativeObject) }
                let additionCount = guint(additions.count)
                additions.withUnsafeMutableBufferPointer { buffer in
                    ultra_gtk_list_store_splice(
                        nativeStore.rawPointer,
                        guint(index),
                        0,
                        buffer.baseAddress,
                        additionCount
                    )
                }
            case let .remove(index, count):
                ultra_gtk_list_store_splice(
                    nativeStore.rawPointer,
                    guint(index),
                    guint(count),
                    nil,
                    0
                )
            }
        }

        guard rowCount == transaction.finalTokens.count,
              nativeStoreMatches(
                transaction.finalTokens,
                startingAt: 0,
                count: guint(transaction.finalTokens.count)
              ) else {
            throw GTKListModelTransactionError.nativeModelMismatch
        }

        modelTokens = transaction.finalTokens
        for token in transaction.finalTokens where transaction.reconfiguredTokens.contains(token) {
            reconfigureBoundToken(token)
        }
    }

    private func nativeStoreMatches(
        _ tokens: [GTKListRowToken],
        startingAt index: UInt32,
        count: UInt32
    ) -> Bool {
        let nativeTokens = tokens.map { Optional($0.nativeObject) }
        return nativeTokens.withUnsafeBufferPointer { buffer in
            ultra_gtk_list_store_matches_range(
                nativeStore.rawPointer,
                guint(index),
                buffer.baseAddress,
                guint(count)
            ) != 0
        }
    }

    private func reconfigureBoundToken(_ token: GTKListRowToken) {
        guard let bound = boundRows[token] else { return }
        let item = bound.item
        unbind(item)
        bind(item)
    }

    isolated deinit {
        for bound in boundRows.values {
            let rootWidget = bound.root.widgetPointer
            if ultra_gtk_list_item_has_parented_child(bound.item, rootWidget) != 0 {
                willUnbindRow(bound.root, token: bound.token)
                ultra_gtk_list_item_set_child(bound.item, nil)
            }
        }
        boundRows.removeAll()
    }
}

#endif
