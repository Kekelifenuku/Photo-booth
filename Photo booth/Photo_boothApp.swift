//
//  Photo_boothApp.swift
//  Photo booth
//
//  Created by Fenuku kekeli on 3/17/26.
//

import SwiftUI
import StoreKit

@main
struct PhotoBoothApp: App {
    @AppStorage("booth_onboarding_done") var onboardingDone = false
    @AppStorage("has_rated") var hasRated = false

    var body: some Scene {
        WindowGroup {
            if onboardingDone {
                RootView()
                    .preferredColorScheme(.light)
                    .onAppear {
                        askForRatingIfNeeded()
                    }
            } else {
                BoothOnboardingView {
                    onboardingDone = true
                }
                .preferredColorScheme(.light)
            }
        }
    }

    func askForRatingIfNeeded() {
        // Only ask once
        if !hasRated {
            if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                SKStoreReviewController.requestReview(in: windowScene)
                hasRated = true
            }
        }
    }
}
