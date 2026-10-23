# UltraGTK milestone ledger

UltraGTK is the GTK-native foundation consumed by Ultra. This ledger records local milestone state; remote publication identity is authoritative only after the explicit release/tag/push gate completes.

## Native foundation

- [x] Keep the public product/module identity at `UltraGTK`.
- [x] Keep UltraGTK independent of Ultra / UltraCore.
- [x] Preserve the generated M2 GTK4 native foundation and provenance.
- [x] Provide GTKConstraint + GTKFreeView as the native GtkConstraintLayout/free-content foundation.
- [x] Preserve dependency direction: Ultra consumes UltraGTK; UltraGTK does not depend on Ultra.
- [x] Validate the published constraint/free-view foundation on Swift 6.3.3 and Swift 6.4.0.

Historical published boundary at the start of the current P05 publication preparation:
- annotated `3.0.0-alpha.6`;
- target `c84da5090baef46c4e95ac9dd81bb985aeed077e`.

## P05 — GTKBox lifecycle hooks

- [x] Add truthful post-success GTKBox lifecycle observation without transferring native hierarchy/retention ownership out of GTKBox.
- [x] Keep public `append/remove` non-open.
- [x] Add `_didAppendChild` and `_didRemoveChild` subclass hooks.
- [x] Preserve alias-safe append behavior and exact-wrapper-owned remove behavior.
- [x] Complete independent corrected plan audit CLEAN.
- [x] Complete final independent implementation audit CLEAN.
- [x] Validate Swift 6.3.3: build PASS, focused 5/5, full 62/62.
- [x] Validate Swift 6.4.0: build PASS, focused 5/5, full 62/62.
- [x] Complete real logged-in Wayland validation on both toolchains.
- [x] Complete disposable downstream Ultra compatibility proof.
- [ ] Complete the final release-snapshot audit including release documentation.
- [ ] Pass the explicit local tag and remote publication gates for the intended `3.0.0-alpha.7` release.

P05 source/test commit:
`5450c4037d1567851b66d1f7d1c935657d75b2cf` — `🪚 Add GTK box lifecycle hooks`.

This source tree does not by itself assert that `3.0.0-alpha.7` has been published. The annotated remote tag/ref is the authoritative publication fact.

No broad GTK support claim follows from this milestone alone.
