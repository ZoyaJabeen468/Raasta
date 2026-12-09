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
| A3 | [x] | No training on blurred photos | Pass 5 used mostly sharp, still photos | Add motion-blurred copies in Pass 6 before final training | 🟧 |
| A4 | [~] | Widest (ultra-wide) back lens is chosen | `_pickWidestBackCamera` in `drive_viewfinder.dart` | Far hazards look smaller; use the main lens and compare | 🟦🟩 |
| A5 | [x] | Only 3 boxes drawn on screen | `_maxOverlayBoxes = 3` in `camera_yolo_detector.dart` | Show up to ~8 | 🟦 |
| A6 | [x] | Many hazards in one place: some skipped | One alert per type every 6 s; one road + one life alert at a time | Group them: "3 potholes ahead" | 🟦 |
| A7 | [~] | Nearby hazards treated as the same one | "Same hazard" distance check of 0.16 of the frame | Tighter matching using box overlap as well as distance | 🟦 |
| A8 | [x] | Only announced hazards are counted | Events are created only when an alert is emitted | Count every confirmed hazard for M7, even if not spoken | 🟦 |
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
| T2 Road area and speed | B5, A1, A4 | Export only | Built 2026-11-29: timing on debug chip, main lens 1x, road-area crop (top 35%, test/road_area_test.dart), notebook cell 20 speed-test exports. 2026-11-29: default changed from XNNPack to **CPU** (XNNPack delegate crashed natively on the test phone); CPU fallback kept. Phone 2026-11-29 (old 640 model): 0.4–0.6 fps as the phone warmed. 2026-11-30: **416 Pass 6 model in the app**. Waiting for phone fps test with it |
| T3 Pass 6 training upgrade | A3, B1, B2, B7, B8, A10, C1, C9 | Yes | **Trained 2026-11-29/30 on Kaggle** (2× T4, 92 epochs in the 9.5 h limit, mAP50 0.385 → 0.613, still rising slowly, no overfitting). Results in `ml/pass6_output/` (results below). Not covered: A10 (RDD2022 adds Japan, Czech, USA, Norway, China, not South Asia), B8 puddles (no verified public set), C1 (→ T2 road zoom), C9 (→ T4 app gates) |
| T4 M5 smart alerts | C4, C5, C7, C8, C10 | No | Built and unit-tested 2026-11-29 (lib/data/services/road_zone.dart, test/road_zone_test.dart, 18 tests). Phone 2026-11-29: person, cat, dog detected and announced. Waiting for on-road / roadside check |
| T5 Night | B4, C6, A9 | Yes (night data) | Training part done with T3 (night look on 12% of training photos; real-night score 0.750 → 0.818). App part built and unit-tested 2026-12-01: dark frames brightened before the model (gamma curve toward brightness 90/255, strongest 0.45, measured on the road area only; `NightBoost` in yolo_m2_interpreter.dart, test/night_boost_test.dart, 9 tests). Log shows `light N boost G`. Waiting for phone check in a dark scene |
| T6 Better time estimate | A13 | No | Not started |
| T7 Testing | A11, A12, B3, C3 | No | Not started |
| T8 Report | D1–D4, B6 | No | Not started (D3 numbers now available, see below) |

---

## Pass 6 results (Kaggle, 2026-11-30)

Files: `ml/pass6_output/` (exports, `finetune/results.csv`, charts, `results/*.json`).
Test set: 6006 photos; night = 347 real photos darker than 60/255; blur = 600 blurred copies.

**Old vs new, average over the 11 old classes (640 input)**

| Test photos | Pass 5 | Pass 6 |
|---|---|---|
| Normal | 0.610 | 0.650 |
| Night | 0.750 | 0.818 |
| Blur | 0.338 | 0.591 |

**Per class, normal photos (mAP50, 640)**

| Class | Pass 5 | Pass 6 | | Class | Pass 5 | Pass 6 |
|---|---|---|---|---|---|---|
| pothole | 0.432 | 0.468 | | cat | 0.839 | 0.825 |
| crack | 0.084 | 0.351 | | horse | 0.753 | 0.706 |
| speed_bump | 0.517 | 0.530 | | donkey | 0.769 | 0.753 |
| person | 0.244 | 0.489 | | goat | 0.762 | 0.744 |
| cow | 0.657 | 0.638 | | dog | 0.675 | 0.683 |
| buffalo | 0.973 | 0.965 | | 8 vehicle classes (new) | – | 0.38–0.72 |

Animals dropped slightly (0.01–0.05); road damage and people improved.
Night pothole (1.000) and speed bump (no score) come from very few dark road
photos and are not reliable. Pothole is still below the 0.55 target (B2).

**Input size (mAP50)**

| Size | All 19 | Old 11 | Vehicles | Pothole | Crack | Person |
|---|---|---|---|---|---|---|
| 640 | 0.613 | 0.650 | 0.562 | 0.468 | 0.351 | 0.489 |
| **416 (in app)** | 0.575 | 0.609 | 0.529 | 0.441 | 0.305 | 0.385 |
| 320 | 0.517 | 0.555 | 0.466 | 0.401 | 0.247 | 0.291 |

416 chosen: same old-class score as the Pass 5 app model (0.609 vs 0.610)
with about 2.4× less work per frame. Pass 5 model backed up in
`ml/pass6_output/pass5_backup/`.

---

## Other work (outside this plan)

- **Pass 7 night training** (2026-12-02, notebooks written, not run yet): `ml/colab/RAASTA_PASS7_KAGGLE_DATA.ipynb` (NPD night potholes, BharatPotHole, ThirdEye night frames, Roboflow night / unpainted bumps; Pass 6 fills missing labels at ≥ 0.50; NPD test and ThirdEye night benchmark kept for scoring only) and `RAASTA_PASS7_KAGGLE_TRAIN.ipynb` (from Pass 6, 20 classes with new `animal`, ~9 h, Pass 6 vs Pass 7 on normal / night / blur / NPD / ThirdEye night, prints USE PASS 7 only if day drops ≤ 0.01 and night gains > 0.01). Guide: `ml/colab/RAASTA_PASS7.md`. App 20-class support waits for the decision. Python not run locally (no Python on the laptop), so the first Kaggle run is the real check.

- **GPS hazard memory** (2026-12-01, built and unit-tested, `test/hazard_map_test.dart` 17 tests; needs two real drives on the same road to check): confirmed potholes, speed bumps and cracks (≥ 0.50) are saved on the phone with GPS position (moved 10 m ahead, where the camera saw it) and direction of travel; the same type within 15 m is merged. Later drives warn 30–200 m ahead (about 12 s at speed), same direction only, once per trip, with the normal sentence and a "SAVED HAZARD" card; not counted in the trip log. Self-cleaning: passing it twice with the camera on without seeing it again removes it (repaired); unseen for 60 days removes it; at most 5,000 kept (~100 bytes each). Files: `saved_hazard.dart`, `hazard_map.dart`, `local_store.dart` (box `hazard_map`), `drive_provider.dart`, `drive_alert.dart`.
- **Hazard memory review fixes** (2026-12-01, 21 tests): deleted as repaired only after 3 camera-on passes in a row without a sighting (was 2; the model finds a pothole in ~40% of frames); a re-sighting counts from 0.42; "ahead" = within 15 m sideways of the line of travel (the 25° cone caught parallel roads); not saved without a direction; cracks not saved; the live voice is skipped for 20 s after a memory warning of the same type (card still shows); each pass judged once per trip.
- **Speed test builds** (2026-12-01): `build/test_cpu4.apk` (current default), `build/test_gpu.apk` (`RAASTA_ACCEL=gpu`), `build/test_cpu6.apk` (`RAASTA_THREADS=6`). Waiting for phone fps comparison.

- **M7 trip score** (2026-11-29, phone-checked): score from overspeed count, time over the limit and wrong-way warnings (hazards don't lower it); trip starts at 5 km/h; summary shows speeding; Discard asks first. `test/trip_score_test.dart`, 9 tests.
- **Crash fixes** (2026-11-29): Drive close crash (model closed while a frame was running) fixed in `yolo_m2_interpreter.dart` (phone-checked) and `sign_interpreter.dart` (Amna's file, not yet phone-checked).
- **Zoya's review fixes** (2026-12-01, `test/animal_crowd_test.dart`, 15 tests): animal gate 0.58 → 0.45 (buffalo back to normal, cat stays 0.65); summed animal scores ≥ 0.55 count as an animal; unsure kind (top < 0.60 or kind changes between frames) shown and spoken as "Animal" / "جانور"; a close animal on the road goes on one frame; potholes and speed bumps go on the first frame at ≥ 20 km/h (cracks still two); people counted over 2 s for crowds, a growing crowd may speak once inside the pedestrian gap; crowd single-person gate 0.80 → 0.60 (**changes SRS rule, report C8**); emoji icons for animals (cow showed a cat paw). Alert wording unchanged by request. Still open: alerts come late because the model only sees road damage at ~10–15 m and runs at ~1 fps (next: GPU test, then GPS hazard memory); speed bumps never scored above 0.19; no night animal training data.
- **Video test 3 fixes** (2026-12-01): crack gate 0.34 → 0.45 with no small-box discount (false "Crack" on smooth road); crack / pothole boxes 60%+ inside a vehicle box dropped (rickshaw panel read as crack).
- **Video test 2 fixes** (2026-12-01): person on a two- or three-wheeler box is the rider, not a pedestrian; size limit now cats only (a close goat read as "dog" was dropped). Video test 2 results: Pass 6 416 confirmed on phone, 0.9–1.2 fps (was 0.4–0.6), night boost active (light 58–84 → boost 0.70–0.94), alert card at top OK; still weak: night detections, speed bumps, goats read as cows.
- **Video test fixes** (2026-12-01, from a 5-minute phone video test, built and unit-tested, `test/false_alarm_test.dart` 15 tests): person box on a car box dropped (Pass 6 vehicles); huge person box (>12% of frame) needs 0.65 and two frames; person over 30% of frame rejected; cat/dog over 10% of frame and animals wider than 3:1 rejected; cat and buffalo need 0.65 (C9); box-inside-box merged; one-frame alerts need 0.55 (else two frames); far people/animals no longer told "slow down now"; overlapping labels hidden; alert card moved to the top over the sky band. Waiting for phone retest.
