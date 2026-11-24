# UltraGTK production-migration candidate

This repository is the accepted in-place H3 UltraGTK native-foundation candidate.

Its C01 research architecture is accepted, and the H3 production extraction/migration plan has passed independent Correction 01 re-audit and PRIMARY plan acceptance.

This repository was developed and validated as a pre-publication candidate; source bytes alone do not establish publication state or production certification.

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

Non-negotiable rules:

- Do not add a dependency on `Ultra`, `UltraCore`, State, or BodyBuilder.
- Do not migrate `GTKPrimitiveAdapter*` or `_GTKMaterializableView` into this repository.
- Do not introduce backend-neutral peer SPI, opaque shadow identities, consumer registration, representable wrappers, or a second GtkWidget peer as the ordinary native path.
- `GTKView` and subclasses remain real GTK/GObject-backed Swift classes with same-object native pointer escape.
- Preserve explicit owned / borrowed / floating GObject provenance and exact finalization.
- Generated source is mechanical output; never hand-edit generated Swift.
- The Swift package baseline remains Swift tools 6.3. By the maintainer's GTK/Qt native UI toolchain policy, Ubuntu GTK UI source builds, UI tests, fixtures and real native/Wayland validation use exact Swift 6.3.3 only. Do not duplicate GTK UI validation on Swift 6.4; separately justified non-UI compiler/ABI compatibility work is outside this restriction. Historical validation evidence remains unchanged.

## Production migration authority

Coordinator authority lives in the canonical UIKitUltra artifact lineage:

`UIKitUltra/.artifacts/planning/h3-production-ultragtk-extraction-migration-2026-09-18/`

The accepted plan is:

`IMPLEMENTATION_PLAN_CORRECTION_01_FROZEN.md`

Implementation work is executed only through numbered frozen Wave task prompts created by PRIMARY under canonical UIKitUltra `.artifacts/implementation/**`.

Do not infer or preload later tasks.

Do not modify canonical UIKitUltra or UltraDemoApp except when the active frozen task explicitly operates on a disposable integration copy.

## Publication boundary

No task may stage, commit, create a remote, tag, push, publish, or claim production support unless a separate explicit Git/publication gate authorizes that exact operation.

Publication is governed by a separate pre-publication audit and byte-bound Git identity process; source bytes alone do not authorize stage, commit, tag, push, publication, or production-support claims.
