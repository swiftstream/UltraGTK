# UltraGTK — H3 Gate C01 experimental candidate

**Validation provenance:** this package was developed and validated as a pre-publication candidate to test native GTK inheritance, ownership, object identity, SwiftPM external-package isolation, and end-to-end integration with disposable copies. Production support is determined by the project's explicit release process, not by these source bytes alone.

The native-first topology under test is:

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

The generated M2 bindings and frozen provenance are copied into this candidate for the selected GTK4 closure. `Tools/GTKGenerator` is maintainer tooling, not ordinary consumer API.

## Validation boundary

The frozen C01 contract requires exact Swift 6.3.3 and 6.4.0 validation on Ubuntu 24.04 ARM64 with GTK4/Wayland, plus focused Apple isolation validation using Xcode 27 / Swift 6.4 and Xcode 26.6 / Swift 6.3.3. Passing those experiments does not establish production readiness.

Commit, tag, remote, push, and publication actions are governed by the project's explicit release process; these source bytes do not by themselves authorize or certify a release.
