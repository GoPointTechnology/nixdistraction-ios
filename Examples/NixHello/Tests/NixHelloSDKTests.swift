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

// WorkSessionTracker state-machine tests live in
// Tests/GPTNixDistractionTests/WorkSessionTrackerTests.swift (package target).
