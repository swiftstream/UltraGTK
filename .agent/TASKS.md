# UltraGTK milestone ledger

UltraGTK is the GTK-native foundation consumed by Ultra. This ledger records local milestone state; remote publication identity is authoritative only after the explicit release/tag/push gate completes.

## Native foundation

- [x] Keep the public product/module identity at `UltraGTK`.
- [x] Keep UltraGTK independent of Ultra / UltraCore.
- [x] Preserve the generated M2 GTK4 native foundation and provenance.
- [x] Provide GTKConstraint + GTKFreeView as the native GtkConstraintLayout/free-content foundation.
- [x] Preserve dependency direction: Ultra consumes UltraGTK; UltraGTK does not depend on Ultra.

Published boundary at the start of the current text-input publication preparation:
- annotated `3.0.0-alpha.7`;
- target `4aad288e9a899fa396fe2a41a91e6b2b6c16dc96`.

## GTKBox lifecycle foundation

- [x] Add truthful post-success GTKBox lifecycle observation without transferring native hierarchy/retention ownership out of GTKBox.
- [x] Keep public `append/remove` non-open.
- [x] Preserve alias-safe append behavior and exact-wrapper-owned remove behavior.
- [x] Publish the accepted foundation in annotated `3.0.0-alpha.7`.

## GTKEntry text input foundation

- [x] Add public native `GTKEntry` construction and explicit ownership/adoption paths.
- [x] Add NUL-free Unicode text get/set semantics.
- [x] Add public editable change-signal connection through `GTKSignalConnection`.
- [x] Preserve generated handles as implementation detail.
- [x] Validate exact wrapper identity and finalization behavior.
- [x] Validate disconnect/reconnect and runtime shutdown lifecycle.
- [x] Complete Swift 6.3.3: build PASS, focused 12/12 + 17/17, full 82/82.
- [x] Complete Swift 6.4.0: build PASS, focused 12/12 + 17/17, full 82/82.
- [x] Complete real logged-in Wayland validation.
- [x] Complete public downstream foundation-sufficiency proof.
- [x] Complete final independent implementation audit CLEAN.
- [ ] Complete final release-snapshot audit including release documentation.
- [ ] Pass explicit local tag and remote publication gates for the intended `3.0.0-alpha.8` release.

Accepted implementation commit:
`26bdea6b2795a1c9c9dd67ff8017bfb8eda8fcd9` — `⌨️ Add GTKEntry text input foundation`.

Accepted architecture documentation commit:
`47c4c71fc070d8c5285fed31849d9ababcd0f7d6` — `📖 Document GTKEntry native wrapper`.

This source tree does not by itself assert that `3.0.0-alpha.8` has been published. The annotated remote tag/ref is the authoritative publication fact.

No broad GTK support claim follows from this milestone alone.
