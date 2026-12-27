import Photos

struct PhotoLibraryStore {
    func save(_ urls: [URL]) async throws(SaveError) {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        switch status {
        case .authorized, .limited: break
        case .restricted: throw SaveError.restricted
        default: throw SaveError.denied
        }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                for url in urls {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
                }
            }
        } catch {
            log("save", error)
            throw SaveError.failed
        }
    }
}
