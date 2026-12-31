import Foundation

enum TempFiles {
    private static let imports = URL.temporaryDirectory.appending(path: "import")
    private static let sessions = URL.temporaryDirectory.appending(path: "session")

    static func newImportURL(ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: imports, withIntermediateDirectories: true)
        return imports.appending(path: UUID().uuidString).appendingPathExtension(ext.isEmpty ? "mov" : ext)
    }

    static func newRunDirectory(in parent: URL? = nil) throws -> URL {
        let directory = (parent ?? sessions).appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func remove(_ url: URL) {
        do { try FileManager.default.removeItem(at: url) }
        catch { log("remove", error) }
    }

    /// 連同系統放在 tmp 與 Caches 的檔案一起清掉；iOS 需要時會自行重建。
    static func removeAll() {
        for directory in [URL.temporaryDirectory, .cachesDirectory] {
            let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            files?.forEach(remove)
        }
    }
}
