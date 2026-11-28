# M6 — Wrong-way driving

**Owner:** Zoya
**How it works:** the camera sees which way other vehicles face; GPS confirms
we are moving and detects turns; the conflict must last 60 s.

---

## Pipeline (FE-1 to FE-5)

| FE | What | Where |
|----|------|-------|
| FE-1 | Each inference reports vehicles as `vehicle_front` (coming toward us) or `vehicle_rear` (going our way). Direction comes from one frame, so it works at the phone's < 1 fps. | Pass 6 model → `VehicleFrame` (`lib/data/models/vehicle_observation.dart`) |
| FE-2 | Over the last 10 s: fronts in **our path** (box centre in the left 60% of the frame) are *against* evidence, rears anywhere are *with* evidence, fronts on the right (normal oncoming lane, left-hand traffic) are ignored. Sightings are grouped into distinct vehicles. ≥ 2 distinct facing-us vehicles and ≥ 75% of the evidence → **against us**. | `TrafficFlowEstimator` (`lib/data/services/traffic_flow_estimator.dart`) |
| FE-3 | Our own direction is "forward along the camera"; it only counts while real GPS speed ≥ 8 km/h. | `WrongWayService.tick` |
| FE-4 | Conflict time must add up to **60 s**. Gaps with no vehicles ≤ 15 s pause the timer; longer gaps or traffic going our way reset it; a heading change > 45° within 6 s (turn, U-turn, junction) resets it and clears old flow evidence. Lane changes do not. | `WrongWayService` (`lib/data/services/wrong_way_service.dart`) |
| FE-5 | Pulsing red warning covering ≥ 45% of the screen (English + Urdu), vibration, voice that interrupts other speech, repeated every 20 s (max 3). Tapping it stops the voice and leaves a compact banner. It clears when traffic is with us again or after 30 s with no facing-us vehicles. One `wrongWay` event per confirmation goes to the trip (M7); next event needs a 90 s cooldown. | `DriveProvider`, `WrongWayOverlay`, `TtsService.announceWrongWay` |

## Constants

| Constant | Value |
|----------|-------|
| Flow window | 10 s |
| Our-path zone | box centre x ≤ 0.60 |
| Min facing-us vehicles / share | 2 / 75% |
| Min box area / confidence | 0.2% of frame / 0.45 |
| Confirm (real / demo) | 60 s / 20 s |
| Pause gap before reset | 15 s |
| Turn | > 45° within 6 s |
| Min speed | 8 km/h (real GPS only) |
| Voice repeat | every 20 s, max 3 |
| Clear after quiet | 30 s |
| Cooldown between events | 90 s |

## Demo mode (viva / indoor)

**Settings → M6 · Wrong-way → Wrong-way demo mode → ON.** Every second counts
as conflict, so the warning appears ~20 s after Drive opens, even parked and
without GPS. Demo events are shown and spoken but **not saved** to trip
history. Turn it OFF for road tests.

## Status

- **Phase 1 (done):** flow logic, timer, warning UI, voice, demo mode, unit
  and widget tests (`test/traffic_flow_estimator_test.dart`,
  `test/wrong_way_service_test.dart`, `test/wrong_way_overlay_test.dart`).
- **Phase 2:** Pass 6 model with `vehicle_front` / `vehicle_rear` (classes
  11–12); the detector feeds `DriveProvider.addVehicleFrame`. Until then real
  mode never sees vehicles, so only demo mode can raise the warning.
- **Phase 3:** phone clip tests, one safe staged road test, report section.

## Limitations

- Needs visible vehicles (report LI-6): an empty road gives no evidence.
- On a one-way road where oncoming cars keep to *their* left (our right of
  frame), only cars in our path count, so detection relies on cars ahead of us.
- Night accuracy depends on how well the model sees headlights vs tail-lights.
