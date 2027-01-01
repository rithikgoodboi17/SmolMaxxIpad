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
    var expectedBytes: Int64? = nil

    var deviceWarning: String? {
        switch id {
        case "qwen7": return "CAUTION · 4.7 GB weights; may fail on 8 GB after context/runtime memory."
        case "qwen8": return "HIGH RISK · 5.0 GB weights; not recommended for this iPad."
        case "olmoe": return "EXPERIMENTAL MoE TEST · 3.02 GB weights. Requires compatible host-backed expert placement and cache behavior; not verified on this iPad. Try 1K context and monitor memory."
        case "qwen14": return "NOT YET SUPPORTED FOR GENERATION · the current chat engine loads full GGUF models; storage streaming is not connected to inference."
        case "qwen32": return "NOT YET SUPPORTED FOR GENERATION · downloading is possible, but the current chat engine cannot stream its layers from storage."
        default: return nil
        }
    }

    static let all: [ModelListing] = [
        ModelListing(id: "qwen05", name: "Qwen 2.5 0.5B Instruct", family: "Qwen", parameters: "0.5B", quantization: "Q4_K_M", size: "491 MB", description: "Tiny and responsive. A good first model for testing local inference.", url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf")!, filename: "qwen2.5-0.5b-instruct-q4_k_m.gguf", recommended: false, useCase: "Fast lightweight chat", estimatedSpeed: "25–50 tok/s"),
        ModelListing(id: "llama1", name: "Llama 3.2 1B Instruct", family: "Meta", parameters: "1B", quantization: "Q4_K_M", size: "808 MB", description: "Compact general assistant for everyday questions and short tasks.", url: URL(string: "https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf")!, filename: "Llama-3.2-1B-Instruct-Q4_K_M.gguf", recommended: false, useCase: "General chat", estimatedSpeed: "18–38 tok/s"),
        ModelListing(id: "qwen15", name: "Qwen 2.5 1.5B Instruct", family: "Qwen", parameters: "1.5B", quantization: "Q4_K_M", size: "1.12 GB", description: "Best starting balance of capability, file size and speed for this iPad.", url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf")!, filename: "qwen2.5-1.5b-instruct-q4_k_m.gguf", recommended: true, useCase: "Balanced everyday assistant", estimatedSpeed: "12–28 tok/s"),
        ModelListing(id: "smollm", name: "SmolLM2 1.7B Instruct", family: "Hugging Face", parameters: "1.7B", quantization: "Q4_K_M", size: "1.06 GB", description: "Small open model designed for resource-conscious local use.", url: URL(string: "https://huggingface.co/HuggingFaceTB/SmolLM2-1.7B-Instruct-GGUF/resolve/main/smollm2-1.7b-instruct-q4_k_m.gguf")!, filename: "smollm2-1.7b-instruct-q4_k_m.gguf", recommended: false, useCase: "Compact assistant", estimatedSpeed: "10–24 tok/s"),
        ModelListing(id: "qwen3", name: "Qwen 2.5 3B Instruct", family: "Qwen", parameters: "3B", quantization: "Q4_K_M", size: "2.1 GB", description: "More capable, but uses more memory and may run slower. Try after smaller models.", url: URL(string: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf")!, filename: "qwen2.5-3b-instruct-q4_k_m.gguf", recommended: false, useCase: "Higher capability", estimatedSpeed: "6–16 tok/s"),
        ModelListing(id: "qwen4", name: "Qwen3 4B Instruct", family: "Qwen", parameters: "4B", quantization: "Q4_K_M", size: "2.5 GB", description: "A stronger small model for reasoning and general chat. A sensible upper-range experiment for this iPad.", url: URL(string: "https://huggingface.co/bartowski/Qwen_Qwen3-4B-GGUF/resolve/main/Qwen_Qwen3-4B-Q4_K_M.gguf")!, filename: "Qwen_Qwen3-4B-Q4_K_M.gguf", recommended: false, useCase: "Reasoning and general chat", estimatedSpeed: "4–10 tok/s"),
        ModelListing(id: "gemma4", name: "Gemma 3 4B Instruct", family: "Google Gemma", parameters: "4B", quantization: "Q4_K_M", size: "2.49 GB", description: "Gemma 3 instruction model. Text chat is supported by compatible llama.cpp builds; vision inputs are not exposed in this app yet.", url: URL(string: "https://huggingface.co/bartowski/google_gemma-3-4b-it-GGUF/resolve/main/gemma-3-4b-it-Q4_K_M.gguf")!, filename: "gemma-3-4b-it-Q4_K_M.gguf", recommended: false, useCase: "General chat and reasoning", estimatedSpeed: "Not measured"),
        ModelListing(id: "qwen7", name: "Qwen 2.5 7B Instruct", family: "Qwen", parameters: "7B", quantization: "Q4_K_M", size: "4.7 GB", description: "Larger general-purpose model. It may load only with a short context and low memory pressure; not a guaranteed fit.", url: URL(string: "https://huggingface.co/bartowski/Qwen2.5-7B-Instruct-GGUF/resolve/main/Qwen2.5-7B-Instruct-Q4_K_M.gguf")!, filename: "Qwen2.5-7B-Instruct-Q4_K_M.gguf", recommended: false, useCase: "Higher capability", estimatedSpeed: "1–5 tok/s"),
        ModelListing(id: "qwen8", name: "Qwen3 8B", family: "Qwen", parameters: "8B", quantization: "Q4_K_M", size: "5.0 GB", description: "Large experimental model. File size is only the weights; context and runtime memory are additional.", url: URL(string: "https://huggingface.co/bartowski/Qwen_Qwen3-8B-GGUF/resolve/main/Qwen_Qwen3-8B-Q4_K_M.gguf")!, filename: "Qwen_Qwen3-8B-Q4_K_M.gguf", recommended: false, useCase: "Experimental large model", estimatedSpeed: "May be very slow"),
        ModelListing(id: "olmoe", name: "OLMoE 1B/7B Instruct · MoE", family: "AllenAI OLMoE", parameters: "7B total · ~1B active", quantization: "Q3_K_S", size: "3.02 GB", description: "Architecture-specific MoE cache test candidate. The pinned llama.cpp v1.2.0 supports the OLMoE architecture. This is an experiment, not a guaranteed fit or proven cache result.", url: URL(string: "https://huggingface.co/allenai/OLMoE-1B-7B-0924-Instruct-GGUF/resolve/main/olmoe-1b-7b-0924-instruct-q3_k_s.gguf")!, filename: "olmoe-1b-7b-0924-instruct-q3_k_s.gguf", recommended: false, useCase: "Experimental MoE cache test", estimatedSpeed: "Not measured"),
        ModelListing(id: "qwen14", name: "Qwen3 14B", family: "Qwen", parameters: "14B", quantization: "Q4_K_M", size: "9.0 GB", description: "10B+ experimental entry. Included so you can explore the catalogue, but this quantization exceeds the iPad Air 8 GB physical memory before runtime overhead.", url: URL(string: "https://huggingface.co/bartowski/Qwen_Qwen3-14B-GGUF/resolve/main/Qwen_Qwen3-14B-Q4_K_M.gguf")!, filename: "Qwen_Qwen3-14B-Q4_K_M.gguf", recommended: false, useCase: "10B+ experimental", estimatedSpeed: "Not expected to run"),
        ModelListing(id: "qwen32", name: "Qwen3 32B", family: "Qwen", parameters: "32B", quantization: "Q4_K_M", size: "19.8 GB", description: "Very large experimental catalogue entry. Cannot fit in this iPad 8 GB memory as a local model.", url: URL(string: "https://huggingface.co/Qwen/Qwen3-32B-GGUF/resolve/main/Qwen3-32B-Q4_K_M.gguf")!, filename: "Qwen3-32B-Q4_K_M.gguf", recommended: false, useCase: "10B+ experimental", estimatedSpeed: "Not expected to run")
    ]
}


// Stable namespace used by the SwiftUI storefront.
enum ModelCatalog {
    static var all: [ModelListing] { ModelListing.all }
}
