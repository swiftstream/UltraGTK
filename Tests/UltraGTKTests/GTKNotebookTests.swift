import UltraCGTK
import UltraGTKBridge
import XCTest
@testable import UltraGTK

private final class GTKNotebookFinalizationCounter {
    var count = 0
}

private let gtkNotebookFinalizationCallback: UltraGTKWeakNotify = { data, _ in
    guard let data else { return }
    Unmanaged<GTKNotebookFinalizationCounter>.fromOpaque(data).takeUnretainedValue().count += 1
}

@MainActor
private func notebookWidget(_ view: GTKView) -> UnsafeMutablePointer<GtkWidget> {
    UnsafeMutableRawPointer(view.withNativeWidget { $0 }).assumingMemoryBound(to: GtkWidget.self)
}

private func assumeNotebookMainActor(_ body: @MainActor () -> Void) {
    MainActor.assumeIsolated(body)
}

final class GTKNotebookTests: XCTestCase {
    override func setUp() {
        super.setUp()
        gtk_init()
    }

    func testConstructionAndNativeIdentity() {
        assumeNotebookMainActor {
            let notebook = GTKNotebook()
            let widgetPointer = notebook.withNativeWidget { $0 }
            let notebookPointer = notebook.withNativeNotebook { $0 }

            XCTAssertEqual(notebookPointer, widgetPointer)
            XCTAssertEqual(notebook.pageCount, 0)
            XCTAssertEqual(notebook.currentPageIndex, -1)
            XCTAssertNil(notebook.page(at: 0))
        }
    }

    func testInsertAppendCurrentPageReorderAndRemovalUseNativeHierarchy() {
        assumeNotebookMainActor {
            let notebook = GTKNotebook()
            let first = GTKButton("first")
            let second = GTKButton("second")
            let middle = GTKButton("middle")
            let label = GTKLabel("Middle")

            XCTAssertEqual(notebook.appendPage(first), 0)
            XCTAssertEqual(notebook.appendPage(second), 1)
            XCTAssertEqual(notebook.insertPage(middle, label: label, at: 1), 1)
            XCTAssertEqual(notebook.pageCount, 3)
            XCTAssertEqual(notebook.page(at: 0), first.withNativeWidget { $0 })
            XCTAssertEqual(notebook.page(at: 1), middle.withNativeWidget { $0 })
            XCTAssertEqual(notebook.index(of: second), 2)

            notebook.currentPageIndex = 2
            XCTAssertEqual(notebook.currentPageIndex, 2)
            notebook.reorderPage(middle, to: -1)
            XCTAssertEqual(notebook.index(of: middle), 2)
            XCTAssertEqual(notebook.index(of: second), 1)

            notebook.removePage(at: 1)
            XCTAssertEqual(notebook.pageCount, 2)
            XCTAssertEqual(notebook.index(of: second), -1)
            XCTAssertNil(gtk_widget_get_parent(notebookWidget(second)))

            notebook.removePage(at: -1)
            XCTAssertEqual(notebook.pageCount, 1)
            XCTAssertEqual(notebook.index(of: middle), -1)
            XCTAssertNil(gtk_widget_get_parent(notebookWidget(middle)))
            notebook.removePage(at: 20)
            XCTAssertEqual(notebook.pageCount, 1)
        }
    }

    func testGroupScrollableAndPerTabNativeFlags() {
        assumeNotebookMainActor {
            let notebook = GTKNotebook()
            let page = GTKBox()
            let other = GTKButton("other")

            notebook.groupName = "ultra-notebook-group"
            XCTAssertEqual(notebook.groupName, "ultra-notebook-group")
            notebook.groupName = nil
            XCTAssertNil(notebook.groupName)

            notebook.isScrollable = true
            XCTAssertTrue(notebook.isScrollable)
            notebook.isScrollable = false
            XCTAssertFalse(notebook.isScrollable)

            XCTAssertEqual(notebook.appendPage(page), 0)
            XCTAssertFalse(notebook.isTabReorderable(page))
            XCTAssertFalse(notebook.isTabDetachable(page))
            notebook.setTabReorderable(true, for: page)
            notebook.setTabDetachable(true, for: page)
            XCTAssertTrue(notebook.isTabReorderable(page))
            XCTAssertTrue(notebook.isTabDetachable(page))

            // Operations on nonmembers are rejected before GTK's assertion-bearing APIs are called.
            notebook.setTabReorderable(true, for: other)
            notebook.setTabDetachable(true, for: other)
            XCTAssertFalse(notebook.isTabReorderable(other))
            XCTAssertFalse(notebook.isTabDetachable(other))
            notebook.detachTab(other)
            XCTAssertEqual(notebook.pageCount, 1)
        }
    }

    func testDetachTabUsesNativeDetachablePage() {
        assumeNotebookMainActor {
            let notebook = GTKNotebook()
            let page = GTKButton("detachable")
            XCTAssertEqual(notebook.appendPage(page), 0)
            notebook.setTabDetachable(true, for: page)

            // With no create-window destination, GTK removes the page from this notebook.
            notebook.detachTab(page)
            XCTAssertEqual(notebook.index(of: page), -1)
            XCTAssertEqual(notebook.pageCount, 0)
            XCTAssertNil(gtk_widget_get_parent(notebookWidget(page)))
        }
    }

    func testWrongNotebookAndUnsafePageOrLabelInsertionAreRejected() {
        assumeNotebookMainActor {
            let notebook = GTKNotebook()
            let otherNotebook = GTKNotebook()
            let page = GTKButton("page")
            let label = GTKLabel("label")

            XCTAssertEqual(notebook.appendPage(page), 0)
            XCTAssertEqual(otherNotebook.insertPage(page), -1)
            XCTAssertEqual(otherNotebook.pageCount, 0)
            XCTAssertEqual(notebook.index(of: page), 0)

            let parentedPage = GTKBox()
            let parentedLabel = GTKLabel("parented")
            let parent = GTKBox()
            parent.append(parentedPage)
            parent.append(parentedLabel)
            XCTAssertEqual(otherNotebook.insertPage(parentedPage), -1)
            XCTAssertEqual(otherNotebook.insertPage(GTKButton("fresh"), label: parentedLabel), -1)
            XCTAssertEqual(otherNotebook.pageCount, 0)

            // A child that already encloses the notebook would create a native hierarchy cycle.
            let cycleNotebook = GTKNotebook()
            let enclosingBox = GTKBox()
            enclosingBox.append(cycleNotebook)
            XCTAssertEqual(cycleNotebook.appendPage(enclosingBox), -1)
            XCTAssertEqual(cycleNotebook.pageCount, 0)

            // The page and tab label cannot be the same native widget.
            let sameWidgetNotebook = GTKNotebook()
            let sameWidget = GTKLabel("one widget")
            XCTAssertEqual(sameWidgetNotebook.insertPage(sameWidget, label: sameWidget), -1)
            XCTAssertEqual(sameWidgetNotebook.pageCount, 0)

            XCTAssertEqual(notebook.insertPage(GTKButton("negative"), at: -2), -1)
            XCTAssertEqual(notebook.pageCount, 1)
            XCTAssertNil(gtk_widget_get_parent(notebookWidget(label)))
        }
    }

    func testNotebookDoesNotRetainPageWrapperAndRemovalFinalizesNativePageOnce() {
        assumeNotebookMainActor {
            let notebook = GTKNotebook()
            let counter = GTKNotebookFinalizationCounter()
            var page: GTKButton? = GTKButton("lifetime")
            let raw = page!.withNativeWidget { $0 }
            ultra_gtk_object_weak_ref(
                UnsafeMutableRawPointer(raw).assumingMemoryBound(to: GObject.self),
                gtkNotebookFinalizationCallback,
                Unmanaged.passUnretained(counter).toOpaque()
            )

            XCTAssertEqual(notebook.appendPage(page!), 0)
            page = nil
            XCTAssertEqual(counter.count, 0)

            notebook.removePage(at: 0)
            XCTAssertEqual(counter.count, 1)
        }
    }

    func testWindowDestroyReleasesItsRetainedChildWrapper() {
        assumeNotebookMainActor {
            let window = GTKWindow()
            var child: GTKBox? = GTKBox()
            weak let weakChild = child
            window.setChild(child)
            child = nil
            XCTAssertNotNil(weakChild)

            window.destroy()
            XCTAssertNil(weakChild)
        }
    }
}
