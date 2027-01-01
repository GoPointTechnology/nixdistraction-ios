//
//  NixMonitor.swift
//  NixHello
//
//  Host integration point: license key, GPTNixDistraction.shared(), and the
//  two delegate protocols (GPTConnectionDelegate, GPTExceptionDelegate). Set
//  GPTNixDistraction.permissionRequestMode = .manual before calling shared().
//

import Foundation
import SwiftUI
import CoreLocation
import GPTNixDistraction
import os.log

// MARK: - Event Logging

/// Host-app os_log (subsystem com.gopointtech.NixHello), separate from SDK logs
/// (subsystem com.gopointtech.GPTNixDistraction). Filter Console.app on either.
private let nixHelloLog = OSLog(subsystem: "com.gopointtech.NixHello", category: "Events")

/// Host-app log. Compiled out of Release. Do not use this for SDK logLevel.
func logEvent(_ message: String) {
    #if DEBUG
    os_log("%{public}@", log: nixHelloLog, type: .default, message)
    #endif
}

/// Host wrapper around the SDK singleton. @MainActor: touch @Published state
/// and this type only on the main thread. The SDK delegate methods below are
/// `nonisolated` and hop to main, so the conformances compile under Swift 6.
@MainActor
final class NixMonitor: NSObject, ObservableObject {
    
    // MARK: - Shared Instance
    
    /// Use one instance for AppDelegate (background relaunch) and the SwiftUI UI
    /// so delegates are not overwritten.
    static let shared = NixMonitor()
    
    // MARK: - Published Properties
    
    /// Mirrors GPTNixDistraction.btConnected after nixConnectionEvent(_:)
    @Published var isConnected: Bool = false
    
    /// Mirrors GPTNixDistraction.nixException after nixExceptionEvent(_:)
    @Published var currentException: ExceptionType = .none
    
    @Published var lastEvent: NixEvent?
    
    /// Derived from isLicenseValid / licenseInfo (see updateLicenseStatus())
    @Published var licenseInfo: LicenseInfo?
    @Published var licenseStatus: String = "Unknown"
    @Published var licenseStatusDetail: String = ""
    @Published var isLicenseValid: Bool = false
    
    /// In-SDK work-session metrics (`GPTNixDistraction.workSessions`).
    /// Fed automatically by the SDK from licensed exception/connection events
    /// and UIApplication lifecycle — do not also forward those events here.
    var sessionTracker: WorkSessionTracker {
        // shared() is safe after permissionRequestMode = .manual (AppDelegate).
        GPTNixDistraction.shared().workSessions
    }
    
    /// Strong reference for `WorkSessionDelegate` (the tracker holds `delegate` weakly).
    /// Demonstrates `workSessionDidEnd` as a host upload/logging hook.
    private let sessionUploadHook = SessionUploadHook()
    
    /// Host UI flag (ContentView vs PermissionExplanationView). Not an SDK API.
    @Published var hasCompletedPermissionFlow = false
    
    // MARK: - Internal Properties
    
    /// GPTNixDistraction.shared(), created in startMonitoring(). The permission
    /// screen uses this to call requestBluetoothPermission / requestLocationPermission.
    var distraction: GPTNixDistraction?
    
    private var isMonitoringStarted = false
    
    // MARK: - Initialization
    
    override init() {
        // Do not call GPTNixDistraction.shared() here. Create the singleton
        // in startMonitoring() after permissionRequestMode is .manual
        // (set in AppDelegate.didFinishLaunchingWithOptions).
        super.init()
        
        #if DEBUG
        logEvent("🚀 NixMonitor initialized - SDK access deferred until after splash")
        #endif
    }
    
    // MARK: - SDK Start
    
    /// Call once per process: shared(), licenseKey, logLevel, delegates.
    /// There is no start() API — monitoring begins when the instance is
    /// licensed and Bluetooth + location are authorized.
    /// Permissions are requested in PermissionExplanationView (and AppDelegate
    /// for already-granted relaunch), not here.
    func startMonitoring() {
        guard !isMonitoringStarted else { return }
        isMonitoringStarted = true
        
        // With permissionRequestMode == .manual, shared() does not prompt.
        self.distraction = GPTNixDistraction.shared()
        
        guard let distraction = self.distraction else { return }
        
        // Required: set licenseKey before detection will run. Load the token from
        // Info.plist (NIXLicenseKey), which is filled from gitignored Secrets.xcconfig.
        // Format: nixlic_v1.<payload>.<signature>
        // Request a key from sales@gopointtech.com — never commit a real key.
        let licenseKey = Bundle.main.object(forInfoDictionaryKey: "NIXLicenseKey") as? String
        distraction.licenseKey = licenseKey
        if licenseKey == nil || licenseKey?.isEmpty == true || licenseKey?.contains("REPLACE_WITH") == true {
            #if DEBUG
            logEvent("⚠️ No license key in Info.plist — copy Secrets.xcconfig.example to Secrets.xcconfig and set NIX_LICENSE_KEY")
            #endif
        }
        
        #if DEBUG
        // Debug only: .verbose can include location coordinates and identifiers.
        distraction.logLevel = .verbose
        #else
        // Release: warnings and errors only. Do not ship .verbose.
        distraction.logLevel = .warning
        #endif
        
        // Set both immediately after shared() so early events are not missed.
        // The SDK currently delivers callbacks on main; the delegate methods are
        // nonisolated and still hop to main, so they stay safe either way.
        distraction.connectionDelegate = self
        distraction.exceptionDelegate = self
        
        // Attach WorkSessionDelegate for completed-session upload/logging.
        // Keep sessionUploadHook strongly referenced (delegate is weak).
        let sessions = distraction.workSessions
        sessions.applyConfiguration(
            WorkSessionConfiguration(countForegroundUseAsDistraction: false)
        )
        sessions.delegate = sessionUploadHook
        // Stale orphans (>12h) close during WorkSessionTracker init — before the
        // delegate is set — so workSessionDidEnd never fires for them. The
        // summary lives only in lastSession; forward it now (deduped by id).
        if let pending = sessions.lastSession {
            sessionUploadHook.deliverIfNeeded(pending)
        }
        
        updateLicenseStatus()
        
        #if DEBUG
        logEvent("🚀 SDK initialized - ready for permission requests")
        #endif
    }
    
    /// Host UI flag only. Then snapshot btConnected and nixException so the
    /// UI has current SDK state without waiting for the next delegate call.
    func completePermissionFlow() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.hasCompletedPermissionFlow = true
            
            if let distraction = self.distraction {
                self.isConnected = distraction.btConnected
                // Touch workSessions so a kill-and-resume orphan is picked up if
                // btConnected was already true before delegates were set.
                _ = distraction.workSessions
                self.currentException = distraction.nixException
            }
            
            #if DEBUG
            logEvent("✅ Permission flow complete - showing main UI")
            #endif
        }
    }
    
    /// The SDK can emit `.locationServicesOff` shortly after a location
    /// authorization change that is not yet Always. If status(for: .location)
    /// is already `.authorized` (Always), drop that exception from the UI.
    func clearStaleLocationException() {
        if currentException == .locationServicesOff && GPTNixDistraction.status(for: .location) == .authorized {
            currentException = .none
        }
    }
    
    // MARK: - License Status
    
    private var lastLoggedLicenseSummary: String?
    
    func updateLicenseStatus() {
        guard let distraction = self.distraction else {
            licenseInfo = nil
            isLicenseValid = false
            licenseStatus = "Not Started"
            licenseStatusDetail = "SDK not initialized"
            return
        }
        
        let info = distraction.licenseInfo
        licenseInfo = info
        isLicenseValid = distraction.isLicenseValid
        
        let display = NixLicenseFailureDisplay.make(
            licenseInfo: info,
            isValid: isLicenseValid
        )
        licenseStatus = display.title
        licenseStatusDetail = display.detail
        
        let summary = "\(info.status.rawValue)|\(licenseStatus)|\(licenseStatusDetail)"
        if summary != lastLoggedLicenseSummary {
            lastLoggedLicenseSummary = summary
            logEvent("📄 License status: \(licenseStatus) — \(licenseStatusDetail)")
        }
    }
}


// MARK: - WorkSessionDelegate (host upload hook)

/// Example `WorkSessionDelegate`: log / upload `WorkSessionSummary` when a
/// session ends. Replace the body with your backend persistence. The SDK never
/// uploads — identity (employee, shift) stays in the host app.
@MainActor
final class SessionUploadHook: WorkSessionDelegate {
    /// Session ids already handed to the host upload/log path (dedupe stale flush).
    private var deliveredSessionIDs = Set<UUID>()

    func workSessionDidEnd(_ summary: WorkSessionSummary) {
        deliverIfNeeded(summary)
    }

    /// Forward a completed summary once (by id). Used for live `workSessionDidEnd`
    /// and for flushing `lastSession` after attach when stale recovery closed a
    /// session before this delegate existed.
    func deliverIfNeeded(_ summary: WorkSessionSummary) {
        guard deliveredSessionIDs.insert(summary.id).inserted else { return }
        // Host hook: persist or upload WorkSessionSummary to your backend.
        logEvent(
            "📤 workSessionDidEnd id=\(summary.id) duration=\(Int(summary.duration))s " +
            "pickups=\(summary.pickups) distraction=\(Int(summary.distractionTime))s " +
            "reason=\(summary.endReason.rawValue) schema=\(summary.schemaVersion)"
        )
        // Example (your app):
        // Task { await MyBackend.upload(summary) }
    }
}

// MARK: - License Failure Display

/// Maps typed `LicenseInfo` to short UI copy. Host-app helper, not an SDK type.
enum NixLicenseFailureDisplay {
    struct Copy {
        let title: String
        let detail: String
    }
    
    static let gracePeriodSeconds: TimeInterval = 7 * 24 * 60 * 60
    
    static func make(licenseInfo: LicenseInfo, isValid: Bool) -> Copy {
        return make(
            status: licenseInfo.status,
            expiryDate: licenseInfo.expiryDate,
            invalidReason: licenseInfo.invalidReason
        )
    }
    
    static func make(
        status: LicenseStatus,
        expiryDate: Date?,
        invalidReason: String?,
        timeZone: TimeZone = .current,
        locale: Locale = .current
    ) -> Copy {
        switch status {
        case .valid:
            return Copy(title: "Valid", detail: "Detection enabled")
        case .grace:
            let title: String
            if let expiry = expiryDate {
                let graceEnd = expiry.addingTimeInterval(gracePeriodSeconds)
                let formatter = DateFormatter()
                formatter.dateFormat = "MMM d, h:mm a zzz"
                formatter.timeZone = timeZone
                formatter.locale = locale
                title = "Licensed (grace period, ends \(formatter.string(from: graceEnd)))"
            } else {
                title = "Licensed (grace period)"
            }
            return Copy(
                title: title,
                detail: "Detection continues until then. Renew and install a new license key before the grace period ends."
            )
        case .expired:
            return Copy(
                title: "Expired",
                detail: "License expired — detection disabled. Renew your license and rebuild the app."
            )
        case .missing:
            return Copy(
                title: "Missing",
                detail: invalidReason ?? "No license key provided"
            )
        case .invalid:
            return mapInvalidReason(invalidReason)
        @unknown default:
            return mapInvalidReason(invalidReason)
        }
    }
    
    private static func mapInvalidReason(_ reason: String?) -> Copy {
        let raw = reason ?? ""
        let lower = raw.lowercased()
        
        if isMalformed(lower) {
            return Copy(
                title: "Malformed",
                detail: raw.isEmpty ? "The license key is not in a recognized format" : raw
            )
        }
        if lower.contains("bundle id") {
            return Copy(
                title: "Bundle ID mismatch",
                detail: raw.isEmpty ? "This license is not for this app's bundle ID" : raw
            )
        }
        if lower.contains("unknown signing key") || lower.contains("unknown key") {
            return Copy(
                title: "Unknown key ID",
                detail: raw.isEmpty ? "The license was signed with an unknown key" : raw
            )
        }
        if lower.contains("invalid signature") {
            return Copy(
                title: "Bad signature",
                detail: raw.isEmpty ? "The license signature is invalid" : raw
            )
        }
        if raw.isEmpty {
            return Copy(title: "Invalid", detail: "Detection disabled — set a valid license key")
        }
        return Copy(title: "Invalid", detail: raw)
    }
    
    private static func isMalformed(_ lower: String) -> Bool {
        lower.contains("invalid token format")
            || lower.contains("failed to decode")
            || lower.contains("failed to parse")
            || lower.contains("unsupported format version")
    }
    
    private static let expiryFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}

// MARK: - GPTConnectionDelegate

extension NixMonitor: GPTConnectionDelegate {
    /// Beacon connect/disconnect. The SDK currently calls this on main; it is
    /// `nonisolated` and hops to main so it compiles under Swift 6 and stays safe either way.
    /// The SDK also sends nixExceptionEvent(.nixConnected / .nixDisconnected);
    /// this example uses this callback for UI and to resume a saved session
    /// after a kill, and the exception callback for session start/end. Region exit is a no-op in the SDK — use disconnect
    /// (or your own policy), not region exit, to end a work session.
    nonisolated func nixConnectionEvent(_ connected: Bool) {
        DispatchQueue.main.async {
            self.isConnected = connected
            
            let message = connected ? "NIX beacon connected" : "NIX beacon disconnected"
            let icon = connected ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash"
            self.lastEvent = NixEvent(
                type: .connection,
                message: message,
                icon: icon
            )
            
            logEvent("🔵 Connection: \(connected ? "CONNECTED" : "DISCONNECTED")")
            // Session resume on kill-and-reconnect is handled inside the SDK
            // (`workSessions`); do not feed a second host-side tracker.
        }
    }
}

// MARK: - GPTExceptionDelegate

extension NixMonitor: GPTExceptionDelegate {
    /// Bluetooth/location/screen/connection exceptions, with the time each one
    /// happened. The SDK calls this instead of nixExceptionEvent(_:) because it
    /// is implemented. Delivered on main today; `nonisolated` + hop to main
    /// keeps it Swift 6 safe either way. Use `date` for session start/end: a
    /// disconnect reported on a later wake (or after a relaunch) is dated at
    /// the loss. Handle every ExceptionType case and `@unknown default`.
    nonisolated func nixExceptionEvent(_ exception: ExceptionType, occurredAt date: Date) {
        DispatchQueue.main.async {
            self.handleException(exception, at: date)
        }
    }
    
    /// Required by the protocol. Only SDKs without the dated callback call it;
    /// the event is then dated on arrival.
    nonisolated func nixExceptionEvent(_ exception: ExceptionType) {
        let date = Date()
        DispatchQueue.main.async {
            self.handleException(exception, at: date)
        }
    }
    
    private func handleException(_ exception: ExceptionType, at date: Date) {
        // `.locationServicesOff` can arrive a few seconds after a location
        // authorization change that was not Always yet. If status(for:)
        // is already `.authorized` (Always), the event is stale — do not show it.
        if exception == .locationServicesOff && GPTNixDistraction.status(for: .location) == .authorized {
            logEvent("⚠️ Ignored stale LOCATION_SERVICES_OFF (location is now Always)")
            return
        }
        
        currentException = exception
        
        if exception != .none {
            self.lastEvent = NixEvent(
                type: .exception,
                message: exception.eventMessage,
                icon: exception.iconName
            )
        }
        
        let exceptionName: String
        switch exception {
        case .bluetoothOff:
            exceptionName = "BLUETOOTH_OFF"
        case .nixPaused:
            exceptionName = "NIX_PAUSED"
        case .nixConnected:
            exceptionName = "NIX_CONNECTED"
        case .nixDisconnected:
            exceptionName = "NIX_DISCONNECTED"
        case .locationServicesOff:
            exceptionName = "LOCATION_SERVICES_OFF"
        case .screenLocked:
            exceptionName = "SCREEN_LOCKED"
        case .screenUnLocked:
            exceptionName = "SCREEN_UNLOCKED"
        case .none:
            exceptionName = "NONE"
        @unknown default:
            exceptionName = "UNKNOWN"
        }
        let age = Date().timeIntervalSince(date)
        logEvent(age >= 1 ? "⚠️ Exception: \(exceptionName) (occurred \(Int(age))s ago)" : "⚠️ Exception: \(exceptionName)")
        // Work sessions / pickups / in-app vs distraction are computed in-SDK
        // (`workSessions`). Raw events remain available for custom host logic.
    }
}

// MARK: - NixEvent Model

/// Host-app UI model for the last event banner. Not an SDK type.
struct NixEvent: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let type: EventType
    let message: String
    let icon: String
    
    enum EventType {
        case connection
        case exception
        case location
        case info
    }
    
    var color: Color {
        switch type {
        case .connection:
            return Color("NixCyan")
        case .exception:
            return .orange
        case .location:
            return .blue
        case .info:
            return .gray
        }
    }
}

// MARK: - ExceptionType Extensions

extension ExceptionType {
    /// Host-app display name for ExceptionType (SDK provides the enum only)
    var displayName: String {
        switch self {
        case .bluetoothOff:
            return "Bluetooth Off"
        case .nixPaused:
            return "Monitoring Paused"
        case .nixConnected:
            return "Connected"
        case .nixDisconnected:
            return "Disconnected"
        case .locationServicesOff:
            return "Location Services Off"
        case .screenLocked:
            return "Screen Locked"
        case .screenUnLocked:
            return "Screen Unlocked"
        case .none:
            return "Ready"
        @unknown default:
            return "Unknown State"
        }
    }
    
    var eventMessage: String {
        switch self {
        case .bluetoothOff:
            return "Bluetooth was turned off"
        case .nixPaused:
            return "Monitoring paused by system"
        case .nixConnected:
            return "NIX beacon connected"
        case .nixDisconnected:
            return "NIX beacon disconnected"
        case .locationServicesOff:
            return "Location services disabled"
        case .screenLocked:
            return "Device screen locked"
        case .screenUnLocked:
            return "Device screen unlocked"
        case .none:
            return "No exception"
        @unknown default:
            return "Unknown exception occurred"
        }
    }
    
    var iconName: String {
        switch self {
        case .bluetoothOff:
            return "exclamationmark.triangle.fill"
        case .nixPaused:
            return "pause.circle.fill"
        case .nixConnected:
            return "checkmark.circle.fill"
        case .nixDisconnected:
            return "xmark.circle.fill"
        case .locationServicesOff:
            return "exclamationmark.triangle.fill"
        case .screenLocked:
            return "lock.fill"
        case .screenUnLocked:
            return "lock.open.fill"
        case .none:
            return "checkmark.circle"
        @unknown default:
            return "questionmark.circle.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .nixConnected:
            return Color("NixCyan")
        case .bluetoothOff, .locationServicesOff:
            return .orange
        case .nixDisconnected:
            return .red
        case .screenLocked:
            return .blue
        case .screenUnLocked:
            return Color("NixCyan")
        case .nixPaused:
            return .yellow
        case .none:
            return .gray
        @unknown default:
            return .gray
        }
    }
}
