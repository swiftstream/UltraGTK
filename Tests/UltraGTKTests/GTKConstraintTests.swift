import XCTest
import UltraCGTK
import UltraGTKBridge
@testable import UltraGTK

@MainActor
private func constraintNativeWidget(_ view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    view.withNativeWidget { pointer in
        UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: GtkWidget.self)
    }
}

final class GTKConstraintTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testCreatesEachRelationAndRemovesByNativeHandle() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)

            var handles: [GTKConstraintHandle] = []
            for relation in GTKConstraintRelation.allCases {
                let handle = try! GTKConstraint.install(
                    in: parent,
                    target: child,
                    targetAttribute: .top,
                    relation: relation,
                    source: parent,
                    sourceAttribute: .top,
                    constant: 10,
                    strength: 750
                )
                handles.append(handle)
            }

            XCTAssertEqual(parent.constraintCount, 3)
            XCTAssertEqual(handles.map(\.nativeRelation), GTKConstraintRelation.allCases.map { Optional($0.rawValue) })
            XCTAssertEqual(handles.map(\.nativeStrength), [750, 750, 750])

            handles[1].remove()
            XCTAssertFalse(handles[1].isActive)
            XCTAssertEqual(parent.constraintCount, 2)
            handles[0].remove()
            handles[2].remove()
            XCTAssertEqual(parent.constraintCount, 0)
        }
    }

    func testUpdatesConstantAndStrengthWithoutLeavingDuplicateConstraints() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            let handle = try! GTKConstraint.install(
                in: parent,
                target: child,
                targetAttribute: .width,
                relation: .equal,
                source: parent,
                sourceAttribute: .width,
                multiplier: 0.5,
                constant: 10,
                strength: 500
            )

            XCTAssertEqual(handle.nativeConstant, 10)
            XCTAssertEqual(handle.nativeStrength, 500)
            XCTAssertEqual(handle.nativeMultiplier, 0.5)
            XCTAssertEqual(parent.constraintCount, 1)

            try! handle.update(constant: 25)
            XCTAssertEqual(handle.nativeConstant, 25)
            XCTAssertEqual(handle.nativeStrength, 500)
            XCTAssertEqual(parent.constraintCount, 1)

            try! handle.update(strength: 750)
            XCTAssertEqual(handle.nativeConstant, 25)
            XCTAssertEqual(handle.nativeStrength, 750)
            XCTAssertEqual(parent.constraintCount, 1)
        }
    }

    func testStrengthMappingPartitionsFiniteAndNonFiniteInputs() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)

            // R01: legacy 750 is forwarded unclamped.
            let exact = try! GTKConstraint.install(in: parent, target: child, targetAttribute: .width, relation: .equal, strength: 750)
            XCTAssertEqual(exact.nativeStrength, 750)
            XCTAssertFalse(exact.strengthWasClamped)
            exact.remove()

            // R02: legacy 1000 is native MEDIUM (1000), never REQUIRED (1001001000).
            let medium = try! GTKConstraint.install(in: parent, target: child, targetAttribute: .height, relation: .equal, strength: 1000)
            XCTAssertEqual(medium.nativeStrength, 1000)
            XCTAssertNotEqual(medium.nativeStrength, Int(GTKConstraintNativeStrength.required.rawValue))
            XCTAssertFalse(medium.strengthWasClamped)
            medium.remove()

            let weak = try! GTKConstraint.install(in: parent, target: child, targetAttribute: .width, relation: .equal, strength: 0.5)
            XCTAssertEqual(weak.nativeStrength, 1)
            XCTAssertTrue(weak.strengthWasClamped)
            weak.remove()

            // R03: legacy 1500 clamps down to native MEDIUM.
            let high = try! GTKConstraint.install(in: parent, target: child, targetAttribute: .width, relation: .equal, strength: 1500)
            XCTAssertEqual(high.nativeStrength, 1000)
            XCTAssertTrue(high.strengthWasClamped)
            high.remove()

            // R22: invalid legacy strength input still fails closed.
            for invalid in [Float.nan, Float(0), -Float.infinity] {
                do {
                    _ = try GTKConstraint.install(in: parent, target: child, targetAttribute: .width, relation: .equal, strength: invalid)
                    XCTFail("invalid strength should be a structural conflict")
                } catch {
                    XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.invalidStrength))
                }
            }
            XCTAssertEqual(parent.constraintCount, 0)

            do {
                _ = try GTKConstraint.install(in: parent, target: child, targetAttribute: .none, relation: .equal)
                XCTFail("none should not be a valid target attribute")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.invalidTargetAttribute))
            }

            // R04: legacy +infinity clamps down to native MEDIUM.
            let positiveInfinity = try! GTKConstraint.install(in: parent, target: child, targetAttribute: .width, relation: .equal, strength: Float.infinity)
            XCTAssertEqual(positiveInfinity.nativeStrength, 1000)
            XCTAssertTrue(positiveInfinity.strengthWasClamped)
        }
    }

    func testAttributeProjectionAndSignedMarginFolding() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let target = GTKLabel("target")
            let source = GTKLabel("source")
            parent.append(target)
            parent.append(source)
            let parentPointer = constraintNativeWidget(parent)
            let targetPointer = constraintNativeWidget(target)
            let sourcePointer = constraintNativeWidget(source)
            gtk_widget_set_margin_top(targetPointer, 7)
            gtk_widget_set_margin_bottom(targetPointer, 9)
            gtk_widget_set_margin_start(targetPointer, 10)
            gtk_widget_set_margin_end(targetPointer, 4)
            gtk_widget_set_margin_start(sourcePointer, 6)
            gtk_widget_set_margin_end(sourcePointer, 3)
            gtk_widget_set_margin_bottom(sourcePointer, 9)
            gtk_widget_set_direction(targetPointer, GTK_TEXT_DIR_LTR)
            gtk_widget_set_direction(sourcePointer, GTK_TEXT_DIR_LTR)

            let topMargin = try! GTKConstraint.install(in: parent, target: target, targetAttribute: .topMargin, relation: .equal, source: parent, sourceAttribute: .top, constant: 10)
            XCTAssertEqual(topMargin.nativeTargetAttribute, Int32(GTK_CONSTRAINT_ATTRIBUTE_TOP.rawValue))
            XCTAssertEqual(topMargin.nativeConstant, 3)
            topMargin.remove()

            let bottomMargin = try! GTKConstraint.install(in: parent, target: target, targetAttribute: .bottomMargin, relation: .equal, source: parent, sourceAttribute: .bottom, constant: 10)
            XCTAssertEqual(bottomMargin.nativeTargetAttribute, Int32(GTK_CONSTRAINT_ATTRIBUTE_BOTTOM.rawValue))
            XCTAssertEqual(bottomMargin.nativeConstant, 19)
            bottomMargin.remove()

            let sourceLeading = try! GTKConstraint.install(in: parent, target: target, targetAttribute: .leading, relation: .equal, source: source, sourceAttribute: .leadingMargin, multiplier: 2, constant: 10)
            XCTAssertEqual(sourceLeading.nativeSourceAttribute, Int32(GTK_CONSTRAINT_ATTRIBUTE_START.rawValue))
            XCTAssertEqual(sourceLeading.nativeConstant, 22)
            sourceLeading.remove()

            let targetTrailing = try! GTKConstraint.install(in: parent, target: target, targetAttribute: .trailingMargin, relation: .equal, source: source, sourceAttribute: .right, constant: 0)
            XCTAssertEqual(targetTrailing.nativeTargetAttribute, Int32(GTK_CONSTRAINT_ATTRIBUTE_END.rawValue))
            XCTAssertEqual(targetTrailing.nativeSourceAttribute, Int32(GTK_CONSTRAINT_ATTRIBUTE_RIGHT.rawValue))
            XCTAssertEqual(targetTrailing.nativeConstant, 4)
            targetTrailing.remove()

            let bothMargins = try! GTKConstraint.install(in: parent, target: target, targetAttribute: .topMargin, relation: .equal, source: source, sourceAttribute: .bottomMargin, multiplier: 2, constant: 10)
            XCTAssertEqual(bothMargins.nativeConstant, -15)
            bothMargins.remove()

            let centerMargins = try! GTKConstraint.install(in: parent, target: target, targetAttribute: .centerXWithinMargins, relation: .equal, source: parent, sourceAttribute: .centerX, constant: 10)
            XCTAssertEqual(centerMargins.nativeTargetAttribute, Int32(GTK_CONSTRAINT_ATTRIBUTE_CENTER_X.rawValue))
            XCTAssertEqual(centerMargins.nativeConstant, 7)
            centerMargins.remove()

            XCTAssertEqual(gtk_widget_get_parent(targetPointer), parentPointer)
            XCTAssertEqual(gtk_widget_get_parent(sourcePointer), parentPointer)
        }
    }

    func testRefreshingChangedMarginsRecomputesNativeConstantWithoutDuplicates() throws {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let target = GTKLabel("target")
            let source = GTKLabel("source")
            parent.append(target)
            parent.append(source)
            GTKLayout.setAllSidesMargin(4, on: target)
            GTKLayout.setAllSidesMargin(6, on: source)
            gtk_widget_set_direction(constraintNativeWidget(target), GTK_TEXT_DIR_LTR)
            gtk_widget_set_direction(constraintNativeWidget(source), GTK_TEXT_DIR_LTR)

            let handle = try! GTKConstraint.install(
                in: parent,
                target: target,
                targetAttribute: .trailingMargin,
                relation: .equal,
                source: source,
                sourceAttribute: .leadingMargin,
                multiplier: 2,
                constant: 10
            )

            XCTAssertEqual(handle.nativeConstant, 26)
            XCTAssertEqual(parent.constraintCount, 1)

            GTKLayout.setAllSidesMargin(8, on: target)
            try! parent.refreshConstraints(referencing: target)
            XCTAssertEqual(handle.nativeConstant, 30)
            XCTAssertEqual(parent.constraintCount, 1)

            GTKLayout.setAllSidesMargin(9, on: source)
            try! parent.refreshConstraints(referencing: source)
            XCTAssertEqual(handle.nativeConstant, 36)
            XCTAssertEqual(parent.constraintCount, 1)
        }
    }

    func testRefreshingBothMarginAttributesUsesCurrentSignedProjections() throws {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let target = GTKLabel("target")
            let source = GTKLabel("source")
            parent.append(target)
            parent.append(source)
            let targetPointer = constraintNativeWidget(target)
            let sourcePointer = constraintNativeWidget(source)
            gtk_widget_set_margin_top(targetPointer, 7)
            gtk_widget_set_margin_bottom(sourcePointer, 9)

            let handle = try! GTKConstraint.install(
                in: parent,
                target: target,
                targetAttribute: .topMargin,
                relation: .equal,
                source: source,
                sourceAttribute: .bottomMargin,
                multiplier: 2,
                constant: 10
            )
            XCTAssertEqual(handle.nativeConstant, -15)

            gtk_widget_set_margin_bottom(sourcePointer, 3)
            try! parent.refreshConstraints(referencing: source)
            XCTAssertEqual(handle.nativeConstant, -3)

            gtk_widget_set_margin_top(targetPointer, 2)
            try! parent.refreshConstraints(referencing: target)
            XCTAssertEqual(handle.nativeConstant, 2)
            XCTAssertEqual(parent.constraintCount, 1)
        }
    }

    func testUnsupportedAttributesAndSpecializedParentsFailClosed() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            do {
                _ = try GTKConstraint.install(in: parent, target: child, targetAttribute: .baseline, relation: .equal)
                XCTFail("baseline should be a structural conflict")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.unsupportedAttribute(.baseline)))
            }
            XCTAssertEqual(parent.constraintCount, 0)

            let box = GTKBox()
            let boxChild = GTKLabel("box child")
            box.append(boxChild)
            do {
                _ = try GTKConstraint.install(in: box, target: boxChild, targetAttribute: .width, relation: .equal)
                XCTFail("GTKBox should not accept free-layout constraints")
            } catch {
                XCTAssertEqual(error as? GTKConstraintError, .structuralConflict(.parentIsNotFreeContent))
            }
        }
    }

    func testRemovingChildRemovesItsParentOwnedConstraints() {
        MainActor.assumeIsolated {
            let parent = GTKFreeView()
            let child = GTKLabel("child")
            parent.append(child)
            let handle = try! GTKConstraint.install(in: parent, target: child, targetAttribute: .width, relation: .equal, constant: 80)
            XCTAssertEqual(parent.constraintCount, 1)

            parent.remove(child)

            XCTAssertFalse(handle.isActive)
            XCTAssertEqual(parent.constraintCount, 0)
            XCTAssertNil(gtk_widget_get_parent(constraintNativeWidget(child)))
        }
    }
}
