//
//  SplashView.swift
//  NixHello
//
//  Example-app launch splash only. Not required for SDK integration.
//

import SwiftUI

struct SplashView: View {
    @State private var isAnimating = false
    @State private var showLockup = false
    @State private var showText = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    var body: some View {
        ZStack {
            Color(red: 0x10/255.0, green: 0x11/255.0, blue: 0x14/255.0)
                .ignoresSafeArea()
            
            shieldLockup
                .opacity(showLockup ? 1 : 0)
                .scaleEffect(reduceMotion ? 1 : (showLockup ? 1 : 0.96))
                .animation(.easeOut(duration: 0.35), value: showLockup)
            
            VStack(spacing: 0) {
                Spacer()
                
                VStack(spacing: 14) {
                    HStack(spacing: 0) {
                        Text("Nix")
                            .foregroundColor(Color(red: 0xC8/255.0, green: 0xC9/255.0, blue: 0xCC/255.0))
                        Text("Hello")
                            .foregroundColor(Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0))
                    }
                    .font(.system(size: 46, weight: .semibold))
                    .tracking(-1.4)
                    
                    Text("ATTENTION STAYS ON THE WORK")
                        .font(.system(size: 14, weight: .regular))
                        .tracking(2.5)
                        .foregroundColor(Color.white.opacity(0.48))
                }
                .opacity(showText ? 1 : 0)
                .animation(.easeIn(duration: 0.3), value: showText)
                .padding(.bottom, 100)
                
                VStack(spacing: 14) {
                    Image("GoPointWordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 36)
                    
                    Text("EXAMPLE APP")
                        .font(.system(size: 11, weight: .regular))
                        .tracking(3.1)
                        .foregroundColor(Color.white.opacity(0.38))
                }
                .opacity(showText ? 1 : 0)
                .animation(.easeIn(duration: 0.3), value: showText)
                .padding(.bottom, 60)
            }
        }
        .onAppear {
            showLockup = true
            
            if !reduceMotion {
                isAnimating = true
            }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                showText = true
            }
        }
    }
    
    // MARK: - Shield Lockup
    
    private var shieldLockup: some View {
        ZStack {
            ShieldShape()
                .stroke(
                    LinearGradient(
                        colors: [
                            Color(red: 0xF1/255.0, green: 0x5D/255.0, blue: 0x2E/255.0),
                            Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0),
                            Color(red: 0x9A/255.0, green: 0x2A/255.0, blue: 0x0A/255.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 3.5
                )
                .frame(width: 300, height: 380)
                .shadow(
                    color: Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0).opacity(reduceMotion ? 0.3 : (isAnimating ? 0.5 : 0.3)),
                    radius: reduceMotion ? 12 : (isAnimating ? 20 : 12)
                )
                .animation(
                    reduceMotion ? nil : Animation.easeInOut(duration: 1.5).repeatForever(autoreverses: true),
                    value: isAnimating
                )
            
            ShieldShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0).opacity(0.16),
                            Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0).opacity(0.03)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 300, height: 380)
            
            VStack(spacing: 0) {
                Image("DiamondBadge")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 70, height: 70)
                    .shadow(color: Color.black.opacity(0.5), radius: 12, x: 0, y: 5)
                    .offset(y: -20)
                
                phoneDevice
                    .offset(y: 20)
            }
        }
        .onAppear {
            if !reduceMotion {
                isAnimating = true
            }
        }
    }
    
    private var phoneDevice: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 42, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0x3A/255.0, green: 0x3B/255.0, blue: 0x40/255.0),
                            Color(red: 0x1C/255.0, green: 0x1D/255.0, blue: 0x21/255.0),
                            Color(red: 0x0A/255.0, green: 0x0A/255.0, blue: 0x0C/255.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 42, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
                .frame(width: 168, height: 340)
            
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0x1A/255.0, green: 0x1C/255.0, blue: 0x22/255.0),
                            Color(red: 0x0C/255.0, green: 0x0D/255.0, blue: 0x10/255.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 152, height: 324)
            
            ZStack {
                Circle()
                    .fill(Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0).opacity(0.06))
                    .overlay(
                        Circle()
                            .stroke(Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0).opacity(0.45), lineWidth: 2)
                    )
                    .frame(width: 48, height: 48)
                
                Image(systemName: "lock.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(Color(red: 0xF0/255.0, green: 0x4E/255.0, blue: 0x23/255.0))
            }
            .offset(y: -20)
        }
    }
}

// MARK: - Shield Shape

struct ShieldShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        
        let width = rect.width
        let height = rect.height
        
        path.move(to: CGPoint(x: width * 0.5, y: height * 0.08))
        
        path.addCurve(
            to: CGPoint(x: width * 0.87, y: height * 0.18),
            control1: CGPoint(x: width * 0.68, y: height * 0.11),
            control2: CGPoint(x: width * 0.84, y: height * 0.14)
        )
        
        path.addCurve(
            to: CGPoint(x: width * 0.5, y: height * 0.95),
            control1: CGPoint(x: width * 0.90, y: height * 0.52),
            control2: CGPoint(x: width * 0.66, y: height * 0.88)
        )
        
        path.addCurve(
            to: CGPoint(x: width * 0.13, y: height * 0.18),
            control1: CGPoint(x: width * 0.34, y: height * 0.88),
            control2: CGPoint(x: width * 0.10, y: height * 0.52)
        )
        
        path.addCurve(
            to: CGPoint(x: width * 0.5, y: height * 0.08),
            control1: CGPoint(x: width * 0.16, y: height * 0.14),
            control2: CGPoint(x: width * 0.32, y: height * 0.11)
        )
        
        path.closeSubpath()
        
        return path
    }
}

// MARK: - Preview

struct SplashView_Previews: PreviewProvider {
    static var previews: some View {
        SplashView()
            .preferredColorScheme(.dark)
    }
}
