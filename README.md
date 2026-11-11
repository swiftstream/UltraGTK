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

`UltraGTK` is intentionally independent of `Ultra` and `UltraCore`. It does not introduce a backend-neutral peer model, shadow widget tree, or third-party Swift UI wrapper. `GTKView`, `GTKButton`, `GTKLabel`, `GTKEntry`, `GTKBox`, `GTKScrolledWindow`, `GTKAdjustment`, `GTKSpinner`, `GTKWindow`, and `GTKPicture` are native GTK-backed Swift classes and expose same-object native escape through `withNativeObject` / `withNativeWidget`. `GTKTexture` completes the image foundation as an immutable, thread-safe `GdkTexture` wrapper boundary.

The generated M2 bindings and frozen provenance provide the selected GTK4 native foundation. `Tools/GTKGenerator` is maintainer tooling, not ordinary consumer API.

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

## Release identity

The authoritative published boundary is annotated tag `3.0.0-alpha.14` at commit `8a819a1a23c9b964da4eceeca4aa82abe0a36d16`.

This source snapshot additionally includes the accepted `GTKEntry.isTextVisible` native prerequisite at commit `cb3ee456326868a84c75ad49ad5790fb100b830f` and is prepared for the intended next prerelease `3.0.0-alpha.15`. Source text alone does **not** assert that alpha.15 has been created, pushed, or published; the actual annotated Git tag and remote ref are authoritative for publication state.

## Validation boundary

For the accepted GTKEntry secure-text-visibility candidate:

- P01-P10: 10/10 PASS.
- Swift 6.3.3: 15 focused tests, 195 full-suite tests, 0 failures; the two historical Wayland material-gate tests remain skipped by their existing gates.
- Swift 6.4: 15 focused tests, 195 full-suite tests, 0 failures on the same accepted bytes; the same two historical skips remain unchanged.
- candidate-attributable compiler warnings: 0.
- candidate-attributable Gtk/GLib warnings or criticals: 0.
- no prerequisite-specific real-Wayland material execution is required for this synchronous native GtkEntry property.
- independent final implementation/evidence audit: CLEAN, A01-A30 = 30/30 PASS.

The published GTK image foundation retains its accepted release boundary at `3.0.0-alpha.14`.

No product-level `USecureTextField` support claim follows from this narrow native-foundation prerequisite alone.

Commit, tag, remote, push, and publication actions remain governed by explicit release gates.
