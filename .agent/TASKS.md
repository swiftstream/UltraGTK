# UltraGTK milestone ledger

UltraGTK is the GTK-native foundation consumed by Ultra. This ledger records local milestone state; remote publication identity is authoritative only after the explicit release/tag/push gate completes.

## Native foundation

- [x] Keep the public product/module identity at `UltraGTK`.
- [x] Keep UltraGTK independent of Ultra / UltraCore.
- [x] Preserve the generated M2 GTK4 native foundation and provenance.
- [x] Provide GTKConstraint + GTKFreeView as the native GtkConstraintLayout/free-content foundation.
- [x] Preserve dependency direction: Ultra consumes UltraGTK; UltraGTK does not depend on Ultra.

Current published boundary:
- annotated `3.0.0-alpha.9`;
- target `6c9968d5cdbf0d53debf8305ffabf06e4711a4f8`.

## GTKBox lifecycle foundation

- [x] Add truthful post-success GTKBox lifecycle observation without transferring native hierarchy/retention ownership out of GTKBox.
- [x] Keep public `append/remove` non-open.
- [x] Preserve alias-safe append behavior and exact-wrapper-owned remove behavior.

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
- [x] Complete Swift 6.3.3 / 6.4.0 validation and real Wayland acceptance.
- [x] Complete public downstream foundation-sufficiency proof.
- [x] Complete final independent implementation audit.
- [x] Publish the accepted scrolling foundation in annotated `3.0.0-alpha.9`.

## GTKBox ancestor-cycle correction

- [x] Share one internal cycle-safe native ancestry helper across GTKBox and GTKScrolledWindow.
- [x] Reject direct, deeper, and native-alias ancestor candidates in `GTKBox.append(_:)` before native mutation.
- [x] Fail closed when a native parent chain repeats.
- [x] Preserve valid append, existing rejection, exact-wrapper remove, and GTKScrolledWindow semantics.
- [x] Complete falsifiable preimage / guard-deletion / repeat-detection evidence.
- [x] Complete Swift 6.3.3: 12/12 focused, 31/31 scrolled, 59/59 relevant, 132/132 full.
- [x] Complete Swift 6.4.0 with the same 12/31/59/132 matrix.
- [x] Complete real logged-in Wayland W01-W16: 16/16 PASS, zero skipped.
- [x] Complete final independent implementation audit CLEAN 72/72.
- [ ] Complete final release-snapshot audit including release documentation.
- [ ] Pass explicit local tag and remote publication gates for intended `3.0.0-alpha.10`.

Accepted correction implementation commit:
`4bb42184877ff04a77cae5afc322024ad8a07004` — `🪚 Prevent GTK box ancestor cycles`.

This source tree does not by itself assert that `3.0.0-alpha.10` has been published. The annotated remote tag/ref is the authoritative publication fact.

No broad GTK support claim follows from this milestone alone.
