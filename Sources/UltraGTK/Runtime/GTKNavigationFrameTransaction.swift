#if os(Linux)

import Foundation
import UltraCGTK

@_spi(Ultra)
public struct GTKNavigationFrameTick: Sendable {
    public let frameCounter: Int64
    public let frameClockIdentity: UInt

    package init(frameCounter: Int64, frameClockIdentity: UInt) {
        self.frameCounter = frameCounter
        self.frameClockIdentity = frameClockIdentity
    }
}

@_spi(Ultra)
public final class GTKNavigationFrameTransaction: @unchecked Sendable {
    package let identifier: UUID

    private let lock = NSLock()
    private weak var runtime: GTKMainActorRuntime?
    private let generation: GTKRuntimeGeneration
    private let body: @MainActor @Sendable (GTKNavigationFrameTick) -> Bool
    private let initialFrameClockIdentity: UInt
    private var widget: UnsafeMutableRawPointer?
    private var callbackIdentifier: guint = 0
    private var frameClock: UnsafeMutableRawPointer?
    private var leaseIsActive = true
    private var isTerminal = false
    private var invocationCount = 0
    private var beginCount = 1
    private var endCount = 0
    private var releasedFrameClockIdentity: UInt?

    @MainActor
    package init(
        identifier: UUID,
        runtime: GTKMainActorRuntime,
        widget: UnsafeMutableRawPointer,
        frameClock: UnsafeMutableRawPointer,
        body: @escaping @MainActor @Sendable (GTKNavigationFrameTick) -> Bool
    ) {
        self.identifier = identifier
        self.runtime = runtime
        self.generation = runtime.generation
        self.widget = widget
        self.frameClock = frameClock
        self.initialFrameClockIdentity = UInt(bitPattern: frameClock)
        self.body = body
        _ = g_object_ref(widget)
        _ = g_object_ref(frameClock)
        gdk_frame_clock_begin_updating(OpaquePointer(frameClock))
    }

    @_spi(Ultra)
    public var _isActiveForTesting: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !isTerminal
    }

    @_spi(Ultra)
    public var _isLeaseActiveForTesting: Bool {
        lock.lock()
        defer { lock.unlock() }
        return leaseIsActive
    }

    @_spi(Ultra)
    public var _beginCountForTesting: Int {
        lock.lock()
        defer { lock.unlock() }
        return beginCount
    }

    @_spi(Ultra)
    public var _endCountForTesting: Int {
        lock.lock()
        defer { lock.unlock() }
        return endCount
    }

    @_spi(Ultra)
    public var _invocationCountForTesting: Int {
        lock.lock()
        defer { lock.unlock() }
        return invocationCount
    }

    @_spi(Ultra)
    public var _initialFrameClockIdentityForTesting: UInt {
        initialFrameClockIdentity
    }

    @_spi(Ultra)
    public var _releasedFrameClockIdentityForTesting: UInt? {
        lock.lock()
        defer { lock.unlock() }
        return releasedFrameClockIdentity
    }

    @_spi(Ultra)
    @MainActor
    public func _invokeForTesting(frameCounter: Int64, frameClockIdentity: UInt) -> Bool {
        invoke(frameCounter: frameCounter, frameClockIdentity: frameClockIdentity) != 0
    }

    package func setCallbackIdentifier(_ identifier: guint) {
        lock.lock()
        guard !isTerminal else {
            lock.unlock()
            return
        }
        callbackIdentifier = identifier
        lock.unlock()
    }

    @MainActor
    package func invoke(frameCounter: Int64, frameClockIdentity currentIdentity: UInt) -> gboolean {
        lock.lock()
        guard !isTerminal,
              leaseIsActive,
              currentIdentity == initialFrameClockIdentity else {
            lock.unlock()
            return 0
        }
        invocationCount += 1
        lock.unlock()

        guard let runtime else { return 0 }
        return runtime.withValidatedMainActor {
            guard runtime.isActive,
                  runtime.generation.isActive,
                  generation.isActive,
                  generation.matches(runtime.generation) else {
                return 0
            }
            let tick = GTKNavigationFrameTick(
                frameCounter: frameCounter,
                frameClockIdentity: currentIdentity
            )
            return body(tick) ? 1 : 0
        }
    }

    @MainActor
    public func cancel() {
        let cleanup = claimTerminalState()
        if let widget = cleanup.widget, cleanup.callbackIdentifier != 0 {
            gtk_widget_remove_tick_callback(
                widget.assumingMemoryBound(to: GtkWidget.self),
                cleanup.callbackIdentifier
            )
        }
        release(frameClock: cleanup.frameClock, widget: cleanup.widget)
        runtime?.retireNavigationFrameTransaction(identifier)
    }

    @MainActor
    package func callbackWasDestroyed() {
        let cleanup = claimTerminalState()
        release(frameClock: cleanup.frameClock, widget: cleanup.widget)
        runtime?.retireNavigationFrameTransaction(identifier)
    }

    private struct Cleanup {
        let widget: UnsafeMutableRawPointer?
        let callbackIdentifier: guint
        let frameClock: UnsafeMutableRawPointer?
    }

    private func claimTerminalState() -> Cleanup {
        lock.lock()
        guard !isTerminal else {
            lock.unlock()
            return Cleanup(widget: nil, callbackIdentifier: 0, frameClock: nil)
        }
        isTerminal = true
        let cleanup = Cleanup(
            widget: widget,
            callbackIdentifier: callbackIdentifier,
            frameClock: leaseIsActive ? frameClock : nil
        )
        widget = nil
        callbackIdentifier = 0
        frameClock = nil
        if leaseIsActive {
            leaseIsActive = false
            endCount += 1
            releasedFrameClockIdentity = initialFrameClockIdentity
        }
        lock.unlock()
        return cleanup
    }

    @MainActor
    private func release(
        frameClock: UnsafeMutableRawPointer?,
        widget: UnsafeMutableRawPointer?
    ) {
        if let frameClock {
            gdk_frame_clock_end_updating(OpaquePointer(frameClock))
            g_object_unref(frameClock)
        }
        if let widget {
            g_object_unref(widget)
        }
    }
}

package let gtkNavigationFrameTickCallback: GtkTickCallback = { _, frameClock, rawContext in
    guard let rawContext, let frameClock else { return 0 }
    let frameClockIdentity = UInt(bitPattern: UnsafeMutableRawPointer(frameClock))
    let frameCounter = Int64(gdk_frame_clock_get_frame_counter(frameClock))
    let transaction = Unmanaged<GTKNavigationFrameTransaction>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    MainActor.preconditionIsolated()
    return MainActor.assumeIsolated {
        transaction.invoke(
            frameCounter: frameCounter,
            frameClockIdentity: frameClockIdentity
        )
    }
}

package let gtkNavigationFrameDestroyCallback: GDestroyNotify = { rawContext in
    guard let rawContext else { return }
    let transaction = Unmanaged<GTKNavigationFrameTransaction>
        .fromOpaque(rawContext)
        .takeUnretainedValue()
    MainActor.preconditionIsolated()
    MainActor.assumeIsolated {
        transaction.callbackWasDestroyed()
    }
    Unmanaged<GTKNavigationFrameTransaction>
        .fromOpaque(rawContext)
        .release()
}

#endif
