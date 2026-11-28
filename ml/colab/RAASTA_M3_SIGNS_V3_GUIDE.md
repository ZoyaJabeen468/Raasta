# M3 sign detector v3: step-by-step training guide

Notebook: `ml/colab/RAASTA_M3_SIGNS_V3.ipynb` · Branch: `feature/amna-m3-signs-v3`
**No photo collection needed.** Everything comes from public datasets.

## What's wrong with the current model (from its own training log)

The base dataset ([Road Signs & Traffic Lights, internship-tvkfo](https://universe.roboflow.com/internship-tvkfo/road-signs-and-traffic-lights-detection-and-color-recognition-using-yolov8)) is clean and well labelled, so we keep it as the base. The problems are how little data it has and how it was trained:

| Problem | Evidence in `RAASTA_M3_SIGNS.ipynb` | Effect in the app |
|---------|-------------------------------------|-------------------|
| Almost no speed-limit signs | `20_mph` has only **2** validation images | Speed-limit signs are rarely detected, so M4 rarely updates the limit |
| Small dataset | 2,770 train images for 22 classes (about 125 per class); val is about 30 per class | The 0.959 mAP50 is measured on very few images, so it isn't reliable |
| Weak traffic lights | `red_light` AP50 **0.78**, recall **0.64**; `yellow_light` AP50 **0.80**, recall **0.66** | About 1 in 3 red or yellow lights are missed |
| Flips on | `fliplr=0.5` | Left/right signs (no left vs no right turn, keep left) get confused |
| Small input | `imgsz=320` | Distant signs are too small to see |
| Only 22 classes | It trained on version 1, so `Give_way_warn` and `cycle_mark` are missing | Give way is never detected |

## The fix

- Keep the base dataset, using **version 4**, which has all 24 classes.
- Add five public datasets for the weak and missing classes.
- Map everything onto the app's 24 class ids.
- Train without flips, at 480 px, for longer.

| # | Dataset | Fills which gap | Licence |
|---|---------|-----------------|---------|
| 1 | [Road Signs & Traffic Lights v4](https://universe.roboflow.com/internship-tvkfo/road-signs-and-traffic-lights-detection-and-color-recognition-using-yolov8) | Base, all 24 classes | CC BY-NC-SA 4.0 |
| 2 | [Speed Limitation](https://universe.roboflow.com/trafficsigns-ziaif/speed-limitation) | about 3.2k km/h speed-limit signs | CC BY 4.0 |
| 3 | [Speed limit detection](https://universe.roboflow.com/graduation-project-bxm12/speed-limit-detection-ifsnl) | Speed signs 20–120 plus stop | see page |
| 4 | [PakistaniSigns](https://universe.roboflow.com/signrecognition/pakistanisigns) | Pakistani give way, bends, no left, no U-turn, no parking (copied 2× in train) | CC BY 4.0 |
| 5 | [traffic-sign-detection-yolov8](https://universe.roboflow.com/university-km5u7/traffic-sign-detection-yolov8-awuus) | No entry, no turns, no stopping, hump | CC BY 4.0 |
| 6 | [Traffic Light (red/green/yellow)](https://universe.roboflow.com/objects1205/traffic-light-v9orl-w1jrt) | More red, yellow and green lights | see page |

All speed-limit signs (20…120) go into **one** `speed_limit` class, and the app's OCR reads the number. The app keeps the same 24 ids, so no Dart change is needed to load the new model.

---

## Step 1: Set up (5 min)

1. Sign in at roboflow.com (free), go to Settings → API Keys, and copy the **private** key.
2. Open the notebook in Colab: File → Open notebook → GitHub tab, choose `ZoyaJabeen468/Raasta`, branch `feature/amna-m3-signs-v3`, then `ml/colab/RAASTA_M3_SIGNS_V3.ipynb`.
3. In the Colab left bar, open 🔑 **Secrets**, add `ROBOFLOW_API_KEY`, and turn on "Notebook access".
4. Choose Runtime → Change runtime type → **T4 GPU**.

Never paste the key into a cell.

## Step 2: Run cells 1–3 (download, about 5 min)

Each dataset should print `OK`. If one prints `FAIL`:

- "not found" or "version" errors: open that dataset's page, go to Versions, and write the version number into its line in `DATASETS`.
- If a dataset fails twice, comment out its line. The rest will still work.

## Step 3: Run cell 4 (check class mapping)

The cell prints every source class with `-> app_class` or `-> DROP`. Check that speed signs go to `speed_limit`, Red/Green/Yellow go to the light classes, and junk names are `DROP`.
If one is wrong, add it to `OVERRIDES`, for example `{("pk", "Slow"): None}`, and re-run the cell.

## Step 4: Run cell 5 (merge, about 3 min)

This removes duplicate images and copies rare classes until each has about 300 boxes. It then prints a count table and saves a zip to Drive.

- If it prints a `WARNING ... flip` line, that dataset version had flips built in. Choose another version on its page (Versions → look for "Flip" under Augmentations), or keep it if no other version exists. Flips only hurt the left/right signs.
- `<-- NO TRAIN DATA` on a class means the model can't learn that class. Tell me which ones and I'll find another dataset.

## Step 5: Run cell 6 (train, about 2–3 h)

Keep the tab open. If Colab disconnects, re-run cell 1, set `RESUME = True` in cell 6, and run it again. Training continues from the last epoch.

## Step 6: Run cell 7 (results)

Targets:

| Metric | Target |
|--------|--------|
| Test mAP50 | ≥ 0.85 |
| `speed_limit` AP50 | ≥ 0.85 |
| `red_light` / `yellow_light` recall | ≥ 0.80 (was 0.64 / 0.66) |

Look at the confusion matrix. If `do_not_turn_l` and `do_not_turn_r` mix, flips from a source dataset are the cause.

**Send me the full cell 7 output and the confusion matrix image.** If a class is weak, I'll add data for it or tune the settings.

If overall accuracy is still low:

1. Set `IMGSZ = 640` and retrain. It's about 1.8× slower on the phone, which is fine because the app only checks a frame every 2.5 s.
2. Set `epochs=200`.
3. Use `YOLO("yolov8s.pt")`. It's more accurate, but the model file is about 3.5× larger.

Cell 8 is optional.

## Step 7: Run cells 9–10 (export and use in the app)

Cell 9 exports the TFLite and checks the output has 28 channels (4 box values + 24 classes), which is what the app expects.

1. Download `MyDrive/raasta/weights/raasta_signs_v3.tflite`.
2. Rename it to `raasta_signs.tflite` and replace `assets/models/raasta_signs.tflite`.
3. Run `flutter run`, open Settings → **Sign test**, and pick a sign photo from your gallery.
4. Commit and push on `feature/amna-m3-signs-v3`.

Cite every dataset above in the report, using the BibTeX on each Roboflow page.
