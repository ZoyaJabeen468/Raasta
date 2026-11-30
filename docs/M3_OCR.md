# M3: English text on road signs (OCR)

The app reads English text on road signs, matches it against a dictionary of road-sign phrases, and speaks it in English, Urdu or both.

## Pipeline

```
camera frame (shared with the M2 hazard detector)
 ├─ every 2.5 s ─ sign model (YOLOv8n, 24 classes) ─ 3-frame confirm ─┐
 │                                                                    ├─ OCR on the sign crop
 │                                                                    │    ├─ speed-limit number ─ HUD limit (M4)
 │                                                                    │    └─ text ─ phrase match (confirmed at once)
 └─ every 4 s ── top 80% of the frame ── ML Kit text blocks ──────────┴─ phrase match / board speed limit
                                                                           └─ 2 reads within 12 s ─ card + voice
```

| Step | File | What it does |
|------|------|--------------|
| Scene scan | `lib/data/services/sign_detector.dart` (`_maybeScanScene`, `_scanScene`) | Every 4 s, crops the top 80% of the upright frame (up to 1280 px), runs ML Kit in the background and returns its text blocks |
| OCR | `lib/data/services/ocr_service.dart` (`readScene`, `readSign`) | Google ML Kit Latin text recognition, fully on the device |
| Phrase matching | `lib/core/utils/sign_phrases.dart` | 35 road-sign phrases (STOP, SLOW, SCHOOL AHEAD, NO HORN, ONE WAY, SPEED BREAKER, DIVERSION…), each with an English and an Urdu voice line |
| Board speed limits | `parseBoardSpeedLimit` | "SPEED LIMIT 60", "MAX 80 KM/H". A speed keyword must be present, so distance boards like "ISLAMABAD 15 KM" are ignored |
| Confirmation | `TextSignConfirmer` in `sign_confirmer.dart` | 2 reads within 12 s, then a 30 s cooldown per phrase. A crop of a detector-confirmed sign counts as 2 reads |
| Battery | `OcrGate.tryBeginScene` | One OCR job at a time, shared by crops and scene scans |
| Drive screen | `drive_provider.dart` (`_onTextSign`), `drive_sign_card.dart` | Card labelled "SIGN TEXT" plus voice. A text speed limit updates the HUD (M4). The text is skipped if the sign model showed the same sign within the last 15 s |
| Test screen | `sign_test_screen.dart` | Lists every text block in a gallery photo and what it means |

## Handling OCR mistakes and noise

- **Digits read inside words** are fixed: `5TOP` → STOP, `SL0W` → SLOW, `SCH0OL` → SCHOOL.
- **Fuzzy matching:** words of 5–7 letters may have 1 wrong letter, and words of 8+ letters may have 2. Words of 4 letters or fewer must be exact, so `STEP` and `SHOP` never become STOP. A corrected word must keep its first letter, so `RANGER` never becomes DANGER.
- **Coverage ≥ 50%:** the phrase must make up at least half of its text block, so a shop board like "ALI GENERAL STORE SCHOOL UNIFORMS" is ignored.
- **The longest wording wins:** "NO U TURN" beats "U TURN", and "BUS STOP" beats "STOP".

## Why ML Kit instead of Tesseract (SRS CON-4)

The SRS lists Tesseract for English. The app uses Google ML Kit text recognition instead, for four reasons:

- **Offline:** it runs on the device, so the offline requirement (CON-3, OE-4) still holds.
- **Faster:** about 100–300 ms per frame on a mid-range phone, which is fast enough for a scan every 4 s.
- **Built for photos:** it's designed for street photos and finds text regions by itself. Tesseract is designed for scanned documents and needs separate text detection and preprocessing.
- **Smaller:** it needs no extra 20–30 MB language data files.

**Suggested CON-4 wording:** "The application shall use an on-device OCR engine (Google ML Kit Text Recognition) for English sign text. Urdu text recognition is a stretch goal (PaddleOCR or a fixed-phrase fallback)."

## Limitations

1. **Distance:** the camera runs at medium resolution (480p), so small text is only read within about 15–25 m. Raising it to 720p would help OCR, but it would also slow down the M2 hazard detector.
2. **Phrases outside the dictionary** are not spoken. This is deliberate, because raw OCR text is too noisy to read aloud. Add new phrases in `signPhrases`.
3. **No Urdu OCR:** ML Kit has no Urdu (Arabic-script) recognizer. Urdu is voice output only.
4. **Text has to be in view in 2 scans** (about 4–8 s) before it is spoken, so a board passed at high speed may be missed. Text inside a detector-confirmed sign is spoken at once.

## Trip log (link to M7)

Every saved trip now records the following (`TripRecord`):

| Field | What it holds |
|-------|---------------|
| `signs` | Road signs shown to the driver, keyed by title, e.g. `{"Stop": 2, "School ahead": 1, "Speed limit 60": 1}` |
| `speedLimitsRead` | How many speed limits were read from signs (round discs or text boards) |
| `speedWarnings` | Each overspeed event: the limit in force, the speed reached, and whether the limit came from a sign (`limitFromSign`) |

Trips saved before this change load with empty values.

Where the data is shown:

- **Trip summary:** a "Road signs read" chip list, the limits in force at each overspeed, and both in the shared summary.
- **Reports → Speed:** signs read, limits read from signs, overspeed against a sign limit, and the 5 most-read signs.
- **Dashboard activity feed:** "N road signs read" with the top signs.
