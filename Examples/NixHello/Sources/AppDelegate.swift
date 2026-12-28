//
//  AppDelegate.swift
//  NixHello
//
//  Host setup that runs on every launch, including background launches
//  when the app is not running: sets `permissionRequestMode`, then starts
//  the SDK if Bluetooth and location are already granted. In a SwiftUI app,
//  connect it with `@UIApplicationDelegateAdaptor` (see NixHelloApp).
//

import UIKit
import GPTNixDistraction

@MainActor
class AppDelegate: NSObject, UIApplicationDelegate {
    
    private var monitor: NixMonitor { NixMonitor.shared }
    
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        
        // Orphan recovery: after startMonitoring() below, touch workSessions
        // so a kill-and-resume session is synced (dated NIX_DISCONNECTED or
        // last-alive fallback). See docs/quick-start.md § workSessions.
        
        #if DEBUG
        // `.location` = region/geofence wake. `.bluetoothCentrals` = Core Bluetooth
        // state restoration (does not relaunch a user-terminated app).
        if let options = launchOptions {
            var launchReasons: [String] = []
            if options[.location] != nil {
                launchReasons.append("location event")
            }
            if options[.bluetoothCentrals] != nil {
                launchReasons.append("Bluetooth restoration")
            }
            if options[.remoteNotification] != nil {
                launchReasons.append("remote notification")
            }
            if !launchReasons.isEmpty {
                logEvent("🚀 App launched for: \(launchReasons.joined(separator: ", "))")
            } else {
                logEvent("🚀 App launched normally")
            }
        } else {
            logEvent("🚀 App launched normally")
        }
        #endif
        
        // Set `.manual` here, before NixMonitor.startMonitoring() creates
        // GPTNixDistraction.shared(). didFinishLaunching runs on every launch,
        // including a background beacon or region relaunch. This is the one
        // place to set it (UIKit AppDelegate, or SwiftUI via
        // `@UIApplicationDelegateAdaptor`). The default `.automatic` can
        // present Bluetooth/location system prompts as soon as the singleton
        // is created; with no UI on a background relaunch, this example only
        // calls the request APIs when status is already decided, or later
        // from the permission screen.
        GPTNixDistraction.permissionRequestMode = .manual
        
        // status(for:) never presents a system prompt.
        // Location: `.authorized` = Always (required for background region
        // monitoring); `.whenInUse` = While Using (foreground only).
        let bluetoothStatus = GPTNixDistraction.status(for: .bluetooth)
        let locationStatus = GPTNixDistraction.status(for: .location)
        
        let bluetoothGranted = bluetoothStatus == .authorized
        let locationGranted = locationStatus == .authorized || locationStatus == .whenInUse
        
        // Do not call requestBluetoothPermission / requestLocationPermission
        // while status is `.notDetermined` during a background launch — that
        // would show a system prompt with no visible UI. If either permission
        // is still undecided or denied, leave SDK start to the permission screen.
        if bluetoothGranted && locationGranted {
            #if DEBUG
            logEvent("✅ Permissions granted at launch - initializing SDK for background support")
            #endif
            
            // shared(), licenseKey, and the three delegates. There is no separate
            // start() API: once licensed and authorized, the SDK begins monitoring.
            monitor.startMonitoring()
            
            guard let distraction = monitor.distraction else {
                #if DEBUG
                logEvent("❌ Failed to initialize SDK")
                #endif
                return true
            }
            
            // Touch workSessions early so kill-and-resume orphans are recovered
            // when the NIX is already connected (matches public iOS docs).
            _ = distraction.workSessions
            
            // Already authorized: these calls do not prompt. They complete the
            // SDK's Bluetooth and location-manager setup so region monitoring
            // can start on this background launch.
            if bluetoothGranted {
                distraction.requestBluetoothPermission { status in
                    #if DEBUG
                    logEvent("🔧 Background Bluetooth setup: \(status.rawValue)")
                    #endif
                }
            }
            
            if locationGranted {
                distraction.requestLocationPermission { status in
                    #if DEBUG
                    logEvent("🔧 Background Location setup: \(status.rawValue)")
                    #endif
                }
            }
            
            // Host UI flag only (permission screen vs main UI). Not an SDK API.
            monitor.completePermissionFlow()
            
        } else {
            #if DEBUG
            logEvent("⏸️ Permissions not granted (BT: \(bluetoothStatus.rawValue), Location: \(locationStatus.rawValue)) - deferring SDK init to UI")
            #endif
        }
        
        return true
    }
}
