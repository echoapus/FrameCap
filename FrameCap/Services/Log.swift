import Foundation
import OSLog

func log(_ stage: String, _ error: any Error) {
    let e = error as NSError
    Logger().error("\(stage, privacy: .public) \(e.domain, privacy: .public) \(e.code, privacy: .public) \(String(describing: error), privacy: .private)")
}
