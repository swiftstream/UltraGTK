# UltraGTK — GTK-native foundation

**Validation provenance:** UltraGTK is a native GTK4/GObject foundation package. Production support is determined by explicit validation, independent audit, release, and publication gates rather than source bytes alone.

The native-first topology is:

```text
GTK4 / GObject
    ↑
UltraGTK
    ↑
Ultra
    ↑
application
```

`UltraGTK` is intentionally independent of `Ultra` and `UltraCore`. It does not introduce a backend-neutral peer model, shadow widget tree, or third-party Swift UI wrapper. `GTKView`, `GTKButton`, `GTKLabel`, `GTKEntry`, `GTKBox`, `GTKScrolledWindow`, `GTKAdjustment`, `GTKSpinner`, `GTKSwitch`, `GTKWindow`, `GTKNotebook`, `GTKListScrollView`, and `GTKPicture` are native GTK-backed Swift classes and expose native identity through the curated wrapper boundary. `GTKTexture` completes the image foundation as an immutable, thread-safe `GdkTexture` wrapper boundary.

The generated M2 bindings and frozen provenance provide the selected GTK4 native foundation. `Tools/GTKGenerator` is maintainer tooling, not ordinary consumer API.

## Native graphics canvas (development branch)

`GTKGraphicsCanvas` is a narrow native substrate for Ultra's `UGraphicsView`, not a second application-facing graphics framework. One custom GtkWidget owns native natural measurement, allocation, map/unmap and scale facts. Its snapshot vfunc appends one retained immutable GskRenderNode; native GTK owns presentation. The Ultra SPI attachment lease uses the existing runtime owner and native frame clock, parks when not needed, protects reentrant replacement with exact registration identity and retires before runtime shutdown. The canvas does not own CALayer, animation evaluation, shared RenderSession or BodyBuilder, and UltraGTK has no dependency on UltraGraphics.

The graphics-specific minimum capability is GTK 4.10 with the required native mask symbol; unsupported graphics construction fails explicitly without raising the general UltraGTK minimum. Actual local qualification used Swift 6.3.3 on ARM64 Ubuntu, GTK 4.14.5 and Wayland: final canvas 4/4 and downstream graphics view 9/9, sensitive F01–F03 regressions, ordinary public App.main with normal exit. Independent final audit CLEAN. This is locally accepted development source, not a new published version or a full GTK version/toolchain matrix. Applications should use Ultra's unified graphics API rather than the canvas SPI.

## Native layout foundation

`GTKConstraint` and `GTKFreeView` provide the native GTK / `GtkConstraintLayout` foundation used by Ultra.

- `GTKFreeView` owns native free/content children and constraint lifetime.
- `GTKConstraint` materializes relationships against the native GTK object graph.
- Legacy `strength: Float` remains the normalized/clamped `1...1000` surface; legacy `1000` remains native GTK `MEDIUM`, not `REQUIRED`.
- `GTKConstraintNativeStrength` exposes the named GTK-native solver strengths exactly: `weak = 1`, `medium = 1000`, `strong = 1_000_000_000`, `required = 1_001_001_000`.
- Constant/strength updates preserve the active normalized/native request mode. Native replacement is constructed detached, the old constraint is proven in the exact parent layout and detached, then the replacement is retained and attached; conflicting REQUIRED equalities are never attached simultaneously.
- Nested rooted constraint views are primed post-order before first presentation and after successful rooted child/constraint lifecycle mutations so native natural-size measurement stays current.
- Successful rooted constraint replacement/removal rebuilds the mutated constraint host and only constraint-layout ancestors with fresh `GtkConstraintLayout` managers while preserving the same native widgets, child parentage, and surviving native constraint pointers.
- Foreign-layout constraint removal fails closed before detach, and observer/snapshot ownership remains balanced across manager rebuild.
- UltraGTK remains the native owner; Ultra sits above it and UltraGTK has no reverse dependency on Ultra.

## GTKBox lifecycle and hierarchy safety

`GTKBox` exposes narrow post-success child lifecycle observation while remaining the sole owner of native hierarchy mutation and retained child ownership.

- public `append(_:)` / `remove(_:)` remain non-open mutation APIs;
- `_didAppendChild(_:)` runs only after a successful retained/native append;
- `_didRemoveChild(_:)` runs only after a successful retained/native remove;
- duplicate/native-alias/already-parented append attempts do not publish false success callbacks;
- `append(_:)` rejects direct, deeper, and native-alias ancestor candidates before native mutation;
- native ancestry traversal is cycle-safe, repeat-detecting, and fail-closed;
- rejected ancestor append does not mutate native hierarchy, retained children, or append hooks;
- remove remains exact-wrapper-owned.

These semantics support higher-level consumers such as Ultra's `UStackView` without introducing a shadow hierarchy.

## GTKEntry text input foundation

The published text-input foundation provides a public native `GTKEntry` wrapper and a narrow editable-change signal connection surface while preserving UltraGTK ownership of native GTK/GObject details.

- `GTKEntry` owns one authoritative `GtkEntry` object;
- owned, borrowed, and floating native adoption paths preserve same-object identity and explicit ownership provenance;
- `text` round-trips NUL-free Unicode through GTK editable text APIs;
- embedded U+0000 is rejected before C-string/native mutation;
- `isTextVisible` maps directly to the native GtkEntry text-visibility getter/setter on the same native object; `false` selects native secure/password presentation and `true` restores ordinary visible text;
- changing `isTextVisible` does not introduce shadow state, a second native object, ownership/refcount mutation, signal/State binding, layout behavior, or password-storage policy;
- `GTKSignalConnection.connectChanged` binds editable change delivery to `GTKMainActorRuntime`;
- explicit disconnect is idempotent and prevents later delivery according to the accepted signal-lifecycle model;
- generated handles remain implementation detail and are not exposed through the public wrapper API.

Product-level `USecureTextField`, shared secure-entry semantics, and any higher-level echo policy remain above UltraGTK.

## GTK scrolling foundation

The published scrolling foundation provides a public native scrolling/container substrate without moving product-level scrolling semantics into UltraGTK.

- `GTKScrolledWindow` owns one authoritative native GtkScrolledWindow object;
- curated child replacement/removal preserves Swift/native ownership and exact native hierarchy truth;
- reciprocal ancestor insertion is rejected before native mutation and ancestry traversal is cycle-safe;
- `GTKAdjustment` exposes the accepted native adjustment truth needed by higher-level consumers;
- `GTKSignalConnection` supports the admitted adjustment value-change connection surface;
- scroll policy maps through the curated public UltraGTK boundary;
- nested scrolling/container composition is supported without requiring additional public sizing API;
- generated M2 expansion is not required for this foundation.

Ultra owns product-level `UScrollView` and any future scroll-stack semantics above this native foundation.

## GTK spinner native foundation

The accepted activity-indicator substrate provides a public native `GTKSpinner` wrapper without moving product-level activity-indicator policy into UltraGTK.

- `GTKSpinner` is an open `GTKView` subclass backed by one authoritative native `GtkSpinner`;
- construction uses `gtk_spinner_new()` and the existing exact-once GObject ownership path;
- `start()` and `stop()` expose the curated native spinning commands;
- `isVisible` maps only the spinner-specific native visibility truth;
- no public spinning getter, signal surface, hides-when-stopped policy, State integration, or product-level `UActivityIndicator` behavior is introduced here;
- no bridge ABI or generated M2 expansion is required.

Ultra owns any future Linux `UActivityIndicator` product semantics above this native foundation.

## GTK image foundation

The published GTK image foundation provides a narrow native image substrate without moving product-level image semantics into UltraGTK.

- `GTKTexture` loads from a trusted local file path only;
- `GTKTexture` wraps an immutable, thread-safe `GdkTexture` payload behind a no-mutation wrapper boundary and exposes native width/height truth;
- `GTKPicture` is a `GTKView` subclass backed by one authoritative `GtkPicture`;
- an assigned `GTKPicture.texture` retains the exact `GTKTexture` Swift wrapper identity, and the underlying native paintable identity corresponds to the exact assigned texture;
- the `GtkPicture` native identity remains stable across payload replacement, and setting `nil` clears the payload with ownership semantics that remain native-first;
- content fit is limited to `fill` and `contain`;
- GTK >=4.8 uses the native `GtkContentFit` path and GTK <4.8 uses the legacy keep-aspect-ratio compatibility path;
- `canShrink` is supported;
- natural measurement follows the assigned texture dimensions and updates on replacement.

Generic `GdkPaintable` API, network loading, `Data` loading, GResource loading, animation loading, tint/template semantics, aspectFill/cover semantics, clipping policy, and product-level `UImage` semantics are not provided by this foundation.

## GtkSwitch native foundation

The accepted GtkSwitch foundation provides the narrow native switch substrate needed by higher-level Ultra products without moving product state policy into UltraGTK.

- `GTKSwitch` owns one authoritative native `GtkSwitch` through the existing GObject ownership model;
- `GTKSwitch.isActive` maps directly to native `GtkSwitch.active` truth for get/set;
- `GTKSignalConnection.connectActiveNotify` observes native `notify::active` through the existing `GTKMainActorRuntime` and signal-lifetime machinery;
- effective programmatic native active changes are observable through that native notification path;
- same-value setter behavior follows the installed GTK implementation; UltraGTK neither synthesizes notifications nor adds deduplication policy;
- explicit disconnect remains idempotent and prevents later callback delivery according to the accepted signal-lifecycle contract;
- there is no shadow Bool truth and no second native switch;
- backend `state` / `state-set` is not exposed as public switch policy;
- this milestone introduces no Ultra State storage, product `onChange` storage, or feedback-suppression policy;
- product-level Linux `UToggle` remains an Ultra responsibility above this foundation.

Forced native-notify liveness evidence used during validation is observability evidence only; it is not described as user interaction and does not imply that same-value setters must emit.

## GTK notebook and tab tear-out foundation

The notebook foundation exposes one authoritative native `GtkNotebook` through `GTKNotebook`. It provides native page identity, ordering, selection, group membership, scrollability, and per-page reorderable/detachable flags. Native child insertion rejects unsafe hierarchy/alias relationships. UltraGTK does not maintain a second logical tab collection.

```swift
let notebook = GTKNotebook()
let page = GTKButton("Content")
let label = GTKLabel("Project")

notebook.groupName = "project-tabs"
notebook.isScrollable = true
notebook.appendPage(page, label: label)
notebook.setTabReorderable(true, for: page)
notebook.setTabDetachable(true, for: page)
```

`GTKNotebookSignalConnection` provides typed page-added, page-removed, page-reordered, switch-page, raw create-window and window close-request observation. The raw return-valued create-window bridge remains faithful to GTK. `GTKNotebookTearOutConnection` combines that native route with an exact-page, exact-drag, source-root-leave, post-signal cancellation fallback for Wayland. An explicit destination/drop attempt, a successful transfer, user cancellation, or stale identity does not become fallback tear-out. The callback may return nil to leave the page in its source notebook; a successful fallback moves the exact page and tab label, preserves tab flags and selects it in the destination.

A semantic tear-out connection requires a notebook rooted in a native window and an active runtime. Keep its connection and destination window/notebook ownership alive as appropriate, and disconnect during teardown. Do not install a competing raw create-window destination provider for the same semantic route.

`GTKMainActorRuntime.scheduleNativeIdle` provides cancellable, generation-validated, one-shot default-main-context work, fenced against premature execution inside the active native callback/signal emission. Typed connections and semantic tear-out preserve explicit callback lifetime and disconnect semantics.

The accepted local implementation is `3d98314d42c33dcb7cc371a43d6364127e11a2e8`. Swift 6.3.3 Ubuntu validation passed (279 total tests, four established material-gate skips, zero failures). The accepted real-Wayland evidence covers reorder, selection, same-group transfer, different-group isolation, semantic tear-out through the reconciled fallback, close veto/allow and teardown. The final ordering-fence correction is accepted by independent source review and deterministic regression tests together with independently approved reuse of the preceding physical evidence; the corrected binary was not physically rerun. The downstream declarative Ultra WindowTabGroup candidate has separately passed G2/G3 qualification and independent final audit; publication and exact remote-pin integration are separate gates. This package provides the native foundation, not the declarative Ultra API.

## GTK native list virtualization foundation

`GTKListScrollView` is the accepted native virtualized-list substrate consumed by Ultra's declarative GTK `UList`.

- one authoritative `GtkScrolledWindow` owns one permanent internal `GtkListView -> GtkNoSelection -> GListStore` document;
- callers cannot replace that internal list document through the public Swift API;
- native row membership uses opaque `GTKListRowToken` identity rather than application values or native positions;
- GTK factory bind lazily materializes row roots for bound tokens, and unbind detaches the exact native child before the recycled list item is reused;
- `GTKListModelTransaction` applies bounded exact token insertion/removal/reconfigure operations and validates native order/count after structural mutation;
- public list-native support includes row count/order checks, bound-row geometry, authoritative scroll adjustments, and native nearest scrolling;
- GTK >=4.12 uses `gtk_list_view_scroll_to`; GTK <4.12 keeps the public `list.scroll-to-item` action compatibility path;
- aligned navigation work is owned by one runtime tick transaction and one balanced retained `GdkFrameClock` UPDATE lease per active operation;
- replacement, map-generation change, unmap/remap, runtime shutdown/detach, destruction, and explicit cancellation retire the exact active callback/lease;
- UltraGTK does not own State, collection deltas/snapshots, dynamic section FIFO policy, declarative `UList`, or product-level navigation semantics.

The accepted local implementation is `265ee182780a6049826c3c7ce8c9a4f44937ff92` — **🪚 Add native `GTKListScrollView` virtualization**. Publication and downstream exact-pin qualification remain separate gates.
## GTK one-axis layout alignment foundation

The accepted one-axis alignment helpers expose the smallest native surface needed by higher-level stack/layout code without moving product semantics into UltraGTK.

- `GTKLayout.centerHorizontally(_:)` maps only the authoritative widget's native `halign` to GTK `CENTER`;
- `GTKLayout.centerVertically(_:)` maps only the authoritative widget's native `valign` to GTK `CENTER`;
- the opposite axis remains unchanged by each one-axis helper;
- the existing `GTKLayout.center(_:)` API and its two-axis behavior remain unchanged;
- the helpers reuse the existing borrowed widget handle and generated native calls rather than exposing `GTKNativeCalls` or creating another wrapper/state layer;
- no widget identity, parent/child hierarchy, ownership, refcount, runtime-generation, or signal-lifetime behavior changes.

The accepted local implementation is `d053778727b3c7d1932dc272697e6d42bbefb591` — **🪚 Add one-axis GTK alignment**.

Native validation used Swift 6.3.3 on Ubuntu 24.04.5 ARM64 with GTK 4.14.5 and the logged-in Wayland session: 11 focused layout tests passed; the full UltraGTK suite passed 291 tests with four established skips and zero failures. Downstream Ultra separately validated its portable stack `.alignment(.center)` lowering against this local commit, but canonical exact-pin integration remains blocked until publication.

## Release identity

RELEASE_SNAPSHOT=`3.0.0-alpha.19`
PREVIOUS_RELEASE=`3.0.0-alpha.18`
PREVIOUS_RELEASE_TARGET=`4a8efa7e722de725a387af51e8bf03f450687672`
ACCEPTED_LOCAL_FOUNDATION=`d053778727b3c7d1932dc272697e6d42bbefb591`

The established published `3.0.0-alpha.18` boundary contains the accepted GTK native-list virtualization foundation and is the exact dependency currently consumed by canonical Ultra. This prepared `3.0.0-alpha.19` snapshot adds only the accepted one-axis GTK layout-alignment helpers above that published boundary.

The future annotated `3.0.0-alpha.19` tag and its remote target will establish publication identity only after a separate explicit maintainer publication gate. A README, local implementation commit, or local release-preparation commit alone is not publication evidence. Downstream Ultra must separately resolve and qualify the exact published `3.0.0-alpha.19` dependency before its GTK stack-alignment lowering can be canonically committed.

## Validation boundary

For the accepted one-axis GTK layout-alignment candidate:

- canonical implementation commit: `d053778727b3c7d1932dc272697e6d42bbefb591`;
- previous published tag: annotated `3.0.0-alpha.18` -> `4a8efa7e722de725a387af51e8bf03f450687672`;
- canonical GTK toolchain: Swift 6.3.3;
- Ubuntu 24.04.5 ARM64 / GTK 4.14.5 / logged-in Wayland;
- focused UltraGTK layout tests: 11 passed;
- full UltraGTK suite: 291 passed, 4 skipped, 0 failures;
- `git diff --check`: clean before the implementation commit;
- downstream Ultra local sibling qualification: 7 GTK stack-alignment tests, 13 affected stack regressions, and 415-test GTK-trait suite with 2 established skips and 0 failures;
- downstream Ultra `Package.swift` was restored byte-for-byte to `isLocalDevelopment = false` after that local qualification;
- no published `3.0.0-alpha.19` identity or canonical Ultra alpha.19 pin is claimed yet.

The secure-text foundation was published in `3.0.0-alpha.15`; GtkSwitch is included in `3.0.0-alpha.16`; the notebook foundation is included in `3.0.0-alpha.17`; and the GTKList virtualization foundation is included in the published `3.0.0-alpha.18` boundary. The one-axis layout-alignment helpers are prepared for `3.0.0-alpha.19` but are not published by this documentation change.

UltraGTK provides only the native one-axis primitive. Portable `UStackAlignment`, stack orientation/cross-axis semantics, State policy, and product-level stack behavior remain owned by Ultra.

Commit, tag, remote, push, and publication actions remain governed by explicit release gates.
