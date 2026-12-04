# Loop log

One line per iteration: date | backlog item | commit | CI result | notes

2026-12-03 | 1 Test harness + CI test job | 45d107f | green (44 tests; test job 15 min, PrintExporter end-to-end ~578 s unoptimized) | draft PR #1 opened; test job now built with -O
2026-12-03 | 2a ScanDataWriter pure formatters | ed7ac80 | green (49 tests, 11 s) | writePLY/writePoses output unchanged; CI -O speedup confirmed (578 s -> 9 s)
2026-12-03 | 2b CaptureModel -> CapturePolicy | cc02f5c | green (63 tests, 7 s) | boost/limit/pass/hint/tracking rules now pure; phase(for:) internal + tested
2026-12-03 | 2c ObjectFinder -> FinderMath | 7da45b1 | green (82 tests, 13 s) | stats/pick/outline/depth/size/ready rules now pure; analyze() just reads the mask and depth
2026-12-03 | 2d Reconstructor + PrintExporter helpers | 51cdebc | green (98 tests, 11 s) | tileBoxes/tiled note/build result + findFloor/taubinSmooth tested; item 2 complete
2026-12-04 | 3a Room scan kind + storage + recovery | bf0edd8 | green (109 tests) | item 3 split into 3a-3c; test job waited ~14 min for a runner and gh API gave 502s (watch loop now re-checks status)
2026-12-04 | 3b Room capture screen (RoomPlan) | 440d7cf | green (117 tests) | RoomCaptureView + model.usdz/room.json save, +-menu Object/Room; on-device behaviour unverified (phone checklist)
2026-12-04 | 3c Room detail page + README | a15ebb3 | green (125 tests) | DetailSections rules tested; item 3 complete; CI wait now a script keyed on head_sha
2026-12-04 | 4a Floor plan geometry + CSV | 71f5c72 | green (135 tests) | item 4 split into 4a-4c; nothing user-visible yet
2026-12-04 | 4b Floor plan drawing on room page | 85e2784 | green (141 tests) | Canvas plan + legend + room size; look unverified on device
2026-12-04 | 4c Floor plan export (PDF/PNG/CSV) | eda8ff9 | green (145 tests) | Share floor plan button; item 4 done; files unverified on device
2026-12-04 | 5a Live mesh merge/weld/crop/OBJ | 287b619 | green (157 tests) | item 5 split into 5a-5d; nothing user-visible yet
2026-12-04 | 5b Furniture live mesh screen | 8408f4d + 0fa4942 | green on 2nd try (169 tests) | 1st try: tests needed @MainActor; mesh scan unverified on device
2026-12-04 | 5c Furniture trim + usdz | f4c49b3 | green (180 tests, 1 skipped) | usdz round-trip skipped: ModelIO cannot write .usdz on simulator; added 5c2 to pack usdz ourselves
2026-12-04 | 5c2 Pack usdz ourselves | f6688bc | green (186 tests, 0 skipped) | usdc packed into aligned zip loads back via ModelIO; fixed 4 lost string interpolations from 5b/5c
2026-12-04 | 5d1 Vertex colours from snapshots | 86b3dec | green (194 tests) | 5d split into 5d1/5d2; nothing user-visible yet
2026-12-04 | 5d2 Colour trimmed furniture | 91813eb | green (199 tests) | OBJ coloured; usdz vertex colours NOT kept by ModelIO USD writer -> added 5d3 texture bake
2026-12-04 | 5d3 Coloured usdz via baked texture | bb17845 | green (207 tests) | ModelIO resolves baseColor to usdz[texture.png]; item 5 done; AR colour unverified on device
2026-12-04 | 6a Temp share/export clean-up | a65067a | green (210 tests) | item 6 split into 6a-6d
2026-12-04 | 6b VoiceOver labels | ef078d4 | green (212 tests) | floor plan summary, rows combined, thumbnails hidden; unverified with VoiceOver
2026-12-04 | 6c Share failure messages | d5f575b + 6a09d42 | green on 2nd try (217 tests) | 1st try: extra full stop after ?; alerts unverified on device
2026-12-04 | 6d README pass | 86ee635 | green (217 tests) | item 6 done; backlog empty -> loop stopped
