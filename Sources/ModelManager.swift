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
            status = "Model imported. Inference support is being integrated."
        } catch {
            status = "Import failed: \(error.localizedDescription)"
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(messages) else { return }
        UserDefaults.standard.set(data, forKey: messagesKey)
    }
}
