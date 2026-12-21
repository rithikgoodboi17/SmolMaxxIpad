import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var store = WorkspaceStore()
    @State private var prompt = ""
    @State private var showImporter = false
    @State private var showSettings = false
    @State private var selectedTab = "Chat"
    @AppStorage("smolmax.context.tokens") private var contextTokens = 2048
    @AppStorage("smolmax.gpu.layers") private var gpuLayers = 0
    @AppStorage("smolmax.thinking.mode") private var thinkingMode = "Balanced"
    @AppStorage("smolmax.temperature") private var temperature = 0.7
    @AppStorage("smolmax.max.output") private var maxOutput = 512
    @AppStorage("smolmax.memory.summary") private var summarizeHistory = true

    private let ink = Color(red: 0.88, green: 0.91, blue: 0.98)
    private let muted = Color(red: 0.48, green: 0.54, blue: 0.65)
    private let accent = Color(red: 0.43, green: 0.66, blue: 1.0)

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.045, green: 0.055, blue: 0.085).ignoresSafeArea()
                VStack(spacing: 0) {
                    header
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            modelPanel
                            if selectedTab == "Chat" { chatPanel }
                            else { toolsPanel }
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                        .padding(.bottom, 24)
                    }
                    composer
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSettings) { settingsSheet }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first { store.importModel(url) }
                case .failure(let error): store.status = error.localizedDescription
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(accent.opacity(0.17)).frame(width: 42, height: 42)
                Image(systemName: "waveform.path").font(.system(size: 20, weight: .semibold)).foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("smolmax").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(ink)
                Text("LOCAL INTELLIGENCE").font(.system(size: 9, weight: .bold, design: .rounded)).tracking(1.8).foregroundStyle(muted)
            }
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ink).frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
            }
            Button { showImporter = true } label: {
                Image(systemName: "plus").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.black).frame(width: 42, height: 42)
                    .background(accent, in: RoundedRectangle(cornerRadius: 13))
            }
        }.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
    }

    private var modelPanel: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("MODEL WORKSPACE", systemImage: "cpu").font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundStyle(muted)
                Spacer()
                Text("ON DEVICE").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(Color.green)
            }
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12).fill(accent.opacity(0.13)).frame(width: 46, height: 46)
                    .overlay(Image(systemName: "cube.transparent").font(.system(size: 21)).foregroundStyle(accent))
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.modelName ?? "No model selected").font(.system(size: 15, weight: .semibold)).foregroundStyle(ink)
                    Text(store.modelDetail).font(.system(size: 11)).foregroundStyle(muted)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 6) {
                    Button { showImporter = true } label: {
                        Text(store.modelName == nil ? "Import" : "Change").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent).padding(.horizontal, 12).padding(.vertical, 8)
                            .background(accent.opacity(0.12), in: Capsule())
                    }
                    if store.modelName != nil {
                        Button { store.loadModel(contextSize: contextTokens, gpuLayers: gpuLayers == 0 ? 8 : gpuLayers) } label: {
                            HStack(spacing: 5) {
                                if store.isLoadingModel { ProgressView().controlSize(.mini) }
                                Text(store.isLoadingModel ? "Loading…" : (store.isModelLoaded ? "Loaded" : "Load model"))
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(store.isModelLoaded ? .green : ink)
                        }
                        .disabled(store.isLoadingModel || store.isModelLoaded)
                    }
                }
            }
            HStack(spacing: 8) {
                metric("CONTEXT", value: contextLabel)
                metric("GPU LAYERS", value: gpuLayers == 0 ? "Auto · 8" : String(gpuLayers))
                metric("MODE", value: "Local")
            }
            Text("llama.cpp runtime is integrated. Import a compatible GGUF model, then load it to begin local inference.")
                .font(.system(size: 10)).foregroundStyle(muted)
        }
        .padding(16).background(Color(red: 0.085, green: 0.10, blue: 0.145), in: RoundedRectangle(cornerRadius: 19))
        .overlay(RoundedRectangle(cornerRadius: 19).stroke(Color.white.opacity(0.055), lineWidth: 1))
    }

    private var contextLabel: String { contextTokens >= 1024 ? "\(contextTokens / 1024)K" : String(contextTokens) }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 8, weight: .bold)).tracking(0.8).foregroundStyle(muted)
            Text(value).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }

    private var chatPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Conversation").font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(ink)
                Spacer()
                Button("New chat") { store.clearChat() }.font(.system(size: 11, weight: .medium)).foregroundStyle(accent)
            }
            if store.messages.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A little more room to think.").font(.system(size: 25, weight: .semibold, design: .rounded)).foregroundStyle(ink)
                    Text("Your private, on-device AI workspace. Import a GGUF model to prepare your local setup.")
                        .font(.system(size: 13)).foregroundStyle(muted).lineSpacing(4)
                    HStack(spacing: 8) {
                        suggestion("Explain a concept", icon: "sparkles")
                        suggestion("Summarize a file", icon: "doc.text")
                    }
                }.padding(.vertical, 18)
            } else {
                ForEach(store.messages) { message in
                    HStack {
                        if message.isUser { Spacer(minLength: 35) }
                        Text(message.text).font(.system(size: 13)).foregroundStyle(ink).padding(13)
                            .background(message.isUser ? accent.opacity(0.2) : Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                        if !message.isUser { Spacer(minLength: 35) }
                    }
                }
            }
            if let status = store.status {
                Text(status).font(.system(size: 10)).foregroundStyle(.orange)
            }
        }
        .padding(16).background(Color(red: 0.065, green: 0.078, blue: 0.115), in: RoundedRectangle(cornerRadius: 19))
    }

    private func suggestion(_ title: String, icon: String) -> some View {
        Button { prompt = title } label: {
            Label(title, systemImage: icon).font(.system(size: 10, weight: .medium))
                .foregroundStyle(ink).padding(10).background(Color.white.opacity(0.06), in: Capsule())
        }
    }

    private var toolsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Studio").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(ink)
            toolRow("Web research", "Search the web and cite sources", "globe", enabled: false)
            toolRow("Voice & dictation", "Speak naturally to your assistant", "waveform", enabled: false)
            toolRow("Camera vision", "Share what your camera sees", "camera", enabled: false)
            toolRow("Create files", "Documents, slides and images", "doc.badge.plus", enabled: false)
            toolRow("Local web server", "Open your iPad workspace in a browser", "network", enabled: false)
            Text("These modules are planned; they are not enabled in this foundation build.")
                .font(.system(size: 11)).foregroundStyle(muted).padding(.top, 4)
        }
        .padding(16).background(Color(red: 0.065, green: 0.078, blue: 0.115), in: RoundedRectangle(cornerRadius: 19))
    }

    private func toolRow(_ title: String, _ detail: String, _ icon: String, enabled: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(accent).frame(width: 38, height: 38)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                Text(detail).font(.system(size: 10)).foregroundStyle(muted)
            }
            Spacer()
            Text("PLANNED").font(.system(size: 8, weight: .bold)).tracking(0.8).foregroundStyle(muted)
        }.padding(.vertical, 3)
    }

    private var composer: some View {
        HStack(spacing: 10) {
            Button { showImporter = true } label: {
                Image(systemName: "paperclip").font(.system(size: 17)).foregroundStyle(muted).frame(width: 34, height: 42)
            }
            TextField("Message smolmax…", text: $prompt, axis: .vertical)
                .lineLimit(1...4).font(.system(size: 13)).foregroundStyle(ink)
            Button {
                if store.isGenerating {
                    store.stopGeneration()
                } else {
                    store.generate(prompt, contextSize: contextTokens, maxTokens: maxOutput, temperature: temperature)
                    prompt = ""
                }
            } label: {
                Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 34, height: 34).background(accent, in: Circle())
            }.disabled(!store.isGenerating && prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Color(red: 0.10, green: 0.12, blue: 0.17), in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.white.opacity(0.07), lineWidth: 1))
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("Runtime controls") {
                    Picker("Context window", selection: $contextTokens) {
                        Text("1K · low memory").tag(1024)
                        Text("2K · recommended").tag(2048)
                        Text("4K · balanced").tag(4096)
                        Text("8K · high memory").tag(8192)
                    }
                    Picker("GPU layers", selection: $gpuLayers) {
                        Text("Auto · 8 layers (recommended start)").tag(0)
                        Text("8").tag(8)
                        Text("16").tag(16)
                        Text("24").tag(24)
                        Text("32").tag(32)
                    }
                    Picker("Thinking mode", selection: $thinkingMode) {
                        Text("Fast").tag("Fast")
                        Text("Balanced").tag("Balanced")
                        Text("Deep").tag("Deep")
                        Text("Auto").tag("Auto")
                    }
                    VStack(alignment: .leading) {
                        HStack { Text("Temperature"); Spacer(); Text(temperature, format: .number.precision(.fractionLength(2))) }
                        Slider(value: $temperature, in: 0...1.5, step: 0.05)
                    }
                    Picker("Max output", selection: $maxOutput) {
                        Text("256 tokens").tag(256)
                        Text("512 tokens").tag(512)
                        Text("1,024 tokens").tag(1024)
                        Text("2,048 tokens").tag(2048)
                    }
                }
                Section("Long conversation memory") {
                    Toggle("Summarize older turns", isOn: $summarizeHistory)
                    Text("Rolling summaries are not implemented yet. This toggle is saved as a preference only; the active prompt keeps recent turns within an estimated context budget.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Runtime status") {
                    LabeledContent("Engine", value: "llama.cpp · integrated; device test pending")
                    LabeledContent("Model files", value: "Stored on this iPad")
                    LabeledContent("Metal", value: "Compiled; offload uses selected GPU layers")
                }
                Section("Privacy") {
                    LabeledContent("Chat storage", value: "On this iPad")
                    LabeledContent("Cloud account", value: "Not connected")
                }
                Section {
                    Text("This build intentionally uses standard app sandbox permissions. No private APIs or increased-memory entitlement are requested.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } } }
        }.preferredColorScheme(.dark)
    }
}
