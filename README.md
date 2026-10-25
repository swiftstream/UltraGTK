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

`UltraGTK` is intentionally independent of `Ultra` and `UltraCore`. It does not introduce a backend-neutral peer model, shadow widget tree, or third-party Swift UI wrapper. `GTKView`, `GTKButton`, `GTKLabel`, `GTKEntry`, `GTKBox`, `GTKScrolledWindow`, `GTKAdjustment`, and `GTKWindow` are native GTK-backed Swift classes and expose same-object native escape through `withNativeObject` / `withNativeWidget`.

The generated M2 bindings and frozen provenance provide the selected GTK4 native foundation. `Tools/GTKGenerator` is maintainer tooling, not ordinary consumer API.

## Native layout foundation

`GTKConstraint` and `GTKFreeView` provide the native GTK / `GtkConstraintLayout` foundation used by Ultra.

- `GTKFreeView` owns native free/content children and constraint lifetime.
- `GTKConstraint` materializes relationships against the native GTK object graph.
- UltraGTK remains the native owner; Ultra sits above it and UltraGTK has no reverse dependency on Ultra.

## GTKBox lifecycle observation

`GTKBox` exposes narrow post-success child lifecycle observation while remaining the sole owner of native hierarchy mutation and retained child ownership.

- public `append(_:)` / `remove(_:)` remain non-open mutation APIs;
- `_didAppendChild(_:)` runs only after a successful retained/native append;
- `_didRemoveChild(_:)` runs only after a successful retained/native remove;
- duplicate/native-alias/invalid-parent append attempts do not publish false success callbacks;
- remove remains exact-wrapper-owned.

These hooks support higher-level consumers such as Ultra's `UStackView` without introducing a shadow hierarchy.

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

The current scrolling candidate adds a public native scrolling/container foundation without moving product-level scrolling semantics into UltraGTK.

- `GTKScrolledWindow` owns one authoritative native GtkScrolledWindow object;
- curated child replacement/removal preserves Swift/native ownership and exact native hierarchy truth;
- reciprocal ancestor insertion is rejected before native mutation and ancestry traversal is cycle-safe;
- `GTKAdjustment` exposes the accepted native adjustment truth needed by higher-level consumers;
- `GTKSignalConnection` supports the admitted adjustment value-change connection surface;
- scroll policy maps through the curated public UltraGTK boundary;
- nested scrolling/container composition is supported without requiring additional public sizing API;
- generated M2 expansion is not required for this foundation.

This foundation remains below Ultra's future product-level `UScrollView` and scroll-stack semantics. It does not itself freeze State directionality, scroll-position product API, indicator conveniences, or the exact first Ultra scrolling product breadth.

## Release identity

At the start of this scrolling publication preparation, the authoritative published boundary is annotated tag `3.0.0-alpha.8` at commit `6b4c919e7f9de03816c1fbec57a4f7f07545d9e8`.

This source snapshot is prepared for the intended next prerelease `3.0.0-alpha.9`. Source text alone does **not** assert that the tag has been created or pushed; the actual annotated Git tag and remote ref are authoritative for publication state.

## Validation boundary

For the GTK scrolling native foundation candidate:

- Swift 6.3.3: GTKScrolledWindowTests 31/31; GTKSignalConnectionTests 29/29; full suite 125/125.
- Swift 6.4.0: same 31/31 + 29/29 + 125/125 matrix.
- candidate-attributable compiler warnings: zero.
- real logged-in Wayland validation: 71 PASS / 0 FAIL on default and pinned Wayland runs.
- native scrolling range, nested scrolling range, adjustment value-change and disconnect behavior: PASS.
- public-only downstream consumer proof: 56 PASS / 0 FAIL.
- downstream scroll-foundation sufficiency: PASS.
- no additional UltraGTK foundation is required for the accepted future scroll-stack product direction.
- final independent implementation audit: CLEAN, 84/84 required checks.

No broad GTK support claim follows from this native-foundation milestone alone.

Commit, tag, remote, push, and publication actions remain governed by explicit release gates.
