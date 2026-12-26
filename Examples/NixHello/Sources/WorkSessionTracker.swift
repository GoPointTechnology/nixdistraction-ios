//
//  WorkSessionTracker.swift
//  NixHello
//
//  Example host-app layer, not part of the SDK. Wire these methods from
//  GPTExceptionDelegate.nixExceptionEvent(_:occurredAt:):
//    .nixConnected     → handleNixConnected(at: date)
//    .nixDisconnected  → handleNixDisconnected(at: date)
//    .screenUnLocked   → handleScreenUnlocked()
//    .screenLocked     → handleScreenLocked()
//  and from the host's scenePhase: handleAppForeground() / handleAppBackground().
//  The SDK does not track sessions, pickups, in-app time, or distraction time.
//  Region exit is a no-op in the SDK; this example ends a session on disconnect,
//  at the time the SDK says the NIX was lost (which can be earlier than the
//  moment the event arrives). The open session is checkpointed so a session
//  orphaned by an iOS kill can be closed after the relaunch (see
//  recoverOrphanedSession).
//

import Foundation
import SwiftUI
import UIKit

/// Host-app session metrics derived from SDK exception events and scenePhase.
///
/// Session accounting hardening (host-app only, no SDK change):
/// - **Unlock reliability.** The SDK can report `.screenUnLocked` on a
///   background launch/wake while the phone is still locked. An unlock is
///   only trusted when the app is active, or protected data is available
///   (and the process is past its launch window). Otherwise it is tentative:
///   it counts as distraction only if a lock follows or protected data is
///   later seen available; time that cannot be confirmed is reported as
///   `unknownTime`, never as distraction.
/// - **Missed locks.** The app is suspended between wakes, so a tick that
///   finds a long gap since the previous tick (suspension) and the phone now
///   locked ends the open distraction stretch at the last time the app was
///   known to be running; the rest of the gap is `unknownTime`. The same rule
///   applies when a `.screenLocked` arrives for an open background pickup
///   after a gap longer than `suspensionGapThreshold` (the SDK reports a lock
///   it missed while the app slept, dated at the wake: the real lock time is
///   somewhere in the gap), and when a pickup restored after a kill was dead
///   for longer than that (see `resumeOrphanedSession`).
/// - **Dated events.** Sessions start and end at the dates the SDK passes with
///   `nixExceptionEvent(_:occurredAt:)`. A disconnect the SDK reports late (the
///   app was suspended when the NIX went out of range) ends the session at the
///   loss, and the open in-app / distraction / unknown stretches are closed at
///   that time, not at the arrival time.
/// - **Orphaned sessions.** The open session is checkpointed to UserDefaults.
///   If iOS kills the app (idle exit, SIGKILL), the SDK reports the old
///   session's dated NIX_DISCONNECTED after the relaunch, before any new
///   NIX_CONNECTED; that closes the orphan at the SDK's time (never earlier
///   than its last-known-alive time). Fallback when the SDK reports nothing
///   (older SDK, or its state was stale): a new session closes the orphan at
///   last-known-alive first, and an orphan older than `orphanMaxAge` is closed
///   at last-known-alive at launch. Recovered sessions end as
///   `.recoveredAfterTermination`.
/// - **Resumed sessions.** When the SDK resumes the killed process's session
///   (NIX present soon after the relaunch: "A kill is not an exit") it sends
///   no exception event, only the connection callback. `handleSDKConnected()`
///   then picks the orphan back up (same session, start and counts) and keeps
///   tracking. The dead time is not flagged. If the SDK's dated disconnect for
///   the old session arrives after all, the orphan is closed at that time as
///   above.
/// - **Open pickups.** The checkpoint also carries the open pickup's start
///   (the unlock that has not been followed by a lock). A resumed session
///   restores it, so the next `.screenLocked` (dated by the SDK, possibly at
///   the relaunch) closes the pickup with its full duration measured from the
///   original unlock; the SDK sends no second unlock, and one that arrives
///   while the resumed pickup is open is not counted again. A pickup that is
///   future-dated or stale (same 12 h rule as the session) is dropped. If the
///   session is instead closed as an orphan at the SDK's dated disconnect, an
///   open background pickup runs to that date (never past it).
@MainActor
final class WorkSessionTracker: ObservableObject {
    
    // MARK: - Configuration
    
    /// false (default): unlocked time in this app is in-app time; unlocked time
    /// in the background is distraction. true: count both as distraction
    /// (inAppTime is still recorded for reporting).
    let countForegroundUseAsDistraction: Bool
    
    /// Unlock events this soon after process launch are never trusted on
    /// their own (the SDK emits one on every background launch).
    private let launchUnlockGrace: TimeInterval = 2.0
    
    /// Heartbeat period while a session is open (app awake).
    private let tickInterval: TimeInterval = 5.0
    
    /// A gap between ticks larger than this means the process was suspended.
    private let suspensionGapThreshold: TimeInterval = 20.0
    
    /// An orphan whose last-known-alive time is older than this at launch is
    /// closed there and then (the SDK drops its own state after 12 h too).
    static let orphanMaxAge: TimeInterval = 12 * 3600
    
    /// UserDefaults key for the checkpointed open session.
    private static let openSessionKey = "com.gopointtech.NixHello.openWorkSession.v1"
    
    // MARK: - Current Session State
    
    /// True after `.nixConnected` until `.nixDisconnected`
    @Published var isOnSite: Bool = false
    
    /// Current session start time, if active
    @Published var currentSessionStart: Date?
    
    /// Phone pickups (screen unlocks) in current session
    @Published var currentPickups: Int = 0
    
    /// Time spent in your app (allowed, not distraction) in current session (seconds)
    @Published var inAppTime: TimeInterval = 0
    
    /// Time spent outside your app (distraction) in current session (seconds)
    @Published var distractionTime: TimeInterval = 0
    
    /// Time that could not be classified (unconfirmed unlock, or a missed lock
    /// while the app was suspended) in current session (seconds). Not distraction.
    @Published var unknownTime: TimeInterval = 0
    
    /// Longest continuous distraction stretch in current session (seconds)
    @Published var longestDistractionStretch: TimeInterval = 0
    
    /// Live in-app time including currently open stretch (if app is in foreground)
    var liveInAppTime: TimeInterval {
        var total = inAppTime
        if let foregroundTime = lastForegroundTime {
            total += clock().timeIntervalSince(foregroundTime)
        }
        return total
    }
    
    /// Live distraction time including currently open stretch (if app is in background)
    var liveDistractionTime: TimeInterval {
        var total = distractionTime
        if let backgroundTime = lastBackgroundTime {
            total += clock().timeIntervalSince(backgroundTime)
        }
        return total
    }
    
    /// Live unknown time including a currently open unconfirmed-unlock stretch
    var liveUnknownTime: TimeInterval {
        var total = unknownTime
        if let tentative = tentativeUnlockStart {
            total += clock().timeIntervalSince(tentative)
        }
        return total
    }
    
    // MARK: - Last Completed Session
    
    /// Summary of the most recently completed work session
    @Published var lastSession: SessionSummary?
    
    // MARK: - Private State
    
    /// When the phone screen was last (trusted-)unlocked (to calculate duration)
    private var lastUnlockTime: Date?
    
    /// Start of an unlock the app could not corroborate (see class comment).
    /// Not counted as a pickup or as distraction until confirmed.
    private var tentativeUnlockStart: Date?
    
    /// Whether app is currently in foreground (tracking app vs. outside-app use)
    private var isAppInForeground: Bool = true
    
    /// When app came to foreground while screen unlocked (for in-app time tracking)
    private var lastForegroundTime: Date?
    
    /// When app last went to background while screen unlocked (for distraction tracking)
    private var lastBackgroundTime: Date?
    
    /// Session ID for the current session
    private var currentSessionId: UUID?
    
    /// True while the open pickup was restored from a killed process's
    /// checkpoint (cleared by the lock that closes it).
    private var resumedOpenPickup = false
    
    /// Set while this process runs a session resumed from an orphan: the
    /// orphan's original record and when it was resumed (see
    /// handleNixDisconnected(at:)).
    private var resumedOrphanRecord: Data?
    private var resumedAt: Date?
    
    /// Process start (tracker creation) time, for the launch-unlock guard.
    private var launchTime: Date = .distantPast
    
    /// Last time this process was known to be running (tick or handler).
    private var lastTick: Date = .distantPast
    
    /// A suspension gap found while a background pickup was open and the
    /// phone was unlocked at the wake (so not resolved then). A lock dated
    /// within one heartbeat of the gap's end may have happened in the gap
    /// (the SDK dates a lock it missed at the wake): it ends distraction at
    /// `from` (last-alive) instead. Cleared when the stretch closes.
    private var unresolvedGap: (from: Date, to: Date)?
    
    private var tickTimer: Timer?
    
    // MARK: - Dependencies (injectable for tests)
    
    private let clock: () -> Date
    private let isProtectedDataAvailable: @MainActor () -> Bool
    private let isAppActive: @MainActor () -> Bool
    private let defaults: UserDefaults
    
    // MARK: - Initialization
    
    init(
        countForegroundUseAsDistraction: Bool = false,
        clock: @escaping () -> Date = { Date() },
        isProtectedDataAvailable: @escaping @MainActor () -> Bool = { UIApplication.shared.isProtectedDataAvailable },
        isAppActive: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .active },
        defaults: UserDefaults = .standard,
        recoverOrphanedSessionAtInit: Bool = true
    ) {
        self.countForegroundUseAsDistraction = countForegroundUseAsDistraction
        self.clock = clock
        self.isProtectedDataAvailable = isProtectedDataAvailable
        self.isAppActive = isAppActive
        self.defaults = defaults
        
        launchTime = clock()
        lastTick = launchTime
        
        // A persisted open session at process start belongs to a dead process.
        // A host on an SDK that reports the dated disconnect for it passes false:
        // the orphan then waits for that disconnect (or the fallback in
        // handleNixConnected), unless it is already stale.
        if recoverOrphanedSessionAtInit {
            recoverOrphanedSession()
        } else {
            recoverOrphanedSessionIfStale()
        }
        observeProtectedData()
    }
    
    // MARK: - Session Management
    
    /// Call from nixExceptionEvent(.nixConnected). Ignores duplicates while on-site.
    func handleNixConnected() {
        handleNixConnected(at: clock())
    }
    
    /// Call from nixExceptionEvent(.nixConnected, occurredAt:). The session
    /// starts at `date` (never later than now). Ignores duplicates while on-site.
    func handleNixConnected(at date: Date) {
        reconcileSuspensionGap()
        if !isOnSite {
            // Fallback: the SDK ends a killed process's session with a dated
            // disconnect before it reports a new connect. If none came, close
            // the orphan at last-alive first; the new session's checkpoint
            // would overwrite its record.
            if hasOrphanedSession {
                logEvent("🏢 NIX connected with no disconnect for the orphaned session - orphan closes at last-alive")
                recoverOrphanedSession()
            }
            startNewSession(at: min(date, clock()))
        }
    }
    
    /// Call from nixConnectionEvent(true), and with btConnected == true at
    /// launch. After a kill and relaunch the SDK may resume the old session
    /// without any exception event; with no session open in this process and
    /// an orphan waiting, the orphan is resumed. Otherwise does nothing (session
    /// starts come from .nixConnected).
    func handleSDKConnected() {
        guard !isOnSite, hasOrphanedSession else { return }
        resumeOrphanedSession()
    }
    
    /// Call from nixExceptionEvent(.nixDisconnected). Ends the session now.
    func handleNixDisconnected() {
        handleNixDisconnected(at: clock())
    }
    
    /// Call from nixExceptionEvent(.nixDisconnected, occurredAt:). Ends the
    /// session at `date`, which can be well before now when the SDK reports the
    /// loss on a later wake. With no session open in this process, closes an
    /// orphaned session (from a killed process) at `date` instead.
    func handleNixDisconnected(at date: Date) {
        if isOnSite {
            if let record = resumedOrphanRecord, let resumed = resumedAt, date < resumed {
                // The SDK ended the old session after all (its connection
                // callback reached us first): close the orphan at the SDK's
                // time, exactly as without the resume.
                logEvent("🏢 SDK ended the resumed session before the resume - closing it as an orphan at the SDK's time")
                abandonResumedSession()
                defaults.set(record, forKey: Self.openSessionKey)
                recoverOrphanedSession(endingAt: date)
                return
            }
            if let start = currentSessionStart, date < start {
                // Belongs to an earlier session (one this process never had open).
                logEvent("🏢 Disconnect dated before the current session started - ignored")
                return
            }
            endCurrentSession(reason: .beaconDisconnected, at: date)
        } else if hasOrphanedSession {
            logEvent("🏢 SDK ended the orphaned session - closing it at the SDK's time")
            recoverOrphanedSession(endingAt: date)
        }
    }
    
    /// Call from nixExceptionEvent(.screenUnLocked). Counts a pickup only
    /// during an active session, and only once the unlock is corroborated.
    func handleScreenUnlocked() {
        guard isOnSite else { return }
        
        // The pickup restored after a kill is still open: this unlock is a
        // report of the same unlock, not a new pickup (and not unknown time).
        if resumedOpenPickup, lastUnlockTime != nil {
            logEvent("📱 Unlock while resumed open pickup #\(currentPickups) is still open - same pickup, not counted again")
            return
        }
        
        reconcileSuspensionGap()
        
        let t = clock()
        
        guard isUnlockCorroborated(at: t) else {
            // Raw event only (typically a background launch/wake with the phone
            // still locked). Do not count a pickup or distraction yet.
            if tentativeUnlockStart == nil && lastUnlockTime == nil {
                tentativeUnlockStart = t
                logEvent("📱 Unlock event not corroborated (app not active, protected data unavailable or launch wake) - tracking as unknown")
                checkpoint()
            }
            return
        }
        
        // A trusted unlock supersedes any earlier tentative one.
        if let tentative = tentativeUnlockStart {
            unknownTime += max(0, t.timeIntervalSince(tentative))
            tentativeUnlockStart = nil
        }
        
        registerTrustedUnlock(at: t)
    }
    
    /// Call from nixExceptionEvent(.screenLocked, occurredAt:). Closes the open
    /// in-app or distraction stretch at `date` (clamped to [open stretch start,
    /// now]); `nil` means now. The date matters after a kill: the SDK can
    /// report the lock at the relaunch, not at the moment of the call.
    func handleScreenLocked(at date: Date? = nil) {
        guard isOnSite else { return }
        
        // A lock closing a pickup restored after a kill is known, not missed:
        // do not let the suspension-gap rule turn its time into unknown.
        let closesResumedPickup = resumedOpenPickup
        resumedOpenPickup = false
        if closesResumedPickup {
            lastTick = clock()
        } else {
            // The lock is itself the evidence that the phone is locked now: an
            // open background pickup after a suspension longer than the
            // threshold ends at last-alive, the rest of the gap is unknown.
            let wake = clock()
            let gap = wake.timeIntervalSince(lastTick)
            let lockAt = min(date ?? wake, wake)
            if gap > suspensionGapThreshold, !isAppInForeground, lastBackgroundTime != nil {
                endDistractionAtLastAlive(lastTick, unknownUntil: wake, gap: gap, cause: "missed lock reported")
                lastTick = wake
            } else if let pending = unresolvedGap, !isAppInForeground, lastBackgroundTime != nil,
                      lockAt <= pending.to.addingTimeInterval(tickInterval) {
                endDistractionAtLastAlive(pending.from, unknownUntil: max(lockAt, pending.to),
                                          gap: pending.to.timeIntervalSince(pending.from), cause: "missed lock reported")
                reconcileSuspensionGap()
            } else {
                reconcileSuspensionGap()
            }
        }
        unresolvedGap = nil
        
        let now = clock()
        var t = now
        if let date = date {
            t = min(date, now)
            let floor = [lastUnlockTime, lastBackgroundTime, lastForegroundTime, tentativeUnlockStart].compactMap { $0 }.max()
            if let floor = floor { t = min(max(t, floor), now) }
        }
        
        // A lock that follows an unconfirmed unlock confirms the phone really
        // was unlocked: count the pickup and the stretch as distraction.
        if let tentative = tentativeUnlockStart {
            tentativeUnlockStart = nil
            currentPickups += 1
            lastUnlockTime = tentative
            if !isAppInForeground {
                lastBackgroundTime = tentative
            } else {
                lastForegroundTime = lastForegroundTime ?? tentative
            }
            logEvent("📱 Lock confirmed earlier unlock - pickup #\(currentPickups)")
        }
        
        if isAppInForeground, let foregroundTime = lastForegroundTime {
            let inAppDuration = t.timeIntervalSince(foregroundTime)
            inAppTime += inAppDuration
            lastForegroundTime = nil
        }
        
        if !isAppInForeground, let backgroundTime = lastBackgroundTime {
            let distractionDuration = t.timeIntervalSince(backgroundTime)
            distractionTime += distractionDuration
            
            if distractionDuration > longestDistractionStretch {
                longestDistractionStretch = distractionDuration
            }
            
            lastBackgroundTime = nil
        }
        
        // Lock without a recorded unlock (stale or missing lastUnlockTime)
        guard let unlockTime = lastUnlockTime else {
            checkpoint()
            return
        }
        
        let totalDuration = t.timeIntervalSince(unlockTime)
        lastUnlockTime = nil
        
        logEvent("📱 Screen locked after \(Int(totalDuration))s (in-app: \(formatDuration(inAppTime)), distraction: \(formatDuration(distractionTime)))")
        checkpoint()
    }
    
    /// Call from scenePhase == .active (host App), not from an SDK callback.
    func handleAppForeground() {
        guard isOnSite else { return }
        reconcileSuspensionGap()
        unresolvedGap = nil
        
        let t = clock()
        
        if let backgroundTime = lastBackgroundTime {
            let distractionDuration = t.timeIntervalSince(backgroundTime)
            distractionTime += distractionDuration
            
            if distractionDuration > longestDistractionStretch {
                longestDistractionStretch = distractionDuration
            }
            
            lastBackgroundTime = nil
            logEvent("📱 App foreground - distraction ended: \(Int(distractionDuration))s")
        }
        
        // The app being active proves the phone is unlocked. An unconfirmed
        // unlock before this point becomes a real pickup; its earlier span
        // stays unknown.
        if let tentative = tentativeUnlockStart {
            unknownTime += max(0, t.timeIntervalSince(tentative))
            tentativeUnlockStart = nil
            currentPickups += 1
            lastUnlockTime = t
            logEvent("📱 App foreground confirmed earlier unlock - pickup #\(currentPickups)")
        }
        
        isAppInForeground = true
        if lastUnlockTime != nil {
            lastForegroundTime = t
            
            if countForegroundUseAsDistraction {
                lastBackgroundTime = t
            }
        }
        checkpoint()
    }
    
    /// Call from scenePhase == .background (host App), not from an SDK callback.
    func handleAppBackground() {
        guard isOnSite else { return }
        reconcileSuspensionGap()
        
        let t = clock()
        
        if let foregroundTime = lastForegroundTime {
            let inAppDuration = t.timeIntervalSince(foregroundTime)
            inAppTime += inAppDuration
            lastForegroundTime = nil
            
            if countForegroundUseAsDistraction, let backgroundTime = lastBackgroundTime {
                let distractionDuration = t.timeIntervalSince(backgroundTime)
                distractionTime += distractionDuration
                
                if distractionDuration > longestDistractionStretch {
                    longestDistractionStretch = distractionDuration
                }
            }
        }
        
        isAppInForeground = false
        
        // Going to background implies the screen is unlocked. If the session
        // started with the phone already unlocked, record unlock now.
        if lastBackgroundTime == nil {
            lastBackgroundTime = t
            
            if lastUnlockTime == nil {
                lastUnlockTime = t
                currentPickups += 1
            }
            
            logEvent("📱 App background - distraction started")
        }
        
        // Last guaranteed moment before suspension: persist for orphan recovery.
        checkpoint()
    }
    
    // MARK: - Orphaned Session Recovery
    
    /// True while a session record from a killed process is waiting to be closed.
    var hasOrphanedSession: Bool {
        defaults.data(forKey: Self.openSessionKey) != nil
    }
    
    /// Closes the orphan at last-known-alive if that is older than `orphanMaxAge`.
    @discardableResult
    func recoverOrphanedSessionIfStale() -> SessionSummary? {
        guard let data = defaults.data(forKey: Self.openSessionKey),
              let r = try? JSONDecoder().decode(OpenSessionRecord.self, from: data) else { return nil }
        guard clock().timeIntervalSince(r.lastAlive) > Self.orphanMaxAge else { return nil }
        logEvent("🏢 Orphaned session is stale - closing it at last-alive")
        return recoverOrphanedSession()
    }
    
    /// Closes a session left open by a process iOS killed (idle exit, SIGKILL).
    /// The session ends at the last time the app was known to be running, or
    /// at `endTime` if the host knows better (the SDK's dated disconnect for
    /// it). `endTime` is clamped to [last-known-alive, now].
    /// Returns the recovered summary, or nil if there was nothing to recover.
    @discardableResult
    func recoverOrphanedSession(endingAt endTime: Date? = nil) -> SessionSummary? {
        guard let data = defaults.data(forKey: Self.openSessionKey) else { return nil }
        defaults.removeObject(forKey: Self.openSessionKey)
        guard let r = try? JSONDecoder().decode(OpenSessionRecord.self, from: data) else {
            return nil
        }
        
        let t = clock()
        let alive = min(max(r.lastAlive, r.start), t)
        
        let end: Date
        if let endTime = endTime {
            end = min(max(endTime, alive), t)
        } else {
            end = alive
        }
        
        // A pickup open when the process died ran until the SDK's dated
        // disconnect (the SDK reported no lock before it), never past it.
        var pickupEnd: Date?
        if let ps = r.openPickupStart, ps <= alive,
           t.timeIntervalSince(r.lastAlive) <= Self.orphanMaxAge {
            pickupEnd = end
        }
        let (inApp, distraction, unknown, longest) = Self.totalsClosed(r, at: alive, backgroundEnd: pickupEnd)
        
        let summary = SessionSummary(
            id: r.id,
            startTime: r.start,
            endTime: end,
            duration: max(0, end.timeIntervalSince(r.start)),
            pickups: r.pickups,
            inAppTime: inApp,
            distractionTime: distraction,
            longestDistractionStretch: longest,
            countsForegroundAsDistraction: r.countsForegroundAsDistraction,
            unknownTime: unknown,
            endReason: .recoveredAfterTermination
        )
        
        lastSession = summary
        
        logEvent("🏢 Recovered orphaned session \(r.id) - closed at \(end), Duration: \(formatDuration(summary.duration)), Pickups: \(r.pickups), In-app: \(formatDuration(inApp)), Distraction: \(formatDuration(distraction)), Unknown: \(formatDuration(unknown))")
        
        uploadSessionToBackend(summary)
        return summary
    }
    
    /// The orphan's totals with the stretches that were open when its process
    /// died closed at `alive` (last-known-alive).
    private static func totalsClosed(_ r: OpenSessionRecord, at alive: Date,
                                     leaveBackgroundOpen: Bool = false,
                                     backgroundEnd: Date? = nil)
        -> (inApp: TimeInterval, distraction: TimeInterval, unknown: TimeInterval, longest: TimeInterval) {
        var inApp = r.inAppTime
        var distraction = r.distractionTime
        var unknown = r.unknownTime
        var longest = r.longestDistractionStretch
        
        func addDistraction(_ d: TimeInterval) {
            let d = max(0, d)
            distraction += d
            if d > longest { longest = d }
        }
        
        if r.isAppInForeground, let fg = r.foregroundStart {
            inApp += max(0, alive.timeIntervalSince(fg))
            if r.countsForegroundAsDistraction, let bg = r.backgroundStart {
                addDistraction(alive.timeIntervalSince(bg))
            }
        }
        if !r.isAppInForeground, !leaveBackgroundOpen, let bg = r.backgroundStart {
            addDistraction((backgroundEnd ?? alive).timeIntervalSince(bg))
        }
        if let tentative = r.tentativeUnlockStart {
            unknown += max(0, alive.timeIntervalSince(tentative))
        }
        return (inApp, distraction, unknown, longest)
    }
    
    /// Continues the orphan in this process (the SDK resumed its session):
    /// same id, start and counts. Stretches open when the old process died are
    /// closed at last-known-alive, as in recoverOrphanedSession; tracking then
    /// restarts from now.
    @discardableResult
    func resumeOrphanedSession() -> Bool {
        guard !isOnSite,
              let data = defaults.data(forKey: Self.openSessionKey),
              let r = try? JSONDecoder().decode(OpenSessionRecord.self, from: data) else { return false }
        let t = clock()
        let alive = min(max(r.lastAlive, r.start), t)
        let isActive = isAppActive()
        
        // The pickup (unlock without a lock yet) the old process had open.
        var pickupStart: Date?
        if let ps = r.openPickupStart {
            if ps > t {
                logEvent("📱 Saved open pickup is dated in the future - dropped")
            } else if ps < r.start {
                logEvent("📱 Saved open pickup predates its session - dropped")
            } else if t.timeIntervalSince(r.lastAlive) > Self.orphanMaxAge {
                logEvent("📱 Saved open pickup is stale - dropped")
            } else {
                pickupStart = ps
            }
        }
        // A background stretch of that pickup stays open (the SDK reported no
        // lock); with the app active it closes at last-alive as before.
        let keepBackground = pickupStart != nil && !isActive && !r.isAppInForeground
            && (r.backgroundStart.map { $0 >= r.start && $0 <= t } ?? false)
        let totals = Self.totalsClosed(r, at: alive, leaveBackgroundOpen: keepBackground)
        
        currentSessionId = r.id
        currentSessionStart = r.start
        isOnSite = true
        currentPickups = r.pickups
        inAppTime = totals.inApp
        distractionTime = totals.distraction
        unknownTime = totals.unknown
        longestDistractionStretch = totals.longest
        tentativeUnlockStart = nil
        unresolvedGap = nil
        
        // The process was dead longer than a heartbeat can explain: whether the
        // phone stayed unlocked is not known (a lock while dead can go
        // unreported to this process). Same policy as a suspension gap: the
        // restored pickup's distraction ends at last-alive and the dead time is
        // unknown. If the phone is unlocked now it continues from now;
        // otherwise it is closed. Short gaps keep counting normally.
        let deadGap = t.timeIntervalSince(alive)
        var restartBackgroundAt: Date?
        var closeRestoredPickup = false
        if keepBackground, deadGap > suspensionGapThreshold, let bg = r.backgroundStart {
            let evidenced = max(0, alive.timeIntervalSince(bg))
            distractionTime += evidenced
            if evidenced > longestDistractionStretch { longestDistractionStretch = evidenced }
            unknownTime += max(0, t.timeIntervalSince(max(bg, alive)))
            let unlockedNow = isProtectedDataAvailable()
            if unlockedNow {
                restartBackgroundAt = t
            } else {
                closeRestoredPickup = true
            }
            logEvent("📱 Resumed open pickup #\(r.openPickupNumber ?? r.pickups) after \(Int(deadGap))s not running - distraction ended at last-alive (\(Int(evidenced))s), rest unknown; \(unlockedNow ? "phone unlocked now, pickup continues from now" : "phone locked now, pickup closed")")
        }
        
        isAppInForeground = isActive
        if isActive {
            lastUnlockTime = pickupStart ?? t
            lastForegroundTime = t
            lastBackgroundTime = countForegroundUseAsDistraction ? t : nil
        } else if closeRestoredPickup {
            lastUnlockTime = nil
            lastForegroundTime = nil
            lastBackgroundTime = nil
            pickupStart = nil
        } else {
            lastUnlockTime = pickupStart
            lastForegroundTime = nil
            lastBackgroundTime = keepBackground ? (restartBackgroundAt ?? r.backgroundStart) : nil
        }
        resumedOpenPickup = pickupStart != nil
        
        resumedOrphanRecord = data
        resumedAt = t
        lastTick = t
        startTicking()
        checkpoint()
        logEvent("🏢 Resumed session \(r.id) after relaunch (SDK connected, no disconnect) - started \(r.start), Pickups: \(r.pickups)")
        if let ps = pickupStart {
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss"
            logEvent("📱 Resumed open pickup #\(r.openPickupNumber ?? r.pickups) started \(f.string(from: ps))")
        }
        return true
    }
    
    /// Drops the in-memory resumed session without a summary.
    private func abandonResumedSession() {
        stopTicking()
        isOnSite = false
        currentSessionStart = nil
        currentSessionId = nil
        currentPickups = 0
        inAppTime = 0
        distractionTime = 0
        unknownTime = 0
        longestDistractionStretch = 0
        tentativeUnlockStart = nil
        lastUnlockTime = nil
        lastForegroundTime = nil
        lastBackgroundTime = nil
        resumedOrphanRecord = nil
        resumedAt = nil
        resumedOpenPickup = false
        unresolvedGap = nil
    }
    
    // MARK: - Private Methods
    
    private func startNewSession(at t: Date) {
        unresolvedGap = nil
        resumedOrphanRecord = nil
        resumedAt = nil
        resumedOpenPickup = false
        currentSessionId = UUID()
        currentSessionStart = t
        isOnSite = true
        currentPickups = 0
        inAppTime = 0
        distractionTime = 0
        unknownTime = 0
        longestDistractionStretch = 0
        tentativeUnlockStart = nil
        
        // On a background region launch, applicationState is not .active.
        let isActive = isAppActive()
        isAppInForeground = isActive
        
        if isActive {
            // Foreground implies unlocked; start in-app time, not a pickup.
            lastUnlockTime = t
            lastForegroundTime = t
            
            lastBackgroundTime = countForegroundUseAsDistraction ? t : nil
            
            logEvent("🏢 Work session started (app active, in-app time tracking started)")
        } else {
            lastUnlockTime = nil
            lastForegroundTime = nil
            lastBackgroundTime = nil
            logEvent("🏢 Work session started (app not active)")
        }
        
        lastTick = t
        startTicking()
        checkpoint()
    }
    
    /// `date`: when the session ended (default now). Clamped to [start, now].
    /// Open stretches are closed at that time, so a late-reported disconnect
    /// does not count the time after the loss.
    private func endCurrentSession(reason: SessionEndReason, at date: Date? = nil) {
        guard let sessionStart = currentSessionStart else { return }
        let now = clock()
        let end = min(max(date ?? now, sessionStart), now)
        reconcileSuspensionGap(at: end)
        
        if isAppInForeground, let foregroundTime = lastForegroundTime {
            let inAppDuration = max(0, end.timeIntervalSince(foregroundTime))
            inAppTime += inAppDuration
            
            if countForegroundUseAsDistraction, let backgroundTime = lastBackgroundTime {
                let distractionDuration = max(0, end.timeIntervalSince(backgroundTime))
                distractionTime += distractionDuration
                if distractionDuration > longestDistractionStretch {
                    longestDistractionStretch = distractionDuration
                }
            }
        }
        
        if !isAppInForeground, let backgroundTime = lastBackgroundTime {
            let distractionDuration = max(0, end.timeIntervalSince(backgroundTime))
            distractionTime += distractionDuration
            if distractionDuration > longestDistractionStretch {
                longestDistractionStretch = distractionDuration
            }
        }
        
        // An unlock never confirmed by a lock, foreground, or protected data
        // is unknown, not distraction.
        if let tentative = tentativeUnlockStart {
            unknownTime += max(0, end.timeIntervalSince(tentative))
            tentativeUnlockStart = nil
        }
        
        let sessionDuration = end.timeIntervalSince(sessionStart)
        if end < now {
            logEvent("🏢 Session end backdated \(Int(now.timeIntervalSince(end)))s to when the NIX was lost")
        }
        
        let summary = SessionSummary(
            id: currentSessionId ?? UUID(),
            startTime: sessionStart,
            endTime: end,
            duration: sessionDuration,
            pickups: currentPickups,
            inAppTime: inAppTime,
            distractionTime: distractionTime,
            longestDistractionStretch: longestDistractionStretch,
            countsForegroundAsDistraction: countForegroundUseAsDistraction,
            unknownTime: unknownTime,
            endReason: reason
        )
        
        lastSession = summary
        
        logEvent("🏢 Work session ended - Duration: \(formatDuration(sessionDuration)), Pickups: \(currentPickups), In-app: \(formatDuration(inAppTime)), Distraction: \(formatDuration(distractionTime)), Unknown: \(formatDuration(unknownTime))")
        
        // Host hook: persist or upload SessionSummary. This example only logs.
        uploadSessionToBackend(summary)
        
        defaults.removeObject(forKey: Self.openSessionKey)
        stopTicking()
        resumedOrphanRecord = nil
        resumedAt = nil
        resumedOpenPickup = false
        unresolvedGap = nil
        
        isOnSite = false
        currentSessionStart = nil
        currentSessionId = nil
        currentPickups = 0
        inAppTime = 0
        distractionTime = 0
        unknownTime = 0
        longestDistractionStretch = 0
        lastUnlockTime = nil
        tentativeUnlockStart = nil
        isAppInForeground = true
        lastForegroundTime = nil
        lastBackgroundTime = nil
    }
    
    // MARK: Unlock corroboration
    
    /// Trusted when the app is active (the phone must be unlocked), or when
    /// protected data is available and the process is past its launch window.
    /// The raw `.screenUnLocked` event alone is not enough: the SDK emits it on
    /// background launches while the phone is locked.
    private func isUnlockCorroborated(at t: Date) -> Bool {
        if isAppActive() { return true }
        if t.timeIntervalSince(launchTime) < launchUnlockGrace { return false }
        return isProtectedDataAvailable()
    }
    
    private func registerTrustedUnlock(at t: Date) {
        lastUnlockTime = t
        
        currentPickups += 1
        
        // Unlock can go straight to another app (no scenePhase .active).
        // Start distraction now if we are already in the background.
        if !isAppInForeground && lastBackgroundTime == nil {
            lastBackgroundTime = t
            logEvent("📱 Phone pickup #\(currentPickups) - distraction started (app in background)")
        } else {
            // Lock → unlock while staying in this app does not fire a
            // foreground scenePhase event, so start in-app time here.
            if isAppInForeground && lastForegroundTime == nil {
                lastForegroundTime = t
                logEvent("📱 Phone pickup #\(currentPickups) - in-app time started")
            } else {
                logEvent("📱 Phone pickup #\(currentPickups)")
            }
        }
        checkpoint()
    }
    
    /// Protected data became available after an unconfirmed unlock: the phone
    /// really is unlocked now. The earlier span stays unknown; distraction
    /// starts from this moment.
    private func promoteTentativeUnlockIfCorroborated() {
        guard isOnSite, let tentative = tentativeUnlockStart else { return }
        let t = clock()
        guard t.timeIntervalSince(launchTime) >= launchUnlockGrace, isProtectedDataAvailable() else { return }
        
        unknownTime += max(0, t.timeIntervalSince(tentative))
        tentativeUnlockStart = nil
        registerTrustedUnlock(at: t)
    }
    
    private func observeProtectedData() {
        _ = NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataDidBecomeAvailableNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.promoteTentativeUnlockIfCorroborated()
            }
        }
    }
    
    // MARK: Suspension gap (missed lock)
    
    /// The app is suspended between wakes and cannot see a lock that happens
    /// meanwhile. If the time since this process was last known to be running
    /// is longer than a heartbeat can explain, and the phone is now locked,
    /// an open distraction stretch is ended at the last known-running time and
    /// the remainder of the gap is unknown.
    private func reconcileSuspensionGap(at reference: Date? = nil) {
        guard isOnSite else { return }
        let t = reference ?? clock()
        let previous = lastTick
        let gap = t.timeIntervalSince(previous)
        defer { lastTick = t }
        guard gap > suspensionGapThreshold else { return }
        guard !isAppInForeground else { return }
        guard !isProtectedDataAvailable() else {
            // Unlocked at the wake: a lock in the gap is not known yet. Keep the
            // gap so a lock the SDK reports for it (dated at the wake) can still
            // end distraction at last-alive.
            if lastBackgroundTime != nil {
                unresolvedGap = (from: previous, to: t)
            }
            return
        }
        
        if lastBackgroundTime != nil {
            endDistractionAtLastAlive(previous, unknownUntil: t, gap: gap, cause: "phone now locked")
        }
        
        if let tentative = tentativeUnlockStart {
            unknownTime += max(0, t.timeIntervalSince(tentative))
            tentativeUnlockStart = nil
        }
    }
    
    /// Ends the open background distraction stretch at `lastAlive`; the time
    /// from there to `until` is unknown. Closes the pickup.
    private func endDistractionAtLastAlive(_ lastAlive: Date, unknownUntil until: Date,
                                           gap: TimeInterval, cause: String) {
        guard let bg = lastBackgroundTime else { return }
        let evidenced = max(0, lastAlive.timeIntervalSince(bg))
        distractionTime += evidenced
        if evidenced > longestDistractionStretch {
            longestDistractionStretch = evidenced
        }
        lastBackgroundTime = nil
        lastUnlockTime = nil
        unresolvedGap = nil
        unknownTime += max(0, until.timeIntervalSince(max(bg, lastAlive)))
        if cause == "phone now locked" {
            logEvent("📱 Suspended \(Int(gap))s and phone now locked - distraction ended at last-alive (\(Int(evidenced))s), rest unknown")
        } else {
            logEvent("📱 Suspended \(Int(gap))s and \(cause) - distraction ended at last-alive (\(Int(evidenced))s), rest unknown")
        }
    }
    
    // MARK: Heartbeat + checkpoint
    
    private func startTicking() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }
    
    private func stopTicking() {
        tickTimer?.invalidate()
        tickTimer = nil
    }
    
    func tick() {
        guard isOnSite else {
            stopTicking()
            return
        }
        reconcileSuspensionGap()
        promoteTentativeUnlockIfCorroborated()
        checkpoint()
    }
    
    /// Persists the open session with a fresh last-known-alive time.
    private func checkpoint() {
        guard isOnSite, let start = currentSessionStart, let id = currentSessionId else { return }
        let record = OpenSessionRecord(
            id: id,
            start: start,
            lastAlive: clock(),
            pickups: currentPickups,
            inAppTime: inAppTime,
            distractionTime: distractionTime,
            unknownTime: unknownTime,
            longestDistractionStretch: longestDistractionStretch,
            isAppInForeground: isAppInForeground,
            foregroundStart: lastForegroundTime,
            backgroundStart: lastBackgroundTime,
            tentativeUnlockStart: tentativeUnlockStart,
            countsForegroundAsDistraction: countForegroundUseAsDistraction,
            openPickupStart: lastUnlockTime,
            openPickupNumber: lastUnlockTime == nil ? nil : currentPickups
        )
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: Self.openSessionKey)
        }
    }
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        let secs = Int(seconds) % 60
        
        if hours > 0 {
            return String(format: "%dh %02dm %02ds", hours, minutes, secs)
        } else if minutes > 0 {
            return String(format: "%dm %02ds", minutes, secs)
        } else {
            return String(format: "%ds", secs)
        }
    }
    
    // MARK: - Backend Integration (Pseudocode)
    
    /// Host-app placeholder. No network call in this example.
    private func uploadSessionToBackend(_ session: SessionSummary) {
        
        /* PSEUDOCODE:
        
        let payload: [String: Any] = [
            "session_id": session.id.uuidString,
            "employee_id": getCurrentEmployeeId(),
            "start_time": session.startTime.iso8601String,
            "end_time": session.endTime.iso8601String,
            "duration_seconds": session.duration,
            "phone_pickups": session.pickups,
            "in_app_seconds": session.inAppTime,
            "distraction_seconds": session.distractionTime,
            "longest_distraction_seconds": session.longestDistractionStretch,
            "unknown_seconds": session.unknownTime,
            "end_reason": session.endReason.rawValue,
            "counts_foreground_as_distraction": session.countsForegroundAsDistraction,
            "device_id": UIDevice.current.identifierForVendor?.uuidString
        ]
        
        let url = URL(string: "https://customer-backend.com/api/v1/work-sessions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(customerApiToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        
        URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                #if DEBUG
                print("Session upload failed: \(error)")
                #endif
                return
            }
            
            #if DEBUG
            print("Session uploaded successfully")
            #endif
        }.resume()
        
        */
        
        logEvent("📤 [Backend] Would upload session: \(session.id) to customer API")
    }
}

// MARK: - Session End Reason

/// Why a session was closed.
enum SessionEndReason: String, Codable {
    /// `.nixDisconnected` from the SDK.
    case beaconDisconnected = "beacon_disconnected"
    /// The process was killed with the session open; closed on relaunch at the
    /// last-known-alive time (or a host-supplied end time).
    case recoveredAfterTermination = "recovered_after_termination"
}

/// Checkpoint of the open session, persisted so a killed process can be recovered.
private struct OpenSessionRecord: Codable {
    let id: UUID
    let start: Date
    let lastAlive: Date
    let pickups: Int
    let inAppTime: TimeInterval
    let distractionTime: TimeInterval
    let unknownTime: TimeInterval
    let longestDistractionStretch: TimeInterval
    let isAppInForeground: Bool
    let foregroundStart: Date?
    let backgroundStart: Date?
    let tentativeUnlockStart: Date?
    let countsForegroundAsDistraction: Bool
    /// Start of the unlock not yet followed by a lock, and its pickup number.
    /// Optional so records written before this field still decode.
    let openPickupStart: Date?
    let openPickupNumber: Int?
}

// MARK: - Session Summary

/// Host-app record of a completed session, ready to persist or upload.
struct SessionSummary: Identifiable {
    let id: UUID
    let startTime: Date
    let endTime: Date
    let duration: TimeInterval              // Total time on-site
    let pickups: Int                        // Number of screen unlocks
    let inAppTime: TimeInterval             // Time in your app (allowed)
    let distractionTime: TimeInterval       // Time outside your app (distraction)
    let longestDistractionStretch: TimeInterval  // Longest continuous distraction
    let countsForegroundAsDistraction: Bool // Configuration: whether foreground counts as distraction
    var unknownTime: TimeInterval = 0       // Time that could not be classified (not distraction)
    var endReason: SessionEndReason = .beaconDisconnected
    
    var formattedDuration: String {
        formatTime(duration)
    }
    
    var formattedInAppTime: String {
        formatTime(inAppTime)
    }
    
    var formattedDistractionTime: String {
        formatTime(distractionTime)
    }
    
    var formattedLongestStretch: String {
        formatTime(longestDistractionStretch)
    }
    
    var formattedUnknownTime: String {
        formatTime(unknownTime)
    }
    
    private func formatTime(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}

// MARK: - Backend Upload Protocol (Stub)

/// Example host protocol for uploading a session. Not used by the SDK.
protocol SessionUploader {
    func uploadSession(_ session: SessionSummary) async throws -> Bool
}

/* EXAMPLE IMPLEMENTATION:

class MyCompanySessionUploader: SessionUploader {
    private let apiClient: MyCompanyAPIClient
    
    func uploadSession(_ session: SessionSummary) async throws -> Bool {
        let endpoint = "/api/v1/work-sessions"
        let payload = SessionPayload(
            sessionId: session.id,
            employeeId: CurrentUser.employeeId,
            startTime: session.startTime,
            endTime: session.endTime,
            metrics: SessionMetrics(
                pickups: session.pickups,
                phoneUseSeconds: session.totalPhoneTime,
                longestStretchSeconds: session.longestStretch
            )
        )
        
        try await apiClient.post(endpoint, body: payload)
        return true
    }
}

*/
