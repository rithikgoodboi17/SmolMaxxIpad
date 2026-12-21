import Foundation

struct ModelListing: Identifiable {
    let id: String
    let name: String
    let family: String
    let parameters: String
    let quantization: String
    let size: String
    let description: String
    let url: URL
    let filename: String
    let recommended: Bool
    let useCase: String
    let estimatedSpeed: String

    static let all: [ModelListing] = [
        ModelListing(id: "qwen05", name: "Qwen 2.5 0.5B Instruct", family: "Qwen", parameters: "0.5B", quantization: "Q4_K_M", size: "491 MB", description: "Tiny and responsive. A good first model for testing local inference.", url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf")!, filename: "qwen2.5-0.5b-instruct-q4_k_m.gguf", recommended: false, useCase: "Fast lightweight chat", estimatedSpeed: "25–50 tok/s"),
        ModelListing(id: "llama1", name: "Llama 3.2 1B Instruct", family: "Meta", parameters: "1B", quantization: "Q4_K_M", size: "808 MB", description: "Compact general assistant for everyday questions and short tasks.", url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf")!, filename: "Llama-3.2-1B-Instruct-Q4_K_M.gguf", recommended: false, useCase: "General chat", estimatedSpeed: "18–38 tok/s"),
        ModelListing(id: "qwen15", name: "Qwen 2.5 1.5B Instruct", family: "Qwen", parameters: "1.5B", quantization: "Q4_K_M", size: "1.12 GB", description: "Best starting balance of capability, file size and speed for this iPad.", url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf")!, filename: "qwen2.5-1.5b-instruct-q4_k_m.gguf", recommended: true, useCase: "Balanced everyday assistant", estimatedSpeed: "12–28 tok/s"),
        ModelListing(id: "smollm", name: "SmolLM2 1.7B Instruct", family: "Hugging Face", parameters: "1.7B", quantization: "Q4_K_M", size: "1.06 GB", description: "Small open model designed for resource-conscious local use.", url: URL(string: "https://huggingface.co/HuggingFaceTB/SmolLM2-1.7B-Instruct-GGUF/resolve/main/smollm2-1.7b-instruct-q4_k_m.gguf")!, filename: "smollm2-1.7b-instruct-q4_k_m.gguf", recommended: false, useCase: "Compact assistant", estimatedSpeed: "10–24 tok/s"),
        ModelListing(id: "qwen3", name: "Qwen 2.5 3B Instruct", family: "Qwen", parameters: "3B", quantization: "Q4_K_M", size: "2.1 GB", description: "More capable, but uses more memory and may run slower. Try after smaller models.", url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf")!, filename: "qwen2.5-3b-instruct-q4_k_m.gguf", recommended: false, useCase: "Higher capability", estimatedSpeed: "6–16 tok/s")
    ]
}


// Stable namespace used by the SwiftUI storefront.
enum ModelCatalog {
    static var all: [ModelListing] { ModelListing.all }
}
