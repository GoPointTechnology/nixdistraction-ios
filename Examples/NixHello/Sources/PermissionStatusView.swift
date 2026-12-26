//
//  PermissionStatusView.swift
//  NixHello
//
//  Post-setup status of GPTNixDistraction.status(for: .bluetooth / .location).
//  `.denied`, `.restricted`, and location `.whenInUse` cannot be re-prompted;
//  deep-link to Settings with UIApplication.openSettingsURLString.
//  Background monitoring needs Location `.authorized` (Always).
//

import SwiftUI
import GPTNixDistraction

struct PermissionStatusView: View {
    @EnvironmentObject var monitor: NixMonitor
    @Environment(\.colorScheme) private var colorScheme
    
    @State private var bluetoothStatus: PermissionStatus = .notDetermined
    @State private var locationStatus: PermissionStatus = .notDetermined
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                statusChip(icon: "antenna.radiowaves.left.and.right", title: "Bluetooth", status: bluetoothStatus)
                statusChip(icon: "location.fill", title: "Location", status: locationStatus)
            }
            
            if let message = actionMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.orange)
                    
                    Text(message)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    
                    Spacer(minLength: 4)
                    
                    Button(action: openSettings) {
                        HStack(spacing: 4) {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Settings")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Color.orange)
                        .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemBackground))
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.3) : Color.black.opacity(0.06),
                    radius: colorScheme == .dark ? 6 : 8,
                    x: 0,
                    y: colorScheme == .dark ? 2 : 3
                )
        )
        // Re-read status(for:) on appear and when returning from Settings.
        // Checking status never prompts.
        .refreshOnForeground(isSettled: allAuthorized) {
            updatePermissionStatus()
        }
    }
    
    // MARK: - Components
    
    private func statusChip(icon: String, title: String, status: PermissionStatus) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Image(systemName: statusIcon(status))
                .font(.system(size: 14))
        }
        .foregroundColor(statusColor(status))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(statusColor(status).opacity(0.14))
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(statusText(status))")
    }
    
    // MARK: - Helpers
    
    private var allAuthorized: Bool {
        bluetoothStatus == .authorized && locationStatus == .authorized
    }
    
    private var actionMessage: String? {
        var issues: [String] = []
        if bluetoothStatus == .denied || bluetoothStatus == .restricted {
            issues.append("Bluetooth is off")
        }
        if locationStatus == .denied || locationStatus == .restricted {
            issues.append("Location is off")
        } else if locationStatus == .whenInUse {
            issues.append("Location needs \"Always\"")
        }
        return issues.isEmpty ? nil : issues.joined(separator: " · ") + " in Settings"
    }
    
    private func statusText(_ status: PermissionStatus) -> String {
        switch status {
        case .notDetermined:
            return "Not requested"
        case .denied:
            return "Denied - tap Settings to enable"
        case .authorized:
            return "Authorized"
        case .restricted:
            return "Restricted by system"
        case .whenInUse:
            return "While Using - upgrade to Always"
        case .provisional:
            return "Limited access"
        @unknown default:
            return "Unknown"
        }
    }
    
    private func statusIcon(_ status: PermissionStatus) -> String {
        switch status {
        case .authorized:
            return "checkmark.circle.fill"
        case .denied, .restricted:
            return "xmark.circle.fill"
        case .whenInUse, .provisional:
            return "exclamationmark.circle.fill"
        case .notDetermined:
            return "questionmark.circle.fill"
        @unknown default:
            return "questionmark.circle"
        }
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
            return .gray
        @unknown default:
            return .gray
        }
    }
    
    private func updatePermissionStatus() {
        let newBluetooth = GPTNixDistraction.status(for: .bluetooth)
        let newLocation = GPTNixDistraction.status(for: .location)
        
        if newBluetooth != bluetoothStatus || newLocation != locationStatus {
            bluetoothStatus = newBluetooth
            locationStatus = newLocation
            logEvent("📋 Permission status updated - BT: \(statusText(bluetoothStatus)), Location: \(statusText(locationStatus))")
        }
        
        // If Settings just granted Always, drop a stale `.locationServicesOff`.
        monitor.clearStaleLocationException()
    }
    
    private func openSettings() {
        if let settingsUrl = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(settingsUrl)
        }
    }
}

// MARK: - Refresh on foreground

/// Re-runs `refresh` on appear and when the app becomes active.
/// After Settings, status(for:) can briefly return the previous value, so this
/// re-checks at 0.5s and 1.5s, and every 1s until `isSettled`. status(for:)
/// never prompts.
struct RefreshOnForeground: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var ticker = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()
    
    let isSettled: Bool
    let refresh: () -> Void
    
    func body(content: Content) -> some View {
        content
            .onAppear { refresh() }
            .onChange(of: scenePhase) { newPhase in
                if newPhase == .active { refreshSoonAndLater() }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                refreshSoonAndLater()
            }
            .onReceive(ticker) { _ in
                if !isSettled { refresh() }
            }
    }
    
    private func refreshSoonAndLater() {
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { refresh() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { refresh() }
    }
}

extension View {
    func refreshOnForeground(isSettled: Bool, refresh: @escaping () -> Void) -> some View {
        modifier(RefreshOnForeground(isSettled: isSettled, refresh: refresh))
    }
}

// MARK: - Preview

struct PermissionStatusView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            PermissionStatusView()
                .environmentObject(NixMonitor())
                .preferredColorScheme(.light)
                .padding()
                .previewDisplayName("Light Mode")
            
            PermissionStatusView()
                .environmentObject(NixMonitor())
                .preferredColorScheme(.dark)
                .padding()
                .previewDisplayName("Dark Mode")
        }
    }
}
