import Combine
import Foundation
import RevenueCat

enum PremiumAccessPresentation {
    case app
    case settings
}

@MainActor
final class RevenueCatManager: ObservableObject {
    private static let freeExportUsedKey = "booth_free_export_used"

    @Published private(set) var hasPremium = false
    @Published private(set) var hasCheckedEntitlements = false
    @Published var isShowingPaywall = false
    @Published var isShowingSettingsPaywall = false
    @Published var isShowingConfigurationAlert = false
    @Published var isShowingSettingsConfigurationAlert = false

    let isConfigured: Bool

    private var observerTask: Task<Void, Never>?
    private var pendingAccessAction: (@MainActor @Sendable () -> Void)?

    private var hasUsedFreeExport: Bool {
        UserDefaults.standard.bool(forKey: Self.freeExportUsedKey)
    }

    init(isConfigured: Bool) {
        self.isConfigured = isConfigured
    }

    func startObservingCustomerInfo() async {
        guard isConfigured else {
            hasCheckedEntitlements = true
            return
        }
        guard observerTask == nil else { return }

        observerTask = Task { [weak self] in
            guard let self else { return }
            do {
                self.apply(try await Purchases.shared.customerInfo())
            } catch {
                self.hasCheckedEntitlements = true
                print("RevenueCat customerInfo failed: \(error)")
            }

            for await info in Purchases.shared.customerInfoStream {
                self.apply(info)
            }
        }
    }

    func requestPremiumAccess(
        presentation: PremiumAccessPresentation = .app,
        onUnlock: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        if hasPremium {
            onUnlock()
            return
        }
        guard isConfigured else {
            showConfigurationAlert(from: presentation)
            return
        }

        pendingAccessAction = onUnlock
        guard !hasCheckedEntitlements else {
            showPaywall(from: presentation)
            return
        }

        Task {
            do {
                apply(try await Purchases.shared.customerInfo())
            } catch {
                hasCheckedEntitlements = true
                print("RevenueCat customerInfo failed: \(error)")
            }

            if hasPremium {
                runPendingAccessAction()
            } else {
                showPaywall(from: presentation)
            }
        }
    }

    func requestExportAccess(onUnlock: @escaping @MainActor @Sendable () -> Void) {
        if hasPremium {
            onUnlock()
            return
        }

        guard isConfigured else {
            if hasUsedFreeExport {
                isShowingConfigurationAlert = true
            } else {
                onUnlock()
            }
            return
        }

        if !hasCheckedEntitlements {
            Task {
                do {
                    apply(try await Purchases.shared.customerInfo())
                } catch {
                    hasCheckedEntitlements = true
                    print("RevenueCat customerInfo failed: \(error)")
                }

                if hasPremium {
                    onUnlock()
                } else if hasUsedFreeExport {
                    requestPremiumAccess(onUnlock: onUnlock)
                } else {
                    onUnlock()
                }
            }
            return
        }

        if hasUsedFreeExport {
            requestPremiumAccess(onUnlock: onUnlock)
        } else {
            onUnlock()
        }
    }

    func recordSuccessfulExport() {
        guard !hasPremium, !hasUsedFreeExport else { return }
        UserDefaults.standard.set(true, forKey: Self.freeExportUsedKey)
    }

    func receive(customerInfo: CustomerInfo) {
        apply(customerInfo)
    }

    func restorePurchases(presentation: PremiumAccessPresentation = .app) async -> Bool {
        guard isConfigured else {
            showConfigurationAlert(from: presentation)
            return false
        }
        do {
            apply(try await Purchases.shared.restorePurchases())
            return hasPremium
        } catch {
            print("RevenueCat restore failed: \(error)")
            return false
        }
    }

    func cancelPendingAccessAction() {
        pendingAccessAction = nil
    }

    private func showPaywall(from presentation: PremiumAccessPresentation) {
        switch presentation {
        case .app:
            isShowingPaywall = true
        case .settings:
            isShowingSettingsPaywall = true
        }
    }

    private func showConfigurationAlert(from presentation: PremiumAccessPresentation) {
        switch presentation {
        case .app:
            isShowingConfigurationAlert = true
        case .settings:
            isShowingSettingsConfigurationAlert = true
        }
    }

    private func apply(_ customerInfo: CustomerInfo) {
        hasPremium = customerInfo.entitlements.active["premium"] != nil
        hasCheckedEntitlements = true
        if hasPremium {
            runPendingAccessAction()
        }
    }

    private func runPendingAccessAction() {
        guard let action = pendingAccessAction else { return }
        pendingAccessAction = nil
        action()
    }
}
