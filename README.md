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

`UltraGTK` is intentionally independent of `Ultra` and `UltraCore`. It does not introduce a backend-neutral peer model, shadow widget tree, or third-party Swift UI wrapper. `GTKView`, `GTKButton`, `GTKLabel`, `GTKBox`, and `GTKWindow` are native GTK-backed Swift classes and expose same-object native escape through `withNativeObject` / `withNativeWidget`.

The generated M2 bindings and frozen provenance provide the selected GTK4 native foundation. `Tools/GTKGenerator` is maintainer tooling, not ordinary consumer API.

## Native layout foundation

`GTKConstraint` and `GTKFreeView` provide the native GTK / `GtkConstraintLayout` foundation used by Ultra.

- `GTKFreeView` owns native free/content children and constraint lifetime.
- `GTKConstraint` materializes relationships against the native GTK object graph.
- UltraGTK remains the native owner; Ultra sits above it and UltraGTK has no reverse dependency on Ultra.

## GTKBox lifecycle observation

The current P05 release candidate adds subclass lifecycle observation for successful `GTKBox` child mutations while preserving GTKBox as the sole native hierarchy and retention owner.

- public `append(_:)` / `remove(_:)` remain non-open mutation APIs;
- `_didAppendChild(_:)` runs only after a successful retained/native append;
- `_didRemoveChild(_:)` runs only after a successful retained/native remove;
- duplicate/native-alias/invalid-parent append attempts do not publish false success callbacks;
- remove remains exact-wrapper-owned;
- no callback registry, shadow hierarchy, bridge ABI change, or ownership transfer is introduced.

These hooks are intentionally narrow infrastructure for higher-level consumers such as Ultra's `UStackView`.

## Release identity

At the start of this P05 publication preparation, the authoritative published boundary was annotated tag `3.0.0-alpha.6` at commit `c84da5090baef46c4e95ac9dd81bb985aeed077e`.

This source snapshot is prepared for the intended next prerelease `3.0.0-alpha.7`. Source text alone does **not** assert that the tag has been created or pushed; the actual annotated Git tag and remote ref are authoritative for publication state.

## Validation boundary

For the P05 GTKBox lifecycle candidate:

- Swift 6.3.3 build PASS; focused 5/5; full 62/62.
- Swift 6.4.0 build PASS; focused 5/5; full 62/62.
- candidate-attributable warnings: zero.
- real logged-in Ubuntu Wayland validation: PASS on both toolchains.
- disposable downstream Ultra/GTK compatibility proof: PASS on both toolchains.
- final independent implementation audit: CLEAN, 100/100 required checks plus 7/7 additional checks.

No broad GTK support claim follows from this milestone alone.

Commit, tag, remote, push, and publication actions remain governed by explicit release gates.
