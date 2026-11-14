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
4. `GTKView`, `GTKButton`, `GTKLabel`, `GTKEntry`, `GTKBox`, `GTKScrolledWindow`, `GTKAdjustment`, `GTKSpinner`, `GTKSwitch`, `GTKWindow`, and `GTKPicture` preserve one authoritative native object, same-object pointer escape, and explicit GObject ownership provenance.
5. The accepted cross-package implementation-support boundary is narrow: top-level `GTKMainActorRuntime`, `GTKSignalConnection`, `GTKLayout`, plus read-only `GTKApplication.runtime`. Runtime generation and owned-operation internals remain non-public.
6. `GTKFreeView` and `GTKConstraint` extend the native-first foundation with parent-owned free/content layout and constraint primitives backed by GTK4 `GtkConstraintLayout`; constraint handles remain tied to the native GTK object graph rather than introducing a second layout/peer model.
7. Ultra remains above UltraGTK. Native-foundation milestones do not introduce any reverse dependency from UltraGTK into Ultra.
8. Curated native hierarchy mutation must fail closed when native ancestry cannot be proven safe. `GTKBox.append(_:)` and `GTKScrolledWindow.setChild(_:)` share an internal exact-native-pointer ancestry traversal with repeat detection rather than a shadow hierarchy.
9. Do not put Ultra-internal runtime/signal support on inherited GTK wrapper members when top-level backend support can carry it; ordinary `import Ultra` must remain clean.
10. Generated files are deterministic mechanical output. Manual edits to generated Swift invalidate provenance.
11. Legacy adapter names and peer-object strategy are prohibited as the production native path.
12. Production promotion happens in place in this repository; no second UltraGTK repository is created.
13. The authoritative published boundary is annotated `3.0.0-alpha.15` at `264b911f14aedf7303648c58f17f36cbf631e25e`. Candidate source beyond that boundary is not published merely because it is locally accepted; the accepted GtkSwitch foundation at `18d2c95c2c90910dcc1623d42942e90553749b92` is intended for `3.0.0-alpha.16`, which remains unpublished until its explicit tag/push publication gate completes.
14. `GTKSpinner` is the native activity-indicator substrate only: one authoritative `GtkSpinner`, exact existing GObject ownership provenance, public construction/start/stop and spinner-specific visibility. Native spinning inspection remains test-only; signals, State integration, hides-when-stopped policy, and product-level `UActivityIndicator` semantics remain above UltraGTK.
15. Constraint strength has two intentionally distinct surfaces: legacy `strength: Float` remains normalized/clamped to `1...1000` with legacy `1000` equal to native GTK `MEDIUM`; `GTKConstraintNativeStrength` exposes only the named GTK-native strengths, including true `REQUIRED = 1_001_001_000`. Replacement updates must construct detached, prove the exact old layout membership, detach old, then retain/attach new so conflicting REQUIRED equalities are never attached simultaneously.
16. Rooted `GtkConstraintLayout` lifecycle changes preserve native measurement truth without creating shadow layout state: nested constraint views are primed post-order before presentation and after successful rooted child/constraint mutations; successful rooted constraint replacement/removal rebuilds the mutated constraint host and only constraint-layout ancestors while preserving widget/child identity, surviving native constraint pointers, and balanced observer/snapshot ownership. Foreign-layout removal fails closed before detach and must remain side-effect-free.
17. Publication remains separately gated. Local source, plan, audit, or commit acceptance is not a broad GTK support/release claim.
18. `GTKTexture` and `GTKPicture` belong to the accepted native wrapper foundation as the narrow GTK image foundation. `GTKTexture` is an immutable/thread-safe `GdkTexture` wrapper boundary for trusted local-file texture loading only, with no mutation surface. `GTKPicture` owns one authoritative `GtkPicture`, retains the exact assigned `GTKTexture` Swift wrapper identity, and its native paintable identity corresponds to the exact assigned texture. Supported content-fit scope is `fill`/`contain` only: GTK >=4.8 uses native `GtkContentFit`, and GTK <4.8 uses the legacy keep-aspect-ratio branch. `canShrink` and natural measurement that follows texture dimensions and replacement belong to this narrow foundation. Generic `GdkPaintable` API, network/URL loading, `Data` loading, GResource/named resource loading, animation loading, and product-level `UImage` semantics are neither provided nor claimed.
19. `GTKEntry.isTextVisible` is a narrow native-foundation capability over the same authoritative `GtkEntry`: its getter/setter map directly to GTK entry text visibility, preserve native pointer identity and existing text/NUL/adoption/finalization semantics, and add no shadow state, signal, State binding, layout behavior, or password-management policy. Product-level `USecureTextField`, shared secure-entry semantics, and any higher-level echo policy remain above UltraGTK.
20. `GTKSwitch` is a narrow native-foundation wrapper over one authoritative `GtkSwitch` using the existing GObject ownership model. `GTKSwitch.isActive` maps directly to native `GtkSwitch.active`; `GTKSignalConnection.connectActiveNotify` observes native `notify::active` through the existing `GTKMainActorRuntime` and signal-lifetime machinery. UltraGTK introduces no shadow Bool, no second native switch, no public backend `state`/`state-set` policy, and no public native-adoption surface for this milestone. Ultra State storage, BodyBuilder policy, product `onChange` storage, feedback suppression, and product-level Linux `UToggle` semantics remain above UltraGTK.
