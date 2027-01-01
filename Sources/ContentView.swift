import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var store = WorkspaceStore()
    @State private var prompt = ""
    @State private var showImporter = false
    @State private var showSettings = false
    @State private var selectedTab = "Home"
    @State private var modelSearch = ""
    @AppStorage("smolmax.context.tokens") private var contextTokens = 2048
    @AppStorage("smolmax.gpu.layers") private var gpuLayers = 0
    @AppStorage("smolmax.moe.cache.mb") private var moeCacheSizeMB = 0
    @AppStorage("smolmax.thinking.mode") private var thinkingMode = "Balanced"
    @AppStorage("smolmax.temperature") private var temperature = 0.7
    @AppStorage("smolmax.max.output") private var maxOutput = 512
    @AppStorage("smolmax.memory.summary") private var summarizeHistory = true
    @AppStorage("smolmax.appearance") private var appearance = "Dark"
    @AppStorage("smolmax.accent") private var accentChoice = "Blue"
    @AppStorage("smolmax.chat.font") private var chatFontSize = 13.0
    @AppStorage("smolmax.compact.chat") private var compactChat = false
    @AppStorage("smolmax.auto.load") private var autoLoadLastModel = false
    @AppStorage("smolmax.liquid.glass") private var liquidGlassEnabled = true
    @AppStorage("smolmax.performance.overlay") private var showPerformanceOverlay = false
    @State private var performanceOverlayOffset = CGSize.zero

    private var ink: Color { .primary }
    private var muted: Color { .secondary }
    private var accent: Color {
        switch accentChoice {
        case "Purple": return Color(red: 0.68, green: 0.52, blue: 1)
        case "Green": return Color(red: 0.35, green: 0.82, blue: 0.62)
        case "Orange": return Color(red: 1, green: 0.62, blue: 0.32)
        case "Pink": return Color(red: 1, green: 0.43, blue: 0.68)
        default: return Color(red: 0.43, green: 0.66, blue: 1)
        }
    }
    private var filteredModels: [ModelListing] {
        guard !modelSearch.isEmpty else { return ModelCatalog.all }
        return ModelCatalog.all.filter {
            $0.name.localizedCaseInsensitiveContains(modelSearch) ||
            $0.family.localizedCaseInsensitiveContains(modelSearch) ||
            $0.useCase.localizedCaseInsensitiveContains(modelSearch)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                VStack(spacing: 0) {
                    header
                    navigationTabs
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if selectedTab == "Models" {
                                modelStorePanel
                                StorageStreamingPanel()
                            }
                            else if selectedTab == "Server" { serverPanel }
                            else {
                                modelPanel
                                if store.modelName == nil { recommendationsPanel }
                                chatPanel
                            }
                        }
                        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 24)
                    }
                    if selectedTab == "Home" { composer }
                }
            }
            .overlay(alignment: .topTrailing) { if showPerformanceOverlay { performanceOverlay.padding(.top, 76).padding(.trailing, 12).offset(performanceOverlayOffset).gesture(DragGesture().onChanged { performanceOverlayOffset = CGSize(width: $0.translation.width, height: $0.translation.height) }) } }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showSettings) { settingsSheet }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls): if let url = urls.first { store.importModel(url) }
                case .failure(let error): store.status = error.localizedDescription
                }
            }
        }
        .preferredColorScheme(appearance == "System" ? nil : (appearance == "Light" ? .light : .dark))
        .tint(accent)
    }

    private var header: some View {
        smolGlassCluster(liquidGlassEnabled) {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(accent.opacity(0.17)).frame(width: 42, height: 42)
                Image(systemName: "waveform.path").font(.system(size: 20, weight: .semibold)).foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("SmolMaxx").font(.system(size: 20, weight: .bold)).foregroundStyle(ink)
                Text("ON-DEVICE AI").font(.system(size: 9, weight: .semibold)).tracking(1.8).foregroundStyle(muted)
            }
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ink).frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
                    .smolGlass(liquidGlassEnabled)
            }
            Button { showImporter = true } label: {
                Image(systemName: "plus").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.black).frame(width: 42, height: 42).background(accent, in: RoundedRectangle(cornerRadius: 13)).smolGlass(liquidGlassEnabled)
            }
        }
        }.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 12)
    }

    private var navigationTabs: some View {
        smolGlassCluster(liquidGlassEnabled) {
        HStack(spacing: 7) {
            ForEach(["Home", "Models", "Server"], id: \.self) { tab in
                Button { selectedTab = tab } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab == "Home" ? "bubble.left.and.bubble.right" : (tab == "Models" ? "square.grid.2x2" : (tab == "Server" ? "network" : "square.grid.2x2")))
                        Text(tab)
                    }.font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selectedTab == tab ? .black : muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(selectedTab == tab ? accent : Color.white.opacity(0.045), in: Capsule())
                        .smolGlass(liquidGlassEnabled)
                }
            }
        }
        }.padding(.horizontal, 18).padding(.bottom, 5)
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
                    Button { selectedTab = "Models" } label: {
                        Text(store.modelName == nil ? "Browse" : "Change").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent).padding(.horizontal, 12).padding(.vertical, 8).background(accent.opacity(0.12), in: Capsule())
                    }
                    if store.modelName != nil {
                        Button { store.loadModel(contextSize: contextTokens, gpuLayers: gpuLayers == 0 ? 8 : gpuLayers, moeCacheSizeMB: moeCacheSizeMB) } label: {
                            HStack(spacing: 5) {
                                if store.isLoadingModel { ProgressView().controlSize(.mini) }
                                Text(store.isLoadingModel ? "Loading…" : (store.isModelLoaded ? "Loaded" : "Load model")).font(.system(size: 10, weight: .semibold))
                            }.foregroundStyle(store.isModelLoaded ? .green : ink)
                        }.disabled(store.isLoadingModel || store.isModelLoaded)
                    }
                }
            }
            HStack(spacing: 8) {
                metric("CONTEXT", value: contextLabel)
                metric("GPU LAYERS", value: gpuLayers == 0 ? "Auto · 8" : String(gpuLayers))
                metric("MODE", value: "Local")
                metric("SPEED", value: store.lastTokensPerSecond.map { String(format: "%.1f tok/s", $0) } ?? "Not measured")
            }
            Text("llama.cpp is integrated. Download or import a GGUF model, then load it to begin local inference.")
                .font(.system(size: 10)).foregroundStyle(muted)
        }.padding(16).smolPanel(liquidGlassEnabled, cornerRadius: 19)
    }

    private var contextLabel: String { contextTokens >= 1024 ? "\(contextTokens / 1024)K" : String(contextTokens) }
    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 8, weight: .bold)).tracking(0.8).foregroundStyle(muted)
            Text(value).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(10).background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }

    private var recommendationsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Made for your iPad").font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(ink)
                    Text("Curated models for an 8 GB iPad Air").font(.system(size: 11)).foregroundStyle(muted)
                }
                Spacer()
                Button("See all") { selectedTab = "Models" }.font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
            }
            featuredModelCard(ModelCatalog.all.first { $0.id == "qwen15" }!)
            HStack(spacing: 10) {
                ForEach(ModelCatalog.all.filter { $0.id == "qwen05" || $0.id == "llama1" }) { model in compactModelCard(model) }
            }
            Text("Downloads come directly from model publishers on Hugging Face. Keep extra free storage for loading and runtime memory.")
                .font(.system(size: 9)).foregroundStyle(muted)
        }
    }

    private func featuredModelCard(_ model: ModelListing) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("BEST STARTING BALANCE", systemImage: "star.fill").font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(accent)
                Spacer()
                Text(model.size + " · " + model.estimatedSpeed).font(.system(size: 10, weight: .semibold)).foregroundStyle(muted)
            }
            Text(model.name).font(.system(size: 16, weight: .bold)).foregroundStyle(ink)
            Text(model.description).font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("\(model.parameters) · \(model.quantization)").font(.system(size: 9, weight: .medium)).foregroundStyle(muted)
                Spacer()
                downloadButton(model)
            }
        }.padding(15).smolPanel(liquidGlassEnabled, cornerRadius: 17)
    }

    private func compactModelCard(_ model: ModelListing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.parameters).font(.system(size: 10, weight: .bold)).foregroundStyle(accent)
            Text(model.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(ink).lineLimit(2)
            Text(model.size + " · est. " + model.estimatedSpeed).font(.system(size: 10)).foregroundStyle(muted)
            downloadButton(model)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
    }

    private var modelStorePanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Models").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(ink)
                Text("Discover local models for your iPad.").font(.system(size: 15)).foregroundStyle(muted)
                Text("\(ModelCatalog.all.count) curated picks plus live Hugging Face discovery · check device-fit warnings before downloading.").font(.system(size: 11)).foregroundStyle(muted)
            }
            VStack(alignment: .leading, spacing: 8) {
                Label("How to get started", systemImage: "hand.tap").font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                Text("1. Tap Get on a model and keep SmolMaxx open while it downloads.  2. When it says Downloaded, go to Home.  3. Tap Load model and wait for the Loaded status.  4. Type a message in the box at the bottom and tap the up arrow. Your prompts and replies then run on this iPad.")
                    .font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                Text("Recommended first download: Qwen 2.5 1.5B Q4. Start with a 2K context and Auto · 8 GPU layers.")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(accent)
            }.padding(13).smolPanel(liquidGlassEnabled, cornerRadius: 15)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(muted)
                TextField("Search models", text: $modelSearch).font(.system(size: 13)).foregroundStyle(ink)
            }.padding(12).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            if let status = store.downloadStatus {
                HStack(spacing: 9) { ProgressView(); Text(status).font(.system(size: 11)).foregroundStyle(ink) }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("MODEL CATALOGUE · \(filteredModels.count)").font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(muted)
                ForEach(filteredModels) { model in modelStoreCard(model) }
            }
            installedModelsPanel
            Text("Speed figures are rough planning estimates for an M2-class iPad, not measured results or guarantees. Actual speed changes with context length, GPU layers, thermal state and memory pressure. A download does not guarantee a successful model load.")
                .font(.system(size: 10)).foregroundStyle(muted).lineSpacing(3)
        }
    }

    private func modelStoreCard(_ model: ModelListing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 11).fill(accent.opacity(0.13)).frame(width: 40, height: 40)
                    .overlay(Image(systemName: "cpu").foregroundStyle(accent).font(.system(size: 18)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                    Text("\(model.family) · \(model.parameters) parameters").font(.system(size: 10)).foregroundStyle(muted)
                }
                Spacer()
                if model.recommended {
                    Text("PICK").font(.system(size: 8, weight: .bold)).tracking(0.7).foregroundStyle(accent)
                        .padding(.horizontal, 8).padding(.vertical, 5).background(accent.opacity(0.12), in: Capsule())
                }
            }
            Text(model.description).font(.system(size: 11)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            if let warning = model.deviceWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Label(model.size, systemImage: "externaldrive").font(.system(size: 9, weight: .medium)).foregroundStyle(muted)
                Text(model.quantization).font(.system(size: 9, weight: .medium)).foregroundStyle(muted)
                Text(store.benchmarkSpeeds[model.filename].map { String(format: "Measured %.1f tok/s", $0) } ?? ("Est. " + model.estimatedSpeed)).font(.system(size: 9, weight: .semibold)).foregroundStyle(accent)
                Spacer()
                downloadButton(model)
            }
            if store.installedModelFilenames.contains(model.filename),
               UserDefaults.standard.string(forKey: "smolmax.model.filename.v1") == model.filename,
               store.isModelLoaded {
                Button {
                    store.benchmarkCurrentModel()
                } label: {
                    Label("Run on-device speed test", systemImage: "speedometer")
                        .font(.system(size: 11, weight: .semibold))
                }
                .disabled(store.isGenerating)
            }
        }.padding(13).smolPanel(liquidGlassEnabled, cornerRadius: 15)
    }

    private func downloadButton(_ model: ModelListing) -> some View {
        let installed = store.installedModelFilenames.contains(model.filename)
        let downloading = store.downloadingModelID == model.id
        return Button {
            if installed { store.selectInstalledModel(model.filename) } else { store.download(model) }
        } label: {
            HStack(spacing: 5) {
                if downloading { ProgressView().controlSize(.mini) }
                else { Image(systemName: installed ? "checkmark" : "arrow.down.to.line") }
                Text(downloading ? "Downloading" : (installed ? "Select" : "Get"))
            }.font(.system(size: 10, weight: .semibold)).foregroundStyle(.black)
                .padding(.horizontal, 12).padding(.vertical, 8).background(accent, in: Capsule())
        }.disabled(store.downloadingModelID != nil)
    }

    private var installedModelsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("YOUR MODELS").font(.system(size: 9, weight: .bold)).tracking(1.1).foregroundStyle(muted)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: store.modelStorageUsed, countStyle: .file) + " used").font(.system(size: 9)).foregroundStyle(muted)
            }
            let installed = store.installedModelFilenames.sorted()
            if installed.isEmpty {
                Text("No models downloaded yet. Choose Get above or import a GGUF file from Files.")
                    .font(.system(size: 11)).foregroundStyle(muted).padding(12)
            } else {
                ForEach(installed, id: \.self) { filename in
                    HStack {
                        Image(systemName: "doc.zipper").foregroundStyle(accent)
                        Text(filename).font(.system(size: 10)).foregroundStyle(ink).lineLimit(1)
                        Spacer()
                        if UserDefaults.standard.string(forKey: "smolmax.model.filename.v1") == filename {
                            Text("SELECTED").font(.system(size: 8, weight: .bold)).foregroundStyle(.green)
                        }
                        Button(role: .destructive) { store.deleteModel(filename) } label: { Image(systemName: "trash").font(.system(size: 11)) }
                    }.padding(.vertical, 5)
                }
            }
        }.padding(14).background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 15))
    }

    private var chatPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Chat").font(.system(size: 18, weight: .bold)).foregroundStyle(ink)
                Spacer()
                Button("New chat") { store.clearChat() }.font(.system(size: 11, weight: .medium)).foregroundStyle(accent)
            }
            if store.messages.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What can I help with?").font(.system(size: 25, weight: .semibold)).foregroundStyle(ink)
                    Text(store.isModelLoaded ? "Your local model is ready. Ask it anything." : "Download a recommended model above or import a GGUF file to prepare your local setup.")
                        .font(.system(size: 13)).foregroundStyle(muted).lineSpacing(4)
                    HStack(spacing: 8) {
                        suggestion("Explain a concept", icon: "sparkles")
                        suggestion("Help me code", icon: "chevron.left.forwardslash.chevron.right")
                    }
                }.padding(.vertical, 18)
            } else {
                ForEach(store.messages) { message in
                    HStack {
                        if message.isUser { Spacer(minLength: 35) }
                        Text(message.text).font(.system(size: chatFontSize)).foregroundStyle(ink)
                            .padding(compactChat ? 9 : 13)
                            .background(message.isUser ? accent.opacity(0.2) : Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
                        if !message.isUser { Spacer(minLength: 35) }
                    }
                }
            }
            if let status = store.status { Text(status).font(.system(size: 10)).foregroundStyle(.orange) }
        }.padding(16).smolPanel(liquidGlassEnabled, cornerRadius: 19)
    }

    private func suggestion(_ title: String, icon: String) -> some View {
        Button { prompt = title } label: {
            Label(title, systemImage: icon).font(.system(size: 10, weight: .medium)).foregroundStyle(ink)
                .padding(10).background(Color.white.opacity(0.06), in: Capsule())
        }
    }

    private var serverPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your AI server").font(.largeTitle.weight(.bold))
            Text("Private AI across your home network").font(.title3).foregroundStyle(.secondary)
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("On-device inference", systemImage: "cpu").font(.headline)
                    Text(store.isModelLoaded ? "A model is loaded on this iPad." : "Load a GGUF model on Home before sharing inference.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("The authenticated LAN listener and browser interface are not active in this build. This screen does not pretend a server is running.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Multi-device cluster", systemImage: "point.3.connected.trianglepath.dotted")
                    Text("A cluster needs secure pairing, compatible runtimes and explicit layer/expert sharding. Devices do not automatically pool their RAM.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Background hosting", systemImage: "moon.zzz")
                    Text("iPadOS may suspend an app in the background. Background transfers and limited system-approved tasks are possible, but an unrestricted always-on server cannot be guaranteed.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var performanceOverlay: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Circle().fill(store.isGenerating ? .green : .secondary).frame(width: 7, height: 7)
                Text("PERFORMANCE").font(.caption2.weight(.bold))
                Spacer()
                Button { showPerformanceOverlay = false } label: { Image(systemName: "xmark").font(.caption2.weight(.bold)) }
            }
            LabeledContent("Speed", value: store.lastTokensPerSecond.map { String(format: "%.1f tok/s", $0) } ?? "—")
            LabeledContent("Thermal", value: ProcessInfo.processInfo.thermalState.smolLabel)
            LabeledContent("Device memory", value: ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
            LabeledContent("Model", value: store.modelName ?? "None")
        }
        .font(.caption).padding(12).frame(width: 220)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
    }

    private var composer: some View {
        smolGlassCluster(liquidGlassEnabled) {
        HStack(spacing: 10) {
            Button { showImporter = true } label: { Image(systemName: "paperclip").font(.system(size: 17)).foregroundStyle(muted).frame(width: 34, height: 42) }
            TextField("Message smolmax…", text: $prompt, axis: .vertical).lineLimit(1...4).font(.system(size: 13)).foregroundStyle(ink)
            Button {
                if store.isGenerating { store.stopGeneration() }
                else {
                    store.generate(prompt, contextSize: contextTokens, maxTokens: maxOutput, temperature: temperature)
                    prompt = ""
                }
            } label: {
                Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 34, height: 34).background(accent, in: Circle())
            }.disabled(!store.isGenerating && prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
        .smolGlass(liquidGlassEnabled)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Toggle("Liquid Glass", isOn: $liquidGlassEnabled)
                    Text("Uses native Liquid Glass controls where supported, with a material fallback on older iPads.").font(.footnote).foregroundStyle(.secondary)
                    Picker("Theme", selection: $appearance) {
                        Text("Dark").tag("Dark")
                        Text("Light").tag("Light")
                        Text("System").tag("System")
                    }
                    Picker("Accent colour", selection: $accentChoice) {
                        ForEach(["Blue", "Purple", "Green", "Orange", "Pink"], id: \.self) { Text($0).tag($0) }
                    }
                    Toggle("Compact chat bubbles", isOn: $compactChat)
                    VStack(alignment: .leading) {
                        HStack { Text("Chat text size"); Spacer(); Text("\(Int(chatFontSize)) pt") }
                        Slider(value: $chatFontSize, in: 11...20, step: 1)
                    }
                }
                Section("Runtime controls") {
                    Picker("Context window", selection: $contextTokens) {
                        Text("1K · low memory").tag(1024)
                        Text("2K · recommended").tag(2048)
                        Text("4K · balanced").tag(4096)
                        Text("8K · high memory").tag(8192)
                    }
                    Picker("GPU layers", selection: $gpuLayers) {
                        Text("Auto · 8 layers").tag(0)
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
                    Toggle("Auto-load last selected model", isOn: $autoLoadLastModel)
                    Text("The app remembers this preference; automatic launch loading is not yet implemented.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("llama.cpp runtime diagnostics") {
                    Button {
                        store.unloadModel()
                    } label: {
                        Label("Unload model & finalize cache statistics", systemImage: "eject")
                    }
                    .disabled(!store.isModelLoaded || store.isGenerating || store.isLoadingModel)
                    Text(store.runtimeDiagnostics.isEmpty ? "No runtime messages captured yet." : store.runtimeDiagnostics)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Includes model/backend placement and MoE cache initialization messages. Hit/miss totals are normally emitted when the model context is destroyed, so they may not appear until the model is unloaded.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("MoE expert cache · experimental") {
                    Picker("Device cache budget", selection: $moeCacheSizeMB) {
                        Text("Off").tag(0)
                        Text("128 MB").tag(128)
                        Text("256 MB").tag(256)
                        Text("512 MB").tag(512)
                    }
                    Text("Uses llama.cpp's native experimental cache for compatible MoE GGUF models. It only caches expert tensors that remain host-backed and belong to layers assigned to a GPU/Metal backend; it is not enabled for every MoE architecture or placement. The requested budget is split across eligible devices/layers and is not proof that any experts were cached. Large prompt batches may still upload experts. This does not stream ordinary dense transformer layers. Dense/shared weights, KV cache, activations and Metal buffers still use memory. If cache setup fails, the app retries once without it; models that require a cache may still fail.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Extended memory diagnostics") {
                    LabeledContent("Device physical memory", value: ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory))
                    LabeledContent("App entitlement", value: "Not requested in this build")
                    Text("iPadOS has no supported public runtime API for an app to inspect its own increased-memory entitlement. This build does not include Apple's entitlement, and AltStore cannot grant it. This reports the app's build configuration, not free RAM.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Performance overlay") {
                    Toggle("Show floating performance panel", isOn: $showPerformanceOverlay)
                    Text("Shows measured generation speed, thermal state and device memory class. iPadOS does not provide a reliable per-app free-memory reading here.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Server & network") {
                    LabeledContent("LAN server", value: "Not running")
                    LabeledContent("Device pairing", value: "Not configured")
                    Text("Network sharing must use explicit start, authenticated pairing and local-network permission.").font(.footnote).foregroundStyle(.secondary)
                }
                Section("Long conversation memory") {
                    Toggle("Summarize older turns", isOn: $summarizeHistory)
                    Text("Rolling summaries are not implemented yet. Prompt history currently uses a conservative character estimate.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Storage & runtime") {
                    LabeledContent("Model storage", value: ByteCountFormatter.string(fromByteCount: store.modelStorageUsed, countStyle: .file))
                    LabeledContent("Engine", value: "llama.cpp · device test pending")
                    LabeledContent("Metal", value: "Compiled; GPU offload configurable")
                    LabeledContent("Chat storage", value: "On this iPad")
                }
                Section("Privacy") {
                    LabeledContent("Cloud account", value: "Not connected")
                    Text("Local inference stays on this iPad. Model downloads connect to their Hugging Face file hosts.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } } }
        }.preferredColorScheme(appearance == "System" ? nil : (appearance == "Light" ? .light : .dark))
    }
}


private extension View {
    func smolPanel(_ enabled: Bool, cornerRadius: CGFloat) -> some View {
        self
            .background(enabled ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(enabled ? 0.075 : 0.045), lineWidth: 1)
            }
    }

    @ViewBuilder
    func smolGlassCluster<Content: View>(_ enabled: Bool, @ViewBuilder content: () -> Content) -> some View {
        if enabled {
            if #available(iOS 26.0, *) { GlassEffectContainer(spacing: 12) { content() } }
            else { content() }
        } else { content() }
    }

    @ViewBuilder
    func smolGlass(_ enabled: Bool) -> some View {
        if enabled {
            if #available(iOS 26.0, *) {
                self.glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
            } else {
                self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        } else {
            self
        }
    }
}

private extension ProcessInfo.ThermalState {
    var smolLabel: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}
