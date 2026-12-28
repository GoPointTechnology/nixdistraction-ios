# Known limitation: a swiped-away app does not stay alive after a background beacon wake

**Status:** KNOWN LIMITATION. Not fixed. Revisit later.
**Recorded:** 2026-11-30, Eastern Time (all times below are ET).
**SDK:** GPTNixDistraction (this repo), iOS, Objective-C.
**Test app:** `Examples/NixHello` (bundle `com.gopointtech.nixhello`).
**Experiment branch:** `test/notify-entry-on-display`, draft PR #17. Do **not** merge as-is (see "State of branches").

This document is written to be read cold, without prior context.

---

## 1. Problem statement

### Goal (product owner's words)

> "The wake should cause the app to continue to run indefinitely if it is within range of a beacon."

### Scenario

1. A worker uses an app that embeds the SDK, with Bluetooth and **Always** location granted.
2. The worker **swipes the app away** in the app switcher, so the process is killed by the user.
3. Later, iOS relaunches the app **in the background** because of a region event. Region monitoring (iBeacon and circular geofence) still relaunches user-killed apps; background fetch, silent push and Bluetooth state restoration do not. The wake can come from one of these:
   - `didEnterRegion` / `didExitRegion` for the beacon region,
   - one of the SDK's "dynamic" 100 m geofences,
   - `didDetermineState` on screen-on when `notifyEntryStateOnDisplay = YES`.
4. The SDK starts detection, scans and may find the beacon. Then the app runs for **about 10-30 s** (one `beginBackgroundTask` window) and iOS **suspends** it.
5. While suspended, nothing runs: no 30 s connection check, no scans, no connect/disconnect events. The app only runs again on the next region event or when the user unlocks or opens the phone.

### Why it matters

The target user is a **stationary worker near a beacon**, for example at a desk. A stationary phone produces few region events, so a swiped-away app is effectively dead until the user picks the phone up. Connection time and distraction tracking go silent for long stretches. A **moving** worker crosses geofences and gets frequent wakes, so the problem is mostly invisible for them.

---

## 2. What works today

- **Foreground-started sessions stay alive in the background.** If the app has been in the foreground in this process (launched by the user or brought forward), it keeps running after it goes to the background. The 30 s `checkConnection` cycle runs continuously.
  - Evidence: NixHello pid 4561 on 2026-11-30, 10:19-11:06. It was in the foreground at 10:19:48, 10:21, 10:35 and 10:37, and in the background in between. Over 47 minutes there was no logging gap longer than 35 s. The 30 s check ran even while the beacon was lost (10:37-10:41).
  - The likely reason is that standard location updates (`allowsBackgroundLocationUpdates = YES`) were started while the app was in the foreground. That keeps the process runnable. Fresh location fixes kept arriving: the dynamic geofences were re-centred on slightly different coordinates every ~30 s. This is an inference; the SDK does not log location updates itself (see section 8).
- **Moving workers** get frequent wakes from geofences and location, so the gaps are short.
- **nixSpaces production app (CocoaPod `GPTNixDistraction` 0.3.5)** has the same wake-handling code as this SPM: region entry handler, 30 s scan cycle, `beginBackgroundTask` only in `backgroundScan`, `pausesLocationUpdatesAutomatically = YES`, and location-pause restart. Its own logs (2024-11 to 2025-10, older pod versions) show the same pattern:
  - long runs only while moving (2025-06-30: 12.7 h, never foregrounded, continuous location events while walking or driving);
  - continuous BLE scan cycles while a beacon was in range (2025-06-25: a 45 min stationary session);
  - otherwise sparse wakes and many relaunches per day.

  There is no nixSpaces-specific keep-alive: no `CLBackgroundActivitySession`, no audio, no `BGTaskScheduler`, and the same background modes. Its AppDelegate also starts significant-location-change monitoring at every launch, which adds wakes when moving but does not keep the app running.

---

## 3. Relevant SDK architecture

Line numbers are at commit `6d1184b` on `test/notify-entry-on-display`. On `main` they are similar but shifted.

| Area | Where | Notes |
|---|---|---|
| Two `CLLocationManager`s, both with the same delegate | `GPTLocationManager.m:53`, `:60` | Every region event arrives **twice**. |
| `pausesLocationUpdatesAutomatically = YES` | `GPTLocationManager.m:56` | A stationary phone lets iOS pause updates. On pause the SDK restarts detection (`GPTNixDistraction.m:1762` `automaticLocationUpdates`). |
| `start`: location updates, beacon region monitoring, ranging | `GPTLocationManager.m:81`; `notifyEntryStateOnDisplay = YES` at `:107` (on `main` it is `NO`) | |
| Region callbacks | `didEnterRegion` `:221`, `didExitRegion` `:229`, `didDetermineState` `:234` | |
| `didDetermineState` debounce | 5 s timer at `GPTLocationManager.m:247` | One shared timer for all regions; any "inside" (including `dyn_*` geofences) is treated as beacon entry. |
| Dynamic regions | `addDynamicRegionForLocation` `GPTLocationManager.m:281`, called on every beacon sighting (`GPTNixDistraction.m:872`) | 100 m circles, capped at 20, no throttle. |
| `allowsBackgroundLocationUpdates = YES` | `GPTNixDistraction.m:1156` | Requires `location` in `UIBackgroundModes` (present in NixHello and nixSpaces). |
| **30 s repeating connection check** | `connectTimer` at `GPTNixDistraction.m:417` (`repeats:YES`), handler `checkConnection` `:1355` | Starts a scan (`backgroundScan`) whenever none is running. **It is an `NSTimer`, so it only fires while the process is running.** |
| `backgroundScan` + `beginBackgroundTask` | `GPTNixDistraction.m:1635`, task at `:1644` | The only background task on `main`. Ends when the scan finds the beacon or times out (~30 s). |
| `poweredOn` (starts a BLE scan) | `GPTNixDistraction.m:806`; **license gate** at `:809` | Scan uses `AllowDuplicates = YES` (`:852`) with service UUIDs `FFF0` + the safety service (`:824`). The beacon is matched by local name (`isMyBeaconWithName:` `:2298`, "GOPOINT NIX"). |
| Scan timeout / beacon loss | `handleScanTimeout` `:963`, `handleBeaconLoss` `:948`, `hasBeaconTimedOut` `:1029` (60 s) | Long-term loss after 600 s (`:442`) → `stopDetectionButKeepRegionMonitoring` (`GPTMotionDetector.m:201`). |
| Region entry handler | `handleRegionEntry:` `GPTNixDistraction.m:2147` | Starts motion detection, location updates and a scan; marks the SDK "connected". |
| (test branch) wake background task | `GPTNixDistraction.m:2108` | See fix 3 below. |
| (test branch) background activity session | `GPTNixDistraction.m:259`, internal header `GPTBackgroundActivitySession.h` | See the 6d1184b experiment below. |

**Key fact:** after a scan finds the beacon, the scan's own timer is cancelled and its background task ends. The **next** scan is triggered by the repeating 30 s `connectTimer`, which is never cancelled. So the SDK *does* schedule more work. The problem is that iOS suspends the process, so the timer never fires.

---

## 4. Chronology of experiments (Nov 29-30, 2026, ET)

| # | When / PID | What we did | Evidence | Conclusion |
|---|---|---|---|---|
| 0 | Nov 29-30, pid 2390 | Overnight run of NixHello; the app was found killed and later relaunched. This was the starting observation. | Xcode termination / relaunch observations (Xcode console only, not in the pulled file log). | Prompted the investigation. Region relaunch after a kill works; staying alive does not. |
| 1 | Nov 30 10:13, pid 4528, commit `3efa33c` (PR #17) | Set `notifyEntryStateOnDisplay = YES` so screen-on inside the beacon region relaunches/wakes the app. Added `[RegionWake]` debug file logging. | Relaunched in the background at 10:13:18 by "inside". The 5 s debounce did not fire until **10:15:25** (the process was suspended for ~2 min). It then scanned, found the beacon in 0.3 s, ended the background task, and was silent after 10:15:30. | Screen-on wake **works** as a trigger, but the app is suspended right after. |
| 2 | Nov 30 10:19-11:06, pid 4561 | Same build; app was brought to the foreground several times. | Continuous 30 s cycles for 47 min, including background stretches (see section 2). | Foreground-started processes stay alive. This is not a valid test of the background-only case. |
| 3 | Nov 30 11:07-11:37, pid 4874 ("real kill") | App swiped away; beacon region exit/entry; phone untouched. | Relaunched by `didExitRegion` at 11:07:52; silent until 11:10:12 (`didEnterRegion`); a scan that started 2 ms earlier timed out at 11:10:43 → 85 s silence → beacon found 11:12:08 and 11:12:11 → silent. Later activity only around later region events (gaps of 80-770 s). | **Background-only wakes do not stay alive.** |
| 4 | Thesis: "stale scanning flag blocks the scan" | Looked at `scanning=1` on region entry in 4874. | The flag was **legitimately** set by a scan begun 2 ms earlier. Neither "Detection disabled due to license" nor "Failed to start background task" appears in the log. | **Wrong**. Not the cause. |
| 5 | Thesis: "after a find, nothing schedules the next scan" | Code trace + logs. | `connectTimer` repeats every 30 s and is never cancelled (`:417`). In 4874 it fired only during wake windows. In 4561 it fired on schedule with no background task held. | **Wrong**. The issue is process suspension, not scheduling. Chaining background tasks would not help (below). |
| 6 | Location after a background wake | Checked whether location updates arrive after the wake. | 4874 added dynamic geofences at 11:12:08.792 (42.536008, -83.217079) and 11:12:11.833 (42.536017, -83.217090), which requires fresh fixes in that process. | Location updates **do start and deliver** after a background-only wake, but **do not keep the process running** (unlike updates started in the foreground). |
| 7 | Commit `5886251` (fixes 1-3) | (1) On region entry, reset a stale scanning flag (set but no valid scan timer, or older than 35 s) and start a scan. (2) In `poweredOn`, on license refusal clear the flag and end the scan/wake background tasks. (3) On a background region wake, hold a background task until the first scan cycle completes. Debug logs and unit tests were added. | Tests 68/68. In the field, the wake task lasts at most ~30 s. | Robustness fixes. They **cannot** extend life beyond one background-task window. |
| 8 | Commit `6d1184b`, Nov 30 13:14-13:23, pid 5736 | Start one `CLBackgroundActivitySession` (iOS 17+, ObjC API) on region entry when the app is not active; end it on beacon loss, long-term loss and `stopDetection`. | Run from Xcode (pid 5727, foreground; session correctly skipped as "foreground"), swiped at 13:13:34. pid 5736 was relaunched by `didExitRegion` at 13:14:19. `didEnterRegion` at 13:16:16 → "bg activity session START" (appState=background) → background task ended 13:16:46. Again at 13:18:52 → START → background task ended 13:19:22 → **219 s of silence while the session was held** → woke only on phone unlock at 13:23:01. The phone showed the white (inactive) location arrow, **not** the blue background-location indicator. | **Failed.** Consistent with Apple: a *new* background activity session can only be started from the foreground. From the background an app can only *rejoin* an existing one (WWDC23). |

### Ideas considered and rejected

- **Chaining `beginBackgroundTask` calls.** In the background all tasks share one ~30 s budget, and iOS does not extend it. A chain is suspended at the same point.
- **`requestStateForRegion` on launch.** Unnecessary: relaunches already detect the beacon fine. The problem is staying alive, not detection.
- **Re-joining a foreground-started `CLBackgroundActivitySession` after a swipe.** Apple documents rejoining after *system* termination. A user swipe-away most likely ends the session. Unverified, but low expectations.
- **Silent audio playback to stay alive.** For example, a UGREEN NAS app appears to do this. This is battery-expensive and a high App Store review risk (the audio background mode used for non-audio purposes). Not acceptable for an SDK shipped to customers.

---

## 5. Secondary finding (unverified): background scans did not see the beacon while locked

In pid 5736, background scans at **13:16:16, 13:16:58 and 13:18:52** reported "No peripherals discovered during scan window" while iOS reported the phone **inside** the beacon region. The scan at **13:23:01**, right after the phone was unlocked, found the beacon in **~1 s**.

**Hypothesis:** iOS background scanning only matches advertised service UUIDs (or the overflow area) and drops the local name. The SDK identifies the beacon by local name "GOPOINT NIX". If the beacon does not advertise `FFF0` / the safety service UUID in its primary advertisement, background scans would not see it.

**To verify:**
- Capture the beacon's advertisement (e.g. nRF Connect) and check the advertised service UUIDs.
- Run a background scan with the screen locked and the app alive (e.g. from a foreground-started session), then compare discovery counts.

This matters for any future keep-alive. Staying alive is useless if the scans can't see the beacon while locked.

---

## 6. Open ideas for a future revisit

1. **Tight ring of small geofences** around the last beacon location, to get more region wakes on small movements. iOS limits an app to 20 regions and enforces a practical minimum radius, so wake frequency for a truly stationary phone stays low.
2. **Foreground-held `CLBackgroundActivitySession`.** Start it while the app is in the foreground (e.g. when Always location is granted, or the beacon is first seen) and hold it. Recreate it on background relaunch to rejoin. Test whether it survives a system termination and whether it survives a user swipe. On iOS 18+, use `backgroundActivitySessionWithQueue:handler:` and log `CLBackgroundActivitySessionDiagnostic` fields (e.g. `authorizationDenied`, `insufficientlyInUse`) to see why a session is not active.
3. **Verify background scan filtering** (section 5) and, if needed, make the beacon advertise a service UUID the SDK scans for, or match on that instead of the name.
4. **Server push-based wake.** Silent pushes do **not** relaunch a user-killed app, so this only helps for system-terminated apps. A visible notification asking the user to open the app is the fallback.
5. **UX / MDM guidance.** Tell workers not to swipe the app away. On supervised devices, explore MDM options (e.g. app lock or managed app configuration), and surface "monitoring paused" state when the app was not running.
6. **App Store considerations.** Any approach must justify background location use. The blue indicator is user-visible, and audio or other mode abuse is likely rejected.

---

## 7. State of branches

- `test/notify-entry-on-display`, draft **PR #17**. **Not for merge as-is**; it contains experiment code and debug logging. Commits:
  - `3efa33c`: `notifyEntryStateOnDisplay = YES` plus `[RegionWake]` debug file log (`Documents/nix-debug.log`, Debug builds only).
  - `5886251`: fixes 1-3 (stale-flag reset, license-refusal cleanup, wake background task until the first scan cycle) plus unit tests.
  - `6d1184b`: `CLBackgroundActivitySession` on background region wake (ineffective, see #8) plus unit tests.
  - Tests at `6d1184b`: 72/72 pass (`xcodebuild test`, scheme `GPTNixDistraction`, iOS Simulator). The NixHello Debug device build succeeds.
- **Debug markers:** all `[RegionWake]` strings are Debug-only (`GPT_INTERNAL_BUILD`) and listed in `scripts/debug-log-markers.txt`. The Release xcframework check verifies they are absent.
- **Logs:**
  - The SDK + NixHello `[RegionWake]` lines go to `Documents/nix-debug.log` in the app container (Debug builds) and to the unified log.
  - NixHello's own event lines (`logEvent`, including its location-update events) go **only** to `os_log` (subsystem `com.gopointtech.NixHello`, category `Events`), not to the file.
  - SDK lines also go to `os_log` under `com.gopointtech.GPTNixDistraction`.
  - The SDK does not log `didUpdateLocations` itself.

### How to reproduce the background-only test

1. Check out `test/notify-entry-on-display`. Build and **Run** NixHello (Debug) from Xcode on a device with Bluetooth and **Always** location granted and a NIX beacon powered nearby.
2. Swipe the app away in the app switcher.
3. Keep the phone connected to the Mac. In **Console.app**, select the device, press Start, and filter on `subsystem:com.gopointtech.NixHello` and `subsystem:com.gopointtech.GPTNixDistraction`.
4. Unplug the beacon for ~1 min, then plug it back in. **Do not touch the phone** for 10+ minutes.
5. Pull the file log:
   ```
   xcrun devicectl device copy from --device <DEVICE_ID> \
     --domain-type appDataContainer --domain-identifier com.gopointtech.nixhello \
     --source Documents/nix-debug.log --destination ./nix-debug.log
   ```
6. **Read the log:**
   - Find the new `pid…` with "app launch … applicationState=background".
   - Check for `didEnterRegion`.
   - Check whether `checkConnection` / `scanForPeripherals` lines continue about every 30 s or stop after one ~30 s window.
   - Note any "bg activity session START/END" lines and whether the **blue** location indicator appeared.
   - Unified logs can also be collected afterwards with `sudo log collect --device --start '<time>' --output x.logarchive` (if the device still retains them).

---

## 8. Apple references

- WWDC23, *Discover streamlined location updates*: background activity session semantics ("If you don't have an outstanding session, then you must start the new session from the foreground, but you can only rejoin an existing one from the background"). https://developer.apple.com/videos/play/wwdc2023/10180/
- `CLBackgroundActivitySession`: https://developer.apple.com/documentation/corelocation/clbackgroundactivitysession
- *Handling location updates in the background*: suspension, background modes, sessions. https://developer.apple.com/documentation/corelocation/handling-location-updates-in-the-background
- *Monitoring the user's proximity to geographic regions*: "If an iOS app isn't running when a condition is satisfied, the system tries to launch it." https://developer.apple.com/documentation/corelocation/monitoring-the-user-s-proximity-to-geographic-regions
