import Combine
import Foundation

@MainActor
final class ReviewRequestManager: ObservableObject {
    static let minimumSuccessfulActions = 3
    static let requestCooldown: TimeInterval = 30 * 24 * 60 * 60

    private enum Key {
        static let successfulActions = "review.successfulActions"
        static let lastRequestedAt = "review.lastRequestedAt"
        static let lastRequestedVersion = "review.lastRequestedVersion"
        static let legacyHasRated = "has_rated"
    }

    @Published private(set) var successfulActionCount: Int

    private let defaults: UserDefaults
    private let now: () -> Date
    private let appVersion: () -> String

    init(
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = { Date() },
        appVersion: @escaping () -> String = {
            Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        }
    ) {
        self.defaults = defaults
        self.now = now
        self.appVersion = appVersion
        self.successfulActionCount = max(0, defaults.integer(forKey: Key.successfulActions))

        // The previous review hook stored only a Boolean. Treat it as a recent
        // request for this version so existing users are not prompted again.
        if defaults.object(forKey: Key.lastRequestedAt) == nil,
           defaults.bool(forKey: Key.legacyHasRated) {
            defaults.set(now(), forKey: Key.lastRequestedAt)
            defaults.set(currentAppVersion, forKey: Key.lastRequestedVersion)
        }
    }

    var isEligible: Bool {
        guard successfulActionCount >= Self.minimumSuccessfulActions,
              !currentAppVersion.isEmpty,
              defaults.string(forKey: Key.lastRequestedVersion) != currentAppVersion else {
            return false
        }

        guard let lastRequestedAt = defaults.object(forKey: Key.lastRequestedAt) as? Date else {
            return true
        }

        return now().timeIntervalSince(lastRequestedAt) >= Self.requestCooldown
    }

    @discardableResult
    func recordSuccessfulAction() -> Bool {
        successfulActionCount = min(successfulActionCount + 1, Self.minimumSuccessfulActions)
        defaults.set(successfulActionCount, forKey: Key.successfulActions)
        return isEligible
    }

    @discardableResult
    func markRequestMade(presentationAllowed: Bool) -> Bool {
        guard presentationAllowed, isEligible else { return false }

        defaults.set(now(), forKey: Key.lastRequestedAt)
        defaults.set(currentAppVersion, forKey: Key.lastRequestedVersion)
        defaults.set(true, forKey: Key.legacyHasRated)
        return true
    }

    private var currentAppVersion: String {
        appVersion().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
