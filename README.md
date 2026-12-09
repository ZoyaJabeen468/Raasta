# RAASTA

AI-powered real-time road hazard awareness for drivers in Pakistan.

RAASTA is a Flutter Android app. The phone's rear camera, GPS and voice alerts (English / Urdu) warn the driver about road damage, pedestrians and animals, traffic signs, speeding and wrong-way driving. All detection runs on the phone (YOLOv8n TFLite), so Drive works without internet. Trips are stored on the phone and backed up to Firestore when online.

Final Year Project, COMSATS University Islamabad (2023–2027). Supervisor: Ma'am Nusrat Shaheen.

**Download:** the final APK is on the [latest release](https://github.com/ZoyaJabeen468/Raasta/releases/latest) (`RAASTA-v1.0.1-arm64.apk`, for 64-bit Android phones). Open it on the phone and allow installing from this source when asked.

**Website:** [zoyajabeen468.github.io/Raasta](https://zoyajabeen468.github.io/Raasta/), the app's download page (source in [`site/`](site/)).

## Modules

| Module | What it does | Owner | Status |
|--------|--------------|-------|--------|
| M1 | Accounts, onboarding, profile, cloud backup and restore (Firestore) | Shared | Done |
| M2 | Road damage: pothole, crack, speed bump | Zoya | Done |
| M3 | Traffic signs (24-class model), English sign text (ML Kit) and Urdu sign text (Tesseract), spoken alerts | Amna | Done |
| M4 | GPS speed filter, smart overspeed alerts with cooldown, live limit from speed-limit signs | Amna | Done |
| M5 | Pedestrians and animals (7 kinds), rider rule | Zoya | Done |
| M6 | Wrong-way driving: camera sees vehicle fronts/rears + GPS, 60 s confirm | Zoya | Done |
| M7 | Trip summary, safety score, dashboard and reports | Zoya | Done |

Features are frozen as of 2026-12-04.

**Known limitations**

- Detection runs at about 1 frame per second on a mid-range phone (two YOLOv8n models share the processor); the camera preview stays smooth, and GPS hazard memory warns about saved potholes on later drives.
- Wrong-way warning (M6) works on clear daytime traffic but missed unfamiliar car fronts at dusk.
- Urdu sign text is read well only at close range (Tesseract is built for printed documents).
- Hazard memory and overspeed were tested on a simulated GPS route; a check on a real road is still recommended.

## Hazard model (M2, M5, M6)

- File: `assets/models/raasta_m2_m5.tflite`, **Pass 8**, YOLOv8n, 416 px input, output `[1, 25, 3549]`.
- 21 classes: 0 pothole, 1 crack, 2 speed_bump, 3 person, 4–10 cow / buffalo / dog / cat / horse / donkey / goat, 11–14 two/three-wheeler front/rear, 15–16 four-wheeler front/rear, 17–18 heavy vehicle front/rear, 19 animal (general, not used for alerts), 20 rider.
- Pass 8 cut rider-as-pedestrian false alarms from 94 to 52 on 125 test frames, compared with Pass 7.
- Wrong-way details: [`docs/M6_WRONG_WAY.md`](docs/M6_WRONG_WAY.md).

## Sign model and OCR (M3, M4)

- File: `assets/models/raasta_signs.tflite`, YOLOv8n, 24 sign classes (v3). mAP50 0.934 on unseen test images; training curves in `docs/eval/m3_signs_v3/`.
- Every round speed-limit disc is one class; the number is read by OCR on the sign crop and becomes the live speed limit (M4).
- English sign text: Google ML Kit. Urdu sign text: Tesseract (`assets/tessdata/urd.traineddata`). Both are matched to known road-sign phrases and spoken in English or Urdu.
- Details: [`docs/M3_OCR.md`](docs/M3_OCR.md) and [`docs/M4_SPEED.md`](docs/M4_SPEED.md).

## What's in this repo

| Path | Contents |
|------|----------|
| `lib/` | Flutter app (auth, drive, dashboard, reports, settings, cloud backup) |
| `assets/models/` | On-device TFLite models (hazards and signs) |
| `test/` | Automated Dart tests |
| `tool/` | Phone test runner (`rider_bench.dart`) |
| `ml/` | Training notebooks (Colab / Kaggle), scripts, dataset notes |
| `docs/` | Work plan, M3 sign text (OCR), M4 speed monitoring, M6 wrong-way design, dataset notes, model results (`docs/eval/`) |
| `firestore.rules` | Cloud backup rules: each user reads and writes only their own data |
| `FIREBASE_SETUP.md` | Firebase project setup |

## Run the app

```powershell
git clone https://github.com/ZoyaJabeen468/Raasta.git
cd Raasta
flutter pub get
flutter run
```

Phone: enable **Developer options → USB debugging**, plug in USB, accept the prompt, then `flutter devices` / `flutter run`.

Before a demo or release build, check these settings are **OFF** unless you want to show them (they are for indoor testing):

- **Settings → M6 · Wrong-way (demo)**: *Wrong-way demo mode* and *Wrong-way video test* (they never save events).
- **Settings → M4 · Speed monitoring**: *Speed demo mode* (it replaces the GPS speed with a simulated speed that goes over the limit).

## Build a release APK

1. Put the Firebase file `google-services.json` in `android/app/` (it is not in the repo; see `FIREBASE_SETUP.md`).
2. Build:

```powershell
flutter build apk --release --target-platform android-arm64
```

The APK is in `build/app/outputs/flutter-apk/app-release.apk`. `android/app/proguard-rules.pro` keeps R8 from stopping on the ML Kit language options that are not bundled. On a laptop where Windows App Control blocks the 32-bit build tool, keep `--target-platform android-arm64`.

## Run the tests

```powershell
flutter test
```

The tests run on the computer (no phone needed): 287 tests in 23 files. They cover the trip score, detection rules, rider rule, wrong-way logic, cloud backup, sign reading (English and Urdu) and speed monitoring.

## ML training

- Passes 1–5: Google Colab (T4 GPU), e.g. `ml/colab/RAASTA_PASS5_BIG_BALANCED.ipynb`.
- Passes 6–8: Kaggle, e.g. `ml/colab/RAASTA_PASS8_KAGGLE.ipynb` with notes in `ml/colab/RAASTA_PASS8.md`.
- More: `ml/README.md`, `ml/DATASETS.md`.

Do **not** commit API keys, datasets or training outputs. Weights and datasets live on Google Drive / Kaggle.

## Branches and milestones

| Name | What it is |
|------|------------|
| `main` | Final app with all modules (both members' work merged from `release/final`) |
| `release/final` | Merge of `feature/zoya-final` and `feature/amna-m4-speed` |
| `feature/zoya-final` | Zoya's final work on M2, M5, M6, M7 and cloud backup |
| `feature/amna-*` | Amna's work on M3 and M4 (`feature/amna-m4-speed` is her final branch) |

Milestone tags: `m6-wrong-way`, `model-pass6`, `model-pass7`, `model-pass8`, `v1.0.0` (first final build) and `v1.0.1` (final build for the evaluation, with the Speed report fix); each has its APK on the release page.

Commit messages name the module, e.g. `feat(m6): ...`, `fix(m5): ...`.

## Security notes

- Firebase **client** config lives in `lib/firebase_options.dart` (normal for Flutter). Restrict that API key in Google Cloud (Android package + SHA-1).
- Cloud backup access is limited by `firestore.rules`; deploy them to the Firebase project.
- Never commit: API keys, app secrets, `google-services.json`, keystores (`.jks`) or `.env` files.

## Team workflow

```powershell
git pull origin main
git checkout -b feature/yourname-topic
# ... make changes ...
git add -A
git commit -m "feat(mX): short description"
git push -u origin feature/yourname-topic
```

Then open a **Pull Request** on GitHub into `main`; the other member reviews it.
