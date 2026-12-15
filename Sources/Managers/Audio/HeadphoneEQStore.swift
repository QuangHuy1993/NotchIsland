import Foundation

/// Persists module toggles, per-UID profile assignment, and a crash-recovery output UID.
@MainActor
final class HeadphoneEQStore {
    private enum DefaultsKey {
        static let enabled = "notchisland.eq.enabled"
        static let systemEQEnabled = "notchisland.eq.systemEnabled"
        static let uidMap = "notchisland.eq.uidProfileMap"
        static let customProfiles = "notchisland.eq.customProfiles"
        static let savedRealOutputUID = "notchisland.eq.savedRealOutputUID"
    }

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    /// Module master switch. Default on so jack/Bluetooth matching works; system-wide tap stays off.
    var isEnabled: Bool {
        get {
            if userDefaults.object(forKey: DefaultsKey.enabled) == nil { return true }
            return userDefaults.bool(forKey: DefaultsKey.enabled)
        }
        set { userDefaults.set(newValue, forKey: DefaultsKey.enabled) }
    }

    /// Opt-in CoreAudio process tap. Default off so sleep/wake cannot inherit a live aggregate on first launch.
    var isSystemEQEnabled: Bool {
        get { userDefaults.bool(forKey: DefaultsKey.systemEQEnabled) }
        set { userDefaults.set(newValue, forKey: DefaultsKey.systemEQEnabled) }
    }

    var savedRealOutputUID: String? {
        get {
            let value = userDefaults.string(forKey: DefaultsKey.savedRealOutputUID)
            return (value?.isEmpty == false) ? value : nil
        }
        set {
            if let newValue, !newValue.isEmpty {
                userDefaults.set(newValue, forKey: DefaultsKey.savedRealOutputUID)
            } else {
                userDefaults.removeObject(forKey: DefaultsKey.savedRealOutputUID)
            }
        }
    }

    func profileID(forDeviceUID uid: String) -> String? {
        uidMap()[uid]
    }

    func setProfileID(_ profileID: String?, forDeviceUID uid: String) {
        var map = uidMap()
        if let profileID {
            map[uid] = profileID
        } else {
            map.removeValue(forKey: uid)
        }
        userDefaults.set(map, forKey: DefaultsKey.uidMap)
    }

    func customProfile(id: String) -> HeadphoneProfile? {
        customProfiles().first { $0.id == id }
    }

    func saveCustomProfile(_ profile: HeadphoneProfile) {
        var profiles = customProfiles().filter { $0.id != profile.id }
        profiles.append(profile.clamped())
        if let data = try? JSONEncoder().encode(profiles) {
            userDefaults.set(data, forKey: DefaultsKey.customProfiles)
        }
    }

    func resolvedProfile(id: String) -> HeadphoneProfile {
        if let builtIn = HeadphoneProfile.builtIn(id: id) {
            return customProfile(id: id) ?? builtIn
        }
        return customProfile(id: id) ?? HeadphoneProfile.wiredJack
    }

    // MARK: - Private Helpers

    private func uidMap() -> [String: String] {
        userDefaults.dictionary(forKey: DefaultsKey.uidMap) as? [String: String] ?? [:]
    }

    private func customProfiles() -> [HeadphoneProfile] {
        guard let data = userDefaults.data(forKey: DefaultsKey.customProfiles),
              let decoded = try? JSONDecoder().decode([HeadphoneProfile].self, from: data)
        else {
            return []
        }
        return decoded
    }
}
