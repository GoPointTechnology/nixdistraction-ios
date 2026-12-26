//
//  NixHelloApp.swift
//  NixHello
//
//  Example host App entry. `@UIApplicationDelegateAdaptor` connects
//  AppDelegate, which sets up the SDK at launch, including background
//  launches when the app is not running.
//

import SwiftUI
import GPTNixDistraction

@main
struct NixHelloApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    // Same instance as AppDelegate so delegates assigned on a background
    // launch are not replaced by a second NixMonitor.
    @ObservedObject private var monitor = NixMonitor.shared
    
    @State private var showingSplash = true
    
    /// Gates the permission screen until the splash fade finishes. SDK start
    /// itself is not tied to this flag: AppDelegate starts it immediately
    /// when permissions are already granted.
    @State private var splashFinished = false
    
    @Environment(\.scenePhase) private var scenePhase
    
    // MARK: - Splash Timing
    
    private let splashDisplayDuration: TimeInterval = 2.5
    
    private let splashFadeDuration: TimeInterval = 0.4
    
    var body: some Scene {
        WindowGroup {
            ZStack {
                if monitor.hasCompletedPermissionFlow {
                    ContentView(splashFinished: $splashFinished)
                        .environmentObject(monitor)
                } else if splashFinished {
                    // First-run (or not-yet-authorized) path. The SDK singleton
                    // is created only after the user taps a permission button
                    // (startMonitoring → shared()). Continue still calls
                    // requestBluetoothPermission / requestLocationPermission
                    // for already-authorized permissions so setup runs without
                    // a prompt — including location `.whenInUse`, which cannot
                    // be upgraded to Always by calling the request API again
                    // (send the user to Settings).
                    PermissionExplanationView {
                        if monitor.distraction == nil {
                            monitor.startMonitoring()
                        }
                        
                        guard let distraction = monitor.distraction else {
                            monitor.completePermissionFlow()
                            return
                        }
                        
                        let bluetoothStatus = GPTNixDistraction.status(for: .bluetooth)
                        let locationStatus = GPTNixDistraction.status(for: .location)
                        
                        if bluetoothStatus == .authorized {
                            distraction.requestBluetoothPermission { _ in }
                        }
                        
                        if locationStatus == .authorized || locationStatus == .whenInUse {
                            distraction.requestLocationPermission { _ in }
                        }
                        
                        monitor.completePermissionFlow()
                    }
                    .environmentObject(monitor)
                    .transition(.opacity)
                }
                
                if showingSplash {
                    SplashView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + splashDisplayDuration) {
                    withAnimation(.easeOut(duration: splashFadeDuration)) {
                        showingSplash = false
                    }
                    // AppDelegate already set hasCompletedPermissionFlow
                    // synchronously when permissions were already granted, so
                    // this only controls the splash fade, not SDK start.
                    DispatchQueue.main.asyncAfter(deadline: .now() + splashFadeDuration) {
                        splashFinished = true
                    }
                }
            }
        }
        .onChange(of: scenePhase) { newPhase in
            // Host session logic, not an SDK API. The SDK does not track
            // in-app vs distraction time; forward scene changes yourself.
            switch newPhase {
            case .active:
                monitor.sessionTracker.handleAppForeground()
            case .background:
                monitor.sessionTracker.handleAppBackground()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }
}
