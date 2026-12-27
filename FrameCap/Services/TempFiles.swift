import Foundation

enum TempFiles {
    private static let imports = URL.temporaryDirectory.appending(path: "import")
    private static let sessions = URL.temporaryDirectory.appending(path: "session")

    static func newImportURL(ext: String) throws -> URL {
        try FileManager.default.createDirectory(at: imports, withIntermediateDirectories: true)
        return imports.appending(path: UUID().uuidString).appendingPathExtension(ext.isEmpty ? "mov" : ext)
    }

    static func newRunDirectory() throws -> URL {
        let directory = sessions.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func remove(_ url: URL) {
        do { try FileManager.default.removeItem(at: url) }
        catch { log("remove", error) }
    }

    static func removeAll() {
        remove(imports)
        remove(sessions)
    }
}
