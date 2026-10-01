# C01 task ledger

- [x] Bootstrap an experimental sibling candidate for pre-publication validation.
- [x] Keep the public product vocabulary at `UltraGTK` and keep `UltraGTK` independent of `Ultra` / `UltraCore`.
- [x] Generate the selected M2 closure with candidate provenance and deterministic output.
- [x] Prove native subclassing, body-child closure, native escape, ownership/finalization, and live GTK4/Wayland lifecycle.
- [x] Validate Swift 6.3.3 and Swift 6.4.0 on Ubuntu.
- [x] Complete disposable UIKitUltra and UltraDemoApp integration evidence.
- [x] Complete focused Xcode 27 and Xcode 26.6 isolation evidence.

## Current local constraint milestone

- [x] Commit `GTKConstraint` and `GTKFreeView` as the native GTK / `GtkConstraintLayout` foundation.
- [x] Preserve dependency direction: UIKitUltra/Ultra consumes UltraGTK; UltraGTK does not depend on UIKitUltra/Ultra.
- [x] Revalidate the complete UltraGTK milestone on exact Swift 6.3.3 and Swift 6.4 with GTK4 on Ubuntu ARM64.
- [x] Revalidate focused UIKitUltra compatibility against this exact local UltraGTK milestone on Swift 6.3.3 and Swift 6.4.
- [ ] Complete a fresh independent whole-milestone audit.
- [ ] Pass the explicit release/tag gate before publication.

Publication state:
- local milestone HEAD is committed but not yet published;
- `3.0.0-alpha.5` remains the currently published/tagged dependency boundary;
- no `3.0.0-alpha.6` publication or broad GTK support claim is implied by the local source.

This ledger is intentionally not a production roadmap. Publication is governed by the separate pre-publication audit and byte-bound Git identity process.
