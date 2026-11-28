# M3 sign detector v3: step-by-step training guide

Notebook: `ml/colab/RAASTA_M3_SIGNS_V3.ipynb` · Branch: `feature/amna-m3-signs-v3`

## Why v3

The current `raasta_signs.tflite` was trained on **one** dataset with 2,770 training images, mostly UK signs:

- The only speed class is `20_mph`, so Pakistani 60 km/h discs get labelled as "20 mph".
- It was trained with left/right flips on, which confuses no-left-turn with no-right-turn.
- It used 320 px input, which loses small, distant signs.
- Its 0.959 mAP50 is on that dataset's own test images, not on Pakistani roads.

v3 merges five public datasets plus your own photos. It keeps the **same 24 class ids** so the app needs no code change. Class 0 becomes a general `speed_limit` class, and OCR reads the number.

## Datasets

| # | Dataset | What it adds | Licence |
|---|---------|--------------|---------|
| 1 | [Road Signs & Traffic Lights (internship-tvkfo) v4](https://universe.roboflow.com/internship-tvkfo/road-signs-and-traffic-lights-detection-and-color-recognition-using-yolov8) | Base 24 classes (the current model's data) | CC BY-NC-SA 4.0 |
| 2 | [Speed Limitation (trafficsigns-ziaif)](https://universe.roboflow.com/trafficsigns-ziaif/speed-limitation) | about 3.2k speed-limit signs, km/h | CC BY 4.0 |
| 3 | [Speed limit detection (graduation-project-bxm12)](https://universe.roboflow.com/graduation-project-bxm12/speed-limit-detection-ifsnl) | 20–120 speed signs + stop | see page |
| 4 | [PakistaniSigns (signrecognition)](https://universe.roboflow.com/signrecognition/pakistanisigns) | **Pakistani** give way, bends, no left, no U-turn, no parking, slow | CC BY 4.0 |
| 5 | [traffic-sign-detection-yolov8 (university-km5u7)](https://universe.roboflow.com/university-km5u7/traffic-sign-detection-yolov8-awuus) | no entry, no left/right/U-turn, no stopping, hump, bends | CC BY 4.0 |
| 6 | **Your own photos** (step 3) | Real Islamabad/Rawalpindi signs | yours |

Not used: [PTSRD on IEEE DataPort](https://ieee-dataport.org/open-access/pakistani-traffic-sign-recognition-dataset) has 359 images cropped to 32×32 with no boxes. It works for classification but not for detection.

All of these are fine for a non-commercial FYP. Cite them in the report with the BibTeX on each page.

---

## Step 1: Accounts and key (5 min)

1. Sign in at roboflow.com (free).
2. Go to Settings → API Keys and copy the **private** key.
3. Open the notebook in Colab: File → Upload notebook, or open it from GitHub on the branch.
4. In the Colab left bar, open 🔑 **Secrets**, add `ROBOFLOW_API_KEY`, and turn on "Notebook access".
5. Choose Runtime → Change runtime type → **T4 GPU**.

Never paste the key into a cell, because the notebook is committed to GitHub.

## Step 2: Check each dataset page (10 min)

For each link above, open **Versions** and check the Augmentations of the version you'll download:

- If a version lists **Flip: Horizontal**, pick a version without it, or fork the dataset and generate a new version with no flip.
- Write the version number into `DATASETS` in cell 3 (or leave it as `None` for the newest).
- The notebook prints a WARNING if a downloaded set has flips baked in.

## Step 3: Collect your own Pakistani sign photos (the biggest accuracy gain)

Public data looks different from Pakistani roads, so even **150–300 of your own images** help a lot.

1. Drive or walk around and take photos of signs from **5–40 m away**, at the height a dashboard phone would be. Get a mix of sun, shade, dusk and night.
2. Prioritise speed limit (40/50/60/80/100/120), stop, give way, no entry, no left/right/U-turn, pedestrian crossing and traffic lights.
3. You can also take video and extract one frame per second: `ffmpeg -i drive.mp4 -vf fps=1 frames/%04d.jpg`.
4. In Roboflow, create a project called `raasta-local-signs` (Object Detection). Upload the photos, and draw boxes using **exactly these class names**: `speed_limit, Give_way_warn, stop, do_not_enter, do_not_turn_l, do_not_turn_r, do_not_u_turn, ped_crossing, ped_zebra_cross, red_light, yellow_light, green_light, warning, no_parking`. Other names from the 24-class list in cell 4 also work.
5. Generate a version with a 70/20/10 split, **no flip**, and resize to 640.
6. Uncomment the `local` line in cell 3 and set your workspace name.
7. **Keep 20–50 photos out of Roboflow** and put them in `MyDrive/raasta/sign_test_photos/` for the real-world check in step 7.

## Step 4: Download and map classes (cells 3–4)

Run cell 3: each dataset should print `OK`. Then run cell 4 and **read the mapping table**:

- Each source class is shown as `-> app_class` or `-> DROP`.
- If something is wrong, fix it in `OVERRIDES`, for example `{("pk", "No horns"): None}`, and re-run.
- Dropped on purpose: end-of-limit, no overtaking, no horns, no waiting, and Roboflow junk class names.

## Step 5: Merge (cell 5)

This removes duplicate images, keeps the train/val/test splits, and copies rare classes until each has about 300 boxes. It then prints a per-class count table and saves a zip to Drive.

Check the table:

- Every class you care about should have at least 300 train boxes.
- `<-- NO TRAIN DATA` means none of the datasets had that class. Label some yourself in step 3, or accept that the model won't detect it.

## Step 6: Train (cell 6, about 1.5–3 h on T4)

The important settings and why:

| Setting | Value | Why |
|---------|-------|-----|
| `imgsz` | 480 | Small, distant signs survive. The app reads the size from the model. |
| `fliplr` | 0 | A flipped "no left turn" becomes a wrong label. |
| `epochs` / `patience` | 150 / 30 | Training stops early when it plateaus. |
| `hsv_v`, `scale`, `degrees` | 0.5, 0.5, 5 | Lighting, distance and a slight tilt from the dashboard angle. |

If Colab disconnects, re-run cell 1, set `RESUME = True` in cell 6, and run it again.

## Step 7: Evaluate (cells 7–8)

Targets for a credible FYP:

- Validation mAP50 ≥ 0.85 and **test** mAP50 ≥ 0.80.
- `speed_limit` AP50 ≥ 0.85.
- On your own photos (cell 8), detect at least 80% of the signs.

Look at the confusion matrix. If `do_not_turn_l` and `do_not_turn_r` get mixed up, check that flips are really off in the source datasets.

Save the following for the report in `docs/eval/M3_SIGNS.md`: the results table, `confusion_matrix_normalized.png`, `results.png`, and 5–10 failure examples from cell 8.

**If accuracy is still low:**

1. Add more of your own photos for the weak classes. This is the most effective fix.
2. Increase `epochs` to 200.
3. Try `IMGSZ = 640`. It's about 1.8× slower on the phone, which is acceptable because the app only checks a frame every 2.5 s.
4. Switch to `yolov8s.pt`. It's more accurate, but the TFLite file is about 3.5× larger (around 43 MB) and slower.

## Step 8: Export and ship (cells 9–10)

Cell 9 exports a float32 TFLite and checks the output has 28 channels (4 box values + 24 classes), which is what `sign_interpreter.dart` expects.

1. Download `MyDrive/raasta/weights/raasta_signs_v3.tflite`.
2. Replace `assets/models/raasta_signs.tflite`, keeping the same name.
3. Run `flutter run`, open Settings → **Sign test**, and pick a few of your held-out photos.
4. Do a road test with the phone on the dashboard: speed-limit signs should update the HUD limit.
5. Commit on `feature/amna-m3-signs-v3`, for example `git commit -m "feat(m3): sign model v3 trained on merged datasets"`, and open a PR into `main` when you're ready.
