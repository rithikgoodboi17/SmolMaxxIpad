import SwiftUI

struct ContentView: View {
    @StateObject private var modelManager = ModelManager()
    @State private var showingImporter = false
    @State private var chatInput = ""
    @State private var messages: [ChatMessage] = []

    struct ChatMessage: Identifiable {
        let id = UUID()
        let text: String
        let isUser: Bool
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Model selector section
                VStack {
                    Text("Models")
                        .font(.headline)
                        .padding(.top)

                    List {
                        ForEach(modelManager.models) { model in
                            ModelRow(model: model, isSelected: modelManager.currentModel?.id == model.id) {
                                Task {
                                    await modelManager.loadModel(model)
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                modelManager.deleteModel(modelManager.models[index])
                            }
                        }
                    }

                    Button("Import Custom Model (.gguf)") {
                        showingImporter = true
                    }
                    .buttonStyle(.borderedProminent)
                    .padding()
                }

                Divider()

                // Chat interface
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(messages) { message in
                                ChatBubble(message: message)
                            }
                        }
                        .padding()
                    }
                }

                HStack {
                    TextField("Type a message...", text: $chatInput)
                        .textFieldStyle(.roundedBorder)

                    Button("Send") {
                        sendMessage()
                    }
                    .disabled(chatInput.isEmpty || modelManager.currentModel == nil)
                }
                .padding()
            }
            .navigationTitle("SmolMaxxIpad")
            .navigationBarItems(trailing: Button("Unload Model") {
                modelManager.unloadModel()
            })
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                handleFileImport(result)
            }
            .alert("Error", isPresented: .constant(modelManager.lastError != nil)) {
                Button("OK") {
                    modelManager.lastError = nil
                }
            } message: {
                Text(modelManager.lastError ?? "")
            }
        }
    }

    func sendMessage() {
        let message = chatInput
        chatInput = ""

        messages.append(ChatMessage(text: message, isUser: true))

        Task {
            let response = modelManager.chat(
                system: "You are a helpful assistant running locally on iPad.",
                user: message
            )
            messages.append(ChatMessage(text: response, isUser: false))
        }
    }

    func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            if let url = urls.first {
                Task {
                    await modelManager.importModel(from: url)
                }
            }
        case .failure(let error):
            modelManager.lastError = error.localizedDescription
        }
    }
}

struct ModelRow: View {
    let model: LLMModel
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(model.name)
                    .font(.headline)
                Text(model.formattedSize)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.blue)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.isUser {
                Spacer()
                Text(message.text)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
            } else {
                Text(message.text)
                    .padding()
                    .background(Color.gray.opacity(0.2))
                    .foregroundColor(.primary)
                    .cornerRadius(10)
                Spacer()
            }
        }
    }
}