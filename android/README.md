# Android (Jetpack Compose + UniFFI)

运行根目录的 `./scripts/gen-kotlin.sh` 即可将 `crates/epub-core` 的 Kotlin UniFFI 绑定自动生成到：

`android/app/src/main/java/uniffi/epub_core/epub_core.kt`

## 交叉编译 `.so`（arm64-v8a）

```bash
rustup target add aarch64-linux-android
cargo install cargo-ndk
cargo ndk -t arm64-v8a -o android/app/src/main/jniLibs build --release -p epub-core
```

随后在 Android Studio Gradle 工程中引入 `net.java.dev.jna:jna:<version>@aar`（UniFFI Kotlin 运行时）以及 `androidx.media3`（后台播放与锁屏 `MediaSession`），即可像 `ReaderScreen.kt` 那样直接调用 `EpubCoreEngine`。
