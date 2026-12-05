import AppKit
import Foundation
import FTPBeamCore
import Observation

@MainActor
@Observable
final class AppSettings {
    private enum Keys {
        static let showHiddenFiles = "ftpbeam.showHiddenFiles"
        static let localPaneOnLeft = "ftpbeam.localPaneOnLeft"
        static let defaultLocalPath = "ftpbeam.defaultLocalPath"
        static let interfaceLanguage = "ftpbeam.interfaceLanguage"

        static let defaultEditorAppPath = "ftpbeam.defaultEditorAppPath"
        static let autoUploadOnSave = "ftpbeam.autoUploadOnSave"

        static let fileConflictPolicy = "ftpbeam.fileConflictPolicy"
        static let folderConflictPolicy = "ftpbeam.folderConflictPolicy"
        static let maxConcurrentTransfers = "ftpbeam.maxConcurrentTransfers"
        static let playCompletionSound = "ftpbeam.playCompletionSound"
        static let completionSoundName = "ftpbeam.completionSoundName"
        static let autoClearCompletedTransfers = "ftpbeam.autoClearCompletedTransfers"

        static let webDAVURL = "ftpbeam.webDAVURL"
        static let webDAVUsername = "ftpbeam.webDAVUsername"
        static let webDAVFolderName = "ftpbeam.webDAVFolderName"
        static let lastSyncDate = "ftpbeam.lastSyncDate"
    }

    static let systemSoundNames: [String] = [
        "System Alert",
        "Basso", "Blow", "Bottle", "Frog", "Funk",
        "Glass", "Hero", "Morse", "Ping", "Pop",
        "Purr", "Sosumi", "Submarine", "Tink"
    ]

    // MARK: - General

    var showHiddenFiles: Bool {
        didSet { UserDefaults.standard.set(showHiddenFiles, forKey: Keys.showHiddenFiles) }
    }

    var localPaneOnLeft: Bool {
        didSet { UserDefaults.standard.set(localPaneOnLeft, forKey: Keys.localPaneOnLeft) }
    }

    var defaultLocalPath: String {
        didSet { UserDefaults.standard.set(defaultLocalPath, forKey: Keys.defaultLocalPath) }
    }

    var interfaceLanguage: String {
        didSet {
            UserDefaults.standard.set(interfaceLanguage, forKey: Keys.interfaceLanguage)
            if interfaceLanguage == "system" {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.set([interfaceLanguage], forKey: "AppleLanguages")
            }
        }
    }

    // MARK: - Editors

    var defaultEditorAppPath: String {
        didSet { UserDefaults.standard.set(defaultEditorAppPath, forKey: Keys.defaultEditorAppPath) }
    }

    var autoUploadOnSave: Bool {
        didSet { UserDefaults.standard.set(autoUploadOnSave, forKey: Keys.autoUploadOnSave) }
    }

    // MARK: - Transfers

    var fileConflictPolicy: FileConflictPolicy {
        didSet { UserDefaults.standard.set(fileConflictPolicy.rawValue, forKey: Keys.fileConflictPolicy) }
    }

    var folderConflictPolicy: FolderConflictPolicy {
        didSet { UserDefaults.standard.set(folderConflictPolicy.rawValue, forKey: Keys.folderConflictPolicy) }
    }

    var maxConcurrentTransfers: Int {
        didSet { UserDefaults.standard.set(maxConcurrentTransfers, forKey: Keys.maxConcurrentTransfers) }
    }

    var playCompletionSound: Bool {
        didSet { UserDefaults.standard.set(playCompletionSound, forKey: Keys.playCompletionSound) }
    }

    var completionSoundName: String {
        didSet { UserDefaults.standard.set(completionSoundName, forKey: Keys.completionSoundName) }
    }

    var autoClearCompletedTransfers: Bool {
        didSet { UserDefaults.standard.set(autoClearCompletedTransfers, forKey: Keys.autoClearCompletedTransfers) }
    }

    // MARK: - Sync

    var webDAVURL: String {
        didSet { UserDefaults.standard.set(webDAVURL, forKey: Keys.webDAVURL) }
    }

    var webDAVUsername: String {
        didSet { UserDefaults.standard.set(webDAVUsername, forKey: Keys.webDAVUsername) }
    }

    var webDAVFolderName: String {
        didSet { UserDefaults.standard.set(webDAVFolderName, forKey: Keys.webDAVFolderName) }
    }

    var lastSyncDate: Date? {
        didSet {
            if let lastSyncDate {
                UserDefaults.standard.set(lastSyncDate.timeIntervalSince1970, forKey: Keys.lastSyncDate)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.lastSyncDate)
            }
        }
    }

    init() {
        let defaults = UserDefaults.standard
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        self.showHiddenFiles = defaults.object(forKey: Keys.showHiddenFiles) as? Bool ?? true
        self.localPaneOnLeft = defaults.object(forKey: Keys.localPaneOnLeft) as? Bool ?? false
        self.defaultLocalPath = defaults.string(forKey: Keys.defaultLocalPath) ?? home
        self.interfaceLanguage = defaults.string(forKey: Keys.interfaceLanguage) ?? "system"

        self.defaultEditorAppPath = defaults.string(forKey: Keys.defaultEditorAppPath) ?? ""
        self.autoUploadOnSave = defaults.object(forKey: Keys.autoUploadOnSave) as? Bool ?? true

        if let rawFilePolicy = defaults.string(forKey: Keys.fileConflictPolicy),
           let parsed = FileConflictPolicy(rawValue: rawFilePolicy) {
            self.fileConflictPolicy = parsed
        } else {
            self.fileConflictPolicy = .ask
        }

        if let rawFolderPolicy = defaults.string(forKey: Keys.folderConflictPolicy),
           let parsed = FolderConflictPolicy(rawValue: rawFolderPolicy) {
            self.folderConflictPolicy = parsed
        } else {
            self.folderConflictPolicy = .merge
        }

        let storedMax = defaults.integer(forKey: Keys.maxConcurrentTransfers)
        self.maxConcurrentTransfers = storedMax > 0 ? min(5, max(1, storedMax)) : 3
        self.playCompletionSound = defaults.object(forKey: Keys.playCompletionSound) as? Bool ?? true
        self.completionSoundName = defaults.string(forKey: Keys.completionSoundName) ?? "Glass"
        self.autoClearCompletedTransfers = defaults.object(forKey: Keys.autoClearCompletedTransfers) as? Bool ?? false

        self.webDAVURL = defaults.string(forKey: Keys.webDAVURL) ?? ""
        self.webDAVUsername = defaults.string(forKey: Keys.webDAVUsername) ?? ""
        self.webDAVFolderName = defaults.string(forKey: Keys.webDAVFolderName) ?? "FTPBeam"
        if defaults.object(forKey: Keys.lastSyncDate) != nil {
            self.lastSyncDate = Date(timeIntervalSince1970: defaults.double(forKey: Keys.lastSyncDate))
        } else {
            self.lastSyncDate = nil
        }
    }

    func playSound(named name: String) {
        if name == "System Alert" {
            NSSound.beep()
            return
        }
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.play()
        } else {
            NSSound.beep()
        }
    }
}
