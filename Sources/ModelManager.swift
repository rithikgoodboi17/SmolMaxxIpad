import Foundation
import SwiftUI

struct WorkspaceMessage: Identifiable, Codable {
    var id = UUID()
    var text: String
    var isUser: Bool
    var createdAt = Date()
}

@MainActor
final class WorkspaceStore: ObservableObject {
    @Published var messages: [WorkspaceMessage] = []
    @Published var modelName: String?
    @Published var modelDetail = "Import a GGUF file or browse models"
    @Published var status: String?
    @Published var runtimeDiagnostics = "No llama.cpp diagnostics captured yet."
    @Published var isModelLoaded = false
    @Published var isGenerating = false
    @Published var isLoadingModel = false
    @Published var downloadingModelID: String?
    @Published var downloadStatus: String?
    @Published var lastTokensPerSecond: Double?
    @Published var benchmarkSpeeds: [String: Double] = [:]
    private let engine = LlamaEngine()
    private let messagesKey = "smolmax.chat.messages.v2"
    private let modelKey = "smolmax.model.filename.v1"
    private let modelFolder: URL

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        modelFolder = documents.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: modelFolder, withIntermediateDirectories: true)
        if let data = UserDefaults.standard.data(forKey: messagesKey),
           let saved = try? JSONDecoder().decode([WorkspaceMessage].self, from: data) { messages = saved }
        refreshInstalledModel()
        lastTokensPerSecond = UserDefaults.standard.object(forKey: "smolmax.last.tps") as? Double
        benchmarkSpeeds = UserDefaults.standard.dictionary(forKey: "smolmax.model.benchmarks") as? [String: Double] ?? [:]
    }

    func refreshInstalledModel() {
        guard let filename = UserDefaults.standard.string(forKey: modelKey) else { return }
        let url = modelFolder.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        modelName = url.deletingPathExtension().lastPathComponent
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        modelDetail = ByteCountFormatter.string(fromByteCount: Int64(values?.fileSize ?? 0), countStyle: .file)
    }

    var installedModelFilenames: Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(at: modelFolder, includingPropertiesForKeys: nil)) ?? []
        return Set(files.filter { $0.pathExtension.lowercased() == "gguf" }.map { $0.lastPathComponent })
    }

    var modelStorageUsed: Int64 {
        let files = (try? FileManager.default.contentsOfDirectory(at: modelFolder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(Int64(0)) { total, url in
            total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func addMessage(_ text: String, isUser: Bool) {
        messages.append(WorkspaceMessage(text: text, isUser: isUser))
        persist()
    }

    func clearChat() {
        messages.removeAll()
        persist()
        status = nil
    }

    private func unloadRuntimeForModelChange() {
        // LlamaEngine.unload() is safe when no model is loaded and avoids
        // depending on Objective-C getter naming across Swift importer versions.
        engine.unload()
        isModelLoaded = false
        runtimeDiagnostics = engine.runtimeDiagnostics
    }

    func importModel(_ source: URL) {
        guard !isGenerating && !isLoadingModel else {
            status = "Wait for the current model operation to finish before importing another model."
            return
        }
        let granted = source.startAccessingSecurityScopedResource()
        defer { if granted { source.stopAccessingSecurityScopedResource() } }
        guard source.pathExtension.lowercased() == "gguf" else {
            status = "Please choose a .gguf model file."
            return
        }
        do {
            let destination = modelFolder.appendingPathComponent(source.lastPathComponent)
            if source.standardizedFileURL == destination.standardizedFileURL {
                UserDefaults.standard.set(destination.lastPathComponent, forKey: modelKey)
                refreshInstalledModel()
                status = "This GGUF is already in your Models folder and is now selected."
                return
            }
            // Release mmap and backend allocations before replacing a file that
            // may currently be selected or mapped by llama.cpp.
            unloadRuntimeForModelChange()
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.copyItem(at: source, to: destination)
            UserDefaults.standard.set(destination.lastPathComponent, forKey: modelKey)
            refreshInstalledModel()
            status = "Model imported. Load it to start local inference."
        } catch { status = "Import failed: \(error.localizedDescription)" }
    }

    func download(_ listing: ModelListing) {
        guard downloadingModelID == nil else { return }
        let destination = modelFolder.appendingPathComponent(listing.filename)
        if FileManager.default.fileExists(atPath: destination.path) {
            selectInstalledModel(listing.filename)
            return
        }
        if let expected = listing.expectedBytes, expected > 0,
           let attributes = try? FileManager.default.attributesOfFileSystem(forPath: modelFolder.path),
           let free = (attributes[.systemFreeSize] as? NSNumber)?.int64Value,
           free < expected + 256 * 1024 * 1024 {
            status = "Not enough free storage. This file needs about \(ByteCountFormatter.string(fromByteCount: expected, countStyle: .file)) plus temporary download space."
            return
        }
        downloadingModelID = listing.id
        downloadStatus = "Downloading \(listing.name)…"
        status = nil
        Task {
            do {
                let (temporaryURL, response) = try await URLSession.shared.download(from: listing.url)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                let downloaded = (try FileManager.default.attributesOfItem(atPath: temporaryURL.path)[.size] as? NSNumber)?.int64Value ?? -1
                if let expected = listing.expectedBytes, expected > 0, downloaded != expected {
                    throw NSError(domain: "SmolMaxx.Download", code: 2, userInfo: [NSLocalizedDescriptionKey: "Downloaded file size did not match the publisher's metadata. The file was not installed."])
                }
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.moveItem(at: temporaryURL, to: destination)
                UserDefaults.standard.set(listing.filename, forKey: modelKey)
                refreshInstalledModel()
                downloadStatus = nil
                downloadingModelID = nil
                status = "Downloaded \(listing.name). It is selected; load it to start."
            } catch {
                downloadingModelID = nil
                downloadStatus = nil
                status = "Download failed: \(error.localizedDescription). Check your connection and try again."
            }
        }
    }

    func selectInstalledModel(_ filename: String) {
        guard !isGenerating && !isLoadingModel else {
            status = "Wait for the current model operation to finish before switching models."
            return
        }
        guard installedModelFilenames.contains(filename) else { return }
        if UserDefaults.standard.string(forKey: modelKey) == filename {
            status = isModelLoaded ? "This model is already loaded." : "This model is already selected. Load it to begin."
            return
        }
        unloadRuntimeForModelChange()
        UserDefaults.standard.set(filename, forKey: modelKey)
        refreshInstalledModel()
        status = "Selected \(modelName ?? "model"). Load it to begin."
    }

    func deleteModel(_ filename: String) {
        guard !isGenerating && !isLoadingModel else {
            status = "Wait for the current model operation to finish before deleting a model."
            return
        }
        do {
            let isSelected = UserDefaults.standard.string(forKey: modelKey) == filename
            if isSelected { unloadRuntimeForModelChange() }
            try FileManager.default.removeItem(at: modelFolder.appendingPathComponent(filename))
            if isSelected {
                UserDefaults.standard.removeObject(forKey: modelKey)
                modelName = nil
                modelDetail = "Import a GGUF file or browse models"
                isModelLoaded = false
            }
            status = "Model deleted from this iPad."
        } catch { status = "Could not delete model: \(error.localizedDescription)" }
    }

    func loadModel(contextSize: Int, gpuLayers: Int, moeCacheSizeMB: Int = 0) {
        guard let filename = UserDefaults.standard.string(forKey: modelKey) else {
            status = "Choose or download a GGUF model first."
            return
        }
        guard !isLoadingModel, !isGenerating else {
            status = "Wait for the current model operation to finish."
            return
        }
        let url = modelFolder.appendingPathComponent(filename)
        status = "Loading model with mmap…"
        isLoadingModel = true
        isModelLoaded = false
        let runtime = engine
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try runtime.loadModel(atPath: url.path, contextSize: UInt32(contextSize), gpuLayers: Int32(gpuLayers), threads: 4, moeCacheSizeMB: UInt32(max(0, moeCacheSizeMB)))
                DispatchQueue.main.async {
                    self.isLoadingModel = false
                    self.isModelLoaded = true
                    self.status = runtime.modelDescription
                    self.runtimeDiagnostics = runtime.runtimeDiagnostics
                }
            } catch {
                DispatchQueue.main.async {
                    self.isLoadingModel = false
                    self.isModelLoaded = false
                    self.runtimeDiagnostics = runtime.runtimeDiagnostics
                    self.status = "Model load failed: \(error.localizedDescription)"
                }
            }
        }
    }

    func unloadModel() {
        guard !isGenerating && !isLoadingModel else {
            status = "Wait for the current model operation to finish before unloading."
            return
        }
        engine.unload()
        isModelLoaded = false
        runtimeDiagnostics = engine.runtimeDiagnostics
        status = "Model unloaded. Final llama.cpp cache diagnostics captured."
    }

    func generate(_ prompt: String, contextSize: Int, maxTokens: Int, temperature: Double) {
        guard !isLoadingModel else { status = "Wait for the model to finish loading."; return }
        guard isModelLoaded else { status = "Load your GGUF model before starting a conversation."; return }
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isGenerating else { return }
        addMessage(clean, isUser: true)
        let assistantID = UUID()
        messages.append(WorkspaceMessage(id: assistantID, text: "", isUser: false))
        persist()
        isGenerating = true
        status = "Generating locally…"
        let promptTokenBudget = max(128, contextSize - maxTokens - 64)
        let characterBudget = promptTokenBudget * 3
        let systemPrompt = UserDefaults.standard.string(forKey: "smolmax.agent.prompt") ?? "You are SmolMax, a helpful assistant. Answer clearly and accurately."
        let conversation = messages.dropLast().filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var selectedTurns: [WorkspaceMessage] = []
        var remaining = max(256, characterBudget - systemPrompt.utf8.count - 128)
        for message in conversation.suffix(24).reversed() {
            let cost = message.text.utf8.count + 48
            if cost <= remaining { selectedTurns.append(message); remaining -= cost }
            else if selectedTurns.isEmpty {
                let allowance = max(1, remaining - 48)
                selectedTurns.append(WorkspaceMessage(text: String(message.text.suffix(allowance)), isUser: message.isUser))
                break
            } else { break }
        }
        var chatMessages: [[String: String]] = [["role": "system", "content": systemPrompt]]
        for message in selectedTurns.reversed() {
            chatMessages.append(["role": message.isUser ? "user" : "assistant", "content": message.text])
        }
        let runtime = engine
        let input: String
        do {
            input = try runtime.formatChatMessages(chatMessages)
        } catch {
            messages.removeAll { $0.id == assistantID }
            isGenerating = false
            status = "Chat formatting failed: \(error.localizedDescription)"
            persist()
            return
        }
        let benchmarkFilename = UserDefaults.standard.string(forKey: modelKey)
        let generationStarted = Date()
        var emittedPieces = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let answer = runtime.generate(input, maxTokens: Int32(maxTokens), temperature: Float(temperature), onToken: { snapshot in
                emittedPieces += 1
                DispatchQueue.main.async {
                    guard let index = self.messages.firstIndex(where: { $0.id == assistantID }) else { return }
                    self.messages[index].text = snapshot
                }
            })
            DispatchQueue.main.async {
                self.isGenerating = false
                if let index = self.messages.firstIndex(where: { $0.id == assistantID }) {
                    if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.messages.remove(at: index) }
                    else { self.messages[index].text = answer }
                }
                self.persist()
                self.runtimeDiagnostics = runtime.runtimeDiagnostics
                let elapsed = max(Date().timeIntervalSince(generationStarted), 0.001)
                if emittedPieces > 0 {
                    let measuredSpeed = Double(emittedPieces) / elapsed
                    self.lastTokensPerSecond = measuredSpeed
                    UserDefaults.standard.set(measuredSpeed, forKey: "smolmax.last.tps")
                    if let filename = benchmarkFilename {
                        self.benchmarkSpeeds[filename] = measuredSpeed
                        UserDefaults.standard.set(self.benchmarkSpeeds, forKey: "smolmax.model.benchmarks")
                    }
                }
                self.status = nil
            }
        }
    }

    func benchmarkCurrentModel() {
        guard isModelLoaded, !isGenerating, !isLoadingModel else {
            status = "Load a model and finish current generation before benchmarking."
            return
        }
        let filename = UserDefaults.standard.string(forKey: modelKey)
        let runtime = engine
        let started = Date()
        var emittedPieces = 0
        isGenerating = true
        status = "Running a short local speed test…"
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runtime.generate("Write a concise explanation of how a rainbow forms.", maxTokens: 96, temperature: 0.2, onToken: { _ in
                emittedPieces += 1
            })
            DispatchQueue.main.async {
                self.isGenerating = false
                let elapsed = max(Date().timeIntervalSince(started), 0.001)
                if emittedPieces > 0 {
                    let speed = Double(emittedPieces) / elapsed
                    self.lastTokensPerSecond = speed
                    UserDefaults.standard.set(speed, forKey: "smolmax.last.tps")
                    if let filename {
                        self.benchmarkSpeeds[filename] = speed
                        UserDefaults.standard.set(self.benchmarkSpeeds, forKey: "smolmax.model.benchmarks")
                    }
                    self.status = String(format: "Benchmark complete · %.1f tokens/sec", speed)
                } else {
                    self.status = "Benchmark did not generate tokens. Check model status and try again."
                }
            }
        }
    }

    func stopGeneration() {
        engine.stop()
        status = "Stopping generation…"
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(messages) else { return }
        UserDefaults.standard.set(data, forKey: messagesKey)
    }
}
