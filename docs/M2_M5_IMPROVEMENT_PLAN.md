# M2 + M5 improvement plan (Zoya)

Every known flaw, limitation and improvement for **M2 Road damage** and
**M5 Pedestrians & animals**, checked against the feature list (FE) and the
60% report. Tick items off as each task is approved.

**Kind:** 🟦 app code · 🟧 model training · 🟩 testing · 🟨 report

**Done:** [ ] not started · [~] built, waiting for training / test · [x] done and approved

**Workflow per task:** plan → approval → build → test → phone check → final approval.

---

## A. Shared by M2 and M5 (same camera and model)

| # | Done | Problem | Evidence | Fix | Kind |
|---|---|---|---|---|---|
| A1 | [~] | Very slow: 0.6–0.8 frames a second | Report §6; requirement is 300 ms per frame (~3 fps) | Smaller model input (416/320), faster image conversion, try GPU / NNAPI, float16 or int8 model | 🟦🟧 |
| A2 | [ ] | Misses hazards at high speed | Few frames (A1) and blurry frames | A1 + blur training (A3) + shorter exposure where the phone allows | 🟦🟧 |
| A3 | [~] | No training on blurred photos | Pass 5 used mostly sharp, still photos | Add motion-blurred copies in Pass 6 before final training | 🟧 |
| A4 | [~] | Widest (ultra-wide) back lens is chosen | `_pickWidestBackCamera` in `drive_viewfinder.dart` | Far hazards look smaller; use the main lens and compare | 🟦🟩 |
| A5 | [~] | Only 3 boxes drawn on screen | `_maxOverlayBoxes = 3` in `camera_yolo_detector.dart` | Show up to ~8 | 🟦 |
| A6 | [~] | Many hazards in one place: some skipped | One alert per type every 6 s; one road + one life alert at a time | Group them: "3 potholes ahead" | 🟦 |
| A7 | [~] | Nearby hazards treated as the same one | "Same hazard" distance check of 0.16 of the frame | Tighter matching using box overlap as well as distance | 🟦 |
| A8 | [~] | Only announced hazards are counted | Events are created only when an alert is emitted | Count every confirmed hazard for M7, even if not spoken | 🟦 |
| A9 | [~] | Weak at night / low light | No image brightening; little night data; no night score | See B4, C6 | 🟦🟧🟩 |
| A10 | [ ] | Training data not from Pakistan | Report §6 | Add public South Asian road sets (e.g. India RDD, IDD) | 🟧 |
| A11 | [ ] | No real-road tests | Phone tests were clips on a laptop screen | Road video tests + one safe real drive, with results recorded | 🟩 |
| A12 | [ ] | Almost no automatic tests for M2/M5 | One widget test (plus M6 tests) | Tests for thresholds, filters, time estimate, alert grouping | 🟩 |
| A13 | [ ] | Seconds estimate is rough | Fixed guesses of 10 / 25 / 45 m per band | Distance from box position on the road and camera height | 🟦 |
| A14 | [~] | Too many voice alerts; music not lowered | Each warning is spoken separately; report promised music ducking | Short phrases; lower music while speaking | 🟦 |

## B. M2: road damage

| # | Done | FE | Problem | Fix | Kind |
|---|---|---|---|---|---|
| B1 | [~] | FE-1 | Cracks very weak (mAP50 0.18) | More and better crack data; crack-focused training | 🟧 |
| B2 | [~] | FE-1 | Potholes below target (0.47 vs 0.55) | More pothole data: small, far, wet | 🟧 |
| B3 | [ ] | FE-2 | No separate scores for marked and unmarked bumps | Test each type and report | 🟩🟨 |
| B4 | [~] | FE-4 | No night handling | Brighten dark frames, night training photos, night test set | 🟦🟧🟩 |
| B5 | [~] | FE-5 | Whole frame scanned (`lowerRoiFraction = 1.0`) | Scan only the lower road area for pothole / crack / bump; also helps speed | 🟦 |
| B6 | [ ] | FE-3 | Report says "50–100 m"; app warns in seconds | Keep seconds; change wording to "time-to-reach from range and GPS speed" | 🟨 |
| B7 | [~] | FE-6 | False alerts from lane lines and shadows | Keep filters; add unlabelled shadow / lane-line photos to training | 🟧 |
| B8 | [ ] | own | Puddles and patches confused with potholes | Add unlabelled puddle / patch photos | 🟧 |

## C. M5: people and animals

| # | Done | FE | Problem | Fix | Kind |
|---|---|---|---|---|---|
| C1 | [ ] | FE-1 | Far people missed | Small-person data + B5 road area | 🟧 |
| C2 | [~] | FE-2 | Animal 2-frame rule never runs (one-frame shortcut 0.48 < animal gate 0.58) | Fix `_readyToAnnounce` so animals need 2 frames | 🟦 |
| C3 | [ ] | FE-2 | No per-animal scores in app tests | Test each animal and report | 🟩🟨 |
| C4 | [~] | FE-3 | On road vs road edge: not built | Use box position and lane area: "on road" / "roadside" | 🟦 |
| C5 | [~] | FE-4 | Alert doesn't combine proximity and speed | Earlier, more urgent when fast and close; quiet for roadside when slow | 🟦 |
| C6 | [~] | FE-6 | No night handling | Same as B4 + night people / animal data | 🟦🟧🟩 |
| C7 | [~] | FE-5 | Solo vs crowd: not built | Count people per frame: 1 = pedestrian, 3+ = "crowd ahead" | 🟦 |
| C8 | [~] | own | Requirement says 80% confidence for audio in crowded areas; code uses 0.40 | Pick one rule; fix code or report | 🟦🟨 |
| C9 | [ ] | own | Cat and buffalo rare, cause false alerts | Raise gates or merge; check scores | 🟦🟧 |
| C10 | [~] | own | No "close, slow down" red state for people | Red box and urgent voice when a person is near | 🟦 |

## D. Report

| # | Done | Fix |
|---|---|---|
| D1 | [ ] | Explain the time-based (seconds) warning instead of "50–100 m" |
| D2 | [ ] | Speed table: frames per second before and after |
| D3 | [ ] | Per-class scores, including a night score |
| D4 | [ ] | Road test results and new automatic tests |

---

## Tasks

| Task | Items | Model training? | Status |
|---|---|---|---|
| T1 Alerts and counting | A5, A6, A7, A8, A14, C2 | No | Built and unit-tested 2026-11-28 (test/hazard_alerts_test.dart, 14 tests). Phone 2026-11-28: A5, A6, A8 confirmed (summary 14 pothole / 3 person / 1 crack = logs). Pending: A14 music test; C2 unit-tested only (no animal in clip) |
| T2 Road area and speed | B5, A1, A4 | Export only | Built 2026-11-29: timing on debug chip, main lens 1x, road-area crop (top 35%, test/road_area_test.dart), XNNPack default with GPU option and CPU fallback, notebook cell 20 speed-test exports. Waiting for phone fps test and the 416/320 exports |
| T3 Pass 6 training upgrade | A3, B1, B2, B7, B8, A10, C1, C9 | Yes | Built in the notebook (cell 12b, cells 13/14/17) on 2026-11-28; waiting for Pass 6 training. Not covered: A10 (RDD2022 adds Japan, Czech, USA, Norway, China, not South Asia), B8 puddles (no verified public set), C1 (→ T2 road zoom), C9 (→ T4 app gates) |
| T4 M5 smart alerts | C4, C5, C7, C8, C10 | No | Built and unit-tested 2026-11-29 (lib/data/services/road_zone.dart, test/road_zone_test.dart, 18 tests). Waiting for phone check |
| T5 Night | B4, C6, A9 | Yes (night data) | Training part built with T3 (night look on 12% of training photos, real-night score in cell 17); app part not started |
| T6 Better time estimate | A13 | No | Not started |
| T7 Testing | A11, A12, B3, C3 | No | Not started |
| T8 Report | D1–D4, B6 | No | Not started |
