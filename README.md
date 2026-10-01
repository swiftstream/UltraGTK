# UltraGTK — GTK-native foundation candidate

**Validation provenance:** this package is a pre-publication GTK-native foundation. Production support is determined by the project's explicit validation, audit, release, and publication process, not by source bytes alone.

The native-first topology is:

```text
GTK4 / GObject
    ↑
UltraGTK
    ↑
UIKitUltra / Ultra
    ↑
application
```

`UltraGTK` is intentionally independent of `Ultra` and `UltraCore`. It does not contain the old `GTKPrimitiveAdapter*` / `_GTKMaterializableView` object model, a backend-neutral peer SPI, consumer registration, representable wrappers as the ordinary path, or a shadow render tree. `GTKView`, `GTKButton`, `GTKLabel`, `GTKBox`, and `GTKWindow` are native GTK-backed Swift classes and expose same-object native escape through `withNativeObject` / `withNativeWidget`.

The generated M2 bindings and frozen provenance provide the selected GTK4 native foundation. `Tools/GTKGenerator` is maintainer tooling, not ordinary consumer API.

## Current local constraint foundation

The current local `main` source also contains `GTKConstraint` and `GTKFreeView`.

- `GTKFreeView` owns native free/content children and constraint lifetime.
- `GTKConstraint` materializes constraint relationships against the native GTK object graph through the GTK4 `GtkConstraintLayout` foundation.
- This remains UltraGTK-owned native infrastructure; UIKitUltra/Ultra sits above UltraGTK and UltraGTK does not gain a reverse dependency.

This constraint/free-view milestone is locally committed but is not yet published.

## Published dependency boundary

`3.0.0-alpha.5` remains the currently published/tagged UltraGTK dependency boundary.

The local constraint milestone has completed fresh Swift 6.3.3 / Swift 6.4 GTK4 validation and focused UIKitUltra compatibility validation on Ubuntu ARM64. It still requires an independent whole-milestone audit and the explicit release/tag/push gates before any newer published dependency can be claimed.

No broad GTK support claim follows from the current local source.

## Validation boundary

The release-candidate validation completed on Ubuntu 24.04 ARM64 with GTK4 4.14.5: the full UltraGTK suite passed under Swift 6.3.3 and Swift 6.4.0, and the focused cross-package UIKitUltra GTK materializer suite passed against the exact local UltraGTK source under both toolchains. This evidence establishes validation readiness only; publication still depends on the independent audit and explicit release gates.

Commit, tag, remote, push, and publication actions are governed by the project's explicit release process; these source bytes do not by themselves authorize or certify a release.
