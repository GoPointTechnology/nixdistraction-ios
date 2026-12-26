//
//  PermissionExplanationView.swift
//  NixHello
//
//  Manual-mode permission UI (`permissionRequestMode == .manual`).
//  If location is `.whenInUse`, iOS will not show an Always upgrade from
//  the request API — send the user to Settings. Denied / restricted also
//  cannot be re-prompted — open Settings.
//
//  Required Info.plist keys: NSBluetoothAlwaysUsageDescription,
//  NSLocationWhenInUseUsageDescription, NSLocationAlwaysAndWhenInUseUsageDescription.
//  Background region monitoring needs Location Always (PermissionStatus.authorized)
//  plus UIBackgroundModes: location and bluetooth-central.
//

import SwiftUI
import GPTNixDistraction

struct PermissionExplanationView: View {
    @EnvironmentObject var monitor: NixMonitor
    @Environment(\.colorScheme) private var colorScheme
    
    @State private var bluetoothStatus: PermissionStatus = .notDetermined
    @State private var locationStatus: PermissionStatus = .notDetermined
    @State private var isRequestingBluetooth = false
    @State private var isRequestingLocation = false
    
    var onContinue: () -> Void
    
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(.systemBackground),
                    Color(.secondarySystemBackground)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 0) {
                    Spacer()
                        .frame(height: 40)
                    
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 64))
                        .foregroundColor(Color("NixCyan"))
                        .padding(.bottom, 24)
                    
                    Text("Setup Permissions")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 12)
                    
                    Text("Grant each permission to enable workplace monitoring")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.bottom, 36)
                    
                    VStack(spacing: 16) {
                        permissionStepCard(
                            stepNumber: 1,
                            icon: "antenna.radiowaves.left.and.right",
                            title: "Bluetooth",
                            description: "Detects your workplace beacon",
                            status: bluetoothStatus,
                            isRequesting: isRequestingBluetooth,
                            onRequest: requestBluetoothPermission
                        )
                        
                        permissionStepCard(
                            stepNumber: 2,
                            icon: "location.fill",
                            title: "Location (Always)",
                            description: "Monitors workplace regions in the background",
                            status: locationStatus,
                            isRequesting: isRequestingLocation,
                            onRequest: requestLocationPermission
                        )
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
                    
                    Button(action: {
                        onContinue()
                    }) {
                        HStack {
                            Text(canContinue ? "Continue" : "Complete Setup Above")
                                .font(.system(size: 17, weight: .semibold))
                            if canContinue {
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(canContinue ? Color("NixCyan") : Color.gray)
                        .cornerRadius(12)
                    }
                    .disabled(!canContinue)
                    .padding(.horizontal, 24)
                    
                    Spacer()
                        .frame(height: 40)
                }
            }
        }
        // Re-read status(for:) on appear and when returning from Settings.
        // Checking status never prompts. Status can lag briefly after Settings.
        .refreshOnForeground(isSettled: bluetoothStatus == .authorized && locationStatus == .authorized) {
            updatePermissionStatus()
        }
    }
    
    // MARK: - Components
    
    private func permissionStepCard(
        stepNumber: Int,
        icon: String,
        title: String,
        description: String,
        status: PermissionStatus,
        isRequesting: Bool,
        onRequest: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Text("\(stepNumber)")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 32, height: 32)
                    .background(
                        Circle()
                            .fill(statusColor(status))
                    )
                
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundColor(Color("NixCyan"))
                
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.primary)
                
                Spacer()
                
                if status == .authorized {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundColor(.green)
                }
            }
            
            Text(description)
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            
            if status == .authorized {
                HStack {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Permission Granted")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundColor(.green)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Color.green.opacity(0.1))
                .cornerRadius(10)
                
            } else if status == .whenInUse {
                // `.whenInUse` cannot be upgraded via requestLocationPermission.
                // User must choose Always in Settings.
                VStack(spacing: 8) {
                    Text("\"Always\" permission needed for background monitoring")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    Button(action: openSettings) {
                        HStack {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Open Settings")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.orange)
                        .cornerRadius(10)
                    }
                }
                
            } else if status == .denied || status == .restricted {
                // Cannot re-prompt; open Settings (UIApplication.openSettingsURLString).
                VStack(spacing: 8) {
                    Text(status == .denied ? "Permission denied - enable in Settings" : "Permission restricted by system")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    Button(action: openSettings) {
                        HStack {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Open Settings")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Color.red)
                        .cornerRadius(10)
                    }
                }
                
            } else {
                // `.notDetermined` only — this is the one state that may prompt.
                Button(action: onRequest) {
                    HStack {
                        if isRequesting {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(0.9)
                        } else {
                            Text("Allow \(title)")
                                .font(.system(size: 16, weight: .semibold))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(Color("NixCyan"))
                    .cornerRadius(10)
                }
                .disabled(isRequesting)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemBackground))
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.3) : Color.black.opacity(0.08),
                    radius: colorScheme == .dark ? 8 : 12,
                    x: 0,
                    y: colorScheme == .dark ? 3 : 4
                )
        )
    }
    
    // MARK: - Helpers
    
    private var canContinue: Bool {
        // This example allows Continue once both statuses are no longer
        // `.notDetermined`, even if denied or `.whenInUse`. A production host
        // should typically require Bluetooth `.authorized` and Location
        // `.authorized` (Always) before starting background monitoring.
        let bluetoothHandled = bluetoothStatus != .notDetermined
        let locationHandled = locationStatus != .notDetermined
        return bluetoothHandled && locationHandled
    }
    
    private func statusColor(_ status: PermissionStatus) -> Color {
        switch status {
        case .authorized:
            return .green
        case .denied, .restricted:
            return .red
        case .whenInUse, .provisional:
            return .orange
        case .notDetermined:
            return Color("NixCyan")
        @unknown default:
            return .gray
        }
    }
    
    // Host-app permission pattern (`permissionRequestMode` must already be .manual):
    // 1. If the SDK is not created yet, call NixMonitor.startMonitoring() first
    //    (shared(), licenseKey, delegates).
    // 2. GPTNixDistraction.status(for: .bluetooth / .location) — never prompts.
    // 3. Call requestBluetoothPermission / requestLocationPermission only for
    //    what's still `.notDetermined`.
    // 4. Handle each completion independently. The SDK delivers them on the
    //    main queue.
    // requestAllPermissions() is not used here: a host app may already hold
    // one permission, so this example requests only what's missing.
    private func updatePermissionStatus() {
        // status(for:) never presents a system prompt.
        let newBluetooth = GPTNixDistraction.status(for: .bluetooth)
        let newLocation = GPTNixDistraction.status(for: .location)
        guard newBluetooth != bluetoothStatus || newLocation != locationStatus else { return }
        
        bluetoothStatus = newBluetooth
        locationStatus = newLocation
        
        logEvent("📋 Permission status checked - BT: \(bluetoothStatus.rawValue), Location: \(locationStatus.rawValue)")
    }
    
    // MARK: - Permission Requests
    
    private func requestBluetoothPermission() {
        // Only call requestBluetoothPermission while `.notDetermined`.
        guard bluetoothStatus == .notDetermined else {
            return
        }
        
        // First request in this process: startMonitoring() → shared(), licenseKey,
        // delegates. permissionRequestMode must already be .manual.
        if monitor.distraction == nil {
            logEvent("🔧 Initializing SDK for permission request...")
            monitor.startMonitoring()
        }
        
        guard let distraction = monitor.distraction else {
            logEvent("❌ Failed to initialize SDK")
            return
        }
        
        isRequestingBluetooth = true
        logEvent("📲 Requesting Bluetooth permission...")
        
        // SDK calls this completion on the main queue. Shows NSBluetoothAlwaysUsageDescription.
        distraction.requestBluetoothPermission { [self] status in
            DispatchQueue.main.async {
                self.isRequestingBluetooth = false
                self.bluetoothStatus = status
                logEvent("📲 Bluetooth permission response: \(status.rawValue)")
            }
        }
    }
    
    private func requestLocationPermission() {
        // Only call requestLocationPermission while `.notDetermined`.
        // iOS typically prompts When In Use first; Always is a later choice
        // or a Settings change. This example does not request Motion
        // (requestMotionPermission) because standard SDK builds do not use it.
        guard locationStatus == .notDetermined else {
            return
        }
        
        if monitor.distraction == nil {
            logEvent("🔧 Initializing SDK for permission request...")
            monitor.startMonitoring()
        }
        
        guard let distraction = monitor.distraction else {
            logEvent("❌ Failed to initialize SDK")
            return
        }
        
        isRequestingLocation = true
        logEvent("📍 Requesting Location permission...")
        
        // SDK calls this completion on the main queue. Uses
        // NSLocationWhenInUseUsageDescription / NSLocationAlwaysAndWhenInUseUsageDescription.
        distraction.requestLocationPermission { [self] status in
            DispatchQueue.main.async {
                self.isRequestingLocation = false
                self.locationStatus = status
                logEvent("📍 Location permission response: \(status.rawValue)")
            }
        }
    }
    
    private func openSettings() {
        if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(settingsUrl)
        }
    }
}

// MARK: - Preview

struct PermissionExplanationView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            PermissionExplanationView(onContinue: {})
                .environmentObject(NixMonitor())
                .preferredColorScheme(.light)
                .previewDisplayName("Light Mode")
            
            PermissionExplanationView(onContinue: {})
                .environmentObject(NixMonitor())
                .preferredColorScheme(.dark)
                .previewDisplayName("Dark Mode")
        }
    }
}
