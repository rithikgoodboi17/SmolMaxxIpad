import Foundation
import SwiftUI

struct HFModel: Decodable, Identifiable {
    let id: String
    let downloads: Int?
    let likes: Int?
    let siblings: [HFFile]?
}
struct HFFile: Decodable, Identifiable {
    let rfilename: String
    let size: Int64?
    var id: String { rfilename }
}

@MainActor
final class HuggingFaceGGUFSearch: ObservableObject {
    @Published private(set) var models: [HFModel] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var hasMore = false
    private var skip = 0
    private var query = ""
    private let pageSize = 100

    func search(_ value: String, append: Bool = false) async {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !loading else { return }
        if !append { query = clean; skip = 0; models = [] }
        loading = true
        error = nil
        defer { loading = false }
        var c = URLComponents(string: "https://huggingface.co/api/models")
        c?.queryItems = [
            .init(name: "search", value: query), .init(name: "filter", value: "gguf"),
            .init(name: "sort", value: "downloads"), .init(name: "direction", value: "-1"),
            .init(name: "limit", value: String(pageSize)), .init(name: "skip", value: String(skip)),
            .init(name: "full", value: "true"), .init(name: "blobs", value: "true")
        ]
        guard let url = c?.url else { error = "Could not create search request."; return }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            let page = try JSONDecoder().decode([HFModel].self, from: data)
            let known = Set(models.map(\.id))
            models += page.filter { !known.contains($0.id) && !(($0.siblings ?? []).filter { $0.rfilename.lowercased().hasSuffix(".gguf") }.isEmpty) }
            skip += page.count
            hasMore = page.count == pageSize
            if models.isEmpty { error = "No GGUF repositories found. Try Qwen, Gemma, Llama, DeepSeek or Kimi." }
        } catch let caughtError {
            error = "Hugging Face search failed: \(caughtError.localizedDescription)"
        }
    }

    func files(_ model: HFModel) -> [HFFile] {
        (model.siblings ?? []).filter { $0.rfilename.lowercased().hasSuffix(".gguf") && !$0.rfilename.lowercased().contains("mmproj") }
    }

    func listing(_ model: HFModel, _ file: HFFile) -> ModelListing? {
        let filename = URL(fileURLWithPath: file.rfilename).lastPathComponent
        let segmentCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let repo = model.id.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: segmentCharacters) ?? String($0) }.joined(separator: "/")
        let path = file.rfilename.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: segmentCharacters) ?? String($0) }.joined(separator: "/")
        guard let url = URL(string: "https://huggingface.co/\(repo)/resolve/main/\(path)") else { return nil }
        let localFilename = model.id.replacingOccurrences(of: "/", with: "__") + "__" + filename
        let upper = filename.uppercased()
        let quant = ["Q4_K_M","Q4_K_S","Q5_K_M","Q5_K_S","Q4_0","Q3_K_M","Q6_K","Q8_0","IQ4_XS","IQ3_M","IQ2_M","F16","BF16"].first { upper.contains($0) } ?? "GGUF"
        let slug = (model.id + "-" + filename).lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }
        let id = String(slug).split(separator: "-").joined(separator: "-")
        return ModelListing(id: String(id.prefix(90)), name: model.id + " · " + filename, family: "Hugging Face community", parameters: "Community", quantization: quant, size: file.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Unknown size", description: "Community GGUF. Check its model card and license. Downloading does not guarantee compatibility or that it fits this iPad.", url: url, filename: localFilename, recommended: false, useCase: "Community GGUF", estimatedSpeed: "Not measured", expectedBytes: file.size)
    }
}

struct HuggingFaceGGUFBrowser: View {
    let onDownload: (ModelListing) -> Void
    let isDownloading: Bool
    @StateObject private var search = HuggingFaceGGUFSearch()
    @State private var query = "Qwen"
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("LIVE HUGGING FACE GGUF CATALOGUE", systemImage: "globe").font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(.secondary)
            HStack {
                TextField("Search Qwen, Gemma, Llama, Kimi…", text: $query)
                    .font(.system(size: 12)).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit { Task { await search.search(query) } }
                Button { Task { await search.search(query) } } label: {
                    if search.loading { ProgressView().controlSize(.small) } else { Image(systemName: "magnifyingglass") }
                }.disabled(search.loading)
            }.padding(10).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            Text("Searches public Hugging Face repositories and lists single-file GGUF downloads. Split GGUF sets are not supported here. Model licenses, architecture support and memory fit must be checked before use.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            if let error = search.error { Text(error).font(.system(size: 10)).foregroundStyle(.orange) }
            ForEach(search.models) { model in
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        if expanded.contains(model.id) { expanded.remove(model.id) } else { expanded.insert(model.id) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.id).font(.system(size: 12, weight: .semibold)).foregroundStyle(.primary)
                                Text("\(model.downloads ?? 0) downloads · \(search.files(model).count) GGUF files").font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: expanded.contains(model.id) ? "chevron.up" : "chevron.down").foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                    if expanded.contains(model.id) {
                        ForEach(search.files(model)) { file in
                            if let item = search.listing(model, file) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(file.rfilename).font(.system(size: 9, weight: .medium)).lineLimit(2)
                                        Text(file.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Unknown size").font(.system(size: 9)).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Get") { onDownload(item) }.font(.system(size: 10, weight: .semibold)).buttonStyle(.borderedProminent)
                                        .disabled(isDownloading || file.rfilename.range(of: #"-\d{5}-of-\d{5}\.gguf$"#, options: .regularExpression) != nil)
                                }.padding(.vertical, 4)
                            }
                        }
                    }
                }.padding(10).background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }
            if search.hasMore {
                Button("Load next 100 repositories") { Task { await search.search(query, append: true) } }
                    .buttonStyle(.bordered).disabled(search.loading)
            }
        }
        .padding(14).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task { if search.models.isEmpty { await search.search(query) } }
    }
}
