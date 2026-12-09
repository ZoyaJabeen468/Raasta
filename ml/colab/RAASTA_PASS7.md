# RAASTA Pass 7: night training (step by step)

Pass 7 starts from the Pass 6 model and adds real **night** photos, so night detection gets
better without losing the day results. Everything runs on **Kaggle** (no Colab, no Drive
juggling except the Pass 6 dataset link).

| Notebook | What it does | Time |
|---|---|---|
| `RAASTA_PASS7_KAGGLE_DATA.ipynb` | Downloads night data, converts it, lets Pass 6 fill in missing labels, makes `pass7_extra.zip` | ~2–3 h |
| `RAASTA_PASS7_KAGGLE_TRAIN.ipynb` | Joins Pass 6 + extra photos, scores Pass 6, trains Pass 7, scores again, decides, exports | ~11 h |

## What is new in the data

| Source | Use | Licence |
|---|---|---|
| NPD (night potholes, ~3,800) | train + its **test split for scoring only** | research / non-commercial; cite Ling et al., *Nighttime Pothole Detection: A Benchmark*, Electronics 2024 |
| BharatPotHole (Indian dashcam, ~7,000) | train | **check on its Kaggle page before using** |
| ThirdEye Indian Road Dataset, night frames (~4,000 from 30 of 646 parts) | train: people, riders (as `person`), animals (new class `animal`) | CC BY 4.0, credit ThirdEye Labs; labels are machine-made |
| ThirdEye Indian Road Benchmark, night dev frames (~230) | **scoring only** (human-checked) | CC BY 4.0 |
| Roboflow night + unpainted speed bumps | train (if they download) | their Roboflow licences |

New class: **`animal` (id 19)**: ThirdEye does not say which animal. Ids 0–18 are unchanged.
Missing labels (people in pothole photos, vehicles in ThirdEye frames) are filled in by Pass 6
when it is at least 50% sure, so the model is not taught "that is not a person".

## Before you start (once)

1. **Hugging Face** (huggingface.co): make an account, open both pages and press
   **Agree / Access repository**:
   - `thirdeyelabs/indian-road-dataset`
   - `thirdeyelabs/indian-road-benchmark`

   Then Settings → Access Tokens → **New token (Read)**.
2. **Roboflow**: Settings → API keys → **make a new key** (the old one was exposed earlier; delete it).
3. **Kaggle**: open the BharatPotHole dataset page and **read its licence**. If it does not
   allow this use, do not add it as an Input (the notebook skips it).
4. **Never paste keys into a notebook cell, chat, or Git.** On Kaggle they go in
   **Add-ons → Secrets**.
5. **NPD (night potholes)**: on 2026-12-03 its Google Drive file answered "404 Not Found" to
   automatic downloads (removed or made private). The notebook tries two download methods and
   skips NPD if both fail. If the link still opens in your browser, upload it to Kaggle once:
   - Open the Google Drive link from the [NPD GitHub page](https://github.com/hhaozhang/NPD) in
     your browser → **Download** (if it says it can't scan for viruses, **Download anyway**).
   - Kaggle → **Create → New Dataset** → drag the downloaded file in → title
     **`NPD night potholes`** (the name must contain "NPD") → keep it **Private** → **Create**.
   - Add it to the data notebook with **Add Input → Your Work → Datasets**.

## Run 1: data notebook

1. Kaggle → **New Notebook** → File → **Import Notebook** → `RAASTA_PASS7_KAGGLE_DATA.ipynb`.
2. Settings: **GPU T4 x2**, **Internet On**.
3. **Add-ons → Secrets**: add `HF_TOKEN` and `ROBOFLOW_API_KEY`; tick both for this notebook.
4. **Add Input**:
   - Your Work → Notebook Output → the **Pass 6** notebook (it has `raasta_m2_m5_m6_pass6.pt`)
   - Datasets → search `bharatpothole` (only if the licence is fine)
5. **Save Version → Save & Run All (Commit)**. About 2–3 hours.
6. When it is done, open the version → **Logs / Notebook**. Send Claude:
   - the photo counts from cells 3–9
   - `pass7_data_report/label_check.jpg` from the Output tab

   If a source printed "skipped" or "no frames found", send that part of the log too.

## Run 2: train notebook

1. New Notebook → Import `RAASTA_PASS7_KAGGLE_TRAIN.ipynb`. GPU T4 x2, Internet On.
2. **Add Input**: the **Run 1** output (`pass7_extra.zip`) and the **Pass 6** output.
3. Google Drive: share `MyDrive/raasta/raw/pass6_dataset.zip` as **Anyone with the link**;
   paste the link in cell 1 (`P6_ZIP_LINK`, no spaces).
4. **Save & Run All (Commit)**. About 11 hours. You can close the laptop.
5. If it stops at the 12-hour limit: new version, Add Input = this version's output, run again
   (training resumes).
6. Afterwards: set the Drive link back to **Restricted**, download `exports/` and
   `m2_m5_m6_pass7/results/`, and send Claude the cell 6 tables (with the **DECISION** line)
   and the cell 8 sizes.

## How the decision works (cell 6)

**USE PASS 7** only if:
- **Day is not worse:** the 19-class average on normal test photos drops by at most 0.01.
- **Night is better:** the average gain over night pothole (NPD test), night person (ThirdEye
  benchmark) and real night test photos is above 0.01.

Otherwise **KEEP PASS 6**. The app needs a small 20-class update before a Pass 7 file goes in;
Claude does that after the decision.

## Honest limits

- No public night photos of **cow / goat / buffalo by name** were found, so at night the model
  can only learn "animal". The app already says "Animal on the road" when unsure.
- ThirdEye labels are machine-made, so some are wrong.
- The Roboflow speed bump sets may be small; unpainted bumps may stay weak.
- "Perfect" is not a realistic target; the goal is a measured night improvement with day kept.
