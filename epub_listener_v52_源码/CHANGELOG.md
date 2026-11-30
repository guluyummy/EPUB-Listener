# epub_listener 更新汇总

本文档汇总了 `epub_listener`（离线 + 可选在线 API 听书软件）在近期迭代中的全部功能新增、问题修复、架构重构与性能优化。

---

## 一、音质与语音合成优化

1. **修复音频底噪与沙沙声（`lib/utils/wav_util.dart`）**
   - 引入 DC Blocker（55 Hz 一阶高通）消除直流偏置。
   - 引入二阶 Butterworth 低通滤波（截止频率放宽至 `9.5 kHz`），抑制 INT8 声码器高频量化嘶声，同时保留英文清辅音与人声泛音。
   - 增加 `0.95` 安全增益、头尾淡入淡出（`5 ms / 12 ms`）与 TPDF 抖动，消除爆破音削波与量化台阶失真。
2. **新增 3 档「音质处理」开关**
   - 支持 `关闭去噪` / `轻度去嘶声`（默认）/ `深度降噪` 三档切换，设置页即时生效。
   - 默认 `轻度去嘶声` 不启用噪声门限，避免切断轻声字尾与字间连读气口。
3. **修复 Kokoro 中英混读（`lib/models/kokoro_model_config.dart`）**
   - 修复 `language` 默认硬编码为 `'zh'` 导致英文单词无法朗读的问题，改为空字符串 `''` 后由 `kokoro-multi-lang-v1_1` 配合 `lexicon-gb-en.txt`、`lexicon-us-en.txt`、`lexicon-zh.txt` 与 `espeak-ng-data` 自动路由中英文。

---

## 二、性能、线程调度与播放流畅度

1. **Windows 物理大核（P-Core）亲和性锁定（`lib/utils/windows_cpu_affinity.dart`）**
   - 启动时通过 Windows `GetSystemCpuSetInformation` + `SetProcessAffinityMask` 自动将进程锁定到最高能效等级的物理大核，避免 ONNX Runtime 线程被调度到能效核（E-Core）引发同步拖慢与卡顿。
2. **双优先级 TTS 队列与 N+5 预合成窗口**
   - 前台滑动预合成窗口设为 `N+5`，并在启动前台预合成前自动暂停整章后台缓存（`ChapterCacheManager.stop()`），确保前台播放窗口享有绝对最高优先级，消除两个任务在同一个 TTS Isolate 内的队列争抢。
3. **消除切句路径同步 I/O 阻塞**
   - 将 `WavCacheCoordinator.getCachedPath` 与 `BookAudioHandler` 切句路径中的 `existsSync()` 全部替换为异步 `await File.exists()`，避免阻塞 UI 主线程。
4. **Windows 端播放器兼容修复**
   - 接入 `just_audio_windows 0.2.3`，并在 `windows/CMakeLists.txt` 添加 `/utf-8` 编译选项。
   - 修复 Windows `WinRT MediaPlayer` 每次 `setFilePath` 后倍速重置为 `1.0` 的问题。
   - 解除 `await _player.play()` 对后续 `_prefetchAhead` 预合成的阻塞。
5. **切句耗时日志**
   - 新增 `[Perf] 句#index | 缓存命中 | 合成耗时 | 切句起播耗时` 调试日志，方便定位卡顿来源。

---

## 三、格式支持与在线引擎扩展

1. **新增 TXT 电子书支持（`lib/services/txt_book_parser.dart`）**
   - 基于 `charset` 自动识别 UTF-8 / UTF-16 / GBK 等常见编码。
   - 支持正则自动识别中英文章节标题，无明显章节标识时按 5000 字自动分段。
2. **新增在线 TTS API 模式（`lib/models/tts_api_config.dart`、`lib/services/online_tts_service.dart`）**
   - 支持 Qwen-TTS（百炼多模态格式）与 OpenAI `/v1/audio/speech` 兼容接口。
   - 在 `AndroidManifest.xml` 补充 `INTERNET` 权限，支持本地离线与在线 API 随时切换。

---

## 四、界面交互与功能完善

1. **音乐软件式歌词居中滚动（`lib/ui/widgets/sentence_list_view.dart`）**
   - 将当前播放句子的 `Scrollable.ensureVisible` 对齐设为 `0.5`（屏幕正中），并结合 `LayoutBuilder` 动态增加上下 `38%` 视口高度留白，使首尾句也能居中显示。
   - 加入 `GlobalKey` 滑动窗口裁剪，避免长章节内存占用持续增长。
2. **播放控制与辅助功能**
   - 新增语速 `+ / -` 微调按钮、空闲整章后台缓存（`ChapterCacheManager`）与睡眠定时（`SleepTimerController`，支持倒计时与「播完本章停止」）。
3. **设置页增强**
   - 新增 Material 3 主题配色选择、正文字号调节（14~26）、CPU 推理线程数切换（2/4/6/8 核）、音频缓存统计与一键清空。

---

## 五、代码架构重构

- 拆分过长核心文件：独立出 `KokoroModelConfig`（`lib/models/kokoro_model_config.dart`）、`tts_types.dart`（`lib/services/tts_types.dart`）与 `WavCacheCoordinator`（`lib/services/wav_cache_coordinator.dart`），降低单文件复杂度，提升可维护性。

---

## 六、最新验证与桌面端产物

- **静态分析**：`flutter analyze` 通过（`No issues found!`）
- **单元测试**：`flutter test` 全部 66 项测试通过
- **最新 Windows Release 产物**：`C:\Users\qian2\Desktop\听书-v0.1.0-Windows-v14\epub_listener.exe`
