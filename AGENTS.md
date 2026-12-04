# EPUB Listener — Root Notes

- Flutter SDK: `/Users/qianyian/flutter/bin/flutter` (use `--no-pub` for offline tests/analyze).
- Verify UI & architecture invariants with:
  `flutter test --no-pub test/architecture_invariants_test.dart test/ui/dark_theme_ui_fixes_test.dart`
- Do not modify TTS/audio/parser business logic during UI/settings tasks.
- External ExFAT volumes may create `._*` AppleDouble files; ignore them and exclude them when zipping IPAs (`COPYFILE_DISABLE=1 zip -x "*/._*" "._*" "*.DS_Store"`).
- Unsigned iOS IPA build: `flutter build ios --release --no-codesign`, then zip `build/ios/iphoneos/Runner.app` inside `Payload/`.
- Matcha local TTS is single-speaker (`sid=0`); multi-speaker selection requires Online API mode.
