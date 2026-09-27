#if os(Linux)

import UltraCGTK
import UltraGTKBridge

public enum GTKConstraintAttribute: Int32, CaseIterable, Sendable {
    case none = 0
    case left = 1
    case right = 2
    case top = 3
    case bottom = 4
    case leading = 5
    case trailing = 6
    case width = 7
    case height = 8
    case centerX = 9
    case centerY = 10
    case topMargin = 11
    case bottomMargin = 12
    case leadingMargin = 13
    case trailingMargin = 14
    case leftMargin = 15
    case rightMargin = 16
    case centerXWithinMargins = 17
    case centerYWithinMargins = 18
    case baseline = 19
}

public enum GTKConstraintRelation: Int32, CaseIterable, Sendable {
    case lessThanOrEqual = -1
    case equal = 0
    case greaterThanOrEqual = 1
}

public enum GTKConstraintConflictReason: Equatable, Sendable {
    case parentIsNotFreeContent
    case targetIsNotOwnedByParent
    case sourceIsNotOwnedByParent
    case unsupportedAttribute(GTKConstraintAttribute)
    case invalidTargetAttribute
    case invalidSourceAttribute
    case invalidStrength
    case invalidMultiplier
    case invalidConstant
    case inactiveHandle
    case nativeOperationFailed
}

public enum GTKConstraintError: Error, Equatable, Sendable {
    case structuralConflict(GTKConstraintConflictReason)
}

fileprivate struct _GTKConstraintStrengthResolution {
    let nativeValue: Int32
    let wasClamped: Bool
}

fileprivate struct _GTKConstraintMaterialization {
    let nativeConstraint: OpaquePointer
    let strength: _GTKConstraintStrengthResolution
}

fileprivate func _gtkConstraintStrength(_ value: Float) throws -> _GTKConstraintStrengthResolution {
    if value.isNaN || value <= 0 {
        throw GTKConstraintError.structuralConflict(.invalidStrength)
    }
    if value == .infinity {
        return _GTKConstraintStrengthResolution(nativeValue: 1000, wasClamped: true)
    }
    if value < 1 {
        return _GTKConstraintStrengthResolution(nativeValue: 1, wasClamped: true)
    }
    if value > 1000 {
        return _GTKConstraintStrengthResolution(nativeValue: 1000, wasClamped: true)
    }
    return _GTKConstraintStrengthResolution(nativeValue: Int32(value.rounded()), wasClamped: false)
}

fileprivate func _gtkConstraintProjection(
    _ attribute: GTKConstraintAttribute,
    on view: GTKView
) throws -> (native: Int32, offset: Double) {
    var nativeAttribute: Int32 = -1
    var offset = 0.0
    guard ultra_gtk_constraint_project_attribute(
        view.widgetPointer,
        attribute.rawValue,
        &nativeAttribute,
        &offset
    ) != 0 else {
        throw GTKConstraintError.structuralConflict(.unsupportedAttribute(attribute))
    }
    return (nativeAttribute, offset)
}

fileprivate func _gtkConstraintBelongs(_ view: GTKView, to parent: GTKFreeView) -> Bool {
    let viewPointer = view.widgetPointer
    return viewPointer == parent.widgetPointer || gtk_widget_get_parent(viewPointer) == parent.widgetPointer
}

fileprivate func _gtkConstraintMaterialize(
    in parent: GTKFreeView,
    target: GTKView,
    targetAttribute: GTKConstraintAttribute,
    relation: GTKConstraintRelation,
    source: GTKView?,
    sourceAttribute: GTKConstraintAttribute,
    multiplier: Double,
    constant: Double,
    strength: Float
) throws -> _GTKConstraintMaterialization {
    guard multiplier.isFinite else {
        throw GTKConstraintError.structuralConflict(.invalidMultiplier)
    }
    guard constant.isFinite else {
        throw GTKConstraintError.structuralConflict(.invalidConstant)
    }
    guard targetAttribute != .none else {
        throw GTKConstraintError.structuralConflict(.invalidTargetAttribute)
    }
    guard _gtkConstraintBelongs(target, to: parent) else {
        throw GTKConstraintError.structuralConflict(.targetIsNotOwnedByParent)
    }
    if let source {
        guard _gtkConstraintBelongs(source, to: parent) else {
            throw GTKConstraintError.structuralConflict(.sourceIsNotOwnedByParent)
        }
        guard sourceAttribute != .none else {
            throw GTKConstraintError.structuralConflict(.invalidSourceAttribute)
        }
    } else {
        guard sourceAttribute == .none else {
            throw GTKConstraintError.structuralConflict(.invalidSourceAttribute)
        }
    }

    let targetProjection = try _gtkConstraintProjection(targetAttribute, on: target)
    let sourceProjection = try source.map {
        try _gtkConstraintProjection(sourceAttribute, on: $0)
    }
    let foldedConstant = constant + (sourceProjection?.offset ?? 0) * multiplier - targetProjection.offset
    guard foldedConstant.isFinite else {
        throw GTKConstraintError.structuralConflict(.invalidConstant)
    }

    let strengthResolution = try _gtkConstraintStrength(strength)
    guard let nativeConstraint = ultra_gtk_constraint_create(
        parent.widgetPointer,
        target.widgetPointer,
        targetProjection.native,
        relation.rawValue,
        source?.widgetPointer,
        sourceProjection?.native ?? GTKConstraintAttribute.none.rawValue,
        multiplier,
        foldedConstant,
        strengthResolution.nativeValue
    ) else {
        throw GTKConstraintError.structuralConflict(.nativeOperationFailed)
    }
    return _GTKConstraintMaterialization(
        nativeConstraint: nativeConstraint,
        strength: strengthResolution
    )
}

@MainActor
public final class GTKConstraintHandle {
    private weak var owner: GTKFreeView?
    private weak var target: GTKView?
    private weak var source: GTKView?
    private let targetAttribute: GTKConstraintAttribute
    private let relation: GTKConstraintRelation
    private let sourceAttribute: GTKConstraintAttribute
    private let multiplier: Double
    private var semanticConstant: Double
    private var semanticStrength: Float
    private var nativeAddress: UInt?

    private var nativeConstraint: OpaquePointer? {
        guard let nativeAddress else {
            return nil
        }
        return OpaquePointer(bitPattern: nativeAddress)
    }

    public private(set) var strengthWasClamped: Bool

    fileprivate init(
        owner: GTKFreeView,
        target: GTKView,
        targetAttribute: GTKConstraintAttribute,
        relation: GTKConstraintRelation,
        source: GTKView?,
        sourceAttribute: GTKConstraintAttribute,
        multiplier: Double,
        constant: Double,
        strength: Float,
        materialization: _GTKConstraintMaterialization
    ) {
        self.owner = owner
        self.target = target
        self.source = source
        self.targetAttribute = targetAttribute
        self.relation = relation
        self.sourceAttribute = sourceAttribute
        self.multiplier = multiplier
        self.semanticConstant = constant
        self.semanticStrength = strength
        self.nativeAddress = UInt(bitPattern: materialization.nativeConstraint)
        self.strengthWasClamped = materialization.strength.wasClamped
    }

    public var isActive: Bool {
        nativeConstraint != nil
    }

    public var nativeConstant: Double? {
        nativeConstraint.map(ultra_gtk_constraint_get_constant)
    }

    public var nativeStrength: Int? {
        nativeConstraint.map { Int(ultra_gtk_constraint_get_strength($0)) }
    }

    /// The GTK attribute used by the active native target, if materialized.
    public var nativeTargetAttribute: Int32? {
        nativeConstraint.map { Int32(ultra_gtk_constraint_get_target_attribute($0)) }
    }

    /// The GTK attribute used by the active native source, if materialized.
    public var nativeSourceAttribute: Int32? {
        nativeConstraint.map { Int32(ultra_gtk_constraint_get_source_attribute($0)) }
    }

    package var nativeRelation: Int32? {
        nativeConstraint.map { Int32(ultra_gtk_constraint_get_relation($0)) }
    }

    package var nativeMultiplier: Double? {
        nativeConstraint.map(ultra_gtk_constraint_get_multiplier)
    }

    package func references(_ view: GTKView) -> Bool {
        target === view || source === view
    }

    public func update(constant: Double? = nil, strength: Float? = nil) throws {
        guard let owner, let target, let nativeConstraint else {
            throw GTKConstraintError.structuralConflict(.inactiveHandle)
        }
        let nextConstant = constant ?? semanticConstant
        let nextStrength = strength ?? semanticStrength
        let materialization = try _gtkConstraintMaterialize(
            in: owner,
            target: target,
            targetAttribute: targetAttribute,
            relation: relation,
            source: source,
            sourceAttribute: sourceAttribute,
            multiplier: multiplier,
            constant: nextConstant,
            strength: nextStrength
        )
        guard ultra_gtk_constraint_remove(owner.widgetPointer, nativeConstraint) != 0 else {
            ultra_gtk_constraint_remove(owner.widgetPointer, materialization.nativeConstraint)
            throw GTKConstraintError.structuralConflict(.nativeOperationFailed)
        }
        self.nativeAddress = UInt(bitPattern: materialization.nativeConstraint)
        self.semanticConstant = nextConstant
        self.semanticStrength = nextStrength
        self.strengthWasClamped = materialization.strength.wasClamped
    }

    /// Recomputes the folded native constant from the current GTK margins.
    /// Call after changing a referenced widget's margins through raw GTK APIs.
    public func refresh() throws {
        try update()
    }

    public func remove() {
        guard let nativeConstraint else {
            return
        }
        if let owner {
            if ultra_gtk_constraint_remove(owner.widgetPointer, nativeConstraint) == 0 {
                ultra_gtk_constraint_release(nativeConstraint)
            }
            owner.unregister(self)
        } else {
            ultra_gtk_constraint_release(nativeConstraint)
        }
        self.nativeAddress = nil
    }

    nonisolated deinit {
        guard let nativeAddress else {
            return
        }
        ultra_gtk_constraint_release(OpaquePointer(bitPattern: nativeAddress))
    }

}

@MainActor
public enum GTKConstraint {
    @discardableResult
    public static func install(
        in parent: GTKView,
        target: GTKView,
        targetAttribute: GTKConstraintAttribute,
        relation: GTKConstraintRelation,
        source: GTKView? = nil,
        sourceAttribute: GTKConstraintAttribute = .none,
        multiplier: Double = 1,
        constant: Double = 0,
        strength: Float = 1000
    ) throws -> GTKConstraintHandle {
        guard let freeParent = parent as? GTKFreeView else {
            throw GTKConstraintError.structuralConflict(.parentIsNotFreeContent)
        }
        return try install(
            in: freeParent,
            target: target,
            targetAttribute: targetAttribute,
            relation: relation,
            source: source,
            sourceAttribute: sourceAttribute,
            multiplier: multiplier,
            constant: constant,
            strength: strength
        )
    }

    @discardableResult
    public static func install(
        in parent: GTKFreeView,
        target: GTKView,
        targetAttribute: GTKConstraintAttribute,
        relation: GTKConstraintRelation,
        source: GTKView? = nil,
        sourceAttribute: GTKConstraintAttribute = .none,
        multiplier: Double = 1,
        constant: Double = 0,
        strength: Float = 1000
    ) throws -> GTKConstraintHandle {
        guard ultra_gtk_is_constraint_view(parent.widgetPointer) != 0 else {
            throw GTKConstraintError.structuralConflict(.parentIsNotFreeContent)
        }
        let materialization = try _gtkConstraintMaterialize(
            in: parent,
            target: target,
            targetAttribute: targetAttribute,
            relation: relation,
            source: source,
            sourceAttribute: sourceAttribute,
            multiplier: multiplier,
            constant: constant,
            strength: strength
        )
        let handle = GTKConstraintHandle(
            owner: parent,
            target: target,
            targetAttribute: targetAttribute,
            relation: relation,
            source: source,
            sourceAttribute: sourceAttribute,
            multiplier: multiplier,
            constant: constant,
            strength: strength,
            materialization: materialization
        )
        parent.register(handle)
        return handle
    }
}

#endif
