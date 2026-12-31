import EpubCoreBindings
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: LibraryStore

    private struct EngineOption: Identifiable {
        let mode: TtsEngineMode
        let title: String
        let subtitle: String
        let icon: String
        var id: TtsEngineMode { mode }
    }

    private struct AppearanceOption: Identifiable {
        let mode: AppearanceMode
        let title: String
        let icon: String
        var id: AppearanceMode { mode }
    }

    private let engineOptions: [EngineOption] = [
        EngineOption(mode: .offlineKokoro, title: "Kokoro", subtitle: "离线朗读", icon: "waveform"),
        EngineOption(mode: .offlineZipVoice, title: "ZipVoice", subtitle: "离线克隆", icon: "sparkles"),
        EngineOption(mode: .system, title: "系统语音", subtitle: "无需下载", icon: "speaker.wave.2"),
        EngineOption(mode: .onlineApi, title: "在线语音", subtitle: "联网合成", icon: "cloud"),
    ]

    private let appearanceOptions: [AppearanceOption] = [
        AppearanceOption(mode: .system, title: "跟随系统", icon: "circle.lefthalf.filled"),
        AppearanceOption(mode: .light, title: "浅色", icon: "sun.max"),
        AppearanceOption(mode: .dark, title: "深色", icon: "moon"),
    ]

    var body: some View {
        List {
            // MARK: - 朗读引擎
            Section("朗读引擎") {
                ForEach(engineOptions) { option in
                    let selected = store.settings.tts.mode == option.mode
                    Button {
                        store.settings.tts.mode = option.mode
                        store.saveSettings()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.icon)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(selected ? LGToken.accent : LGToken.inkSecondary)
                                .frame(width: 24, alignment: .center)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.title)
                                    .font(.system(size: 15, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? LGToken.accent : LGToken.inkPrimary)
                                Text(option.subtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(LGToken.inkTertiary)
                            }

                            Spacer()

                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(LGToken.accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(selected ? LGToken.accentSoft : LGToken.card)
                }

                // 状态 + 试听合并为一行
                HStack(spacing: 10) {
                    Circle()
                        .fill(engineReady ? LGToken.statusReady : LGToken.statusWarning)
                        .frame(width: 7, height: 7)
                    Text(engineReady ? "已就绪" : "未就绪")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(engineReady ? LGToken.inkPrimary : LGToken.statusWarning)
                    if let banner = store.statusBanner {
                        Text(banner)
                            .font(.system(size: 12))
                            .foregroundStyle(LGToken.inkTertiary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        store.testVoice()
                    } label: {
                        HStack(spacing: 4) {
                            if store.isSynthesizing {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(LGToken.accent)
                            } else {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            Text(store.isSynthesizing ? "合成中" : "试听")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(LGToken.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(LGToken.accentSoft))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isSynthesizing)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(LGToken.card)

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
                    .foregroundStyle(LGToken.inkPrimary)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(LGToken.card)
                } else if store.settings.tts.mode == .offlineZipVoice {
                    Picker("音色", selection: Binding<String>(
                        get: { store.settings.tts.zipvoiceVoice },
                        set: {
                            store.settings.tts.zipvoiceVoice = $0
                            store.saveSettings()
                        }
                    )) {
                        ForEach(store.zipvoiceVoices, id: \.self) { voice in
                            Text(VoiceLabel.displayName(voice)).tag(voice)
                        }
                    }
                    .foregroundStyle(LGToken.inkPrimary)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(LGToken.card)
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
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(LGToken.card)

                    TextField("接口地址", text: Binding(
                        get: { store.settings.tts.baseUrl },
                        set: { store.settings.tts.baseUrl = $0; store.saveSettings() }
                    ))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)

                    SecureField("密钥", text: Binding(
                        get: { store.settings.tts.apiKey },
                        set: { store.settings.tts.apiKey = $0; store.saveSettings() }
                    ))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)

                    TextField("模型", text: Binding(
                        get: { store.settings.tts.model },
                        set: { store.settings.tts.model = $0; store.saveSettings() }
                    ))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)

                    TextField("音色", text: Binding(
                        get: { store.settings.tts.voice },
                        set: { store.settings.tts.voice = $0; store.saveSettings() }
                    ))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)
                }
            }

            // MARK: - 阅读排版
            Section("阅读排版") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("正文字号")
                            .font(.system(size: 15))
                            .foregroundStyle(LGToken.inkPrimary)
                        Spacer()
                        Text("\(Int(store.settings.fontSize)) pt")
                            .font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(LGToken.inkSecondary)
                    }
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
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(LGToken.card)

                Toggle("整篇阅读视图", isOn: Binding(
                    get: { store.settings.readerMode },
                    set: {
                        store.settings.readerMode = $0
                        store.saveSettings()
                    }
                ))
                .font(.system(size: 15))
                .foregroundStyle(LGToken.inkPrimary)
                .tint(LGToken.accent)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .listRowBackground(LGToken.card)
            }

            // MARK: - 外观
            Section("外观") {
                ForEach(appearanceOptions) { option in
                    let selected = store.settings.appearance == option.mode
                    Button {
                        store.settings.appearance = option.mode
                        store.saveSettings()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.icon)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(selected ? LGToken.accent : LGToken.inkSecondary)
                                .frame(width: 24, alignment: .center)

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
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(selected ? LGToken.accentSoft : LGToken.card)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 40)
        #else
        .listStyle(.inset)
        .frame(width: 520, height: 500)
        #endif
        .scrollContentBackground(.hidden)
        .background(LGToken.background)
        .tint(LGToken.accent)
    }

    private var engineReady: Bool {
        switch store.settings.tts.mode {
        case .offlineKokoro:
            return store.isKokoroBundled
        case .offlineZipVoice:
            return store.isZipVoiceBundled
        case .system:
            return true
        case .onlineApi:
            return !store.settings.tts.baseUrl.trimmingCharacters(in: .whitespaces).isEmpty
                && !store.settings.tts.apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }
}
