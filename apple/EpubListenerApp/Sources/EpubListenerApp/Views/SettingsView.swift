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

    private let engineOptions: [EngineOption] = [
        EngineOption(mode: .offlineKokoro, title: "Kokoro", subtitle: "离线朗读", icon: "waveform"),
        EngineOption(mode: .offlineZipVoice, title: "ZipVoice", subtitle: "离线克隆", icon: "sparkles"),
        EngineOption(mode: .system, title: "系统语音", subtitle: "无需下载", icon: "speaker.wave.2"),
        EngineOption(mode: .onlineApi, title: "在线语音", subtitle: "联网合成", icon: "cloud"),
    ]

    var body: some View {
        List {
            // MARK: - 朗读引擎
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
                                            Text(engineReady ? "已就绪" : "未就绪")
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

                // 音色 + 试听（紧凑合并）
                if store.settings.tts.mode == .offlineKokoro {
                    HStack(spacing: 10) {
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

                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(LGToken.card)
                } else if store.settings.tts.mode == .offlineZipVoice {
                    HStack(spacing: 10) {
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

                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                    .listRowBackground(LGToken.card)
                } else if store.settings.tts.mode == .system {
                    HStack {
                        Text(store.statusBanner ?? "系统自带语音")
                            .font(.system(size: 14))
                            .foregroundStyle(LGToken.inkSecondary)
                            .lineLimit(1)
                        Spacer()
                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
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

                    HStack(spacing: 10) {
                        TextField("音色", text: Binding(
                            get: { store.settings.tts.voice },
                            set: { store.settings.tts.voice = $0; store.saveSettings() }
                        ))
                        previewVoiceButton
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(LGToken.card)
                }
            } header: {
                sectionHeader("朗读引擎")
            }

            // MARK: - 阅读排版
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    // 所见即所得字号实时预览
                    Text("静下来听一本书，时间会走得慢一些。微风吹过山谷，带来松针的清香。")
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
                        Text("正文字号")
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

                Toggle("整篇阅读视图", isOn: Binding(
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
                sectionHeader("阅读排版")
            }

            // MARK: - 外观（横向三联迷你缩略卡）
            Section {
                HStack(spacing: 12) {
                    AppearanceThumbnailButton(
                        mode: .system,
                        title: "跟随系统",
                        selected: store.settings.appearance == .system
                    ) {
                        store.settings.appearance = .system
                        store.saveSettings()
                    }
                    AppearanceThumbnailButton(
                        mode: .light,
                        title: "浅色",
                        selected: store.settings.appearance == .light
                    ) {
                        store.settings.appearance = .light
                        store.saveSettings()
                    }
                    AppearanceThumbnailButton(
                        mode: .dark,
                        title: "深色",
                        selected: store.settings.appearance == .dark
                    ) {
                        store.settings.appearance = .dark
                        store.saveSettings()
                    }
                }
                .padding(.vertical, 6)
                .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                .listRowBackground(LGToken.card)
            } header: {
                sectionHeader("外观")
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .environment(\.defaultMinListRowHeight, 40)
        #else
        .listStyle(.inset)
        .frame(width: 520, height: 540)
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
                        .font(.system(size: 9, weight: .semibold))
                }
                Text(store.isSynthesizing ? "合成中" : "试听")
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

/// Mini iOS-style appearance preview card (System / Light / Dark)
private struct AppearanceThumbnailButton: View {
    let mode: AppearanceMode
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                previewCanvas
                    .frame(height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                selected ? LGToken.accent : LGToken.cardSubtleBorder,
                                lineWidth: selected ? 2 : 1
                            )
                    )

                HStack(spacing: 4) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(LGToken.accent)
                    }
                    Text(title)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? LGToken.inkPrimary : LGToken.inkSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var previewCanvas: some View {
        switch mode {
        case .light:
            miniPage(
                bg: Color(red: 242/255, green: 242/255, blue: 247/255),
                card: .white,
                linePrimary: Color(red: 28/255, green: 28/255, blue: 30/255),
                lineSecondary: Color(red: 28/255, green: 28/255, blue: 30/255).opacity(0.28)
            )
        case .dark:
            miniPage(
                bg: Color(red: 19/255, green: 19/255, blue: 20/255),
                card: Color(red: 36/255, green: 37/255, blue: 39/255),
                linePrimary: Color(red: 245/255, green: 245/255, blue: 247/255),
                lineSecondary: Color(red: 245/255, green: 245/255, blue: 247/255).opacity(0.28)
            )
        case .system:
            HStack(spacing: 0) {
                miniPage(
                    bg: Color(red: 242/255, green: 242/255, blue: 247/255),
                    card: .white,
                    linePrimary: Color(red: 28/255, green: 28/255, blue: 30/255),
                    lineSecondary: Color(red: 28/255, green: 28/255, blue: 30/255).opacity(0.28)
                )
                miniPage(
                    bg: Color(red: 19/255, green: 19/255, blue: 20/255),
                    card: Color(red: 36/255, green: 37/255, blue: 39/255),
                    linePrimary: Color(red: 245/255, green: 245/255, blue: 247/255),
                    lineSecondary: Color(red: 245/255, green: 245/255, blue: 247/255).opacity(0.28)
                )
            }
        }
    }

    private func miniPage(bg: Color, card: Color, linePrimary: Color, lineSecondary: Color) -> some View {
        ZStack(alignment: .topLeading) {
            bg
            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(linePrimary.opacity(0.75))
                    .frame(width: 20, height: 4)
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(linePrimary.opacity(0.55))
                        .frame(height: 3)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(lineSecondary)
                        .frame(width: 28, height: 3)
                }
                .padding(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(card))
            }
            .padding(6)
        }
    }
}
