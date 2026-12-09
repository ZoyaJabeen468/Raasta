# RAASTA Pass 8: riders are not pedestrians

**Problem (phone test, 2026-12-03):** riders on motorbikes gave "Pedestrian ahead" and
"Crowd ahead" alerts. The phone test runner (`tool/rider_bench.dart`, 30 Karachi frames) showed
why: every pass labelled riders as `person`, and the model hardly sees Pakistani two-wheelers,
so the app's "person on a bike box" check never fired.

| Best score in 30 busy frames | Pass 6 | Pass 7 |
|---|---|---|
| car (four_wheeler) | 0.76 | 0.77 |
| motorbike (two_wheeler) | 0.39 | 0.21 |
| rickshaw (three_wheeler) | 0.005 | 0.002 |

**Fix:** a new class **`rider` (id 20)**. Ids 0-19 are unchanged.

## How the labels are made (`RAASTA_PASS8_KAGGLE.ipynb`, cell 4)
1. YOLO11x (COCO) finds motorcycles and bicycles (confidence 0.35) on every photo that has a
   labelled `person`.
2. A `person` becomes `rider` when its centre is over the bike, its top is above the bike's top,
   its feet reach the bike's lower part, and the boxes overlap at least 40% in width.
   People walking beside or behind parked bikes stay `person`.
3. A check sheet `results/rider_check.jpg` (green = rider, blue = person, orange = bike).

## One notebook, about 6 hours (fits the 7.4 GPU hours left that week)
Cells: data (Pass 6 zip + Pass 7 extra) → rider labels → Pass 7 score → train 4.5 h from
Pass 7 → Pass 7 vs Pass 8 → export 416 / 640.

**Inputs:** Pass 7 train output (`raasta_m2_m5_m6_pass7.pt`), Pass 7 data output
(`pass7_extra.zip`), the `pass6_dataset.zip` Drive link in cell 1 (set back to Restricted after).

## Decision (cell 7): USE PASS 8 only if
- day and night averages (Pass 6 classes except `person`) drop by at most 0.01, and
- `rider` mAP50 is at least 0.30.

`person` is left out of the fair average: Pass 7's `person` counted riders, Pass 8's does not.

## App (already done)
`YoloM2Interpreter` reads the 21-class head `[1, 25, 3549]`. A rider box from 0.35 is never an
alert and drops any `person` box on it (same overlap rule as a motorbike box); at one anchor,
a rider score at least the person score means rider.

## Limits
- Labels are machine-made; a person standing just behind a bike may be marked as rider.
- Rickshaw drivers stay `person`: COCO has no rickshaw class.
- No missing motorbike boxes were added (time), so motorbike detection for M6 is unchanged.
