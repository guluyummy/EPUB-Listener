import EpubCoreBindings
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: LibraryStore

    var body: some View {
        Form {
            Section("朗读引擎") {
                Picker("引擎模式", selection: Binding<TtsEngineMode>(
                    get: { store.settings.tts.mode },
                    set: {
                        store.settings.tts.mode = $0
                        store.saveSettings()
                    }
                )) {
                    Text("Kokoro CoreML").tag(TtsEngineMode.offlineKokoro)
                    Text("系统语音").tag(TtsEngineMode.system)
                    Text("在线 API").tag(TtsEngineMode.onlineApi)
                }
                .pickerStyle(.segmented)

                if store.settings.tts.mode == .offlineKokoro {
                    HStack {
                        Label(
                            store.isKokoroBundled
                                ? "已内置 Kokoro-82M v1.1-zh CoreML（ANE 加速）"
                                : "未检测到内置模型（首次合成将按需加载）",
                            systemImage: store.isKokoroBundled ? "checkmark.seal.fill" : "exclamationmark.triangle"
                        )
                        .font(.caption)
                        .foregroundStyle(store.isKokoroBundled ? LGToken.accentEmerald : LGToken.accentAmber)
                    }

                    Picker("内置音色（10 款精选）", selection: Binding<String>(
                        get: { store.settings.tts.kokoroVoice },
                        set: {
                            store.settings.tts.kokoroVoice = $0
                            store.saveSettings()
                        }
                    )) {
                        ForEach(store.curatedVoices, id: \.self) { voice in
                            Text(voiceDisplayName(voice)).tag(voice)
                        }
                    }
                } else if store.settings.tts.mode == .onlineApi {
                    Picker("接口协议", selection: Binding<TtsApiProvider>(
                        get: { store.settings.tts.provider },
                        set: { provider in
                            store.settings.tts.provider = provider
                            if provider == .qwen {
                                store.settings.tts.baseUrl = "https://dashscope.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation"
                                store.settings.tts.model = "qwen3-tts-flash"
                                store.settings.tts.voice = "Cherry"
                            } else {
                                store.settings.tts.baseUrl = "https://api.openai.com/v1/audio/speech"
                                store.settings.tts.model = "tts-1"
                                store.settings.tts.voice = "alloy"
                            }
                            store.saveSettings()
                        }
                    )) {
                        Text("OpenAI 兼容").tag(TtsApiProvider.openAi)
                        Text("阿里云百炼 Qwen").tag(TtsApiProvider.qwen)
                    }

                    TextField("API URL", text: Binding(
                        get: { store.settings.tts.baseUrl },
                        set: { store.settings.tts.baseUrl = $0; store.saveSettings() }
                    ))
                    SecureField("API Key", text: Binding(
                        get: { store.settings.tts.apiKey },
                        set: { store.settings.tts.apiKey = $0; store.saveSettings() }
                    ))
                    TextField("模型名称", text: Binding(
                        get: { store.settings.tts.model },
                        set: { store.settings.tts.model = $0; store.saveSettings() }
                    ))
                    TextField("音色", text: Binding(
                        get: { store.settings.tts.voice },
                        set: { store.settings.tts.voice = $0; store.saveSettings() }
                    ))
                }

                HStack {
                    Button(store.isSynthesizing ? "合成中…" : "测试发音") {
                        store.testVoice()
                    }
                    .disabled(store.isSynthesizing)
                    Spacer()
                    if let banner = store.statusBanner {
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("阅读排版") {
                VStack(alignment: .leading) {
                    Text("正文字号 (\(Int(store.settings.fontSize)) pt)")
                    Slider(
                        value: Binding(
                            get: { Double(store.settings.fontSize) },
                            set: {
                                store.settings.fontSize = Float($0)
                                store.saveSettings()
                            }
                        ),
                        in: 14...26,
                        step: 1
                    )
                }

                Toggle("整篇阅读视图", isOn: Binding(
                    get: { store.settings.readerMode },
                    set: {
                        store.settings.readerMode = $0
                        store.saveSettings()
                    }
                ))
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        .frame(width: 520, height: 420)
        #endif
    }

    private func voiceDisplayName(_ id: String) -> String {
        switch id {
        case "zf_001": return "中文女声 01 (zf_001 · 默认)"
        case "zf_002": return "中文女声 02 (zf_002)"
        case "zf_003": return "中文女声 03 (zf_003)"
        case "zf_004": return "中文女声 04 (zf_004)"
        case "zf_005": return "中文女声 05 (zf_005)"
        case "zm_009": return "中文男声 09 (zm_009)"
        case "zm_010": return "中文男声 10 (zm_010)"
        case "zm_011": return "中文男声 11 (zm_011)"
        case "af_maple": return "英文女声 Maple (af_maple)"
        case "af_sol": return "英文女声 Sol (af_sol)"
        default: return id
        }
    }
}
