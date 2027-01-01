//
//  NixHelloSDKTests.swift
//  NixHelloTests
//
//  Public-API smoke tests for GPTNixDistraction (status(for:),
//  permissionRequestMode, request* method selectors, licenseInfo, canDetect(),
//  workSessions configuration / summary types).
//  These run against the SDK, not a device/UI test of NixHello. They must not
//  call requestBluetoothPermission / requestLocationPermission — that would
//  present system prompts.
//

import XCTest
import GPTNixDistraction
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
    
    // MARK: - workSessions public API smoke
    
    @MainActor
    func testWorkSessionsConfigurationAndSummaryTypes() {
        GPTNixDistraction.permissionRequestMode = .manual
        let sdk = GPTNixDistraction.shared()
        let sessions = sdk.workSessions
        
        let config = WorkSessionConfiguration(
            countForegroundUseAsDistraction: false,
            persistInProgressSession: true
        )
        XCTAssertFalse(config.countForegroundUseAsDistraction)
        XCTAssertTrue(config.persistInProgressSession)
        sessions.applyConfiguration(config)
        
        // Read-only live metrics are accessible without feeding events.
        let _ = sessions.isOnSite
        let _ = sessions.currentPickups
        let _ = sessions.liveInAppTime
        let _ = sessions.liveDistractionTime
        let _ = sessions.liveUnknownTime
        let _ = sessions.lastSession
        
        let summary = WorkSessionSummary(
            id: UUID(),
            startTime: Date(),
            endTime: Date(),
            duration: 0,
            pickups: 0,
            inAppTime: 0,
            distractionTime: 0,
            longestDistractionStretch: 0,
            countsForegroundAsDistraction: false,
            unknownTime: 0,
            endReason: .beaconDisconnected
        )
        XCTAssertEqual(summary.schemaVersion, WorkSessionSummary.currentSchemaVersion)
        XCTAssertEqual(WorkSessionEndReason.recoveredAfterTermination.rawValue, "recovered_after_termination")
        XCTAssertEqual(WorkSessionEndReason.manual.rawValue, "manual")
    }

    // MARK: - NixHello License Display Mapping
    
    func testLicenseDisplayValid() {
        let copy = NixLicenseFailureDisplay.make(
            status: .valid,
            expiryDate: Date(timeIntervalSince1970: 1_800_000_000),
            invalidReason: nil
        )
        XCTAssertEqual(copy.title, "Valid")
        XCTAssertEqual(copy.detail, "Detection enabled")
    }
    
    func testLicenseDisplayGraceWithExpiryDate() {
        // Sun Dec 27, 2026 10:08:24 AM EST -> grace ends Sun Jan 3, 2027 10:08:24 AM EST
        let expiry = Date(timeIntervalSince1970: 1_798_384_104)
        let eastern = TimeZone(identifier: "America/New_York")!
        let copy = NixLicenseFailureDisplay.make(
            status: .grace,
            expiryDate: expiry,
            invalidReason: nil,
            timeZone: eastern,
            locale: Locale(identifier: "en_US_POSIX")
        )
        XCTAssertEqual(copy.title, "Licensed (grace period, ends Jan 3, 10:08 AM EST)")
        XCTAssertEqual(
            copy.detail,
            "Detection continues until then. Renew and install a new license key before the grace period ends."
        )
    }
    
    func testLicenseDisplayGraceWithoutExpiryDate() {
        let copy = NixLicenseFailureDisplay.make(
            status: .grace,
            expiryDate: nil,
            invalidReason: nil
        )
        XCTAssertEqual(copy.title, "Licensed (grace period)")
        XCTAssertEqual(
            copy.detail,
            "Detection continues until then. Renew and install a new license key before the grace period ends."
        )
    }
    
    func testLicenseDisplayExpired() {
        let copy = NixLicenseFailureDisplay.make(
            status: .expired,
            expiryDate: Date(timeIntervalSince1970: 1_798_384_104),
            invalidReason: "License expired"
        )
        XCTAssertEqual(copy.title, "Expired")
        XCTAssertEqual(
            copy.detail,
            "License expired — detection disabled. Renew your license and rebuild the app."
        )
    }
}
