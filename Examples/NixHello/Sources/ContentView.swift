//
//  ContentView.swift
//  NixHello
//
//  Example UI bound to NixMonitor's published SDK state (btConnected,
//  nixException, location, licenseInfo). Not required for integration;
//  replace with your own UI. WorkSessionCard displays in-SDK
//  `workSessions` metrics (upload/identity remain host concerns).
//

import SwiftUI
import CoreLocation
import MapKit
import GPTNixDistraction

struct ContentView: View {
    @EnvironmentObject var monitor: NixMonitor
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    
    @Binding var splashFinished: Bool
    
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
            
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 10) {
                        PermissionStatusView()
                            .environmentObject(monitor)
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                        
                        statusCard
                            .padding(.horizontal, 20)
                        
                        WorkSessionCard(tracker: monitor.sessionTracker)
                            .padding(.horizontal, 20)
                        
                        footerView
                            .padding(.bottom, 16)
                    }
                }
            }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                monitor.updateLicenseStatus()
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if Task.isCancelled { break }
                monitor.updateLicenseStatus()
            }
        }
    }
    
    // MARK: - Status Card
    
    private var statusCard: some View {
        VStack(spacing: 0) {
            connectionStatusHeader
            
            Divider()
                .padding(.vertical, 10)
            
            VStack(spacing: 8) {
                // Show the license status section when invalid or in grace period
                if !monitor.isLicenseValid || monitor.licenseInfo?.status == .grace {
                    licenseStatusSection
                }
                
                combinedStatusSection
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemBackground))
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.3) : Color.black.opacity(0.08),
                    radius: colorScheme == .dark ? 10 : 20,
                    x: 0,
                    y: colorScheme == .dark ? 4 : 8
                )
        )
    }
    
    // MARK: - Connection Status Header
    
    private var connectionStatusHeader: some View {
        HStack {
            Circle()
                .fill(monitor.isConnected ? Color("NixCyan") : Color(.systemGray3))
                .frame(width: 16, height: 16)
                .overlay(
                    Circle()
                        .stroke(Color(.secondarySystemBackground), lineWidth: 3)
                )
                .shadow(color: monitor.isConnected ? Color("NixCyan").opacity(0.4) : Color.clear, radius: 8)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(monitor.isConnected ? "NIX Connected" : "Waiting for NIX")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.primary)
                
                Text(monitor.isConnected ? "Monitoring active" : "Searching for beacon...")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if monitor.licenseInfo?.status == .grace {
                graceBadge
            } else if monitor.isLicenseValid {
                licenseBadge
            }
            
            Image(systemName: monitor.isConnected ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                .font(.system(size: 28, weight: .regular))
                .foregroundColor(monitor.isConnected ? Color("NixCyan") : Color(.systemGray3))
        }
    }
    
    // MARK: - License Badge
    
    private var licenseBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.green)
            
            Text("Licensed")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color.green.opacity(0.15))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.green.opacity(0.3), lineWidth: 1)
        )
    }
    
    private var graceBadge: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.orange)
            
            Text("Grace period")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color.orange.opacity(0.15))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }
    
    // MARK: - License Status Section
    
    private var licenseStatusSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: "License Status", icon: "key.fill")
            
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(monitor.licenseStatus)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.primary)
                    
                    Text(monitor.licenseStatusDetail)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                let isHealthy = monitor.licenseInfo?.status == .valid
                Image(systemName: isHealthy ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundColor(isHealthy ? .green : .orange)
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(.tertiarySystemBackground))
            )
        }
    }
    
    // MARK: - Combined Status Section (Beacon + Location + Last Event)
    
    private var combinedStatusSection: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader(title: "Beacon Status", icon: "dot.radiowaves.left.and.right")
                
                HStack(spacing: 10) {
                    Image(systemName: monitor.currentException.iconName)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(monitor.currentException.color)
                        .frame(width: 24)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(monitor.currentException.displayName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.primary)
                        
                        Text(monitor.isConnected ? "Signal strength: Good" : "Ensure beacon is in range")
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(.tertiarySystemBackground))
                )
            }
            
            Divider()
                .padding(.vertical, 8)
            
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader(title: "Last Event", icon: "clock.fill")
                
                if let lastEvent = monitor.lastEvent {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: lastEvent.icon)
                            .font(.system(size: 18))
                            .foregroundColor(lastEvent.color)
                            .frame(width: 24)
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lastEvent.message)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            
                            Text(lastEvent.timestamp, style: .relative)
                                .font(.system(size: 12, weight: .regular))
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(.tertiarySystemBackground))
                    )
                } else {
                    HStack(spacing: 10) {
                        Image(systemName: "clock")
                            .font(.system(size: 16))
                            .foregroundColor(.secondary)
                        
                        Text("No events yet")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        
                        Spacer()
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(.tertiarySystemBackground))
                    )
                }
            }
        }
    }
    
    // MARK: - Section Header Helper
    
    private func sectionHeader(title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color("NixCyan"))
            
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Color("NixCyan"))
                .textCase(.uppercase)
                .tracking(0.8)
        }
    }
    
    // MARK: - Footer
    
    private var footerView: some View {
        VStack(spacing: 6) {
            Text("GPTNixDistraction SDK")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.primary)
            
            Text("Simple integration. Seamless monitoring.")
                .font(.system(size: 11, weight: .regular))
                .foregroundColor(.secondary)
        }
        .padding(.bottom, 10)
    }
}

// MARK: - Work Session Card

struct WorkSessionCard: View {
    @ObservedObject var tracker: WorkSessionTracker
    @State private var currentTime = Date()
    @Environment(\.colorScheme) private var colorScheme
    
    let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Work Session", systemImage: "briefcase.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.primary)
                
                Spacer()
                
                HStack(spacing: 6) {
                    Circle()
                        .fill(tracker.isOnSite ? Color("NixCyan") : Color(.systemGray4))
                        .frame(width: 8, height: 8)
                    
                    Text(tracker.isOnSite ? "On-Site" : "Off-Site")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.bottom, 14)
            
            Divider()
                .padding(.bottom, 14)
            
            if tracker.isOnSite {
                currentSessionView
            } else if let lastSession = tracker.lastSession {
                lastSessionView(lastSession)
            } else {
                noSessionView
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemBackground))
                .shadow(
                    color: colorScheme == .dark ? Color.black.opacity(0.3) : Color.black.opacity(0.08),
                    radius: colorScheme == .dark ? 10 : 20,
                    x: 0,
                    y: colorScheme == .dark ? 4 : 8
                )
        )
        .onReceive(timer) { _ in
            currentTime = Date()
        }
    }
    
    private var currentSessionView: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12)
            ], spacing: 12) {
                compactMetric(
                    icon: "clock.fill",
                    label: "Duration",
                    value: formatSessionDuration()
                )
                
                compactMetric(
                    icon: "hand.tap.fill",
                    label: "Pickups",
                    value: "\(tracker.currentPickups)"
                )
                
                compactMetric(
                    icon: "checkmark.circle.fill",
                    label: "In-App",
                    value: formatDuration(tracker.liveInAppTime),
                    color: .green
                )
                
                compactMetric(
                    icon: "exclamationmark.triangle.fill",
                    label: "Distraction",
                    value: formatDuration(tracker.liveDistractionTime),
                    color: .orange
                )
            }
        }
    }
    
    private func lastSessionView(_ session: WorkSessionSummary) -> some View {
        VStack(spacing: 12) {
            Text("Last Session")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 4)
            
            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12)
            ], spacing: 12) {
                compactMetric(
                    icon: "clock.fill",
                    label: "Duration",
                    value: session.formattedDuration
                )
                
                compactMetric(
                    icon: "hand.tap.fill",
                    label: "Pickups",
                    value: "\(session.pickups)"
                )
                
                compactMetric(
                    icon: "checkmark.circle.fill",
                    label: "In-App",
                    value: session.formattedInAppTime,
                    color: .green
                )
                
                compactMetric(
                    icon: "exclamationmark.triangle.fill",
                    label: "Distraction",
                    value: session.formattedDistractionTime,
                    color: .orange
                )
            }
        }
    }
    
    private var noSessionView: some View {
        VStack(spacing: 6) {
            Image(systemName: "briefcase")
                .font(.system(size: 28))
                .foregroundColor(.secondary.opacity(0.5))
            
            Text("No work session active")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.secondary)
            
            Text("Session starts when NIX is detected")
                .font(.system(size: 11))
                .foregroundColor(.secondary.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
    
    private func compactMetric(icon: String, label: String, value: String, color: Color? = nil) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundColor(color ?? Color("NixCyan"))
                
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                
                Spacer()
            }
            
            Text(value)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.tertiarySystemBackground))
        )
    }
    
    private func formatSessionDuration() -> String {
        guard let start = tracker.currentSessionStart else { return "0m" }
        let duration = currentTime.timeIntervalSince(start)
        return formatDuration(duration)
    }
    
    private func formatDuration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}

// MARK: - Preview

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ContentView(splashFinished: .constant(true))
                .environmentObject(NixMonitor())
                .preferredColorScheme(.light)
                .previewDisplayName("Light Mode")
            
            ContentView(splashFinished: .constant(true))
                .environmentObject(NixMonitor())
                .preferredColorScheme(.dark)
                .previewDisplayName("Dark Mode")
        }
    }
}
