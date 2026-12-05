//
//  Photo_boothApp.swift
//  Photo booth
//
//  Created by Fenuku kekeli on 3/17/26.
//

import SwiftUI
import RevenueCat
import RevenueCatUI

@main
struct PhotoBoothApp: App {
    @AppStorage("booth_onboarding_done") var onboardingDone = false
    @State private var splashFinished = false
    @StateObject private var revenueCat: RevenueCatManager

    init() {
        let apiKey = Bundle.main.object(forInfoDictionaryKey: "RevenueCatAPIKey") as? String
        let isConfigured = apiKey?.hasPrefix("appl_") == true

        if isConfigured, let apiKey {
            #if DEBUG
            Purchases.logLevel = .debug
            #endif
            Purchases.configure(withAPIKey: apiKey)
        }

        _revenueCat = StateObject(wrappedValue: RevenueCatManager(isConfigured: isConfigured))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if splashFinished {
                    if onboardingDone {
                        RootView()
                    } else {
                        BoothOnboardingView {
                            onboardingDone = true
                        }
                    }
                } else {
                    BoothSplashView {
                        withAnimation(.easeOut(duration: 0.25)) {
                            splashFinished = true
                        }
                    }
                }
            }
            .environmentObject(revenueCat)
            .task {
                await revenueCat.startObservingCustomerInfo()
            }
            .sheet(isPresented: $revenueCat.isShowingPaywall, onDismiss: {
                revenueCat.cancelPendingAccessAction()
            }) {
                RevenueCatPaywallSheet()
            }
            .alert("Purchases unavailable", isPresented: $revenueCat.isShowingConfigurationAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Add the RevenueCat public iOS key to RevenueCat.local.xcconfig, then rebuild the app.")
            }
        }
    }

}

struct RevenueCatPaywallSheet: View {
    @EnvironmentObject private var revenueCat: RevenueCatManager

    var body: some View {
        PaywallView(displayCloseButton: true)
            .onPurchaseCompleted { customerInfo in
                revenueCat.receive(customerInfo: customerInfo)
            }
            .onRestoreCompleted { customerInfo in
                revenueCat.receive(customerInfo: customerInfo)
            }
    }
}

private struct BoothSplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onComplete: () -> Void

    @State private var isVisible = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.boothCream.ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer(minLength: 24)

                    Image("BoothWelcome")
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: min(geometry.size.width * 0.68, 290),
                            height: min(geometry.size.height * 0.46, 340)
                        )
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .stroke(.white.opacity(0.8), lineWidth: 1)
                        }
                        .shadow(color: Color.boothInk.opacity(0.16), radius: 24, x: 0, y: 12)
                        .accessibilityHidden(true)

                    HStack(spacing: 11) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.boothAction)
                                .frame(width: 42, height: 42)
                            Image(systemName: "camera.aperture")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(Color.boothActionText)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("PHOTO BOOTH")
                                .font(.custom("Georgia-Bold", size: 13))
                                .tracking(1.8)
                                .foregroundStyle(Color.boothRedDeep)
                            Text("GOOD NIGHTS, KEPT CLOSE")
                                .font(.system(size: 8, weight: .semibold))
                                .tracking(1.6)
                                .foregroundStyle(Color.boothBrown.opacity(0.72))
                        }
                    }
                    .padding(.top, 25)

                    Spacer(minLength: 32)

                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Color.boothRed)
                        Text("Getting your booth ready")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.boothBrown.opacity(0.75))
                    }
                    .padding(.bottom, max(geometry.safeAreaInsets.bottom, 20) + 12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .opacity(isVisible ? 1 : 0)
            .scaleEffect(isVisible || reduceMotion ? 1 : 0.985)
            .animation(
                reduceMotion ? .easeOut(duration: 0.16) : .spring(response: 0.62, dampingFraction: 0.88),
                value: isVisible
            )
            .task {
                isVisible = true
                try? await Task.sleep(for: .milliseconds(1_250))
                guard !Task.isCancelled else { return }
                onComplete()
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Photo Booth. Good nights, kept close. Getting your booth ready.")
    }
}
