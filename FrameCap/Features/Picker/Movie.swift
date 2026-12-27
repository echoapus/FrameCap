import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct Movie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = try TempFiles.newImportURL(ext: received.file.pathExtension)
            // 匯入結束後原檔失效。
            do { try FileManager.default.copyItem(at: received.file, to: copy) }
            catch { TempFiles.remove(copy); throw error }
            return Movie(url: copy)
        }
    }
}
