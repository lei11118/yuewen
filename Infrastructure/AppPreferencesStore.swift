import Foundation

/// 应用非机密偏好配置与默认导出文件夹安全作用域书签管理（第 15.3 / 17.3 / 19 章）。
/// API Key 绝不存入此存储，仅由 `KeychainStore` 保管。
public enum AppPreferencesStore {
    private static let keyPreferences = "yuewen.stored_backup_preferences.v1"
    private static let keyDefaultExportBookmark = "yuewen.default_export_folder_bookmark.v1"
    private static let keyDefaultExportFolderName = "yuewen.default_export_folder_name.v1"

    public static func loadPreferences(defaults: UserDefaults = .standard) -> StoredBackupPreferences {
        guard let data = defaults.data(forKey: keyPreferences),
              let prefs = try? JSONDecoder().decode(StoredBackupPreferences.self, from: data) else {
            return StoredBackupPreferences()
        }
        return prefs
    }

    public static func savePreferences(_ preferences: StoredBackupPreferences, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: keyPreferences)
    }

    public static func saveDefaultExportFolder(_ folderURL: URL, defaults: UserDefaults = .standard) throws {
        let accessed = folderURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { folderURL.stopAccessingSecurityScopedResource() }
        }
        #if os(iOS)
        let bookmark = try folderURL.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #else
        let bookmark = try folderURL.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #endif
        defaults.set(bookmark, forKey: keyDefaultExportBookmark)
        defaults.set(folderURL.lastPathComponent, forKey: keyDefaultExportFolderName)
    }

    public static func defaultExportFolderDisplayName(defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: keyDefaultExportFolderName)
    }

    public static func resolveDefaultExportFolder(defaults: UserDefaults = .standard) -> URL? {
        guard let data = defaults.data(forKey: keyDefaultExportBookmark) else { return nil }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            return nil
        }
        if stale {
            try? saveDefaultExportFolder(url, defaults: defaults)
        }
        return url
    }

    public static func clearDefaultExportFolder(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: keyDefaultExportBookmark)
        defaults.removeObject(forKey: keyDefaultExportFolderName)
    }
}
