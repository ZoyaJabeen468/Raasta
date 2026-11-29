# Pass 6 training on Kaggle (Sittings D + E)

Notebook: `ml/colab/RAASTA_PASS6_KAGGLE_TRAIN.ipynb`.
Use it **after** Colab cell 13 has saved `pass6_dataset.zip` to Drive.

Why Kaggle: 2 x T4 GPUs, up to 12 hours per run, keeps running with the laptop closed. One run trains, scores and exports.

---

## One-time setup (10 min)

1. Make a Kaggle account and **verify your phone number** (Settings → Phone verification). Without it there is no GPU or internet.
2. On Google Drive, right-click each file → **Share** → General access: **Anyone with the link** → **Copy link**:
   - `MyDrive/raasta/raw/pass6_dataset.zip`
   - `MyDrive/raasta/weights/m2_m5_pass5/finetune/weights/best.pt`
   Keep these links private (do not post them). Turn sharing off again after training.

## Start the run

1. Kaggle → **Create → New Notebook** → **File → Import Notebook** → upload `RAASTA_PASS6_KAGGLE_TRAIN.ipynb`.
2. Right panel (**Session options**): Accelerator **GPU T4 x2**, Internet **On**.
3. In **cell 1**, paste the two links between the quotes.
4. Click **Save Version** → **Save & Run All (Commit)** → **Save**.
5. You can close the laptop. It takes about **10–11 hours**.

## When it finishes

Open the notebook → **Versions** → the latest version → **Output** tab. Download:
- `exports/` (three `.tflite` phone files and the `.pt` model)
- `m2_m5_m6_pass6/results/` and `m2_m5_m6_pass6/finetune/` (scores, curves, pictures for the report)

Send me the tables from **cell 6** (old vs new: normal, night, blur) and **cell 8** (accuracy at 640 / 416 / 320).

## Problems

| Message | Fix |
|---|---|
| No GPU / `GPU T4 x2` missing | Verify your phone number on Kaggle |
| gdown: `Too many users have viewed or downloaded this file` | Upload `pass6_dataset.zip` and `best.pt` as a Kaggle dataset instead (**Create → New Dataset**), then **Add Input** in the notebook and leave the links empty |
| Run stopped at 12 hours | New version → **Add Input** → your previous version's output → Save & Run All. Training resumes |
| `two-GPU training failed, using one GPU` | Nothing to do; it continues on one GPU (slower) |
