import XCTest
@testable import FrameCap

final class LocalizationTests: XCTestCase {
    func testFallsBackToEnglish() {
        XCTAssertEqual(Bundle.main.developmentLocalization, "en")
    }

    func testEveryLanguageIsBundled() throws {
        let expected = [
            "zh-Hant": ["取消", "間隔至少 0.001 秒", "1.500 秒"],
            "en": ["Cancel", "The interval must be at least 0.001 seconds", "1.500 sec"],
            "ja": ["キャンセル", "間隔は0.001秒以上にしてください", "1.500秒"],
            "ko": ["취소", "간격을 0.001초 이상으로 설정해 주세요", "1.500초"]
        ]
        for (language, texts) in expected {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"), language)
            let bundle = try XCTUnwrap(Bundle(path: path))
            let locale = Locale(identifier: language)
            XCTAssertEqual(String(localized: "取消", bundle: bundle, locale: locale), texts[0])
            XCTAssertEqual(String(localized: "間隔至少 \(CaptureTimes.minInterval, format: .number) 秒", bundle: bundle, locale: locale), texts[1])
            XCTAssertEqual(String(localized: "\(1.5, specifier: "%.3f") 秒", bundle: bundle, locale: locale), texts[2])
            let usage = "NSPhotoLibraryAddUsageDescription"
            XCTAssertNotEqual(bundle.localizedString(forKey: usage, value: nil, table: "InfoPlist"), usage)
        }
    }
}
