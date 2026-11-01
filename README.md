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

`UltraGTK` is intentionally independent of `Ultra` and `UltraCore`. It does not introduce a backend-neutral peer model, shadow widget tree, or third-party Swift UI wrapper. `GTKView`, `GTKButton`, `GTKLabel`, `GTKEntry`, `GTKBox`, `GTKScrolledWindow`, `GTKAdjustment`, `GTKSpinner`, and `GTKWindow` are native GTK-backed Swift classes and expose same-object native escape through `withNativeObject` / `withNativeWidget`.

The generated M2 bindings and frozen provenance provide the selected GTK4 native foundation. `Tools/GTKGenerator` is maintainer tooling, not ordinary consumer API.

## Native layout foundation

`GTKConstraint` and `GTKFreeView` provide the native GTK / `GtkConstraintLayout` foundation used by Ultra.

- `GTKFreeView` owns native free/content children and constraint lifetime.
- `GTKConstraint` materializes relationships against the native GTK object graph.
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
- `GTKSignalConnection.connectChanged` binds editable change delivery to `GTKMainActorRuntime`;
- explicit disconnect is idempotent and prevents later delivery according to the accepted signal-lifecycle model;
- generated handles remain implementation detail and are not exposed through the public wrapper API.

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

## Release identity

The authoritative published boundary is annotated tag `3.0.0-alpha.10` at commit `597301e2d8f0a637e2408108d8042e27e8d5b45f`.

This source snapshot includes the accepted `GTKSpinner` native foundation and is prepared for the intended next prerelease `3.0.0-alpha.11`. Source text alone does **not** assert that alpha.11 has been created or pushed; the actual annotated Git tag and remote ref are authoritative for publication state.

## Validation boundary

For the `GTKSpinner` native foundation candidate:

- Swift 6.3.3: focused GTKSpinner 19/19; relevant ownership/native-wrapper suites 89/89; full UltraGTKTests 151/151; generator tests 74/74.
- Swift 6.4.0: the same 19/89/151 matrix and generator 74/74 on the exact same accepted candidate bytes.
- candidate-attributable compiler warnings: zero.
- real logged-in Wayland validation: W01-W11 11/11 PASS, zero skipped.
- one authoritative native object and `g_object_ref_sink` ownership: PASS.
- start/stop native spinning truth and visibility round-trip: PASS.
- exact-once native finalization: PASS.
- dual-toolchain compile probes reject unavailable adoption initializer shape and nonisolated construction as intended.
- candidate-attributable GTK/GLib/GDK warning/critical diagnostics: zero through proven-live diagnostic paths.
- final independent implementation audit: CLEAN, 96/96 required checks.

No broad GTK support claim follows from this narrow native-foundation milestone alone.

Commit, tag, remote, push, and publication actions remain governed by explicit release gates.
