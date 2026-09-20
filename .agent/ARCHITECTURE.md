# UltraGTK architecture guardrails

UltraGTK is the accepted GTK-native foundation below UIKitUltra's common `Ultra` module.

## Dependency direction

~~~text
GTK / GObject
    ↑
UltraGTK
    ↑
Ultra
    ↑
application
~~~

1. `UltraGTK` owns GTK-native wrappers, GObject ownership, generated native foundation, bridge/main-loop mechanics, runtime generation/owned-operation internals, signal connection lifetime, and native application/window lifecycle.
2. `UltraGTK` must not import, link, or otherwise depend on `Ultra`, `UltraCore`, State, or BodyBuilder.
3. A user subclass such as `final class MyNativeWidget: GTKView {}` remains a real native wrapper and becomes a first-class Ultra BodyBuilder child through the Ultra-owned retroactive `GTKView: BodyBuilderItemable` conformance. UltraGTK itself does not know BodyBuilder.
4. `GTKView`, `GTKButton`, `GTKLabel`, `GTKBox`, and `GTKWindow` preserve one authoritative native object, same-object pointer escape, and explicit GObject ownership provenance.
5. The accepted cross-package implementation-support boundary is narrow: top-level `GTKMainActorRuntime`, `GTKSignalConnection`, `GTKLayout`, plus read-only `GTKApplication.runtime`. Runtime generation and owned-operation internals remain non-public.
6. Do not put Ultra-internal runtime/signal support on inherited GTK wrapper members when top-level backend support can carry it; ordinary `import Ultra` must remain clean.
7. Generated files are deterministic mechanical output. Manual edits to generated Swift invalidate provenance.
8. Legacy adapter names and peer-object strategy are prohibited as the production native path.
9. Production promotion happens in place in this repository; no second UltraGTK repository is created.
10. Publication remains separately gated. Plan acceptance is not a support/release claim.
