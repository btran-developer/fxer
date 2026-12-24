import Foundation

/// Which app other apps turn to for "Show in Finder". macOS keeps it in the preferences that all apps share, under `NSFileViewer`.
public struct FileViewerSetting {
    private static var key: CFString { "NSFileViewer" as CFString }
    private let own: String
    private let domain: CFString
    /// FXer's own notes: whether it was turned on here, and what was there before.
    private let notes: UserDefaults

    /// - Parameter domain: the shared one, except in tests.
    public init(own: String, notes: UserDefaults, domain: String? = nil) {
        self.own = own
        self.notes = notes
        self.domain = domain.map { $0 as CFString } ?? kCFPreferencesAnyApplication
    }

    private var value: CFPropertyList? {
        get {
            CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            return CFPreferencesCopyValue(Self.key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        nonmutating set {
            CFPreferencesSetValue(Self.key, newValue, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
    }

    /// The app set now. Nil stands for Finder.
    public var current: String? { value as? String }
    /// As it is, not as it was left.
    public var isOn: Bool { current?.caseInsensitiveCompare(own) == .orderedSame }

    /// Turned on here, and since set back by macOS or another app.
    public var wasReset: Bool { notes.bool(forKey: "fileViewer.wanted") && !isOn }

    /// False when macOS did not take it.
    @discardableResult
    public func turnOn() -> Bool {
        if !isOn {
            notes.set(value, forKey: "fileViewer.before")
            value = own as CFString
        }
        notes.set(isOn, forKey: "fileViewer.wanted")
        return isOn
    }

    /// Puts back what was there before, unless someone else has changed it since.
    public func turnOff() {
        if isOn { value = notes.object(forKey: "fileViewer.before") as CFPropertyList? }
        forget()
    }

    /// Accepts that it was reset.
    public func forget() {
        notes.removeObject(forKey: "fileViewer.wanted")
        notes.removeObject(forKey: "fileViewer.before")
    }
}
