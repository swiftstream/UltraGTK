# UltraGTK milestone ledger

UltraGTK is the GTK-native foundation consumed by Ultra. This ledger records local milestone state; remote publication identity is authoritative only after the explicit release/tag/push gate completes.

## Native foundation

- [x] Keep the public product/module identity at `UltraGTK`.
- [x] Keep UltraGTK independent of Ultra / UltraCore.
- [x] Preserve the generated M2 GTK4 native foundation and provenance.
- [x] Provide GTKConstraint + GTKFreeView as the native GtkConstraintLayout/free-content foundation.
- [x] Preserve dependency direction: Ultra consumes UltraGTK; UltraGTK does not depend on Ultra.

## GTK graphics canvas foundation

- [x] Add one native GtkWidget canvas with truthful native measurement, map/unmap, allocation and scale facts.
- [x] Retain one immutable native GskRenderNode; preserve exact replacement/clear and callback lifetime ownership.
- [x] Integrate the runtime-owned graphics attachment lease and native frame clock, including reentrant registration identity, parking and shutdown retirement.
- [x] Guard the graphics-specific GTK 4.10 mask capability without raising the unrelated foundation minimum.
- [x] Keep UltraGraphics, CALayer, RenderSession, rendering policy and public UGraphicsView above UltraGTK.
- [x] Complete actual Swift 6.3.3 / ARM64 / GTK 4.14.5 Wayland qualification: final canvas 4/4, downstream graphics view 9/9, F01–F03 RED/GREEN and ordinary public App.main exit 0.
- [x] Complete independent final Sol implementation audit CLEAN, A–E PASS, F01–F03 CLOSED.
- [x] Integrate exact eight-file foundation candidate into local main as `5de45e5b261ae5526162b4871f4ddce3e7cea019` — `🎨 Add native GTK graphics canvas`.
- [x] Obtain explicit maintainer publication authority for annotated `3.0.0-alpha.20` and main push.
- [ ] Confirm publication through the actual remote tag and target (external receipt).
- [ ] Complete downstream Ultra exact remote-pin delivery qualification and canonical integration.

The accepted predecessor broad Ultra and shared suites are not new final-byte full-suite runs. No new runtime matrix for GTK 4.10–4.13 or other toolchains is claimed. The original alignment release information below remains historical until a new authorized release is published.

Release snapshot: `3.0.0-alpha.20` (prepared; remote tag authoritative).
Previous established published boundary:
- annotated `3.0.0-alpha.18`;
- target `4a8efa7e722de725a387af51e8bf03f450687672`.
Actual publication identity is established by the remote annotated tag.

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
- [x] Complete final release-snapshot audit including release documentation.
- [x] Publish the accepted hierarchy correction in annotated `3.0.0-alpha.10`.

Accepted correction implementation commit:
`4bb42184877ff04a77cae5afc322024ad8a07004` — `🪚 Prevent GTK box ancestor cycles`.

## GTKSpinner native foundation

- [x] Add public `GTKSpinner: GTKView` construction backed by one authoritative `GtkSpinner`.
- [x] Preserve exact-once GObject ownership through the existing `g_object_ref_sink` path.
- [x] Add curated public `start()` / `stop()` commands.
- [x] Add spinner-specific `isVisible` native round-trip.
- [x] Keep the native spinning getter test-only.
- [x] Keep signals, State integration, hides-when-stopped policy, and product-level `UActivityIndicator` semantics out of UltraGTK.
- [x] Keep bridge ABI and generated M2 surface unchanged.
- [x] Complete dual-toolchain compile probes and strict-concurrency validation.
- [x] Complete Swift 6.3.3 focused 19/19, relevant 89/89, full 151/151, generator 74/74.
- [x] Complete Swift 6.4.0 with the same accepted candidate bytes and validation matrix.
- [x] Complete real logged-in Wayland W01-W11 11/11, zero skipped.
- [x] Complete final independent implementation audit CLEAN 96/96.
- [x] Complete final alpha.11 release-snapshot preparation and audit.
- [x] Publish the accepted spinner foundation in annotated `3.0.0-alpha.11`.

Accepted GTKSpinner implementation commit:
`c437ecc22ba2e91f59322175039c13a436f51478` — `🌀 Add GTK spinner native foundation`.

Published GTKSpinner release snapshot:
`8c514b7fa82ed8bbe6ef2d1d94e73513f73cd2e7` — `📖 Prepare GTK spinner release`, tagged `3.0.0-alpha.11`.

## GTKConstraint native-strength foundation

- [x] Add `GTKConstraintNativeStrength` with exact GTK-native weak / medium / strong / required values.
- [x] Preserve legacy `strength: Float` source compatibility and normalized/clamped `1...1000` semantics.
- [x] Keep legacy `1000` equal to native GTK `MEDIUM`; expose true `REQUIRED = 1_001_001_000` only through the named native-strength surface.
- [x] Preserve normalized/native request mode across constant-only updates and `refresh()`; support explicit mode transitions in both directions.
- [x] Replace native constraints through detached construction, exact old-layout membership proof, old detach, then new retain/attach.
- [x] Preserve recoverable failure safety and balanced bridge/GObject ownership.
- [x] Remove the rejected public test-only layout-membership bridge hook; keep material observability test-only through UltraCGTK.
- [x] Complete final Swift 6.3.3 / Swift 6.4 validation with zero candidate-attributable compiler warnings.
- [x] Complete exactly one authoritative real-Wayland W01-W14 material execution: 14/14 PASS.
- [x] Complete final independent implementation/integration audit CLEAN, A01-A21 = 21/21 PASS.
- [x] Accept and locally commit the exact five-file candidate.
- [x] Complete final `3.0.0-alpha.12` release-snapshot preparation and audit.
- [x] Publish the accepted native-strength foundation in annotated `3.0.0-alpha.12`.

Accepted GTKConstraint native-strength implementation commit:
`627bfc06e762fe77763a6a880a2ca4694e30b6ca` — `🪚 Add native GTK constraint strengths`.

Published GTKConstraint native-strength release snapshot:
`9f4fd0aee114e7594d59594e2a3f801fcf663151` — `📖 Prepare GTK constraint strength release`, tagged `3.0.0-alpha.12`.

## GTKFreeView constraint measurement lifecycle correction

- [x] Preserve post-order nested constraint-view measurement priming before first native window presentation.
- [x] Prime the rooted constraint subtree after successful child add/remove and rooted constraint creation.
- [x] Prove exact layout membership before constraint detach so foreign-layout removal is side-effect-free.
- [x] Rebuild the mutated `GtkConstraintLayout` host and only constraint-layout ancestors after successful rooted replace/remove.
- [x] Preserve native widget identity, child identity/parentage, and surviving native `GtkConstraint` pointers across rebuild.
- [x] Preserve exact observer `GListModel`, snapshot item, and old/fresh manager ownership without persistent extra retains.
- [x] Complete 25 rooted replacement cycles and 25 width install/remove cycles without drift.
- [x] Complete Swift 6.3.3 full validation plus M01-M12, REQUIRED W01-W14, and G3 W01-W14 material gates.
- [x] Complete Swift 6.4 full validation plus M01-M12, REQUIRED W01-W14, and G3 W01-W14 material gates on the same accepted bytes.
- [x] Complete fresh final G3 integration W01-W14 14/14.
- [x] Complete final independent implementation/evidence audit CLEAN, A01-A40 = 40/40 PASS.
- [x] Integrate the exact accepted two-file candidate into canonical `main` as `1559541c40de12fab0ace96dd82ba9900815bf37`.
- [x] Complete final `3.0.0-alpha.13` release-snapshot validation and independent audit including this release documentation.
- [x] Pass explicit remote publication gates for `3.0.0-alpha.13`.

Accepted GTKFreeView lifecycle correction implementation commit:
`1559541c40de12fab0ace96dd82ba9900815bf37` — `🛠 Fix GTK constraint measurement lifecycle`.

Published GTKFreeView lifecycle correction release snapshot:
`ecc9f4de0a6cf29fc75f722187206f5998ed8b94` — `📖 Prepare GTK constraint measurement release`, tagged `3.0.0-alpha.13`.

No broad GTK support claim follows from this milestone alone.

## GTK image foundation

- [x] Add public `GTKTexture` loading from a trusted local file path only.
- [x] Keep `GTKTexture` an immutable/thread-safe `GdkTexture` wrapper boundary with no mutation surface and native width/height truth.
- [x] Add `GTKPicture: GTKView` backed by one authoritative `GtkPicture` that retains the exact assigned `GTKTexture` Swift wrapper identity.
- [x] Keep the underlying native paintable identity bound to the exact assigned texture and the `GtkPicture` native identity stable through payload replacement.
- [x] Limit content fit to `fill` and `contain`: native `GtkContentFit` on GTK >=4.8, legacy keep-aspect-ratio branch on GTK <4.8.
- [x] Support `canShrink`; natural measurement follows texture dimensions and replacement.
- [x] Keep generic `GdkPaintable` API, network/URL/`Data`/GResource/animation loading, and product-level `UImage` semantics out of UltraGTK.
- [x] Complete UGT01-UGT32 validation: 32/32 PASS.
- [x] Complete GTK <4.8 actual branch-selection validation: PASS.
- [x] Complete Swift 6.3.3 validation: 27 focused, 192 full, 0 failures.
- [x] Complete Swift 6.4 validation on the same accepted bytes: 27 focused, 192 full, 0 failures.
- [x] Keep candidate-attributable compiler warnings at 0 and bridge warnings at 0.
- [x] Complete real Wayland foundation acceptance: PASS, with candidate diagnostics before liveness = 0.
- [x] Complete independent final Sol implementation/evidence audit: CLEAN.
- [x] Land the exact accepted five-file candidate into canonical `main` as `2a5a9f7fce451d69e0af9f5ac1a773c82e6a6041`.
- [x] Complete final `3.0.0-alpha.14` release-snapshot validation and independent audit including release documentation.
- [x] Pass explicit remote publication gates for `3.0.0-alpha.14`.

Accepted GTK image foundation implementation commit:
`2a5a9f7fce451d69e0af9f5ac1a773c82e6a6041` — `🪚 Add GTK image foundation`.

Published GTK image foundation release snapshot:
`8a819a1a23c9b964da4eceeca4aa82abe0a36d16` — `📖 Prepare GTK image foundation release`, tagged `3.0.0-alpha.14`.

No broad GTK image-support claim follows from this milestone alone.

## GTKEntry secure text visibility prerequisite

- [x] Add public `GTKEntry.isTextVisible: Bool` over the same authoritative native `GtkEntry`.
- [x] Map directly to native entry visibility without shadow state, a second GtkEntry, ownership/refcount mutation, signal, State binding, layout behavior, or password-management policy.
- [x] Preserve existing `GTKEntry.text`, embedded-NUL rejection, native pointer identity, and owned/borrowed/floating finalization semantics.
- [x] Complete P01-P10: 10/10 PASS.
- [x] Complete Swift 6.3.3 validation: focused 15/15, full 195/195, 0 failures, with the two historical Wayland material-gate skips unchanged.
- [x] Complete Swift 6.4 validation on the same accepted bytes: focused 15/15, full 195/195, 0 failures, with the same two historical skips.
- [x] Keep candidate-attributable compiler warnings at 0 and candidate-attributable Gtk/GLib diagnostics at 0.
- [x] Complete independent final implementation/evidence audit: CLEAN, A01-A30 = 30/30 PASS.
- [x] Commit the exact accepted two-file candidate as `cb3ee456326868a84c75ad49ad5790fb100b830f`.
- [x] Complete final `3.0.0-alpha.15` release-snapshot validation and independent audit including this release documentation.
- [x] Pass explicit remote publication gates for `3.0.0-alpha.15`.

Accepted GTKEntry secure text visibility implementation commit:
`cb3ee456326868a84c75ad49ad5790fb100b830f` — `🪚 Add GTK entry text visibility`.

Published GTKEntry secure text visibility release snapshot:
`264b911f14aedf7303648c58f17f36cbf631e25e` — `📖 Prepare GTK text visibility release`, tagged `3.0.0-alpha.15`.

No product-level `USecureTextField` support claim follows from this native prerequisite alone.

## GtkSwitch native foundation

- [x] Add public `GTKSwitch: GTKView` construction backed by one authoritative native `GtkSwitch` using the existing GObject ownership model.
- [x] Add public `GTKSwitch.isActive: Bool` getter/setter mapped directly to native `GtkSwitch.active` with no shadow Bool and no second native switch.
- [x] Add public `GTKSignalConnection.connectActiveNotify` observation over native `notify::active` through the existing `GTKMainActorRuntime` and signal-lifetime machinery.
- [x] Keep backend `state` / `state-set` out of the public surface and keep product State/onChange/feedback-suppression policy above UltraGTK.
- [x] Complete O01-O12: 12/12 PASS.
- [x] Complete B01-B10: 10/10 PASS.
- [x] Complete N01-N18: 18/18 PASS.
- [x] Complete Swift 6.3.3 validation: focused 40 with 2 gated skips / 0 failures; full 235 with 4 skips / 0 failures.
- [x] Complete Swift 6.4 validation: focused 40 with 2 gated skips / 0 failures; full 235 with 4 skips / 0 failures.
- [x] Complete public-only downstream sufficiency D01-D08: 8/8 PASS.
- [x] Complete one authoritative real-Wayland W01-W12 material execution: 12/12 PASS; one-shot Wayland budget consumed and not rerun.
- [x] Keep candidate-attributable compiler warnings at 0 and candidate native diagnostics at 0.
- [x] Complete final independent implementation/evidence Sol audit: CLEAN, A01-A60 = 60/60 PASS, FINDING_COUNT=0.
- [x] Land the exact accepted implementation commit into canonical `main`.
- [x] Establish the `3.0.0-alpha.16` release snapshot and publication boundary at `336f847b80116711e72917fa9767e53ac4b65d6b`.

Accepted GtkSwitch native-foundation implementation commit:
`18d2c95c2c90910dcc1623d42942e90553749b92` — `🪚 Add GTK switch foundation`.

Canonical implementation landed at `18d2c95c2c90910dcc1623d42942e90553749b92`. The later release snapshot `336f847b80116711e72917fa9767e53ac4b65d6b` is the established annotated `3.0.0-alpha.16` boundary.

No product-level Linux `UToggle` implementation or release claim follows from this native foundation alone.

## GTK notebook and tab tear-out foundation

- [x] Add native `GTKNotebook` construction and page identity/membership/order/selection/group/flags, preserving GObject ownership and hierarchy safety.
- [x] Add typed notebook/window signal connections with faithful return-valued create-window and close-request semantics.
- [x] Add runtime-owned cancellable one-shot native idle with generation and signal-emission fences.
- [x] Add semantic tear-out with faithful native route and exact-drag/page/root Wayland fallback, no false fallback for rejected explicit drop attempts.
- [x] Preserve exact page and label identity, flags, selection, dispatch lifetime, once-only generation semantics and disconnect behavior.
- [x] Validate Ubuntu Swift 6.3.3: 24 tear-out, 7 notebook, 6 notebook signals, 7 native idle, 29 signal regression; full 279 tests, four established skips, zero failures.
- [x] Accept real Wayland native reorder, selection, same-group transfer, different-group isolation, positive semantic fallback tear-out, close veto/allow and teardown. Reuse physical evidence after the final narrow ordering-fence fix by independent source/deterministic compatibility audit; no physical retry.
- [x] Close F01/F02/F03; cumulative independent implementation/evidence/Git audit CLEAN, 0 findings.
- [x] Land the exact 13-file candidate locally in `main` as `3d98314d42c33dcb7cc371a43d6364127e11a2e8` — `🪚 Add native GTK notebook and tab tear-out`.
- [x] Complete downstream isolated Ultra GTK WindowTabGroup G2/G3 qualification, including P04/F1 and P05 corrections; final independent audit CLEAN, 15/15 phases, 282/282 checks.
- [x] Prepare the maintainer-authorized `3.0.0-alpha.17` release snapshot with unchanged native product bytes.
- [x] Verify actual remote publication identity for `3.0.0-alpha.17`; the later Ubuntu remote-pin detour was closed by PRIMARY as non-blocking/not required after the published tree and accepted G1/G2/G3 evidence were established.

No declarative Ultra WindowTabGroup implementation or new release claim follows from this native foundation alone.

## GTKList native virtualization foundation

- [x] Add public native `GTKListScrollView` backed by one immutable `GtkScrolledWindow -> GtkListView -> GtkNoSelection -> GListStore` topology.
- [x] Keep native row membership keyed by opaque `GTKListRowToken` identity; row roots materialize only through GTK factory bind and recycle through unbind.
- [x] Add exact list-model transactions for token insertion/removal/reconfigure without introducing a second matcher or shadow native document.
- [x] Add public row count/order verification, bound-row geometry, authoritative adjustments, and native nearest scrolling primitives.
- [x] Add one runtime-owned navigation frame transaction with one balanced retained `GdkFrameClock` UPDATE lease per operation.
- [x] Preserve map-generation readiness, latest-request replacement, unmap/remap, runtime shutdown/detach, destroy-notify, and exact cancellation/release semantics.
- [x] Preserve GTK <4.12 compatibility through the public `list.scroll-to-item` action; GTK >=4.12 uses `gtk_list_view_scroll_to`.
- [x] Keep UltraGTK independent of Ultra/UltraCore/State/BodyBuilder; declarative sections, collection deltas, snapshots, and `UList` semantics remain owned by Ultra.
- [x] Validate the accepted candidate on Ubuntu Swift 6.3.3 / GTK 4.14.5 / Wayland: full UltraGTK suite 288 passed, 4 skipped, 0 failed.
- [x] Complete downstream Ultra GTK qualification 65/65, Qt regression 21/21, expected-negative ordinary Qt BodyBuilder gate, TUI/no-trait isolation, and Apple/macOS shared ForEach snapshot regression 5/5 applicable.
- [x] Complete fresh independent Luna source/diff audit and PRIMARY source/diff review with zero blocking findings.
- [x] Land the exact nine-path implementation candidate locally in `main` as `265ee182780a6049826c3c7ce8c9a4f44937ff92` — **🪚 Add native `GTKListScrollView` virtualization**.
- [x] Prepare the `3.0.0-alpha.18` release documentation snapshot from the accepted implementation/evidence.
- [x] Pass the final `3.0.0-alpha.18` release-snapshot audit.
- [x] Create/push/publish annotated `3.0.0-alpha.18` after explicit maintainer publication approval; remote tag resolves to `4a8efa7e722de725a387af51e8bf03f450687672`.
- [x] Requalify and land canonical Ultra against exact published `3.0.0-alpha.18`; canonical pin commit is `6a7907690dce7e7e2e29b2f80d0eb2b9c4d91a25`.

Accepted GTKList implementation commit:
`265ee182780a6049826c3c7ce8c9a4f44937ff92` — **🪚 Add native `GTKListScrollView` virtualization**.

Published release boundary for this foundation:
`4a8efa7e722de725a387af51e8bf03f450687672` — `📖 Prepare GTKListScrollView release`, tagged `3.0.0-alpha.18`.

No product-level Ultra `UList` release claim follows from this native foundation alone.
## GTKLayout one-axis alignment foundation

- [x] Add public `GTKLayout.centerHorizontally(_:)` and `GTKLayout.centerVertically(_:)` over the existing authoritative widget/native-call path.
- [x] Preserve `GTKLayout.center(_:)` source/behavior compatibility and keep each one-axis helper from mutating the opposite alignment axis.
- [x] Preserve widget identity, hierarchy, ownership/refcount, runtime-generation, and signal-lifetime behavior.
- [x] Validate focused native alignment semantics: 11 focused tests passed on Ubuntu Swift 6.3.3 / GTK 4.14.5 / live Wayland.
- [x] Validate the full UltraGTK suite: 291 passed, 4 established skips, 0 failures.
- [x] Land the exact implementation locally as `d053778727b3c7d1932dc272697e6d42bbefb591` — **🪚 Add one-axis GTK alignment**.
- [x] Validate downstream Ultra portable stack alignment locally against that sibling commit: 7 focused alignment tests, 13 affected stack regressions, full GTK-trait suite 415 executed / 2 established skips / 0 failures; downstream `Package.swift` restored to `isLocalDevelopment = false`.
- [x] Prepare the `3.0.0-alpha.19` release documentation snapshot from the accepted implementation/evidence.
- [ ] Create/push/publish annotated `3.0.0-alpha.19` only after a separate explicit maintainer publication approval.
- [ ] Requalify downstream Ultra against the exact published `3.0.0-alpha.19` pin before committing/integrating the GTK stack-alignment lowering.

Accepted one-axis alignment implementation commit:
`d053778727b3c7d1932dc272697e6d42bbefb591` — **🪚 Add one-axis GTK alignment**.

Previous published release boundary:
`4a8efa7e722de725a387af51e8bf03f450687672` — `📖 Prepare GTKListScrollView release`, tagged `3.0.0-alpha.18`.

UltraGTK owns only the native one-axis primitive. Portable `UStackAlignment` and stack cross-axis semantics remain owned by Ultra.
