import EpubCoreBindings
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: LibraryStore

    private struct EngineOption: Identifiable {
        let mode: TtsEngineMode
        let title: String
        var id: TtsEngineMode { mode }
    }

    private let engineOptions: [EngineOption] = [
        EngineOption(mode: .offlineKokoro, title: "本地语音"),
        EngineOption(mode: .system, title: "系统语音"),
        EngineOption(mode: .onlineApi, title: "在线语音"),
    ]

    var body: some View {
        Form {
            Section("朗读引擎") {
                ForEach(engineOptions) { option in
                    let selected = store.settings.tts.mode == option.mode
                    Button {
                        store.settings.tts.mode = option.mode
                        store.saveSettings()
                    } label: {
                        HStack {
                            Text(option.title)
                                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? LGToken.accent : LGToken.inkPrimary)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(LGToken.accent)
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(selected ? LGToken.accentSoft : LGToken.panel)
                }

                HStack {
                    Text("状态")
                        .foregroundStyle(LGToken.inkSecondary)
                    Spacer()
                    Text(engineReady ? "已就绪" : "未就绪")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(engineReady ? LGToken.statusReady : LGToken.statusWarning)
                }
                .listRowBackground(LGToken.panel)

                if store.settings.tts.mode == .offlineKokoro {
                    Picker("音色", selection: Binding<String>(
                        get: { store.settings.tts.kokoroVoice },
                        set: {
                            store.settings.tts.kokoroVoice = $0
                            store.saveSettings()
                        }
                    )) {
                        ForEach(store.curatedVoices, id: \.self) { voice in
                            Text(VoiceLabel.displayName(voice)).tag(voice)
                        }
                    }
                    .listRowBackground(LGToken.panel)
                } else if store.settings.tts.mode == .onlineApi {
                    Picker("服务商", selection: Binding<TtsApiProvider>(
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
                        Text("通义语音").tag(TtsApiProvider.qwen)
                    }
                    .listRowBackground(LGToken.panel)

                    TextField("接口地址", text: Binding(
                        get: { store.settings.tts.baseUrl },
                        set: { store.settings.tts.baseUrl = $0; store.saveSettings() }
                    ))
                    .listRowBackground(LGToken.panel)

                    SecureField("密钥", text: Binding(
                        get: { store.settings.tts.apiKey },
                        set: { store.settings.tts.apiKey = $0; store.saveSettings() }
                    ))
                    .listRowBackground(LGToken.panel)

                    TextField("模型", text: Binding(
                        get: { store.settings.tts.model },
                        set: { store.settings.tts.model = $0; store.saveSettings() }
                    ))
                    .listRowBackground(LGToken.panel)

                    TextField("音色", text: Binding(
                        get: { store.settings.tts.voice },
                        set: { store.settings.tts.voice = $0; store.saveSettings() }
                    ))
                    .listRowBackground(LGToken.panel)
                }

                HStack {
                    Button(store.isSynthesizing ? "合成中…" : "测试发音") {
                        store.testVoice()
                    }
                    .foregroundStyle(LGToken.accent)
                    .disabled(store.isSynthesizing)
                    Spacer()
                    if let banner = store.statusBanner {
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(LGToken.inkSecondary)
                    }
                }
                .listRowBackground(LGToken.panel)
            }

            Section("阅读排版") {
                VStack(alignment: .leading) {
                    Text("正文字号 (\(Int(store.settings.fontSize)) pt)")
                        .foregroundStyle(LGToken.inkPrimary)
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
                    .tint(LGToken.accent)
                }
                .listRowBackground(LGToken.panel)

                Toggle("整篇阅读视图", isOn: Binding(
                    get: { store.settings.readerMode },
                    set: {
                        store.settings.readerMode = $0
                        store.saveSettings()
                    }
                ))
                .tint(LGToken.accent)
                .listRowBackground(LGToken.panel)
            }
        }
        .scrollContentBackground(.hidden)
        .background(LGToken.background)
        #if os(macOS)
        .formStyle(.grouped)
        .frame(width: 520, height: 460)
        #endif
    }

    private var engineReady: Bool {
        switch store.settings.tts.mode {
        case .offlineKokoro:
            return store.isKokoroBundled
        case .system:
            return true
        case .onlineApi:
            return !store.settings.tts.baseUrl.trimmingCharacters(in: .whitespaces).isEmpty
                && !store.settings.tts.apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }
}
