# Backlog

Ordered: the loop takes the top unblocked item. Items over ~300 changed lines get split here first.
Mark `[x]` when done (CI green), or `blocked: <reason>`.

1. [x] **Test harness + CI test job green.**
   Done when: `ObjectScannerTests` target exists in `project.yml`, the `test` job in `build-ipa.yml` passes, and the
   `build` job still produces `ObjectScanner.ipa`.

2. [ ] **Refactor untestable logic into pure, tested functions (no behaviour change).**
   Split into pieces:
   - 2a. `ScanDataWriter`: move PLY text and poses JSON formatting into functions over plain arrays; test them.
   - 2b. `CaptureModel` (CaptureView.swift): pull boost/photo-timing decisions, phase mapping and pass logic out of the class.
   - 2c. `ObjectFinder`: pull the label/instance statistics and centering/size maths out of `analyze`.
   - 2d. `Reconstructor`: pull `tileBoxes` and result/note text out; `PrintExporter` floor detection and smoothing made internal and tested.
   Done when: each piece has tests and CI is green; the app's behaviour is unchanged.

3. [ ] **Room mode with Apple RoomPlan.**
   New `ScanKind.room` in `Models.swift`; capture screen with `RoomCaptureView`/`RoomCaptureSession`; export the
   `CapturedRoom` to `.usdz` saved via `ScanStore`; show in list, detail and share. Guard with `RoomCaptureSession.isSupported`.
   Done when: CI green, room scans decode alongside old saves (test), and the phone checklist lists the on-device checks.

4. [ ] **Room results.** 2D floor plan view (walls, doors, windows, openings from `CapturedRoom`), room dimensions,
   floor plan PDF/PNG export and a dimensions CSV.
   Done when: plan geometry and CSV are pure functions with tests; CI green.

5. [ ] **Furniture mode (README roadmap Phase 2).** Live LiDAR scene mesh
   (`ARWorldTrackingConfiguration.sceneReconstruction`) exported to `.usdz`/`.obj` via `MeshIO`.
   Done when: mesh conversion/export is tested; CI green.

6. [ ] **Quality passes.** Error handling and user-facing messages, accessibility labels, storage cleanup,
   README updates for every user-visible feature.
   Done when: each pass is its own small commit with CI green.

## Discovered
<!-- New items found while working go here, then get slotted into the order above. -->
- Keep CI fast: the full PrintExporter tests take ~4 min each unoptimized; the test job now builds with `-O`. If it is still slow, shrink the voxel grid via an internal option used only by tests.
