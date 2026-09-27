#if os(Linux)

import UltraCGTK
import UltraGTKBridge

@MainActor
open class GTKFreeView: GTKView {
    private var retainedChildren: [GTKView] = []
    private var retainedConstraints: [ObjectIdentifier: GTKConstraintHandle] = [:]

    public override init() {
        guard let raw = ultra_gtk_constraint_view_new() else {
            fatalError("GTK constraint view construction returned nil")
        }
        super.init(
            validatedNativeObject: UnsafeMutableRawPointer(raw),
            adoption: .gObjectRefSinkExactlyOnce
        )
    }

    public func append(_ child: GTKView) {
        guard ultra_gtk_constraint_view_add_child(widgetPointer, child.widgetPointer) != 0 else {
            return
        }
        retainedChildren.append(child)
        _didAppendChild(child)
    }

    public func remove(_ child: GTKView) {
        _willRemoveChild(child)
        removeConstraints(involving: child)
        guard ultra_gtk_constraint_view_remove_child(widgetPointer, child.widgetPointer) != 0 else {
            return
        }
        retainedChildren.removeAll { $0 === child }
        _didRemoveChild(child)
    }

    open func _didAppendChild(_ child: GTKView) {}

    open func _willRemoveChild(_ child: GTKView) {}

    open func _didRemoveChild(_ child: GTKView) {}

    public var children: [GTKView] {
        retainedChildren
    }

    public var constraintCount: Int {
        Int(ultra_gtk_constraint_count(widgetPointer))
    }

    /// Refreshes parent-owned constraints that reference `view` after its margins change.
    /// Call this after changing margins with `GTKLayout` or raw GTK setters.
    public func refreshConstraints(referencing view: GTKView) throws {
        for handle in Array(retainedConstraints.values) where handle.references(view) {
            try handle.refresh()
        }
    }

    package func register(_ handle: GTKConstraintHandle) {
        retainedConstraints[ObjectIdentifier(handle)] = handle
    }

    package func unregister(_ handle: GTKConstraintHandle) {
        retainedConstraints.removeValue(forKey: ObjectIdentifier(handle))
    }

    private func removeConstraints(involving child: GTKView) {
        for handle in Array(retainedConstraints.values) where handle.references(child) {
            handle.remove()
        }
    }
}

#endif
