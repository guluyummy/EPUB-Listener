# 听书 - Offline EPUB Audio Reader

A Flutter-based offline EPUB reader with on-device Kokoro text-to-speech synthesis engine.

## License

This project is licensed under the **MIT License** - see the [LICENSE](LICENSE) file for details.

## Features

- 📖 Offline EPUB reading with Material You theming
- 🎤 On-device TTS synthesis using Kokoro (Sherpa-ONNX)
- 🌈 Multiple color themes (Sage, Rainbow, etc.) with dark mode support
- 📱 iOS and Android support
- ⚙️ Configurable synthesis speed, voice, and audio quality
- 💾 WAV cache for repeat playback
- 🧵 Multi-threaded CPU inference optimization

## Building

### Prerequisites
- Flutter 3.50.1+
- Dart 3.14.0+
- iOS Xcode 15+ or Android SDK 34+

### iOS Release Build
```bash
flutter build ios --release --no-codesign
```

### Android Release Build  
```bash
flutter build apk --release
```

## Releases

See [Releases](https://github.com/guluyummy/listener/releases) for pre-built binaries and release notes.
