enum ExportState: Equatable { case idle, saving, failed(SaveError) }

enum SaveError: Error, Equatable { case denied, restricted, failed }
