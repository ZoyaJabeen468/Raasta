# Raasta FYP — Joint Work Plan (Zoya & Amna)

**Project:** Raasta — Real-time road hazard awareness for drivers (Pakistan)  
**Team:** Zoya (BS Data Science) · Amna (BAI)  
**App stack:** Flutter + on-device TFLite (YOLOv8) + Firebase Auth + Hive + Firestore backup  
**Last updated:** 2026-12-04 (all modules built; documentation phase starts 2026-12-05)  
**Collaboration:** GitHub (one repo, PR-based)  
**Document purpose:** Single source of truth for who does what, how, and when. Update this file when scope changes.

---

## 1. Project goal (one sentence)

Raasta uses the phone’s rear camera, GPS, and voice alerts to warn drivers about road damage, people/animals, traffic signs, speeding, and wrong-way driving, then stores a local trip summary — with no internet required while driving.

---

## 2. Modules overview & current status

| Module | Name | Status (2026-12-04) | Owner |
|--------|------|---------------------|-------|
| M1 | User onboarding & profile | **Done**; plus cloud backup of trips, settings and saved hazards to Firestore (restores after reinstall, phone-tested) | Shared |
| M2 | Road damage detection | **Done**: Pass 8 model (21 classes, 416 px); false-alarm rules (no pothole/crack/speed bump on a vehicle, small-box check) | **Zoya** |
| M3 | Traffic sign reading | **Done**: 24-class sign TFLite + English OCR (ML Kit) + spoken alerts; Urdu is voice only (ML Kit has no Urdu reader) | **Amna** |
| M4 | Speed monitoring & alerts | **Done**: live limit from detected speed-limit signs (60 km/h until a sign is read) | **Amna** |
| M5 | Pedestrians & animals | **Done**: person + 7 animals + general animal; rider rule (people on bikes/rickshaws are not pedestrians) | **Zoya** |
| M6 | Wrong-way driving | **Done**: camera sees vehicle fronts/rears + GPS; 60 s confirm; demo mode and video test mode; video test warned on `wrongway1` | **Zoya** |
| M7 | Driver insights dashboard | **Done**: all hazard types + wrong-way counts, trip summary, weekly dashboard, hazard memory | **Zoya** |

**Remaining work is documentation only:** report chapters, evaluation pack, demo video, slides, viva prep. No new features.

---

## 3. Equal workload split

### Zoya (BS Data Science) — ~50%

| Area | Responsibility |
|------|----------------|
| **M2 + M5** | One YOLOv8n model, 21 classes (Pass 8) → TFLite → Flutter alerts |
| **M6** | Wrong-way detection (vehicle direction from the same model + GPS + delay + alerts) |
| **M7** | Trip/hazard analytics for all new event types |
| **Evaluation** | Metrics tables, confusion notes, failure cases for report |

### Amna (BAI) — ~50%

| Area | Responsibility |
|------|----------------|
| **M3** | Sign detection + OCR (EN/Urdu) + speak in preferred language |
| **M4 link** | Speed limit from detected signs (replace fixed 60 km/h) |
| **Pipeline** | Run OCR only when a sign is detected (battery) |
| **Integration** | Clean APIs so Zoya’s M7 can log sign/speed events |

### Shared (both)

- GitHub PRs and code review of each other’s work  
- Joint road tests and demo video  
- Final report merge, slides, viva prep  
- Week 8–9 full-app integration

---

## 4. Class / event contracts (so we don’t conflict)

### Zoya’s YOLO classes (`raasta_m2_m5`)

| ID | Class | Module |
|----|--------|--------|
| 0 | `pothole` | M2 |
| 1 | `crack` | M2 |
| 2 | `speed_bump` | M2 |
| 3 | `person` | M5 |
| 4 | `cow` | M5 |
| 5 | `buffalo` | M5 |
| 6 | `dog` | M5 |
| 7 | `cat` | M5 |
| 8 | `horse` | M5 |
| 9 | `donkey` | M5 |
| 10 | `goat` | M5 |
| 11–14 | two/three-wheeler front/rear | M5 rider rule, M6 |
| 15–16 | four_wheeler front/rear | M6 |
| 17–18 | heavy vehicle front/rear | M6 |
| 19 | `animal` (general; not used for alerts) | M5 |
| 20 | `rider` | M5 rider rule |

Current file: `assets/models/raasta_m2_m5.tflite` = Pass 8, output `[1, 25, 3549]`.

### Events Amna must emit for M7 (Zoya displays)

When these happen, write into the same trip log structure (extend Hive model together in one PR):

- `speed_warning` (limit used, current speed)  
- `sign_read` (optional count: signs spoken)  
- `wrong_way` — **Zoya emits this**; Amna does not own M6  

### Events Zoya must emit for M7

- Counts: pothole, crack, speed_bump, person, cow, buffalo, dog, cat, horse, donkey, goat  
- `wrongWay` alert count (M6)  

---

## 5. How to work — Zoya (detailed)

### 5.1 M2 + M5 — Train one model

> **Status (2026-12-04): done.** Trained in passes 1–8 (Colab, then Kaggle for Pass 7–8). Pass 8 is in the app; on 125 test frames it cut pedestrian false alarms on riders from 94 to 52 compared with Pass 7. The steps below are kept as the original plan.

**Goal:** Fine-tune `yolov8n.pt` on 11 classes; ship `assets/models/raasta_m2_m5.tflite`.

**Where:** Google Colab (T4 GPU). Local PC has no NVIDIA GPU — do **not** train locally.

**Start here:**

1. Read `ml/README.md` and `ml/DATASETS.md`  
2. Open Colab → upload `ml/colab/RAASTA_YOLOv8_M2_M5.ipynb`  
3. Runtime → GPU (T4)  
4. Add Roboflow API key  
5. Run all → download `.pt` + `.tflite`  
6. Put TFLite in `assets/models/raasta_m2_m5.tflite`  
7. Update Flutter interpreter: `numClasses = 11`, map new `HazardType`s, TTS phrases  

**Target:** mAP50 ≈ 0.55–0.75 (realistic). Do not chase 96% paper numbers.

**Polish (after baseline works):**

- Add 50–200 local Islamabad/Rawalpindi frames if possible  
- Tune confidence per class (speed_bump usually higher threshold)  
- Keep ROI focused on road; night = more night images + torch, not a second model  

**Done when:** Live phone demo detects at least pothole/bump + person (and ideally 1 animal class) with voice alert.

### 5.2 M6 — Wrong-way (no custom training)

**Goal:** Visual + voice warning after confirmation delay.

**Implemented approach:**

1. The YOLO model labels each vehicle as **front** (facing us) or **rear** (going our way)  
2. Over 10 s, ≥ 2 facing-us vehicles in our path and ≥ 75% of the evidence → "against us"  
3. Counts only while GPS speed ≥ 8 km/h; a turn > 45° or a vehicle going our way resets the timer  
4. After **60 s** conflict → warning + voice, **90 s** cooldown  
5. **Demo mode** (Settings): warning after ~20 s indoors. **Video test** (Settings): real camera check on simulated speed, for testing with YouTube clips on a laptop screen. Neither saves events  
6. Real events are logged as `HazardType.wrongWay` into trip history (M7)

Full details: `docs/M6_WRONG_WAY.md`.

**Do not** train a wrong-way neural net for FYP.

**Done when:** Demo (or staged reverse) shows delayed alert + M7 count.

### 5.3 M7 — Dashboard extensions

**Goal:** Show new hazard types + wrong-way + keep weekly overview accurate.

**Tasks:**

- Extend `HazardType` / trip counters for M5 + wrong-way  
- Trip summary sheet after drive  
- Weekly totals still work offline (Hive)  

**Done when:** After a test drive, dashboard numbers match what was announced.

### 5.4 Evaluation pack (viva)

Save in `docs/eval/` or report appendix:

- Training curves / best mAP50  
- Per-class notes (what fails: small cracks, night goats, etc.)  
- 5–10 screenshot/video failure examples  

---

## 6. How to work — Amna (detailed)

### 6.1 M3 — Traffic sign reading

**Goal:** Detect sign → OCR text → speak in user language (EN / Urdu / bilingual).

**Do this in layers (don’t start with Urdu OCR):**

| Step | What | How |
|------|------|-----|
| 1 | Sign **detector** | Fine-tune small YOLO on traffic signs **or** use a public sign model; export TFLite |
| 2 | **English OCR** | Prefer Google ML Kit Text Recognition (on-device) or similar pretrained OCR — **do not train OCR from scratch** |
| 3 | **Urdu OCR** | Pretrained Urdu-capable OCR; if weak, demo common signs with template/fallback phrases |
| 4 | Translate when needed | Simple mapping / translation for spoken output — not a full NMT research model |
| 5 | TTS | Reuse existing `TtsService` + language preference from M1 |
| 6 | Battery | Run OCR **only** when detector finds a sign (gate high-res crop) |

**Scope safety (if time is short):** English + numeric speed-limit signs first; Urdu as best-effort for viva.

**Done when:** Point phone at a speed-limit / stop-style sign → text appears and is spoken.

### 6.2 M4 — Speed limit from signs

**Goal:** Replace hard-coded `speedLimitKph = 60`.

**Tasks:**

1. When OCR/sign pipeline reads a speed limit (e.g. 40/50/60/80), update active limit  
2. Keep existing GPS speed, margin (~3 km/h), cooldown (~45s), green/yellow/red HUD  
3. Optional: remember last known limit for the trip until a new sign appears  

**Done when:** Overspeed alert uses the **sign’s** limit, not always 60.

### 6.3 Integration notes for Amna

- Prefer new files under clear names, e.g. `lib/data/services/sign_detector.dart`, `ocr_service.dart`  
- Avoid rewriting Zoya’s YOLO M2/M5 interpreter unless agreed in a GitHub Issue  
- Document in PR: how Drive screen calls your pipeline (order of models / frame skip)

---

## 7. GitHub workflow (both must follow)

### Branches

```text
main                 → demo-ready only
develop              → weekly integration
feature/zoya-m2-m5
feature/zoya-m6-wrong-way
feature/zoya-m7-extend
feature/amna-m3-signs
feature/amna-m4-speed-limit
```

### Rules

1. **No direct commits to `main`**  
2. Open a PR → other person reviews (even a short “LGTM”) → merge to `develop`  
3. Sunday (or agreed day): merge `develop` → `main`, tag `v0.x.y`  
4. Issue labels: `zoya`, `amna`, `shared`, `blocked`, `scope-change`  
5. Commit style: `feat(m5): add animal classes to interpreter`  

### Folder ownership (reduce merge pain)

| Path | Primary owner |
|------|----------------|
| `ml/` (datasets, Colab, train scripts) | Zoya |
| `ml/` sign-specific subfolder (if needed) | Amna |
| `assets/models/raasta_m2_m5.tflite` | Zoya |
| `assets/models/` sign / OCR assets | Amna |
| M5 / M6 / M7 Dart services | Zoya |
| M3 / M4-from-sign Dart services | Amna |
| Shared: `drive_provider`, trip Hive models | Coordinate via Issue before big edits |

---

## 8. 10-week timeline (parallel)

| Week | Zoya | Amna | Shared |
|------|------|------|--------|
| **1** | Dataset merge + Colab baseline train | Sign dataset + detector baseline | Repo branches + Issues board |
| **2** | Improve mAP; export TFLite v1 | Sign TFLite / detector in app stub | — |
| **3** | Flutter: 11-class + M5 TTS | English OCR + speak | Smoke test on one phone |
| **4** | Thresholds + night samples | Urdu / bilingual path | — |
| **5** | Start M6 prototype (delay logic) | M4: live speed limit from signs | — |
| **6** | M6 alerts + M7 wrong-way log | Harden OCR gating / battery | Joint road test #1 |
| **7** | M7 charts for all new types | Polish M3 false positives | — |
| **8** | Integration fixes | Integration fixes | One APK with all modules |
| **9** | Report: data, train, M2/M5/M6/M7 | Report: M3, M4, algorithms | Merge report |
| **10** | Viva prep | Viva prep | Demo video + slides |

Weeks 1–8 are complete: all modules are built and run together in one APK.

### 8a. Final stretch (from 2026-12-04)

| Day | Zoya | Amna | Shared |
|-----|------|------|--------|
| **Fri 2026-12-04** | Pass 8 in app, false-alarm rules, wrong-way video test; commit and push | — | All features frozen |
| **Sat 2026-12-05** | Report: M2/M5/M6/M7 chapters, Pass 8 results, limitations | Report: M3/M4 chapters, sign model results | Merge report chapters |
| **After** | Evaluation pack + failure screenshots | Evaluation pack for signs | Demo video, slides, viva prep |

**Housekeeping before the final build:** Video test and Demo mode OFF; the Drive share link for training data back to Restricted.

---

## 9. Definition of done (committee checklist)

### Must demo (both present)

- [x] Login + permissions + language  
- [x] Live M2 hazards (pothole / bump)  
- [x] M5 at least person (+ one animal if possible)  
- [x] Sign read + spoken (Amna)  
- [x] Overspeed uses sign limit (Amna)  
- [x] Wrong-way delayed alert (Zoya): demo mode, plus video test on `wrongway1` (warned at 2:38)  
- [x] Trip saved + weekly dashboard (Zoya)  
- [x] Cloud backup and restore after reinstall (Firestore)

### Report must include

- [ ] Module ownership table (this document’s §3)  
- [ ] Dataset sources + train setup, Pass 1–8 history (Zoya)  
- [ ] M3 pipeline diagram (Amna)  
- [ ] M6 algorithm + why 60s delay (Zoya)  
- [ ] Limitations (honest), see the list below  

### Known limitations (for the report)

- Small false potholes on smooth highways (tiny boxes)  
- Riders seen from behind are sometimes alerted as pedestrians  
- Goats are detected weakly  
- Wrong-way needs about 60 s of evidence; one car seen from behind resets it  
- Wrong-way is weak on foreign cars at dusk or night (`wrongway2` test: car fronts scored ≤ 0.15, so none counted) and on far-away top-down views  
- Urdu signs are not read (ML Kit has no Urdu reader); Urdu is voice output only  
- Night accuracy is lower for all classes  

---

## 10. Communication

- Prefer GitHub Issues for tasks and blockers  
- For urgent blocks: message + link the Issue  
- Scope changes only with label `scope-change` and both agree (update **this file**)  
- Do not silently take the other’s module  

---

## 11. Quick “what do I do tomorrow?” (Sat 2026-12-05)

### Zoya

1. Write/update report sections for M2, M5, M6, M7 with Pass 8 numbers  
2. Add the limitations list from §9 and 5–10 failure screenshots  
3. Share the final APK and model notes with Amna  

### Amna

1. Write/update report sections for M3 and M4  
2. Add the sign model training curves (`docs/fyp-report/evidence/m3_*.png`)  
3. Merge chapters with Zoya’s into one report  

---

## 12. Document control

| Version | Date | Notes |
|---------|------|--------|
| 1.0 | 2026-08-11 | Initial equal split: Zoya = M2+M5+M6+M7; Amna = M3+M4 link |
| 2.0 | 2026-12-04 | All modules done; Pass 8 model (21 classes), camera-based M6 with video test, cloud backup; final-stretch plan and limitations added |

**Owners of this plan file:** Zoya & Amna (both may edit via PR).

---

*Raasta — work equally, merge weekly, demo one app.*
