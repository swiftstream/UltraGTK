#if os(Linux)

import Foundation

package final class GTKRuntimeGeneration: @unchecked Sendable {
    private let lock = NSLock()
    private let identity = UUID()
    private var active = true

    package init() {}

    package var id: UUID {
        identity
    }

    package var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    package func invalidate() {
        lock.lock()
        active = false
        lock.unlock()
    }

    package func matches(_ other: GTKRuntimeGeneration) -> Bool {
        identity == other.identity
    }
}

#endif
