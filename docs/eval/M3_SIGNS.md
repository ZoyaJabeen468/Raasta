# M3 traffic-sign detector: evaluation (v3)

Model: `assets/models/raasta_signs.tflite` (YOLOv8n, 24 classes, 480×480, float32, 12.2 MB)
Training notebook: `ml/colab/RAASTA_M3_SIGNS_V3_KAGGLE.ipynb` (Kaggle, Tesla T4)
Charts in this folder: `m3_signs_v3/` (confusion matrix, F1/PR/P/R curves, `results.csv`, `results.png`)

## 1. Why a v3 model

The v2 model was trained on a single dataset: 2,770 train images, mostly UK signs, at 320 px, with horizontal flips on. Its validation score of mAP50 0.959 came from only 490 images, and speed limits had just **2** validation images. Red and yellow lights were weak (AP50 0.78 / 0.80, recall 0.64 / 0.66), and give way wasn't in the model at all.

## 2. Data

Six public Roboflow datasets were merged onto the app's 24 class ids. Every speed-limit disc (20–120) became one `speed_limit` class, and the app's OCR reads the number.

| Key | Dataset | Version | Used for | Licence |
|-----|---------|---------|----------|---------|
| base | [Road Signs & Traffic Lights](https://universe.roboflow.com/internship-tvkfo/road-signs-and-traffic-lights-detection-and-color-recognition-using-yolov8) | 4 | All 24 classes | CC BY-NC-SA 4.0 |
| speed1 | [Speed Limitation](https://universe.roboflow.com/trafficsigns-ziaif/speed-limitation) | 7 | Speed limits 50–120 km/h | CC BY 4.0 |
| speed2 | [Speed limit detection](https://universe.roboflow.com/graduation-project-bxm12/speed-limit-detection-ifsnl) | 8 | Speed limits 20–120, stop | see page |
| pk | [PakistaniSigns](https://universe.roboflow.com/signrecognition/pakistanisigns) | 1 | Pakistani give way, bends, no left, slow (2× in train) | CC BY 4.0 |
| misc | [traffic-sign-detection-yolov8](https://universe.roboflow.com/university-km5u7/traffic-sign-detection-yolov8-awuus) | 11 | No entry, no stopping, no U-turn, hump, roadwork | CC BY 4.0 |
| lights | [Traffic Light](https://universe.roboflow.com/student-esos5/traffic-light-v9orl) | 3 | Red / yellow / green lights | see page |

**Dropped classes** (no app class for them): end of speed limit, start/end of residential zone, minimum speed, no horns, no overtaking, roundabout.

**Merge steps:**
1. Removed duplicate images by MD5 hash (95 removed).
2. Removed 2,361 images whose labels were all dropped classes.
3. Copied rare classes until each had about 300 train boxes.
4. Capped `speed_limit` at 4,000 train boxes. It started at 16,941, about 50× the other classes, so 7,421 images containing only speed signs were removed.
5. Moved 15% of the images into validation for classes with fewer than 30 validation boxes, so every class can be measured.

**Final split:** 11,521 train images · 3,766 validation images (5,537 boxes) · 860 test images (1,076 boxes).

## 3. Training

| Setting | Value | Why |
|---------|-------|-----|
| Base model | `yolov8n.pt` | Small enough for real-time use on a phone |
| Image size | 480 | Signs are small in a dashcam frame |
| Epochs | 100, patience 30 | Stopped early at epoch 94; best was epoch 64 |
| `fliplr` / `flipud` | 0 / 0 | A flipped "no left turn" would be a wrong label |
| Augmentation | mosaic 1.0, mixup 0.05, HSV-V 0.5, scale 0.5, degrees 5 | Lighting, distance and dashboard tilt |
| Learning rate | cosine schedule, `close_mosaic=15` | |
| Time | 1.94 h on one Tesla T4 | |

## 4. Results

### Overall

| Split | Images | mAP50 | mAP50-95 | Precision | Recall |
|-------|--------|-------|----------|-----------|--------|
| v2 validation (old model) | 490 | 0.959 | 0.798 | 0.947 | 0.917 |
| **v3 validation** | 3,766 | **0.965** | **0.782** | **0.954** | **0.927** |
| **v3 test (unseen)** | 860 | **0.934** | **0.759** | **0.788** | **0.936** |

The v3 numbers come from 7.7× more validation images than v2, so they are much more reliable.

### Per class (AP50)

| Class | Validation (boxes) | Test (boxes) | v2 validation |
|-------|-------------------|--------------|---------------|
| speed_limit | 0.897 (3447) | **0.969** (324) | 0.995 (2) |
| Give_way_warn | 0.820 (5) | n/a | not in model |
| bus_stop | 1.000 (13) | 0.967 (75) | n/a |
| cycle_mark | 1.000 (8) | 1.000 (1) | n/a |
| do_not_enter | 0.896 (86) | 0.694 (10) | 0.995 |
| do_not_stop | 0.929 (95) | 0.769 (6) | 0.949 |
| do_not_turn_l | 0.998 (34) | n/a | 0.995 |
| do_not_turn_r | 0.988 (31) | n/a | 0.966 |
| do_not_u_turn | 0.971 (67) | 1.000 (5) | 0.975 |
| enter_left_lane | 0.970 (30) | n/a | 0.988 |
| green_light | 0.956 (565) | 0.940 (240) | 0.933 |
| left_right_lane | 0.993 (46) | 1.000 (9) | 0.995 |
| no_parking | 0.961 (34) | n/a | 0.941 |
| parking | 0.975 (52) | 0.990 (81) | n/a |
| ped_crossing | 1.000 (40) | 1.000 (10) | n/a |
| ped_zebra_cross | 1.000 (36) | n/a | 0.995 |
| railway_crossing | 1.000 (30) | n/a | 0.995 |
| red_light | 0.917 (339) | 0.898 (138) | **0.783** |
| stop | 0.998 (198) | 0.931 (33) | 0.978 |
| t_intersection_l | 1.000 (30) | n/a | 0.995 |
| traffic_light | 1.000 (30) | n/a | 0.995 |
| u_turn | 0.994 (13) | 0.977 (70) | n/a |
| warning | 0.932 (127) | 0.885 (21) | 0.995 |
| yellow_light | 0.963 (181) | 0.993 (53) | **0.802** |

"n/a" in the test column means none of the source datasets had test images for that class.

### Confusion matrix (`m3_signs_v3/confusion_matrix_normalized.png`)

- The diagonal is 0.88–1.00 for every class.
- Left/right signs are not confused: no left turn 1.00, no right turn 0.97, keep left 1.00. This is despite flipped copies baked into three source datasets.
- Mix-ups between real signs are rare (≤ 0.06). The largest are no stopping vs no parking at 0.06, and no U-turn vs no left turn at 0.03.
- **False positives on background:** 58% are predicted as `speed_limit`, 12% as red light and 11% as green light.

## 5. App integration

- **Confidence 0.62:** the F1-confidence curve peaks at **0.61** (F1 0.94), so the existing app threshold is kept.
- **Traffic lights need 0.70:** this cuts the light false positives (test precision: red 0.51, green 0.67). The F1 curve is flat from 0.6 to 0.75, so little recall is lost.
- **`speed_limit` is silent on its own:** OCR must read a valid limit (10–120, a multiple of 5) before the HUD changes. This also removes most of the background false positives.
- **Confirmation:** a sign must appear in 3 inferences in a row, one every 2.5 s, and the same sign can't repeat within 20 s.
- **Speed:** inference takes 1.3 ms per image on a T4. On the phone it runs in a background isolate every 2.5 s; 480 px costs about 2.25× the 320 px model.

## 6. Limitations

1. **No Pakistani road test data.** Only about 50 images come from Pakistan (the pk set). The test split comes from the source datasets, not Islamabad/Rawalpindi roads.
2. **Small test sets for some classes.** do_not_enter (10) and do_not_stop (6) have very few test boxes, and 9 classes have no test images, so validation scores are reported for those.
3. **Give way** has only 5 validation images, so its 0.82 is a rough estimate.
4. **Lights at a distance:** red light recall is 0.74 on validation, because small, far-away lights get missed.
5. **Urdu OCR uses Tesseract:** ML Kit has no Urdu recognizer, so Tesseract (`urd` model) reads Urdu boards. It is less accurate than ML Kit on street photos; see `docs/M3_OCR.md`.
6. **Classes with no app equivalent were dropped:** no overtaking, roundabout and no horns are not detected.
