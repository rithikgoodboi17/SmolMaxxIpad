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
    @Published var modelDetail = "Import a GGUF file to begin"
    @Published var status: String?
    @Published var isModelLoaded = false
    @Published var isGenerating = false
    @Published var isLoadingModel = false
    private let engine = LlamaEngine()

    private let messagesKey = "smolmax.chat.messages.v1"
    private let modelKey = "smolmax.model.filename.v1"
    private let modelFolder: URL

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        modelFolder = documents.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: modelFolder, withIntermediateDirectories: true)
        if let data = UserDefaults.standard.data(forKey: messagesKey),
           let saved = try? JSONDecoder().decode([WorkspaceMessage].self, from: data) {
            messages = saved
        }
        if let filename = UserDefaults.standard.string(forKey: modelKey) {
            let url = modelFolder.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: url.path) {
                modelName = url.deletingPathExtension().lastPathComponent
                let values = try? url.resourceValues(forKeys: [.fileSizeKey])
                modelDetail = ByteCountFormatter.string(fromByteCount: Int64(values?.fileSize ?? 0), countStyle: .file)
            }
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

    func importModel(_ source: URL) {
        let granted = source.startAccessingSecurityScopedResource()
        defer { if granted { source.stopAccessingSecurityScopedResource() } }
        guard source.pathExtension.lowercased() == "gguf" else {
            status = "Please choose a .gguf model file."
            return
        }
        do {
            let destination = modelFolder.appendingPathComponent(source.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
            modelName = destination.deletingPathExtension().lastPathComponent
            let values = try destination.resourceValues(forKeys: [.fileSizeKey])
            modelDetail = ByteCountFormatter.string(fromByteCount: Int64(values.fileSize ?? 0), countStyle: .file)
            UserDefaults.standard.set(destination.lastPathComponent, forKey: modelKey)
            isModelLoaded = false
            status = "Model imported. Load it to start local inference."
        } catch {
            status = "Import failed: \(error.localizedDescription)"
        }
    }

    func loadModel(contextSize: Int, gpuLayers: Int) {
        guard let filename = UserDefaults.standard.string(forKey: modelKey) else {
            status = "Import a GGUF model first."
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
                try runtime.loadModel(atPath: url.path, contextSize: UInt32(contextSize), gpuLayers: Int32(gpuLayers), threads: 4)
                DispatchQueue.main.async {
                    self.isLoadingModel = false
                    self.isModelLoaded = true
                    self.status = runtime.modelDescription
                }
            } catch {
                DispatchQueue.main.async {
                    self.isLoadingModel = false
                    self.isModelLoaded = false
                    self.status = "Model load failed: \(error.localizedDescription)"
                }
            }
        }
    }

    func generate(_ prompt: String, contextSize: Int, maxTokens: Int, temperature: Double) {
        guard !isLoadingModel else {
            status = "Wait for the model to finish loading."
            return
        }
        guard isModelLoaded else {
            status = "Load your GGUF model before starting a conversation."
            return
        }
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isGenerating else { return }
        addMessage(clean, isUser: true)
        let assistantID = UUID()
        messages.append(WorkspaceMessage(id: assistantID, text: "", isUser: false))
        persist()
        isGenerating = true
        status = "Generating locally…"
        // Reserve room for the requested completion and prompt framing.
        // This is a conservative character estimate, not exact token accounting.
        let promptTokenBudget = max(128, contextSize - maxTokens - 64)
        let characterBudget = promptTokenBudget * 3
        let systemPrompt = "You are smolmax, a helpful assistant. Answer clearly and accurately.\n\n"
        var selectedTurns: [String] = []
        var remaining = max(256, characterBudget - systemPrompt.utf8.count - 32)
        for message in messages.suffix(24).reversed() {
            let role = message.isUser ? "User: " : "Assistant: "
            let line = role + message.text
            let cost = line.utf8.count + 1
            if cost <= remaining {
                selectedTurns.append(line)
                remaining -= cost
            } else if selectedTurns.isEmpty {
                let allowance = max(1, remaining - role.utf8.count)
                selectedTurns.append(role + String(message.text.suffix(allowance)))
                break
            } else {
                break
            }
        }
        let transcript = selectedTurns.reversed().joined(separator: "\n")
        let input = systemPrompt + transcript + "\nAssistant:"
        let runtime = engine
        DispatchQueue.global(qos: .userInitiated).async {
            let answer = runtime.generate(input, maxTokens: Int32(maxTokens), temperature: Float(temperature), onToken: { snapshot in
                DispatchQueue.main.async {
                    guard let index = self.messages.firstIndex(where: { $0.id == assistantID }) else { return }
                    self.messages[index].text = snapshot
                }
            })
            DispatchQueue.main.async {
                self.isGenerating = false
                if let index = self.messages.firstIndex(where: { $0.id == assistantID }) {
                    if answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.messages.remove(at: index)
                    } else {
                        self.messages[index].text = answer
                    }
                }
                self.persist()
                self.status = nil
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
