# Loop log

One line per iteration: date | backlog item | commit | CI result | notes

2026-12-03 | 1 Test harness + CI test job | 45d107f | green (44 tests; test job 15 min, PrintExporter end-to-end ~578 s unoptimized) | draft PR #1 opened; test job now built with -O
2026-12-03 | 2a ScanDataWriter pure formatters | ed7ac80 | green (49 tests, 11 s) | writePLY/writePoses output unchanged; CI -O speedup confirmed (578 s -> 9 s)
2026-12-03 | 2b CaptureModel -> CapturePolicy | cc02f5c | green (63 tests, 7 s) | boost/limit/pass/hint/tracking rules now pure; phase(for:) internal + tested
2026-12-03 | 2c ObjectFinder -> FinderMath | 7da45b1 | green (82 tests, 13 s) | stats/pick/outline/depth/size/ready rules now pure; analyze() just reads the mask and depth
2026-12-03 | 2d Reconstructor + PrintExporter helpers | 51cdebc | green (98 tests, 11 s) | tileBoxes/tiled note/build result + findFloor/taubinSmooth tested; item 2 complete
