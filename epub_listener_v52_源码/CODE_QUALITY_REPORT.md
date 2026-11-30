# EPUB Listener v52 代码质量与重构报告

**分析日期**：2026-11-30  
**报告范围**：本轮播放链路与本地 TTS 服务重构  
**版本**：1.0.0+53

## 结论

本轮已完成针对音频播放和本地 TTS 的职责拆分、异步生命周期隔离和错误反馈改造。原报告中关于“342 个函数”、精确循环复杂度、const 使用比例和总体评分的结论没有可靠的工具统计依据，已从本报告删除。

验证结果以本轮最终代码的实际命令输出为准。Flutter 静态分析和完整测试均已执行。真实 sherpa-onnx 模型推理、iOS 真机播放和未签名 IPA 构建仍需要设备与 CocoaPods 环境验证。

## 本轮完成的修改

### 1. 播放调度职责拆分

`BookAudioHandler` 保留公开音频处理器 API，并将具体流程委托给现有及新增组件。

- `ChapterNavigationService` 负责查找下一章、跳过成功读取的空章节，并区分临时文件读取失败与格式错误。
- `SentenceAudioPreparer` 负责预加载切换、WAV 缓存命中、合成重试和播放器音源加载。
- `SentenceQueue` 继续负责句子位置、epoch 抢占和连续失败熔断。
- `DualPlayerController` 负责双播放器槽位、预加载和播放错误回调。
- `WavCacheCoordinator`、`ChapterCacheManager`、`PlaybackProgressCoordinator` 和 `SleepTimerController` 保持各自已有职责。

`_playCurrent()` 的缓存、合成、音源加载和播放切换流程已通过 `SentenceAudioPreparer` 降低耦合。章节切换流程已通过 `ChapterNavigationService` 复用。

### 2. TTS 服务职责拆分

`TtsIsolateService` 现在作为协调门面，具体工作由以下组件完成。

- `TtsWorker` 管理单个 isolate 的启动、通信、退出、错误收尾和原生引擎释放。
- `TtsTaskQueue` 管理高低优先级任务、FIFO 顺序、取消和关闭时的 Future 收尾。
- `TtsWavCache` 管理确定性缓存路径、WAV 校验、临时文件、原子发布和缓存清理。

每次引擎初始化和重载使用 generation 隔离。旧 worker 的晚到结果不会发布到新队列，也不会触发新一代性能回调。缓存文件在临时写入完成且代次仍有效后才发布。

### 3. 错误反馈与恢复

- 章节临时文件读取失败最多重试一次，失败耗尽后通过 `lastErrorNotifier` 通知用户，并保留当前位置。
- WAV 合成遇到网络中断或超时最多重试一次。模型配置、鉴权和格式错误直接反馈，不做无效重试。
- 播放器异步 `play()` 失败会进入统一错误停止流程，并更新错误提示。
- 句子连续失败仍使用原有阈值，达到阈值后停止播放并提示用户。
- `stop()`、`pause()`、切书、TTS 重载和 dispose 会使旧的异步播放流程失效。
- 试听使用捕获的 epoch，停止或切书后不会继续加载或播放旧试听音源。
- 预加载任务使用独立操作代次，在合成、停止备用槽位和挂载音源的异步边界检查有效性，避免旧任务覆盖新任务。

### 4. 测试覆盖

本轮新增或补充了以下测试范围。

- 章节导航测试 6 项。
- 句子音源准备测试 4 项。
- TTS 任务队列测试 4 项。
- TTS isolate 服务测试 5 项。
- TTS WAV 缓存测试 5 项。

测试覆盖空章节跳过、临时读取重试、任务取消、优先级队列、worker 重载、dispose 收尾、旧代结果隔离、缓存原子写入和临时文件清理。

## 验证记录

使用项目内 Flutter SDK 执行：

```bash
/Users/qianyian/flutter/bin/flutter analyze
/Users/qianyian/flutter/bin/flutter test
```

最终验证结果：

- `flutter analyze`：无问题。
- `flutter test`：141 项测试通过。

## 仍需设备环境验证的内容

- sherpa-onnx Matcha 模型文件在真实设备上的加载和推理。
- iOS 前后台切换、音频中断、蓝牙路由变化和双播放器无缝切换。
- CocoaPods 安装完成后的 `flutter build ios --release --no-codesign`。
- 从 `Runner.app` 打包生成未签名 IPA。

当前工作区没有成功生成新的未签名 IPA。此前构建被 CocoaPods 缺失阻塞，因此不能把 IPA 构建描述为已完成。

## 说明

本报告不使用未经静态分析工具或测试结果支持的精确复杂度、函数数量、代码评分和架构评级。后续若需要量化复杂度，应使用固定版本的分析工具生成可复现结果，并将工具版本、命令和原始输出一并保存。
