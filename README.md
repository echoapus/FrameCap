# FrameCap

An iPhone and iPad app that extracts up to 500 frames from a video, by count or by interval, with an optional timecode watermark, and saves the ones you pick to Photos. The interface is available in English, Japanese, Korean and Traditional Chinese, and follows the device's language settings, falling back to English.

Requires iOS 18 or later and Xcode 26 or later. No third-party dependencies.

## Build

Open `FrameCap.xcodeproj`, choose your signing team, and run. To run the tests from the command line:

```sh
xcodebuild test -project FrameCap.xcodeproj -scheme FrameCap \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
```

## Status

Early version. GitHub Actions builds the app and runs the unit tests in the simulator. It has not been tested on a real iPhone or iPad yet.

## Design documents (Traditional Chinese)

[plan.md](plan.md) · [HLD.md](HLD.md) · [LLD.md](LLD.md)

## License

[MIT](LICENSE)
