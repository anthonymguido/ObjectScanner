# Backlog

Ordered: the loop takes the top unblocked item. Items over ~300 changed lines get split here first.
Mark `[x]` when done (CI green), or `blocked: <reason>`.

1. [x] **Test harness + CI test job green.**
   Done when: `ObjectScannerTests` target exists in `project.yml`, the `test` job in `build-ipa.yml` passes, and the
   `build` job still produces `ObjectScanner.ipa`.

2. [x] **Refactor untestable logic into pure, tested functions (no behaviour change).**
   Split into pieces:
   - [x] 2a. `ScanDataWriter`: move PLY text and poses JSON formatting into functions over plain arrays; test them.
   - [x] 2b. `CaptureModel` (CaptureView.swift): pull boost/photo-timing decisions, phase mapping and pass logic out of the class.
   - [x] 2c. `ObjectFinder`: pull the label/instance statistics and centering/size maths out of `analyze`.
   - [x] 2d. `Reconstructor`: pull `tileBoxes` and result/note text out; `PrintExporter` floor detection and smoothing made internal and tested.
   Done when: each piece has tests and CI is green; the app's behaviour is unchanged.

3. [x] **Room mode with Apple RoomPlan.**
   New `ScanKind.room` in `Models.swift`; capture screen with `RoomCaptureView`/`RoomCaptureSession`; export the
   `CapturedRoom` to `.usdz` saved via `ScanStore`; show in list, detail and share. Guard with `RoomCaptureSession.isSupported`.
   Done when: CI green, room scans decode alongside old saves (test), and the phone checklist lists the on-device checks.
   Docs checked 2026-12-03: RoomPlan is iOS 16+ (also Mac Catalyst), `RoomCaptureSession.isSupported`,
   `CapturedRoom.export(to:exportOptions:)` (default `.mesh`; `.parametric`, `.model`), `CapturedRoom` is Codable,
   `RoomBuilder.capturedRoom(from:)` turns `CapturedRoomData` into the final room. Only camera permission is needed
   (`NSCameraUsageDescription` already in Info.plist). `RoomCaptureViewDelegate` inherits `NSCoding`.
   Split into pieces:
   - [x] 3a. `ScanKind.room`, `ScanStore.create(kind:)`, `roomDataURL` (room.json; the room's 3D model is model.usdz),
     restart recovery for room scans (pure `ScanStore.recovered`, tested), list row shows "Room".
   - [x] 3b. Room capture screen (`RoomCaptureView` in a `UIViewRepresentable`, Done/Cancel), `RoomBuilder` → export
     model.usdz + room.json, "New room scan" entry point guarded by `RoomCaptureSession.isSupported`.
   - [x] 3c. Room scan detail page: view in AR / share model.usdz, room facts (counts of walls, doors, windows, objects);
     hide the photo/build/print/export sections that only apply to object scans. README section.

4. [x] **Room results.** 2D floor plan view (walls, doors, windows, openings from `CapturedRoom`), room dimensions,
   floor plan PDF/PNG export and a dimensions CSV.
   Done when: plan geometry and CSV are pure functions with tests; CI green.
   Docs checked 2026-12-04: `CapturedRoom.Surface`/`Object` have `transform` (simd_float4x4) and `dimensions`
   (simd_float3; surfaces: width × height); `polygonCorners` (iOS 17) is in local plane coordinates.
   Split into pieces:
   - [x] 4a. Pure `FloorPlan` (segments along each surface's width, object boxes, bounds, size, wall height,
     alignment/normalize, CSV) with tests; `FloorPlanItems` adapter from `CapturedRoom` / room.json.
   - [x] 4b. Floor plan drawing (SwiftUI `Canvas`) on the room page with the dimensions line.
   - [x] 4c. Export: floor plan PDF and PNG, dimensions CSV, via the share sheet.

5. [x] **Furniture mode (README roadmap Phase 2).** Live LiDAR scene mesh
   (`ARWorldTrackingConfiguration.sceneReconstruction`) exported to `.usdz`/`.obj` via `MeshIO`.
   Done when: mesh conversion/export is tested; CI green.
   Split into pieces:
   - [x] 5a. Pure `LiveMesh` (merge `MeshPiece`s to world space, weld seams, crop to a box above the floor, area,
     OBJ text with optional vertex colours) with tests, round-tripped through ModelIO.
   - [x] 5b. Live scanning screen: `ARWorldTrackingConfiguration.sceneReconstruction = .mesh` on LiDAR devices,
     mesh shown as it grows, Done saves pieces; new scan kind "Furniture" in the + menu.
   - [x] 5c. Crop box around the furniture, export `.obj` and `.usdz` (ModelIO), view in 3D / share.
   - [x] 5c2. Pack the usdz ourselves: ModelIO can't write `.usdz` on the CI simulator (the round-trip test skips),
     so write `.usdc` with ModelIO and store it in a zip with 64-byte-aligned data (the USDZ rule). Done when a
     packed file round-trips through ModelIO in a test that does not skip; CI green.
   - [x] 5d. Camera colour: sample captured frames per vertex, coloured OBJ / USDZ. Split into:
     - [x] 5d1. Pure `CameraSnapshot` (projection, pixel sampling, save/load) and `VertexColorer` (weighted per-vertex
       colour from best-facing near views, which frames to keep) with tests on a synthetic camera.
     - [x] 5d2. Keep snapshots during the furniture scan (small RGB from `capturedImage`, scaled intrinsics), colour the
       trimmed mesh, coloured OBJ and vertex-colour USDZ.
     - [x] 5d3. Coloured USDZ: ModelIO's USD writer drops vertex colours (CI: "not kept"), so the model in AR
       is uncoloured. Bake the vertex colours into a texture atlas (each triangle gets a small cell, UVs into it),
       write a `.usda` by hand (mesh, UVs, UsdPreviewSurface with a UsdUVTexture) and pack it with the PNG via
       UsdzPacker. Keep the grey base colour when there are no colours. Done when a coloured usdz loads back with
       its texture in a test; CI green.

6. [x] **Quality passes.** Error handling and user-facing messages, accessibility labels, storage cleanup,
   README updates for every user-visible feature.
   Done when: each pass is its own small commit with CI green.
   Split into passes:
   - [x] 6a. Storage clean-up: share/export copies in tmp removed at launch and when a scan is deleted (tested).
   - [x] 6b. Accessibility labels for icon-only buttons, the floor plan and the live mesh screen.
   - [x] 6c. Error messages: no bare error text without context; failures to prepare a share are shown, not printed.
   - [x] 6d. README pass over every feature.

## Discovered
<!-- New items found while working go here, then get slotted into the order above. -->
- [x] Keep CI fast: the test job builds with `-O`; full test run went from 578 s to 9 s (2026-12-03).
