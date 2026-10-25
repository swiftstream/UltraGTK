# UltraGTK milestone ledger

UltraGTK is the GTK-native foundation consumed by Ultra. This ledger records local milestone state; remote publication identity is authoritative only after the explicit release/tag/push gate completes.

## Native foundation

- [x] Keep the public product/module identity at `UltraGTK`.
- [x] Keep UltraGTK independent of Ultra / UltraCore.
- [x] Preserve the generated M2 GTK4 native foundation and provenance.
- [x] Provide GTKConstraint + GTKFreeView as the native GtkConstraintLayout/free-content foundation.
- [x] Preserve dependency direction: Ultra consumes UltraGTK; UltraGTK does not depend on Ultra.

Current published boundary at the start of scrolling publication preparation:
- annotated `3.0.0-alpha.8`;
- target `6b4c919e7f9de03816c1fbec57a4f7f07545d9e8`.

## GTKBox lifecycle foundation

- [x] Add truthful post-success GTKBox lifecycle observation without transferring native hierarchy/retention ownership out of GTKBox.
- [x] Keep public `append/remove` non-open.
- [x] Preserve alias-safe append behavior and exact-wrapper-owned remove behavior for the accepted published foundation.

## GTKEntry text input foundation

- [x] Add public native `GTKEntry` construction and explicit ownership/adoption paths.
- [x] Add NUL-free Unicode text get/set semantics.
- [x] Add public editable change-signal connection through `GTKSignalConnection`.
- [x] Preserve generated handles as implementation detail.
- [x] Complete Swift 6.3.3 / 6.4.0 validation, real Wayland proof, downstream sufficiency proof and independent final audit.
- [x] Publish the accepted text-input foundation in annotated `3.0.0-alpha.8`.

## GTK scrolling native foundation

- [x] Add curated public `GTKScrolledWindow` native construction/adoption.
- [x] Add curated `GTKAdjustment` native truth and value-change signal connection.
- [x] Preserve one authoritative native object per wrapper and explicit GObject ownership provenance.
- [x] Preserve child replacement/removal ordering and retained-wrapper ownership.
- [x] Reject reciprocal ancestor insertion before native mutation.
- [x] Make production native ancestry traversal cycle-safe and fail closed.
- [x] Preserve nested scrolling/container composition.
- [x] Keep generator/M2 expansion unnecessary.
- [x] Keep additional public sizing API unnecessary.
- [x] Complete Swift 6.3.3: 31/31 + 29/29 + 125/125.
- [x] Complete Swift 6.4.0: 31/31 + 29/29 + 125/125.
- [x] Complete real logged-in Wayland validation: 71/0.
- [x] Complete public downstream foundation-sufficiency proof: 56/0.
- [x] Complete final independent implementation audit CLEAN 84/84.
- [ ] Complete final release-snapshot audit including release documentation.
- [ ] Pass explicit local tag and remote publication gates for the intended `3.0.0-alpha.9` release.

Accepted scrolling implementation commit:
`4fe429a01ebf26e3a7a550fb652273274b3e57e7` — `🖱️ Add GTK scrolling native foundation`.

Accepted scrolling architecture documentation commit:
`9da455c4cc631606909c52a2db6d47035ac98074` — `📖 Document GTK scrolling native wrappers`.

This source tree does not by itself assert that `3.0.0-alpha.9` has been published. The annotated remote tag/ref is the authoritative publication fact.

No broad GTK support claim follows from this milestone alone.
