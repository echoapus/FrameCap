import XCTest
@testable import FrameCap

final class WallpaperTests: XCTestCase {
    func testCropKeepsFaceAndStaysInsideImage() {
        let wide = CGSize(width: 1920, height: 1080)
        // 橫式影片裁成直式：高度不變，以臉為中心
        XCTAssertEqual(Wallpaper.crop(wide, aspect: 0.5, center: CGPoint(x: 1200, y: 300)),
                       CGRect(x: 930, y: 0, width: 540, height: 1080))
        // 臉靠近邊緣時不超出圖片
        XCTAssertEqual(Wallpaper.crop(wide, aspect: 0.5, center: CGPoint(x: 50, y: 0)).minX, 0)
        XCTAssertEqual(Wallpaper.crop(wide, aspect: 0.5, center: CGPoint(x: 1900, y: 0)).maxX, 1920)
        // 直式影片裁成較寬的 iPad 比例：改為上下移動
        XCTAssertEqual(Wallpaper.crop(CGSize(width: 1080, height: 1920), aspect: 0.75, center: CGPoint(x: 0, y: 800)),
                       CGRect(x: 0, y: 80, width: 1080, height: 1440))
    }
}
