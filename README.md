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

`UltraGTK` is intentionally independent of `Ultra` and `UltraCore`. It does not introduce a backend-neutral peer model, shadow widget tree, or third-party Swift UI wrapper. `GTKView`, `GTKButton`, `GTKLabel`, `GTKEntry`, `GTKBox`, and `GTKWindow` are native GTK-backed Swift classes and expose same-object native escape through `withNativeObject` / `withNativeWidget`.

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

The current text-input candidate adds a public native `GTKEntry` wrapper and a narrow editable-change signal connection surface while preserving UltraGTK ownership of native GTK/GObject details.

- `GTKEntry` owns one authoritative `GtkEntry` object;
- owned, borrowed, and floating native adoption paths preserve same-object identity and explicit ownership provenance;
- `text` round-trips NUL-free Unicode through GTK editable text APIs;
- embedded U+0000 is rejected before C-string/native mutation;
- `GTKSignalConnection.connectChanged` binds editable change delivery to `GTKMainActorRuntime`;
- explicit disconnect is idempotent and prevents later delivery according to the accepted signal-lifecycle model;
- generated handles remain implementation detail and are not exposed through the public wrapper API.

This foundation is intentionally below Ultra's future product-level text-field semantics. It does not itself define Ultra `UTextField` State directionality, feedback-loop behavior, delegate breadth, or other Apple-specific conveniences.

## Release identity

At the start of this text-input publication preparation, the authoritative published boundary is annotated tag `3.0.0-alpha.7` at commit `4aad288e9a899fa396fe2a41a91e6b2b6c16dc96`.

This source snapshot is prepared for the intended next prerelease `3.0.0-alpha.8`. Source text alone does **not** assert that the tag has been created or pushed; the actual annotated Git tag and remote ref are authoritative for publication state.

## Validation boundary

For the GTKEntry text-input foundation candidate:

- Swift 6.3.3 build PASS; GTKEntryTests 12/12; GTKSignalConnectionTests 17/17; full suite 82/82.
- Swift 6.4.0 build PASS; GTKEntryTests 12/12; GTKSignalConnectionTests 17/17; full suite 82/82.
- candidate-attributable compiler warnings: zero.
- real logged-in Wayland validation: PASS.
- native text mutation produced exactly one changed callback with exact text readback.
- disconnect suppressed later delivery.
- disposable public-consumer proof: PASS using only the public UltraGTK boundary.
- final independent implementation audit: CLEAN, 36/36 required checks.

No broad GTK support claim follows from this native-foundation milestone alone.

Commit, tag, remote, push, and publication actions remain governed by explicit release gates.
