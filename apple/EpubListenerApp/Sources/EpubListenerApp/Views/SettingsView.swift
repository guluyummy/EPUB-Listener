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

    private var engineOptions: [EngineOption] {
        let l10n = store.l10n
        return [
            EngineOption(mode: .offlineKokoro, title: "Kokoro", subtitle: l10n.t("离线多音色", "Offline Multi-Voice"), icon: "waveform"),
            EngineOption(mode: .offlineMatcha, title: "Matcha", subtitle: l10n.t("离线清晰", "Offline Crisp"), icon: "waveform.path"),
            EngineOption(mode: .system, title: l10n.t("系统语音", "System Voice"), subtitle: l10n.t("无需下载", "Built-in OS"), icon: "speaker.wave.2"),
            EngineOption(mode: .onlineApi, title: l10n.t("在线语音", "Online API"), subtitle: l10n.t("联网合成", "Cloud / Local Server"), icon: "cloud"),
        ]
    }

    var body: some View {
        let l10n = store.l10n

        List {
            // MARK: - 朗读引擎 / Speech Engine
            Section {
                ForEach(engineOptions) { option in
                    let selected = store.settings.tts.mode == option.mode
                    Button {
                        store.settings.tts.mode = option.mode
                        store.saveSettings()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: option.icon)
                                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? LGToken.accent : LGToken.inkSecondary)
                                .frame(width: 24, alignment: .center)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(option.title)
                                        .font(.system(size: 15, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(LGToken.inkPrimary)

                                    if selected {
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(engineReady ? LGToken.statusReady : LGToken.statusWarning)
                                                .frame(width: 5, height: 5)
                                            Text(engineReady ? l10n.t("已就绪", "Ready") : l10n.t("未就绪", "Not Ready"))
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(engineReady ? LGToken.inkSecondary : LGToken.statusWarning)
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(LGToken.accentSoft))
                                    }
                                }
                                Text(option.subtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(LGToken.inkTertiary)
                            }
                            .alignmentGuide(.listRowSeparatorLeading) { d in d[.leading] }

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
                    .listRowBackground(LGToken.card)
                }

                // 音色 + 试听 / Voice + Preview
                if store.settings.tts.mode == .offlineKokoro {
                    HStack(spacing: 10) {
                        Picker(l10n.t("音色", "Voice"), selection: Binding<String>(
                            get: { store.settings.tts.kokoroVoice },
                            set: {
                                store.settings.tts.kokoroVoice = $0
                                store.saveSettings()
                            }
                        )) {
                            ForEach(store.curatedVoices, id: \.self) { voice in
                                Text(l10n.voiceName(voice)).tag(voice)
                            }
                        }
                        .foregroundStyle(LGToken.inkPrimary)

                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(LGToken.card)
                } else if store.settings.tts.mode == .offlineMatcha {
                    HStack {
                        Text(store.statusBanner ?? l10n.t("标准清晰女声", "Standard crisp voice"))
                            .font(.system(size: 14))
                            .foregroundStyle(LGToken.inkSecondary)
                            .lineLimit(1)
                        Spacer()
                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)
                } else if store.settings.tts.mode == .system {
                    HStack {
                        Text(store.statusBanner ?? l10n.t("系统自带语音", "System default voice"))
                            .font(.system(size: 14))
                            .foregroundStyle(LGToken.inkSecondary)
                            .lineLimit(1)
                        Spacer()
                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)
                } else if store.settings.tts.mode == .onlineApi {
                    Picker(l10n.t("服务商", "Provider"), selection: Binding<TtsApiProvider>(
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
                        Text(l10n.t("OpenAI 兼容", "OpenAI Compatible")).tag(TtsApiProvider.openAi)
                        Text(l10n.t("通义语音", "Qwen TTS")).tag(TtsApiProvider.qwen)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(LGToken.card)

                    TextField(l10n.t("接口地址", "Base URL"), text: Binding(
                        get: { store.settings.tts.baseUrl },
                        set: { store.settings.tts.baseUrl = $0; store.saveSettings() }
                    ))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)

                    SecureField(l10n.t("密钥", "API Key"), text: Binding(
                        get: { store.settings.tts.apiKey },
                        set: { store.settings.tts.apiKey = $0; store.saveSettings() }
                    ))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)

                    TextField(l10n.t("模型", "Model"), text: Binding(
                        get: { store.settings.tts.model },
                        set: { store.settings.tts.model = $0; store.saveSettings() }
                    ))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)

                    HStack(spacing: 10) {
                        TextField(l10n.t("音色", "Voice"), text: Binding(
                            get: { store.settings.tts.voice },
                            set: { store.settings.tts.voice = $0; store.saveSettings() }
                        ))
                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)
                }
            } header: {
                sectionHeader(l10n.t("朗读引擎", "Speech Engine"))
            }

            // MARK: - 阅读排版 / Reading
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(l10n.previewSample)
                        .font(.system(size: CGFloat(store.settings.fontSize), design: .serif))
                        .foregroundStyle(LGToken.inkPrimary)
                        .lineSpacing(5)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(LGToken.background)
                        )

                    HStack {
                        Text(l10n.t("正文字号", "Font Size"))
                            .font(.system(size: 14))
                            .foregroundStyle(LGToken.inkPrimary)
                        Spacer()
                        Text("\(Int(store.settings.fontSize)) pt")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(LGToken.inkSecondary)
                    }

                    HStack(spacing: 10) {
                        Text("A")
                            .font(.system(size: 12, weight: .medium, design: .serif))
                            .foregroundStyle(LGToken.inkTertiary)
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
                        Text("A")
                            .font(.system(size: 18, weight: .medium, design: .serif))
                            .foregroundStyle(LGToken.inkSecondary)
                    }
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 10, trailing: 16))
                .listRowBackground(LGToken.card)

                Toggle(l10n.t("整篇阅读视图", "Full Page View"), isOn: Binding(
                    get: { store.settings.readerMode },
                    set: {
                        store.settings.readerMode = $0
                        store.saveSettings()
                    }
                ))
                .font(.system(size: 15))
                .foregroundStyle(LGToken.inkPrimary)
                .tint(LGToken.statusReady)
                .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                .listRowBackground(LGToken.card)
            } header: {
                sectionHeader(l10n.t("阅读排版", "Reading"))
            }

            // MARK: - 外观与语言 / Appearance & Language
            Section {
                HStack(spacing: 12) {
                    AppearanceThumbnailButton(
                        mode: .system,
                        title: l10n.t("跟随系统", "Auto"),
                        selected: store.settings.appearance == .system
                    ) {
                        store.settings.appearance = .system
                        store.saveSettings()
                    }
                    AppearanceThumbnailButton(
                        mode: .light,
                        title: l10n.t("浅色", "Light"),
                        selected: store.settings.appearance == .light
                    ) {
                        store.settings.appearance = .light
                        store.saveSettings()
                    }
                    AppearanceThumbnailButton(
                        mode: .dark,
                        title: l10n.t("深色", "Dark"),
                        selected: store.settings.appearance == .dark
                    ) {
                        store.settings.appearance = .dark
                        store.saveSettings()
                    }
                }
                .padding(.vertical, 6)
                .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                .listRowBackground(LGToken.card)

                Picker(l10n.t("界面语言", "Language"), selection: Binding<AppLanguage>(
                    get: { store.settings.language },
                    set: {
                        store.settings.language = $0
                        store.saveSettings()
                    }
                )) {
                    Text(l10n.t("跟随系统", "System")).tag(AppLanguage.system)
                    Text("简体中文").tag(AppLanguage.zh)
                    Text("English").tag(AppLanguage.en)
                }
                .foregroundStyle(LGToken.inkPrimary)
                .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                .listRowBackground(LGToken.card)
            } header: {
                sectionHeader(l10n.t("外观与语言", "Appearance & Language"))
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 40)
        #else
        .listStyle(.inset)
        .frame(width: 520, height: 560)
        #endif
        .scrollContentBackground(.hidden)
        .background(LGToken.background)
        .tint(LGToken.accent)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(LGToken.inkTertiary)
            .textCase(nil)
    }

    private var previewVoiceButton: some View {
        let l10n = store.l10n
        return Button {
            store.testVoice()
        } label: {
            HStack(spacing: 4) {
                if store.isSynthesizing {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(LGToken.accent)
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9, weight: .semibold))
                }
                Text(store.isSynthesizing ? l10n.t("合成中", "Synthesizing") : l10n.t("试听", "Preview"))
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(LGToken.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(LGToken.accentSoft))
        }
        .buttonStyle(.plain)
        .disabled(store.isSynthesizing)
    }

    private var engineReady: Bool {
        switch store.settings.tts.mode {
        case .offlineKokoro:
            return store.isKokoroBundled
        case .offlineMatcha:
            return store.isMatchaBundled
        case .system:
            return true
        case .onlineApi:
            return !store.settings.tts.baseUrl.trimmingCharacters(in: .whitespaces).isEmpty
                && !store.settings.tts.apiKey.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }
}
