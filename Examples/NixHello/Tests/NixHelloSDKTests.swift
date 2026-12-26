//
//  NixHelloSDKTests.swift
//  NixHelloTests
//
//  Public-API smoke tests for GPTNixDistraction (status(for:),
//  permissionRequestMode, request* method selectors, licenseInfo, canDetect()).
//  These run against the SDK, not a device/UI test of NixHello. They must not
//  call requestBluetoothPermission / requestLocationPermission — that would
//  present system prompts.
//

import XCTest
@testable import GPTNixDistraction
@testable import NixHello

final class NixHelloSDKTests: XCTestCase {
    
    // MARK: - Permission Status Tests
    
    func testPermissionStatusAPI() {
        // status(for:) never presents a system prompt.
        let btStatus = GPTNixDistraction.status(for: .bluetooth)
        let locStatus = GPTNixDistraction.status(for: .location)
        
        XCTAssertTrue([
            .notDetermined, .denied, .authorized, .restricted, .whenInUse, .provisional
        ].contains(btStatus), "Bluetooth status should be a valid value")
        
        XCTAssertTrue([
            .notDetermined, .denied, .authorized, .restricted, .whenInUse
        ].contains(locStatus), "Location status should be a valid value")
    }
    
    func testAllRequiredPermissionsAuthorizedAPI() {
        // Combined check for the permissions this SDK build requires.
        let _ = GPTNixDistraction.allRequiredPermissionsAuthorized()
    }
    
    // MARK: - Manual Permission Mode Tests
    
    func testPermissionRequestModeProperty() {
        let savedMode = GPTNixDistraction.permissionRequestMode
        
        // Set this before GPTNixDistraction.shared() in a real host.
        GPTNixDistraction.permissionRequestMode = .manual
        XCTAssertEqual(GPTNixDistraction.permissionRequestMode, .manual)
        
        GPTNixDistraction.permissionRequestMode = .automatic
        XCTAssertEqual(GPTNixDistraction.permissionRequestMode, .automatic)
        
        GPTNixDistraction.permissionRequestMode = savedMode
    }
    
    func testManualPermissionRequestMethodsExist() {
        // Selector checks only — do not invoke the request APIs here.
        GPTNixDistraction.permissionRequestMode = .manual
        let sdk = GPTNixDistraction.shared()
        
        // PermissionStatus is the Swift name for the request completion value.
        let _: (PermissionStatus) -> Void = { _ in }
        
        XCTAssertTrue(sdk.responds(to: #selector(GPTNixDistraction.requestBluetoothPermission(completion:))),
                     "requestBluetoothPermission method should exist")
        XCTAssertTrue(sdk.responds(to: #selector(GPTNixDistraction.requestLocationPermission(completion:))),
                     "requestLocationPermission method should exist")
        XCTAssertTrue(sdk.responds(to: #selector(GPTNixDistraction.requestMotionPermission(completion:))),
                     "requestMotionPermission method should exist")
        XCTAssertTrue(sdk.responds(to: #selector(GPTNixDistraction.requestAllPermissions(completion:))),
                     "requestAllPermissions method should exist")
    }
    
    // MARK: - Location Warning Behavior Tests
    
    func testLocationManagerDoesNotTriggerWarningForNotDetermined() {
        // Expected public behavior: if status(for: .location) is `.notDetermined`,
        // nixException should not be `.locationServicesOff`. This is a snapshot
        // at call time; the SDK can emit `.locationServicesOff` later after an
        // authorization change that is not Always (see NixMonitor).
        let sdk = GPTNixDistraction.shared()
        let currentException = sdk.nixException
        
        let locStatus = GPTNixDistraction.status(for: .location)
        if locStatus == .notDetermined {
            XCTAssertNotEqual(currentException, .locationServicesOff,
                            "LocationServicesOff should not be posted when status is NotDetermined")
        }
    }
    
    func testLicenseInfoAccessible() {
        let sdk = GPTNixDistraction.shared()
        let info = sdk.licenseInfo
        let _ = info.status
    }
    
    func testCanDetectAPI() {
        // True only when the license is valid, Bluetooth is authorized, and Location is Always.
        let sdk = GPTNixDistraction.shared()
        let _ = sdk.canDetect()
    }
}

// MARK: - Dated SDK events and orphaned sessions (NixHello host logic)

private final class TestClock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
}

@MainActor
final class DatedSessionTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite = ""
    private let clock = TestClock()
    private var protectedData = false

    override func setUp() async throws {
        suite = "DatedSessionTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
        protectedData = false
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func tracker(recoverAtInit: Bool) -> WorkSessionTracker {
        let c = clock
        return WorkSessionTracker(clock: { c.now },
                                  isProtectedDataAvailable: { [unowned self] in self.protectedData },
                                  isAppActive: { false },
                                  defaults: defaults,
                                  recoverOrphanedSessionAtInit: recoverAtInit)
    }

    /// Opens a session and "kills" the process after the last checkpoint.
    private func leaveOrphan() -> Date {
        let old = tracker(recoverAtInit: true)
        old.handleNixConnected(at: clock.now)
        clock.now += 300
        old.tick()               // last-known-alive
        return clock.now
    }

    func testDefaultInitStillRecoversAtLastAlive() {
        let alive = leaveOrphan()
        clock.now += 3600
        let t = tracker(recoverAtInit: true)
        XCTAssertFalse(t.hasOrphanedSession)
        XCTAssertEqual(t.lastSession?.endTime, alive)
    }

    /// Suspended through the exit: the SDK reports the disconnect 4 min late,
    /// dated at the exit, then the reconnect. The session ends at the exit.
    func testLateDisconnectEndsSessionAtTheExitThenReconnects() {
        let t = tracker(recoverAtInit: false)
        let start = clock.now
        t.handleNixConnected(at: start)
        clock.now += 60; t.tick()
        let exit = clock.now + 30
        clock.now += 270                       // wake: NIX already back
        t.handleNixDisconnected(at: exit)
        t.handleNixConnected(at: clock.now)
        XCTAssertEqual(t.lastSession?.endTime, exit)
        XCTAssertEqual(t.lastSession?.duration ?? 0, 90, accuracy: 0.001)
        XCTAssertEqual(t.lastSession?.endReason, .beaconDisconnected)
        XCTAssertEqual(t.currentSessionStart, clock.now)
        XCTAssertTrue(t.isOnSite)
    }

    /// Time after a backdated end is not counted as distraction.
    func testBackdatedEndClosesDistractionAtTheExit() {
        protectedData = true
        let t = tracker(recoverAtInit: false)
        t.handleNixConnected(at: clock.now)
        clock.now += 10
        t.handleScreenUnlocked()               // trusted (protected data available)
        clock.now += 50; t.tick()
        let exit = clock.now                   // 50 s of distraction by the exit
        clock.now += 240
        t.handleNixDisconnected(at: exit)
        XCTAssertEqual(t.lastSession?.distractionTime ?? -1, 50, accuracy: 0.001)
        XCTAssertEqual(t.lastSession?.endTime, exit)
    }

    /// Kill + relaunch: the SDK's dated disconnect for the old session closes
    /// the orphan at that time, before the new connect.
    func testDatedDisconnectAfterKillClosesOrphanAtThatTime() {
        let alive = leaveOrphan()
        clock.now += 900
        let t = tracker(recoverAtInit: false)
        XCTAssertTrue(t.hasOrphanedSession)    // waits for the SDK
        let exit = alive + 120
        t.handleNixDisconnected(at: exit)
        XCTAssertFalse(t.hasOrphanedSession)
        XCTAssertEqual(t.lastSession?.endTime, exit)
        XCTAssertEqual(t.lastSession?.endReason, .recoveredAfterTermination)
        t.handleNixConnected(at: clock.now)
        XCTAssertTrue(t.isOnSite)
        XCTAssertEqual(t.currentSessionStart, clock.now)
    }

    /// The SDK's last sighting can be earlier than the app's last heartbeat;
    /// the orphan was open at last-alive, so it never ends before that.
    func testOrphanDisconnectBeforeLastAliveIsClamped() {
        let alive = leaveOrphan()
        clock.now += 60
        let t = tracker(recoverAtInit: false)
        t.handleNixDisconnected(at: alive - 120)
        XCTAssertEqual(t.lastSession?.endTime, alive)
    }

    /// Fallback: no SDK disconnect before the new session (older SDK, or its
    /// state was stale): the orphan closes at last-alive first.
    func testNewSessionWithoutSDKDisconnectClosesOrphanAtLastAlive() {
        let alive = leaveOrphan()
        clock.now += 900
        let t = tracker(recoverAtInit: false)
        t.handleNixConnected(at: clock.now)
        XCTAssertEqual(t.lastSession?.endTime, alive)
        XCTAssertTrue(t.isOnSite)
        XCTAssertEqual(t.currentSessionStart, clock.now)
        // The new session's checkpoint is not mistaken for the old orphan.
        t.handleNixDisconnected(at: clock.now - 5000)
        XCTAssertTrue(t.isOnSite)
    }

    /// An orphan older than 12 h is closed at last-alive at launch.
    func testStaleOrphanClosedAtLaunch() {
        let alive = leaveOrphan()
        clock.now += WorkSessionTracker.orphanMaxAge + 60
        let t = tracker(recoverAtInit: false)
        XCTAssertFalse(t.hasOrphanedSession)
        XCTAssertEqual(t.lastSession?.endTime, alive)
    }

    /// Kill + relaunch, SDK resumes ("A kill is not an exit"): only the
    /// connection callback arrives. The orphan resumes (same start and counts)
    /// and a later unlock + lock is a pickup in that session.
    func testConnectionCallbackResumesOrphanAndCountsPickups() {
        let old = tracker(recoverAtInit: true)
        let start = clock.now
        old.handleNixConnected(at: start)
        clock.now += 10
        protectedData = true
        old.handleScreenUnlocked()             // pickup #1 in the old process
        clock.now += 20
        old.handleScreenLocked()
        protectedData = false
        clock.now += 270; old.tick()           // last-known-alive, then killed
        clock.now += 180
        let t = tracker(recoverAtInit: false)
        XCTAssertFalse(t.isOnSite)
        t.handleSDKConnected()
        XCTAssertTrue(t.isOnSite)
        XCTAssertEqual(t.currentSessionStart, start)
        XCTAssertEqual(t.currentPickups, 1)
        XCTAssertEqual(t.distractionTime, 20, accuracy: 0.001)
        XCTAssertNil(t.lastSession)
        clock.now += 60
        protectedData = true
        t.handleScreenUnlocked()
        clock.now += 15; t.tick()              // awake: heartbeat (a 30 s silence would be a suspension)
        clock.now += 15
        t.handleScreenLocked()
        protectedData = false
        XCTAssertEqual(t.currentPickups, 2)
        XCTAssertEqual(t.distractionTime, 50, accuracy: 0.001)
        clock.now += 100
        let exit = clock.now
        t.handleNixDisconnected(at: exit)
        XCTAssertEqual(t.lastSession?.startTime, start)
        XCTAssertEqual(t.lastSession?.endTime, exit)
        XCTAssertEqual(t.lastSession?.pickups, 2)
        XCTAssertEqual(t.lastSession?.endReason, .beaconDisconnected)
        XCTAssertFalse(t.hasOrphanedSession)
    }

    /// The SDK ended the old session after all: its dated disconnect closes
    /// the orphan at that time, as today, even if the connection callback
    /// reached the app first. Then NIX_CONNECTED starts a new session.
    func testDatedDisconnectAfterResumeClosesOrphanAtThatTime() {
        let alive = leaveOrphan()
        let start = alive - 300
        clock.now += 900
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()                 // callback raced ahead
        XCTAssertTrue(t.isOnSite)
        let exit = alive + 120
        t.handleNixDisconnected(at: exit)
        XCTAssertFalse(t.isOnSite)
        XCTAssertFalse(t.hasOrphanedSession)
        XCTAssertEqual(t.lastSession?.startTime, start)
        XCTAssertEqual(t.lastSession?.endTime, exit)
        XCTAssertEqual(t.lastSession?.endReason, .recoveredAfterTermination)
        t.handleNixConnected(at: clock.now)
        XCTAssertTrue(t.isOnSite)
        XCTAssertEqual(t.currentSessionStart, clock.now)
    }

    /// No double session: a NIX_CONNECTED after the resume is a duplicate.
    func testNixConnectedAfterResumeDoesNotStartSecondSession() {
        let alive = leaveOrphan()
        let start = alive - 300
        clock.now += 180
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        t.handleNixConnected(at: clock.now)
        t.handleSDKConnected()
        XCTAssertTrue(t.isOnSite)
        XCTAssertEqual(t.currentSessionStart, start)
        XCTAssertNil(t.lastSession)
        XCTAssertTrue(t.hasOrphanedSession)    // the checkpoint of the resumed session
    }

    /// The connection callback with no orphan does not start a session.
    func testConnectionCallbackWithoutOrphanDoesNothing() {
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        XCTAssertFalse(t.isOnSite)
    }

    /// A disconnect with no session and no orphan does nothing.
    func testDisconnectWithNothingOpenIsIgnored() {
        let t = tracker(recoverAtInit: false)
        t.handleNixDisconnected(at: clock.now)
        XCTAssertNil(t.lastSession)
    }

    // MARK: - Open pickup survives a kill

    /// Old process: session starts, the phone is unlocked (pickup #1, app in
    /// the background), 21 s later the last checkpoint, then the process dies
    /// with the pickup still open. Leaves the phone locked in protected-data
    /// terms only when asked.
    private func leaveOpenPickup() -> (start: Date, unlockAt: Date, alive: Date) {
        let old = tracker(recoverAtInit: true)
        let start = clock.now
        old.handleNixConnected(at: start)
        clock.now += 10
        protectedData = true
        old.handleScreenUnlocked()
        let unlockAt = clock.now
        XCTAssertEqual(old.currentPickups, 1)
        clock.now += 21
        old.tick()
        return (start, unlockAt, clock.now)
    }

    /// The pickup open at the kill survives the resume and the next lock
    /// closes it with the full duration from the original unlock (21 s before
    /// the kill + 4 s dead + 23 s after the relaunch).
    func testOpenPickupSurvivesResumeAndClosesWithFullDuration() {
        let (start, _, _) = leaveOpenPickup()
        clock.now += 4
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        XCTAssertTrue(t.isOnSite)
        XCTAssertEqual(t.currentSessionStart, start)
        XCTAssertEqual(t.currentPickups, 1)
        clock.now += 23
        protectedData = false              // phone locked
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.currentPickups, 1)
        XCTAssertEqual(t.distractionTime, 48, accuracy: 0.001)
        XCTAssertEqual(t.longestDistractionStretch, 48, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 0, accuracy: 0.001)
        t.handleNixDisconnected(at: clock.now + 10)
        XCTAssertEqual(t.lastSession?.distractionTime ?? -1, 48, accuracy: 0.001)
        XCTAssertEqual(t.lastSession?.pickups, 1)
    }

    /// Resumed with the phone now locked: the SDK dates SCREEN_LOCKED at the
    /// relaunch; the pickup closes there, not when the event is handled.
    func testRelaunchDatedLockClosesPickupAtThatDate() {
        _ = leaveOpenPickup()
        clock.now += 4
        let relaunch = clock.now
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        protectedData = false
        clock.now += 40                    // the event is handled much later
        t.handleScreenLocked(at: relaunch)
        XCTAssertEqual(t.distractionTime, 25, accuracy: 0.001)   // 21 + 4
        XCTAssertEqual(t.unknownTime, 0, accuracy: 0.001)
    }

    /// Not resumed: the SDK's dated disconnect closes the orphan and the open
    /// pickup runs to that date, not past it.
    func testOpenPickupClosesAtDatedDisconnect() {
        let (_, _, alive) = leaveOpenPickup()
        clock.now += 600
        let t = tracker(recoverAtInit: false)
        let exit = alive + 120
        t.handleNixDisconnected(at: exit)
        XCTAssertFalse(t.hasOrphanedSession)
        XCTAssertEqual(t.lastSession?.endTime, exit)
        XCTAssertEqual(t.lastSession?.distractionTime ?? -1, 141, accuracy: 0.001)   // 21 + 120
        XCTAssertEqual(t.lastSession?.longestDistractionStretch ?? -1, 141, accuracy: 0.001)
    }

    /// Without a dated disconnect the orphan still closes at last-alive.
    func testOpenPickupWithoutDatedDisconnectClosesAtLastAlive() {
        _ = leaveOpenPickup()
        clock.now += 600
        let t = tracker(recoverAtInit: true)
        XCTAssertEqual(t.lastSession?.distractionTime ?? -1, 21, accuracy: 0.001)
    }

    /// Resumed, then the SDK's dated disconnect for the old session arrives:
    /// the open pickup runs to that date.
    func testOpenPickupClosesAtDatedDisconnectAfterResume() {
        let (_, _, alive) = leaveOpenPickup()
        clock.now += 900
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        t.handleNixDisconnected(at: alive + 120)
        XCTAssertEqual(t.lastSession?.endReason, .recoveredAfterTermination)
        XCTAssertEqual(t.lastSession?.distractionTime ?? -1, 141, accuracy: 0.001)
    }

    /// A saved pickup older than the staleness rule is dropped: the lock does
    /// not stretch distraction across the dead time.
    func testStaleOpenPickupIsDropped() {
        _ = leaveOpenPickup()
        clock.now += 4
        let t = tracker(recoverAtInit: false)       // fresh at creation
        clock.now += WorkSessionTracker.orphanMaxAge + 60
        t.handleSDKConnected()
        XCTAssertTrue(t.isOnSite)
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.distractionTime, 21, accuracy: 0.001)
    }

    /// A saved pickup dated after "now" (clock went backwards) is dropped.
    func testFutureDatedOpenPickupIsDropped() {
        let (_, unlockAt, _) = leaveOpenPickup()
        clock.now = unlockAt - 5
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        XCTAssertTrue(t.isOnSite)
        clock.now += 60
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.distractionTime, 0, accuracy: 0.001)
    }

    /// No double count: an unlock reported while the restored pickup is open
    /// is the same pickup, whether or not it is corroborated, and adds no
    /// unknown time. The next real unlock after the lock is pickup #2.
    func testNoDoubleCountOfRestoredPickup() {
        _ = leaveOpenPickup()
        clock.now += 4
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        protectedData = false
        clock.now += 3
        t.handleScreenUnlocked()           // uncorroborated: no tentative unknown
        XCTAssertEqual(t.currentPickups, 1)
        protectedData = true
        clock.now += 3
        t.handleScreenUnlocked()           // corroborated: still the same pickup
        XCTAssertEqual(t.currentPickups, 1)
        XCTAssertEqual(t.unknownTime, 0, accuracy: 0.001)
        XCTAssertEqual(t.liveUnknownTime, 0, accuracy: 0.001)
        clock.now += 10
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.currentPickups, 1)
        XCTAssertEqual(t.distractionTime, 41, accuracy: 0.001)   // 21 + 4 + 3 + 3 + 10
        clock.now += 30
        protectedData = true
        t.handleScreenUnlocked()
        XCTAssertEqual(t.currentPickups, 2)
    }

    /// A second kill with the restored pickup still open keeps it open.
    func testRestoredPickupSurvivesSecondKill() {
        _ = leaveOpenPickup()
        clock.now += 4
        let t1 = tracker(recoverAtInit: false)
        t1.handleSDKConnected()
        clock.now += 6
        t1.tick()                           // last-alive of the second process
        clock.now += 4
        let t2 = tracker(recoverAtInit: false)
        t2.handleSDKConnected()
        clock.now += 15
        protectedData = false
        t2.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t2.currentPickups, 1)
        XCTAssertEqual(t2.distractionTime, 50, accuracy: 0.001)   // 21+4+6+4+15
    }

    // MARK: Missed lock after a long suspension or a kill (last-alive policy)

    /// Dec 10 2026 17:23:48-17:50:15 MT replay: pickup open, last-alive 21 s
    /// later, then the process is dead 1570 s; an unlock relaunches it. The
    /// restored pickup's distraction ends at last-alive, the dead time is
    /// unknown, and the pickup continues from the resume (phone unlocked now)
    /// until the lock 6 s later - not 26 min of distraction.
    func testRelaunchAfterLongDeadGapEndsRestoredPickupAtLastAlive() {
        let (_, _, alive) = leaveOpenPickup()
        clock.now = alive + 1570
        protectedData = true
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        XCTAssertTrue(t.isOnSite)
        XCTAssertEqual(t.currentPickups, 1)
        XCTAssertEqual(t.distractionTime, 21, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 1570, accuracy: 0.001)
        clock.now += 6
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.currentPickups, 1)
        XCTAssertEqual(t.distractionTime, 27, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 1570, accuracy: 0.001)
        t.handleNixDisconnected(at: clock.now + 10)
        XCTAssertEqual(t.lastSession?.distractionTime ?? -1, 27, accuracy: 0.001)
        XCTAssertEqual(t.lastSession?.unknownTime ?? -1, 1570, accuracy: 0.001)
    }

    /// Same relaunch, and the SDK's missed-lock pair (LOCKED then UNLOCKED,
    /// dated at the notice) reaches the app after the resume: the restored
    /// pickup closes at the resume and the unlock is a new pickup.
    func testRelaunchLongDeadGapThenSDKMissedLockPair() {
        let (_, _, alive) = leaveOpenPickup()
        clock.now = alive + 1570
        protectedData = true
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        let notice = clock.now
        t.handleScreenLocked(at: notice)
        t.handleScreenUnlocked()
        XCTAssertEqual(t.distractionTime, 21, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 1570, accuracy: 0.001)
        clock.now += 6
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.currentPickups, 2)
        XCTAssertEqual(t.distractionTime, 27, accuracy: 0.001)
    }

    /// Long dead gap and the phone locked at the resume: the restored pickup
    /// closes at last-alive; the SDK's launch lock adds nothing.
    func testRelaunchLongDeadGapPhoneLockedClosesRestoredPickup() {
        let (_, _, alive) = leaveOpenPickup()
        clock.now = alive + 600
        protectedData = false
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        XCTAssertEqual(t.distractionTime, 21, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 600, accuracy: 0.001)
        clock.now += 30
        t.handleScreenLocked(at: alive + 600)
        XCTAssertEqual(t.distractionTime, 21, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 600, accuracy: 0.001)
        XCTAssertEqual(t.currentPickups, 1)
        clock.now += 30
        protectedData = true
        t.handleScreenUnlocked()
        XCTAssertEqual(t.currentPickups, 2)
    }

    /// A short kill (below the 20 s threshold) keeps counting normally.
    func testRelaunchShortDeadGapKeepsCounting() {
        let (_, _, alive) = leaveOpenPickup()
        clock.now = alive + 19
        protectedData = true
        let t = tracker(recoverAtInit: false)
        t.handleSDKConnected()
        clock.now += 5
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.distractionTime, 45, accuracy: 0.001)   // 21 + 19 + 5
        XCTAssertEqual(t.unknownTime, 0, accuracy: 0.001)
    }

    /// In-process pickup, then a 300 s suspension: the SDK's missed lock
    /// (dated at the wake) is the first thing handled. Distraction ends at
    /// last-alive, the gap is unknown; the unlock after it is a new pickup.
    func testMissedLockAfterSuspensionEndsDistractionAtLastAlive() {
        let t = tracker(recoverAtInit: true)
        t.handleNixConnected(at: clock.now)
        clock.now += 10
        protectedData = true
        t.handleScreenUnlocked()
        clock.now += 5; t.tick()
        clock.now += 5; t.tick()               // last-alive: 10 s of distraction
        clock.now += 300                       // suspended; lock + unlock unseen
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.distractionTime, 10, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 300, accuracy: 0.001)
        t.handleScreenUnlocked()
        XCTAssertEqual(t.currentPickups, 2)
        clock.now += 4; t.tick()
        clock.now += 2
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.distractionTime, 16, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 300, accuracy: 0.001)
    }

    /// Same, but a heartbeat ran at the wake first (phone unlocked then, so
    /// the gap was not resolved): the lock dated at the wake still ends
    /// distraction at last-alive.
    func testMissedLockAfterWakeTickStillUsesLastAlive() {
        let t = tracker(recoverAtInit: true)
        t.handleNixConnected(at: clock.now)
        clock.now += 10
        protectedData = true
        t.handleScreenUnlocked()
        clock.now += 10; t.tick()              // last-alive
        clock.now += 300
        t.tick()                               // wake: unlocked, gap unresolved
        clock.now += 0.2
        t.handleScreenLocked(at: clock.now - 0.1)
        XCTAssertEqual(t.distractionTime, 10, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 300.1, accuracy: 0.01)
    }

    /// A real lock well after the wake (app awake, ticking) is not a missed
    /// lock: the whole stretch is distraction.
    func testRealLockLongAfterWakeCountsFullDistraction() {
        let t = tracker(recoverAtInit: true)
        t.handleNixConnected(at: clock.now)
        clock.now += 10
        protectedData = true
        t.handleScreenUnlocked()
        clock.now += 10; t.tick()
        clock.now += 300
        t.tick()                               // wake: unlocked
        clock.now += 5; t.tick()
        clock.now += 5; t.tick()
        clock.now += 5
        protectedData = false
        t.handleScreenLocked(at: clock.now)
        XCTAssertEqual(t.distractionTime, 325, accuracy: 0.001)
        XCTAssertEqual(t.unknownTime, 0, accuracy: 0.001)
    }
}
