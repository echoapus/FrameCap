import XCTest
@testable import FrameCap

final class TempFilesTests: XCTestCase {
    func testRemoveAllClearsTemporaryFilesAndCaches() throws {
        let name = UUID().uuidString
        let files = [
            try TempFiles.newImportURL(ext: "mov"),
            try TempFiles.newRunDirectory().appending(path: "frame.jpg"),
            URL.temporaryDirectory.appending(path: name),
            URL.cachesDirectory.appending(path: name)
        ]
        for file in files { try Data([1]).write(to: file) }
        TempFiles.removeAll()
        for file in files { XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), file.path) }
    }
}
