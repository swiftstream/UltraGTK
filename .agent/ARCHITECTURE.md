# UltraGTK architecture guardrails

UltraGTK is the accepted GTK-native foundation below Ultra's common module.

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
4. `GTKView`, `GTKButton`, `GTKLabel`, `GTKEntry`, `GTKBox`, `GTKScrolledWindow`, `GTKAdjustment`, and `GTKWindow` preserve one authoritative native object, same-object pointer escape, and explicit GObject ownership provenance.
5. The accepted cross-package implementation-support boundary is narrow: top-level `GTKMainActorRuntime`, `GTKSignalConnection`, `GTKLayout`, plus read-only `GTKApplication.runtime`. Runtime generation and owned-operation internals remain non-public.
6. `GTKFreeView` and `GTKConstraint` extend the native-first foundation with parent-owned free/content layout and constraint primitives backed by GTK4 `GtkConstraintLayout`; constraint handles remain tied to the native GTK object graph rather than introducing a second layout/peer model.
7. Ultra remains above UltraGTK. Native-foundation milestones do not introduce any reverse dependency from UltraGTK into Ultra.
8. Do not put Ultra-internal runtime/signal support on inherited GTK wrapper members when top-level backend support can carry it; ordinary `import Ultra` must remain clean.
9. Generated files are deterministic mechanical output. Manual edits to generated Swift invalidate provenance.
10. Legacy adapter names and peer-object strategy are prohibited as the production native path.
11. Production promotion happens in place in this repository; no second UltraGTK repository is created.
12. The authoritative published boundary at the start of the current text-input publication preparation is annotated `3.0.0-alpha.7` at `4aad288e9a899fa396fe2a41a91e6b2b6c16dc96`. Candidate source beyond that boundary is not published merely because it is locally accepted.
13. Publication remains separately gated. Local source, plan, or audit acceptance is not a broad GTK support/release claim.
