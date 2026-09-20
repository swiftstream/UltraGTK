# UIKitUltra GTK Generator Core

`UltraGTKGeneratorCore` is isolated maintainer tooling for reading selected GObject
Introspection GIR XML and discovering a deterministic, generator-only Native IR.
It has no dependency on the root UIKitUltra package, GTK, pkg-config, or a runtime
introspection library.

Canonical bytes are UTF-8 JSON with LF line endings and exactly one final newline.
Object keys use the exact Swift `String` lexical comparison performed by
`keys.sorted()`; arrays are emitted in the caller's already-canonical order.
This documents the implementation without claiming a separately implemented raw
Unicode-scalar comparator. Physical GIR paths are retained only as read-time
metadata and never enter canonical identity, diagnostic, or closure bytes.

The package contains the isolated core and executable CLI. Real GIR integration
has been proven on Ubuntu Noble ARM64 with Swift 6.3.3. The M2 T03
semantic/config/constructor-ownership freeze is accepted, and T04 mechanical
binding generation consumes that accepted freeze. This remains maintainer
tooling outside the ordinary consumer dependency closure; it is not a broad
Linux support or release claim.

The compiler baseline for this tooling is Swift 6.3.3 or newer. No Swift 6.2
compiler compatibility claim is made.

## M2 binding generation

After the accepted M2 semantic freeze is available, generate the three
provenance-bound mechanical binding files with:

```text
ultra-gtk-generator m2-bindings --generator-root <Tools/GTKGenerator> --configuration <Configuration/M2> --frozen <Configuration/M2/Frozen-UIKitUltra-Identity-Rebase> --gir <logical-id>=<physical-path> ... --output <directory>
```

Verify an installed binding directory without repairing it with:

```text
ultra-gtk-generator m2-bindings-verify --generator-root <Tools/GTKGenerator> --configuration <Configuration/M2> --frozen <Configuration/M2/Frozen-UIKitUltra-Identity-Rebase> --gir <logical-id>=<physical-path> ... --bindings <directory>
```
