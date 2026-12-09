# M4: Speed monitoring and alerts

SRS **MOD-04**: track vehicle speed by GPS, check it against the limit read from signs by M3, and use a *smart cooldown* to avoid alert fatigue. Constraints OE-3 (high-accuracy GPS) and CON-6 (accuracy limited by the phone's GPS) also apply. Speeding events are logged offline for M7.

## Design

```
GPS fix ─▶ SpeedFilter ─▶ speed (HUD) ─┐
                                       ├─▶ OverspeedMonitor ─▶ banner / voice / trip log
M3 sign limit ─▶ SpeedLimitTracker ─▶ limit (HUD)
Settings ─▶ SpeedConfig (every number) ─▶ all three
```

| File | What it does |
|------|--------------|
| `lib/core/speed/speed_config.dart` | **Every number M4 uses, in one place.** User settings: alerts on/off, road type, custom limit, tolerance, demo. Tuning defaults: GPS accuracy, stale time, smoothing, enter/exit times, cooldown, severe threshold, sign expiry. Nothing is hard-coded in the drive code |
| `lib/core/speed/speed_filter.dart` | Turns raw GPS fixes into a steady speed (details below) |
| `lib/core/speed/overspeed_monitor.dart` | Decides when the driver is really speeding, and when to speak |
| `lib/core/speed/speed_limit_tracker.dart` | The limit in force: a sign limit, or the road-type default. Sign limits expire. Also the demo speed profile |
| `lib/presentation/providers/drive_provider.dart` | Wires these together. Runs once per second in the drive loop |
| Settings → **M4 · Speed monitoring** | Speed alerts, Road type, Custom limit, Speeding tolerance, Speed demo mode |

### Speed filter (OE-3 / CON-6)

1. **Accuracy check:** fixes with position accuracy worse than 25 m are ignored.
2. **Trusted speed:** the phone's speed is used only when its own accuracy is within 3 m/s. Otherwise speed = distance ÷ time between good fixes (haversine).
3. **Spike removal:** a median of the last 3 readings, then smoothing (`smoothing` 0.45), so the HUD doesn't jump.
4. **Parked:** below 3 km/h counts as 0, because GPS drifts while stopped.
5. **Stale signal:** no good fix for 4 s → **"GPS weak"** on the HUD, and no new speeding decisions (tunnels, underpasses).

### Smart overspeed alerts (MOD-04 "smart cooldown")

| Rule | Default | Why |
|------|---------|-----|
| Episode **starts** after this long above *limit + tolerance* | 3 s | GPS wobble around the limit isn't speeding |
| Episode **ends** after this long *at or under the limit* | 5 s | One event per speeding spell; a short dip doesn't split it |
| Voice at the start, then repeated only while still over | every 45 s | Prevents alert fatigue |
| Severe "Slow down now" | ≥ 20 km/h over | Escalates once per episode, at least 10 s after the first warning |
| No voice while the GPS is weak | | No false alerts |

The old code counted an event every time the speed crossed the exact limit, so GPS wobble at 59↔61 km/h produced many events and Safety Score penalties. Now one spell of speeding is one event.

### Speed limits

- **Road-type default** from Settings: City 60, Arterial 80, Highway 100, Motorway 120, or Custom. The presets follow NHMP limits for cars as restored in June 2026, and Custom covers any later change.
- **A sign limit** (round disc, English board or Urdu board, from M3) replaces it, and the HUD shows **SIGN** with a sign icon.
- **A sign limit expires** after **3 km or 10 minutes** without a new sign, then returns to the default. This stops a 40 km/h school-zone limit from following the driver onto a highway.

### Trip log (for M7)

Each speeding episode is saved as a `SpeedWarning`: the limit, the speed at the start, the **peak speed**, the **duration**, and whether the limit came from a sign. Each trip also stores **seconds over the limit**.

These appear in:
- the trip summary: "Over the limit 2x for 34s · worst +18 km/h"
- Reports → Speed: *Time over the limit* and *Worst overspeed*
- the shared trip text

Older trips still load, with zeros.

### Demo mode (viva)

Settings → **Speed demo mode** simulates a 70-second loop:

| Seconds | Speed | What happens |
|---------|-------|--------------|
| 0–15 | 15 km/h under the limit | Nothing |
| 15–35 | 12 over | First warning |
| 35–50 | 24 over | Severe warning |
| 50–70 | Back under | Episode ends and is logged |

This shows all M4 behaviour indoors.

## Tests

`test/speed_monitoring_test.dart` covers:
- **Config:** road types, Settings → config.
- **Monitor:** GPS wobble gives no event, steady speeding gives one event with its length and peak, a dip doesn't split an event, voice repeat timing, severe escalation, tolerance, weak GPS, finish.
- **Filter:** accuracy rejection, spike removal, parked = 0, speed from positions, untrusted speed, stale signal, haversine.
- **Limit tracker:** expiry by distance and by time, road-type changes.
- **Demo profile:** the full loop.
- **Trip log:** new fields saved and loaded, and older trips still load.

## Limitations

- GPS speed lags reality by about 1–2 s and is less reliable in dense city centres and under flyovers (CON-6).
- When a sign limit expires, the app can't know the actual road type, so it uses the one chosen in Settings.
- The Safety Score formula belongs to M7 (Zoya). It still subtracts points per speeding event, but because events are no longer double-counted, the score is fairer.
