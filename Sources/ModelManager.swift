import Foundation
import SwiftUI

@MainActor
class ModelManager: ObservableObject {
    @Published var models: [LLMModel] = []
    @Published var currentModel: LLMModel?
    @Published var isLoading = false
    @Published var lastError: String?

    private let wrapper = LlamaWrapper()
    private let modelsDirectory: URL

    init() {
        // Get the app's documents directory for storing custom models
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        modelsDirectory = documents.appendingPathComponent("Models", isDirectory: true)

        // Create Models directory if it doesn't exist
        try? FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)

        // Scan for existing models
        scanModels()

        // Add a default model if none exist (user will add their own)
        if models.isEmpty {
            // Placeholder - user adds their own .gguf files
        }
    }

    func scanModels() {
        do {
            let contents = try FileManager.default.contentsOfDirectory(
                at: modelsDirectory,
                includingPropertiesForKeys: [.fileSizeKey, .creationDateKey],
                options: [.skipsHiddenFiles]
            )

            models = contents
                .filter { $0.pathExtension.lowercased() == "gguf" }
                .map { url in
                    let values = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey])
                    let size = values?.fileSize ?? 0
                    return LLMModel(
                        id: url.lastPathComponent,
                        name: url.deletingPathExtension().lastPathComponent,
                        path: url.path,
                        size: Int64(size)
                    )
                }
                .sorted { $0.name < $1.name }

            objectWillChange.send()
        } catch {
            lastError = "Failed to scan models: \(error.localizedDescription)"
        }
    }

    func importModel(from url: URL) async {
        isLoading = true
        defer { isLoading = false }

        let destURL = modelsDirectory.appendingPathComponent(url.lastPathComponent)

        do {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: url, to: destURL)
            scanModels()
        } catch {
            lastError = "Failed to import model: \(error.localizedDescription)"
        }
    }

    func deleteModel(_ model: LLMModel) {
        do {
            try FileManager.default.removeItem(atPath: model.path)
            scanModels()
        } catch {
            lastError = "Failed to delete model: \(error.localizedDescription)"
        }
    }

    func loadModel(_ model: LLMModel) async -> Bool {
        isLoading = true
        defer { isLoading = false }

        var error: NSError?
        let success = wrapper.initWithModelPath(
            model.path,
            contextSize: 4096,
            threads: 0, // auto
            gpuLayers: 0, // CPU only for now
            error: &error
        )

        if !success {
            lastError = error?.localizedDescription ?? "Unknown error loading model"
            return false
        }

        currentModel = model
        return true
    }

    func chat(system: String, user: String, maxTokens: Int = 2048, temperature: Float = 0.7) -> String {
        return wrapper.chatWithSystem(system, userMessage: user, maxTokens: maxTokens, temperature: temperature)
    }

    func cancel() {
        wrapper.cancelGeneration()
    }

    func unloadModel() {
        wrapper.releaseModel()
        currentModel = nil
    }
}

struct LLMModel: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    let size: Int64

    var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
}