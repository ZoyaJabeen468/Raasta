# Pass 6 — vehicles with direction (how to run)

Notebook: `ml/colab/RAASTA_PASS6_VEHICLES.ipynb` (upload it to Colab: File → Upload notebook).

The model goes from **11 to 19 classes**. The 8 new ones tell M6 which way each vehicle faces:

| Type | Covers | Classes |
|------|--------|---------|
| two_wheeler | motorcycle, bicycle | `two_wheeler_front` (11), `two_wheeler_rear` (12) |
| three_wheeler | rickshaw, loader | `three_wheeler_front` (13), `three_wheeler_rear` (14) |
| four_wheeler | car, van, jeep | `four_wheeler_front` (15), `four_wheeler_rear` (16) |
| heavy | bus, truck, trailer | `heavy_front` (17), `heavy_rear` (18) |

`front` = coming toward us. `rear` = going our way.

---

## Before you start

1. **Roboflow API key** — Roboflow → Settings → API keys. You paste it into cell 3 yourself. Never put it in Git or chat.
2. **nuScenes account** — free at [nuscenes.org](https://www.nuscenes.org/nuscenes#download). Accept the terms of use.
3. **Google Drive space** — about **10 GB free** (Pass 5 zip is already there; Pass 6 adds a vehicle zip and a final zip).
4. On Drive, these must exist from Pass 5:
   - `MyDrive/raasta/weights/m2_m5_pass5/finetune/weights/best.pt`
   - `MyDrive/raasta/raw/pass5_dataset.zip`

---

## Sitting A — build the vehicle data (CPU runtime is fine, 2–4 h)

1. Run **cell 1** (Setup) and **cell 2** (Helpers). Cell 2 must print `helpers ready | 19 classes`.
2. **Cell 3**: paste the Roboflow key, run.
3. **Cell 4**: KITTI (12 GB). If the links fail, register at cvlibs.net and paste the two links (see the note above the cell).
4. **Cell 5a**: on the nuScenes download page (logged in), copy the **Metadata** link and the **keyframe blob** links (parts 1–10) for *Trainval*. Paste the metadata link in the box and the keyframe links one per line between the `"""` quotes. Run. Links expire — if a part fails, copy fresh links and run the cell again (finished parts are skipped).
5. **Cell 5b**: turns the nuScenes 3D boxes into front/rear labels.
6. **Cell 6**: builds the vehicle dataset and prints a table. Any line marked `<-- LOW` is a weak class.
7. **Cell 7**: shows 16 photos with boxes. **Green = rear, red = front.** A car driving ahead of the camera in your lane must be **green**. If it is red, stop and send me the picture.
8. **Cell 8**: saves the vehicle dataset to Drive.

## Sitting B — teacher model (T4 GPU, 4–6 h)

Runtime → Change runtime type → **T4 GPU**. Run **1, 2, R1, 10**.
If Colab disconnects: run **1, 2, R1, 11** (resume).

## Sitting C0 — extra road damage (CPU runtime, about 1.5 h)

Runtime → Change runtime type → **CPU**. Run **1, 2, 12b**.
It downloads RDD2022 (13 GB) and saves `pass6_road_extra.zip` (about 1 GB) to Drive.
If the download stops, run 12b again; it continues where it stopped.

## Sitting C — label the old photos and merge (T4 GPU about 1–1.5 h, or CPU about 2–3 h)

Run **1, 2, R1, 12, 13**. Cell 13:
- adds the RDD2022 road photos from C0,
- gives about 15% of training photos a **motion blur** and about 12% a **night look** (test photos are never changed),
- prints the final 19-class table and saves `pass6_dataset.zip` to Drive.

It deletes `pass6_vehicles.zip` from Drive by itself (the teacher no longer needs it).

## Sitting D — train the phone model (T4 GPU, 6–10 h over several sessions)

Run **1, 2, R2, 14, 15**. After a disconnect: **1, 2, R2, 16** (resume). Repeat until training finishes.

## Sitting E — results and export (T4 GPU, 15 min)

Run **1, 2, R2, 17, 18, 19**. Cell 17 shows old vs new scores on **normal**, **real night** and **blurred** test photos. Cell 19 saves `MyDrive/raasta/exports/raasta_m2_m5_m6_pass6.tflite`.
It should print output shape **[1 23 8400]**. Do not copy it into the app yet — the app needs a small update for 19 classes first.

---

## Speed test — any time (T4 15 min, or CPU)

Run **1, 2, 20**. It scores the current Pass 5 model at input sizes 640, 416 and 320 and saves three phone files to `MyDrive/raasta/exports/speedtest/`.
Send me the table; we test each file on the phone, then set `EXPORT_SIZE` in cell 19.

## Send me

- Table from **cell 6** (vehicle counts)
- Picture from **cell 7** (label check)
- Output of **cell 12b** (road photos per country)
- Table from **cell 13** (final counts and effects)
- Tables from **cell 17** (old vs new: normal, night, blur)

## Problems

| Message | Fix |
|---------|-----|
| `skip KITTI ...` | KITTI links failed → register at cvlibs.net, paste the links in cell 4, rerun |
| `part failed (expired link?)` | Copy fresh nuScenes links, rerun cell 5a |
| `No space left on device` | Use fewer nuScenes parts, or lower `NUSC_MAX` in cell 5b |
| `CUDA out of memory` | Change `batch=16` to `batch=8` in the training cell |
| `No RDD2022 labels found` (cell 12b) | Send me the cell output (the zip layout may have changed) |
| `WARNING: no pass6_road_extra.zip` (cell 13) | Run Sitting C0 first, or continue without the extra road photos |
| Drive full | Delete `pass6_vehicles.zip` after cell 13, or old Pass 3/4 zips |

## Cite in the report

- nuScenes: Caesar et al., *nuScenes: A multimodal dataset for autonomous driving*, CVPR 2020 (CC BY-NC-SA 4.0).
- KITTI: Geiger et al., *Vision meets Robotics: The KITTI Dataset*, IJRR 2013 (CC BY-NC-SA 3.0).
- RDD2022: Arya et al., *RDD2022: A multi-national image dataset for automatic road damage detection*, arXiv:2209.08538 (figshare, doi:10.6084/m9.figshare.21431547, CC BY 4.0).
- Roboflow Universe: `vehicle_front_rear` (Sikhin V C) and `Vehicle_orientation_west` (NODE Lab, University of Alberta), CC BY 4.0.
