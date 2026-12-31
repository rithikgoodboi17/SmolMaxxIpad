import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// A tensor entry read from a SafeTensors header. Offsets are relative to the
/// beginning of the tensor-data section, exactly as defined by SafeTensors.
struct StreamingTensorRecord: Identifiable {
    let id: String
    let shardURL: URL
    let dtype: String
    let shape: [Int]
    let dataOffset: UInt64
    let byteCount: UInt64
    let layerIndex: Int?
    let expertIndex: Int?
}

/// Header-only index. Opening a checkpoint reads JSON headers, never tensor payloads.
protocol StreamingCheckpointIndex {
    var sourceURL: URL { get }
    var tensors: [String: StreamingTensorRecord] { get }
    var shardCount: Int { get }
    var totalWeightBytes: UInt64 { get }
    var layerIndices: [Int] { get }
    var expertLocations: [(layer: Int, expert: Int)] { get }
    var formatDescription: String { get }
    func tensors(inLayer layer: Int) -> [StreamingTensorRecord]
    func tensors(inLayer layer: Int, expert: Int) -> [StreamingTensorRecord]
}

final class SafetensorsModelIndex: StreamingCheckpointIndex {
    let sourceURL: URL
    let tensors: [String: StreamingTensorRecord]
    let shardCount: Int
    let totalWeightBytes: UInt64
    var formatDescription: String { "SafeTensors" }

    var layerIndices: [Int] {
        Array(Set(tensors.values.compactMap(\.layerIndex))).sorted()
    }

    var expertLocations: [(layer: Int, expert: Int)] {
        let pairs = Set(tensors.values.compactMap { tensor -> String? in
            guard let layer = tensor.layerIndex, let expert = tensor.expertIndex else { return nil }
            return "\(layer):\(expert)"
        })
        return pairs.compactMap { value in
            let parts = value.split(separator: ":")
            guard parts.count == 2, let layer = Int(parts[0]), let expert = Int(parts[1]) else { return nil }
            return (layer, expert)
        }.sorted { ($0.layer, $0.expert) < ($1.layer, $1.expert) }
    }

    private init(sourceURL: URL, tensors: [String: StreamingTensorRecord], shardCount: Int) {
        self.sourceURL = sourceURL
        self.tensors = tensors
        self.shardCount = shardCount
        var total: UInt64 = 0
        for tensor in tensors.values {
            let (next, overflow) = total.addingReportingOverflow(tensor.byteCount)
            total = overflow ? UInt64.max : next
        }
        self.totalWeightBytes = total
    }

    static func open(at inputURL: URL) throws -> SafetensorsModelIndex {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: inputURL.path, isDirectory: &isDirectory)
        guard exists else { throw StreamingStoreError.fileNotFound(inputURL.lastPathComponent) }

        let directory: URL
        let manifestURL: URL?
        if isDirectory.boolValue {
            directory = inputURL
            manifestURL = try findManifest(in: directory)
        } else if inputURL.lastPathComponent.hasSuffix(".index.json") {
            directory = inputURL.deletingLastPathComponent()
            manifestURL = inputURL
        } else if inputURL.pathExtension.lowercased() == "safetensors" {
            directory = inputURL.deletingLastPathComponent()
            manifestURL = nil
        } else {
            throw StreamingStoreError.unsupportedInput
        }

        let weightMap: [String: String]?
        if let manifestURL {
            let raw = try Data(contentsOf: manifestURL)
            guard let json = try JSONSerialization.jsonObject(with: raw) as? [String: Any],
                  let map = json["weight_map"] as? [String: String] else {
                throw StreamingStoreError.invalidManifest
            }
            weightMap = map
        } else {
            weightMap = nil
        }

        let shardURLs: [URL]
        if let weightMap {
            let filenames = Set(weightMap.values)
            shardURLs = try filenames.map { filename in
                let candidate = directory.appendingPathComponent(filename).standardizedFileURL
                let root = directory.standardizedFileURL.path + "/"
                guard candidate.path.hasPrefix(root) else { throw StreamingStoreError.invalidShardPath(filename) }
                return candidate
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        } else if inputURL.pathExtension.lowercased() == "safetensors" {
            shardURLs = [inputURL]
        } else {
            shardURLs = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension.lowercased() == "safetensors" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }

        guard !shardURLs.isEmpty else { throw StreamingStoreError.noShards }
        var records: [String: StreamingTensorRecord] = [:]
        for shard in shardURLs {
            let header = try readHeader(from: shard)
            // SafeTensors offsets are shard-relative. Reject aliases/overlaps so
            // two tensor names cannot silently interpret the same payload bytes.
            var shardRanges: [(start: UInt64, end: UInt64, name: String)] = []
            for (name, value) in header {
                if name == "__metadata__" { continue }
                if let weightMap, weightMap[name] != shard.lastPathComponent { continue }
                guard let metadata = value as? [String: Any],
                      let dtype = metadata["dtype"] as? String,
                      let offsets = metadata["data_offsets"] as? [NSNumber],
                      offsets.count == 2,
                      let shapeValues = metadata["shape"] as? [NSNumber] else {
                    throw StreamingStoreError.invalidTensorHeader(name)
                }
                guard offsets.allSatisfy({ $0.int64Value >= 0 }) else {
                    throw StreamingStoreError.invalidTensorRange(name)
                }
                let start = offsets[0].uint64Value
                let end = offsets[1].uint64Value
                guard end >= start else { throw StreamingStoreError.invalidTensorRange(name) }
                shardRanges.append((start: start, end: end, name: name))
                let dataBytes = try dataSectionStart(for: shard)
                let fileSize = try fileSizeOf(shard)
                guard dataBytes <= fileSize, end <= fileSize - dataBytes else {
                    throw StreamingStoreError.tensorOutOfBounds(name)
                }
                let shape = shapeValues.map { $0.int64Value }
                guard shape.allSatisfy({ $0 >= 0 && $0 <= Int64(Int.max) }) else {
                    throw StreamingStoreError.invalidTensorHeader(name)
                }
                let expectedBytes = try Self.expectedTensorBytes(dtype: dtype, shape: shape, name: name)
                guard end - start == expectedBytes else {
                    throw StreamingStoreError.tensorByteCountMismatch(name)
                }
                guard records[name] == nil else { throw StreamingStoreError.duplicateTensor(name) }
                records[name] = StreamingTensorRecord(
                    id: name,
                    shardURL: shard,
                    dtype: dtype,
                    shape: shape.map(Int.init),
                    dataOffset: dataBytes + start,
                    byteCount: end - start,
                    layerIndex: captureIndex(in: name, pattern: #"(?:layers|layer|blocks|block|blk|h)\.(\d+)"#),
                    expertIndex: captureIndex(in: name, pattern: #"(?:experts?|expert)\.(\d+)"#)
                )
            }
            let orderedRanges = shardRanges.sorted {
                $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start
            }
            if orderedRanges.count > 1 {
                for index in 1..<orderedRanges.count {
                    let previous = orderedRanges[index - 1]
                    let current = orderedRanges[index]
                    if current.start < previous.end {
                        throw StreamingStoreError.invalidTensorRange(current.name)
                    }
                }
            }
        }

        if let weightMap {
            let missing = weightMap.keys.filter { records[$0] == nil }
            guard missing.isEmpty else { throw StreamingStoreError.missingTensors(missing.count) }
        }
        guard !records.isEmpty else { throw StreamingStoreError.noTensors }
        return SafetensorsModelIndex(sourceURL: inputURL, tensors: records, shardCount: shardURLs.count)
    }

    func tensors(inLayer layer: Int) -> [StreamingTensorRecord] {
        tensors.values.filter { $0.layerIndex == layer }.sorted { $0.id < $1.id }
    }

    func tensors(inLayer layer: Int, expert: Int) -> [StreamingTensorRecord] {
        tensors.values.filter { $0.layerIndex == layer && $0.expertIndex == expert }.sorted { $0.id < $1.id }
    }

    private static func expectedTensorBytes(dtype: String, shape: [Int64], name: String) throws -> UInt64 {
        let elementBytes: UInt64
        switch dtype {
        case "BOOL", "U8", "I8", "F8_E5M2", "F8_E4M3", "F8_E4M3FN", "F8_E8M0": elementBytes = 1
        case "F16", "BF16", "I16", "U16": elementBytes = 2
        case "F32", "I32", "U32": elementBytes = 4
        case "F64", "I64", "U64": elementBytes = 8
        default: throw StreamingStoreError.unsupportedTensorDType(name, dtype)
        }
        var elements: UInt64 = 1
        for dimension in shape {
            let value = UInt64(dimension)
            let (next, overflow) = elements.multipliedReportingOverflow(by: value)
            guard !overflow else { throw StreamingStoreError.sizeOverflow }
            elements = next
        }
        let (bytes, overflow) = elements.multipliedReportingOverflow(by: elementBytes)
        guard !overflow else { throw StreamingStoreError.sizeOverflow }
        return bytes
    }

    private static func findManifest(in directory: URL) throws -> URL? {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        if let manifest = files.first(where: { $0.lastPathComponent.hasSuffix(".safetensors.index.json") }) {
            return manifest
        }
        return nil
    }

    private static func readHeader(from url: URL) throws -> [String: Any] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let prefix = try handle.read(upToCount: 8), prefix.count == 8 else {
            throw StreamingStoreError.invalidHeader(url.lastPathComponent)
        }
        let headerLength = prefix.enumerated().reduce(UInt64(0)) { value, item in
            value | (UInt64(item.element) << (UInt64(item.offset) * 8))
        }
        guard headerLength > 1, headerLength <= 64 * 1024 * 1024 else {
            throw StreamingStoreError.invalidHeader(url.lastPathComponent)
        }
        guard let headerData = try handle.read(upToCount: Int(headerLength)), headerData.count == Int(headerLength),
              let object = try JSONSerialization.jsonObject(with: headerData) as? [String: Any] else {
            throw StreamingStoreError.invalidHeader(url.lastPathComponent)
        }
        return object
    }

    private static func dataSectionStart(for url: URL) throws -> UInt64 {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let prefix = try handle.read(upToCount: 8), prefix.count == 8 else {
            throw StreamingStoreError.invalidHeader(url.lastPathComponent)
        }
        let headerLength = prefix.enumerated().reduce(UInt64(0)) { value, item in
            value | (UInt64(item.element) << (UInt64(item.offset) * 8))
        }
        return 8 + headerLength
    }

    private static func fileSizeOf(_ url: URL) throws -> UInt64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize, size >= 0 else { throw StreamingStoreError.fileSizeUnavailable }
        return UInt64(size)
    }

    private static func captureIndex(in value: String, pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: value) else { return nil }
        return Int(value[range])
    }
}

enum StreamingStoreError: LocalizedError {
    case fileNotFound(String)
    case unsupportedInput
    case invalidManifest
    case invalidShardPath(String)
    case noShards
    case noTensors
    case invalidHeader(String)
    case invalidTensorHeader(String)
    case unsupportedTensorDType(String, String)
    case tensorByteCountMismatch(String)
    case duplicateTensor(String)
    case invalidTensorRange(String)
    case tensorOutOfBounds(String)
    case missingTensors(Int)
    case tensorNotFound(String)
    case tensorTooLarge(String)
    case noLayer(Int)
    case noExpert(layer: Int, expert: Int)
    case fileSizeUnavailable
    case invalidOuterSlice(String)
    case sizeOverflow

    var errorDescription: String? {
        switch self {
        case .fileNotFound(let name): return "Checkpoint not found: \(name)"
        case .unsupportedInput: return "Choose a .safetensors file, its model.safetensors.index.json, or a folder containing the checkpoint."
        case .invalidManifest: return "The SafeTensors index JSON does not contain a valid weight_map."
        case .invalidShardPath(let path): return "Unsafe shard path in index: \(path)"
        case .noShards: return "No SafeTensors shards were found."
        case .noTensors: return "No tensor entries were found in the checkpoint headers."
        case .invalidHeader(let file): return "Invalid SafeTensors header in \(file)."
        case .invalidTensorHeader(let name): return "Invalid metadata for tensor \(name)."
        case .unsupportedTensorDType(let name, let dtype): return "Tensor \(name) uses unsupported SafeTensors dtype \(dtype)."
        case .tensorByteCountMismatch(let name): return "Tensor \(name) byte range does not match its declared shape and dtype."
        case .duplicateTensor(let name): return "Tensor \(name) appears more than once across checkpoint shards."
        case .invalidTensorRange(let name): return "Invalid byte range for tensor \(name)."
        case .tensorOutOfBounds(let name): return "Tensor \(name) points outside its shard."
        case .missingTensors(let count): return "\(count) tensors listed in the manifest were not found in their shards."
        case .tensorNotFound(let name): return "Tensor not found: \(name)"
        case .tensorTooLarge(let name): return "Tensor \(name) exceeds the configured one-shot memory limit; use chunk streaming."
        case .noLayer(let layer): return "No tensor names were recognized for layer \(layer)."
        case .noExpert(let layer, let expert): return "No tensors were recognized for expert \(expert) in layer \(layer)."
        case .fileSizeUnavailable: return "Could not determine checkpoint file size."
        case .invalidOuterSlice(let name): return "Tensor \(name) cannot be divided into the requested equal outer-dimension slice."
        case .sizeOverflow: return "The total tensor byte count exceeds the supported 64-bit range."
        }
    }
}

struct StreamingReadStatistics {
    var bytesRead: UInt64 = 0
    var cacheHits: UInt64 = 0
    var cacheMisses: UInt64 = 0
    var residentCacheBytes: UInt64 = 0
    var cachedExperts: Int = 0
}

/// Bounded, file-backed tensor access. Dense layer weights can be consumed as
/// chunks; MoE expert tensors can be promoted into a capped LRU resident cache.
final class StorageBackedWeightStore {
    let index: any StreamingCheckpointIndex
    let cacheLimitBytes: UInt64
    private let lock = NSLock()
    /// Serializes cache fills so concurrent requests cannot each allocate a full
    /// expert-sized temporary buffer outside the resident-cache budget.
    private let prefetchLock = NSLock()
    private var expertCache: [String: (tensors: [String: Data], bytes: UInt64, stamp: UInt64)] = [:]
    private var cacheBytes: UInt64 = 0
    private var nextStamp: UInt64 = 0
    private var diskBytesRead: UInt64 = 0
    private var hits: UInt64 = 0
    private var misses: UInt64 = 0

    init(index: any StreamingCheckpointIndex, cacheLimitBytes: UInt64 = 128 * 1024 * 1024) {
        self.index = index
        // A zero-byte budget intentionally disables expert caching. Do not impose
        // a hidden minimum: callers must be able to enforce a tighter RAM budget. 
        self.cacheLimitBytes = cacheLimitBytes
    }

    var statistics: StreamingReadStatistics {
        lock.lock()
        defer { lock.unlock() }
        return StreamingReadStatistics(bytesRead: diskBytesRead, cacheHits: hits, cacheMisses: misses,
                                       residentCacheBytes: cacheBytes, cachedExperts: expertCache.count)
    }

    /// Reads one tensor in bounded chunks. The caller consumes each chunk before
    /// the next is allocated, keeping the reader's temporary buffer predictable.
    func streamTensor(named name: String, chunkBytes: Int = 4 * 1024 * 1024,
                      consume: (Data, UInt64) throws -> Void) throws {
        guard let tensor = index.tensors[name] else { throw StreamingStoreError.tensorNotFound(name) }
        try streamRange(of: tensor, start: 0, length: tensor.byteCount, name: name,
                        chunkBytes: chunkBytes, consume: consume)
    }

    /// Reads one equal contiguous slice along the final indexed tensor dimension.
    /// This is byte I/O only: it does not decode quantization or establish model-specific
    /// expert ordering. The caller must verify that the architecture stores the desired
    /// expert in this dimension and that the slice boundaries are quantization-safe.
    func streamOuterDimensionSlice(named name: String, index sliceIndex: Int,
                                   chunkBytes: Int = 4 * 1024 * 1024,
                                   consume: (Data, UInt64) throws -> Void) throws {
        guard let tensor = index.tensors[name] else { throw StreamingStoreError.tensorNotFound(name) }
        guard let outerCount = tensor.shape.last, outerCount > 0,
              sliceIndex >= 0, sliceIndex < outerCount else {
            throw StreamingStoreError.invalidOuterSlice(name)
        }
        let divisor = UInt64(outerCount)
        guard tensor.byteCount % divisor == 0 else {
            throw StreamingStoreError.invalidOuterSlice(name)
        }
        let sliceBytes = tensor.byteCount / divisor
        let sliceNumber = UInt64(sliceIndex)
        guard sliceNumber == 0 || sliceBytes <= UInt64.max / sliceNumber else {
            throw StreamingStoreError.invalidOuterSlice(name)
        }
        let start = sliceNumber * sliceBytes
        try streamRange(of: tensor, start: start, length: sliceBytes, name: name,
                        chunkBytes: chunkBytes, consume: consume)
    }

    private func streamRange(of tensor: StreamingTensorRecord, start: UInt64, length: UInt64,
                             name: String, chunkBytes: Int,
                             consume: (Data, UInt64) throws -> Void) throws {
        guard start <= tensor.byteCount, length <= tensor.byteCount - start,
              start <= UInt64.max - tensor.dataOffset else {
            throw StreamingStoreError.tensorOutOfBounds(name)
        }
        let chunkSize = min(max(64 * 1024, chunkBytes), 16 * 1024 * 1024)
        let handle = try FileHandle(forReadingFrom: tensor.shardURL)
        defer { try? handle.close() }
        try handle.seek(toOffset: tensor.dataOffset + start)
        var remaining = length
        var offset: UInt64 = 0
        while remaining > 0 {
            let amount = Int(min(remaining, UInt64(chunkSize)))
            guard let data = try handle.read(upToCount: amount), data.count == amount else {
                throw StreamingStoreError.tensorOutOfBounds(name)
            }
            try consume(data, offset)
            lock.lock()
            let (next, overflow) = diskBytesRead.addingReportingOverflow(UInt64(data.count))
            diskBytesRead = overflow ? UInt64.max : next
            lock.unlock()
            remaining -= UInt64(amount)
            offset += UInt64(amount)
        }
    }

    /// Sequentially walks all tensors associated with one transformer layer.
    /// The callback is the hand-off point for a future Metal/CPU layer executor.
    func streamLayer(_ layer: Int, chunkBytes: Int = 4 * 1024 * 1024,
                     consume: (String, Data, UInt64) throws -> Void) throws {
        let layerTensors = index.tensors(inLayer: layer)
        guard !layerTensors.isEmpty else { throw StreamingStoreError.noLayer(layer) }
        for tensor in layerTensors {
            try streamTensor(named: tensor.id, chunkBytes: chunkBytes) { data, offset in
                try consume(tensor.id, data, offset)
            }
        }
    }

    /// Warms one routed expert into the bounded LRU cache. Returns nil when the
    /// expert is larger than the cache budget; such experts remain streamable.
    func prefetchExpert(layer: Int, expert: Int) throws -> [String: Data]? {
        // Only one cache fill may allocate expert tensors at a time. This makes
        // the configured budget cover both cached experts and the expert in flight.
        prefetchLock.lock()
        defer { prefetchLock.unlock() }

        let key = "\(layer):\(expert)"
        lock.lock()
        if var cached = expertCache[key] {
            nextStamp = nextStamp == UInt64.max ? UInt64.max : nextStamp + 1
            cached.stamp = nextStamp
            expertCache[key] = cached
            hits = hits == UInt64.max ? UInt64.max : hits + 1
            let result = cached.tensors
            lock.unlock()
            return result
        }
        misses = misses == UInt64.max ? UInt64.max : misses + 1
        lock.unlock()

        let records = index.tensors(inLayer: layer, expert: expert)
        guard !records.isEmpty else { throw StreamingStoreError.noExpert(layer: layer, expert: expert) }
        let total = try records.reduce(UInt64(0)) { partial, tensor in
            let (next, overflow) = partial.addingReportingOverflow(tensor.byteCount)
            guard !overflow else { throw StreamingStoreError.sizeOverflow }
            return next
        }
        // A zero budget or an oversized expert means stream it directly instead.
        guard total > 0, total <= cacheLimitBytes else { return nil }

        // Evict before allocating the incoming expert, not after. The resident
        // cache plus this one in-flight load therefore never exceeds the budget.
        lock.lock()
        while cacheBytes > cacheLimitBytes - total,
              let oldest = expertCache.min(by: { $0.value.stamp < $1.value.stamp }) {
            cacheBytes -= oldest.value.bytes
            expertCache.removeValue(forKey: oldest.key)
        }
        lock.unlock()

        var loaded: [String: Data] = [:]
        for tensor in records {
            guard tensor.byteCount <= UInt64(Int.max) else { return nil }
            var buffer = Data()
            buffer.reserveCapacity(Int(tensor.byteCount))
            try streamTensor(named: tensor.id, chunkBytes: 8 * 1024 * 1024) { chunk, _ in buffer.append(chunk) }
            loaded[tensor.id] = buffer
        }

        lock.lock()
        nextStamp = nextStamp == UInt64.max ? UInt64.max : nextStamp + 1
        expertCache[key] = (loaded, total, nextStamp)
        cacheBytes += total
        lock.unlock()
        return loaded
    }
}

@MainActor
final class StorageStreamingPanelModel: ObservableObject {
    @Published var report = "Choose a GGUF or SafeTensors checkpoint to inspect its layer and expert layout."
    @Published var isScanning = false
    @Published var isProbing = false
    @Published var index: (any StreamingCheckpointIndex)?
    @Published var probeResult: String?
    @Published var cacheResult: String?
    private var store: StorageBackedWeightStore?
    private var securityScopedURL: URL?
    private var hasSecurityScope = false

    deinit {
        if hasSecurityScope { securityScopedURL?.stopAccessingSecurityScopedResource() }
    }

    func scan(_ url: URL) {
        if hasSecurityScope { securityScopedURL?.stopAccessingSecurityScopedResource() }
        hasSecurityScope = url.startAccessingSecurityScopedResource()
        securityScopedURL = url
        isScanning = true
        report = "Reading checkpoint headers only…"
        probeResult = nil
        cacheResult = nil
        index = nil
        store = nil
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let parsed: any StreamingCheckpointIndex
                if url.pathExtension.lowercased() == "gguf" {
                    parsed = try GGUFModelIndex.open(at: url)
                } else {
                    parsed = try SafetensorsModelIndex.open(at: url)
                }
                let weightSize = ByteCountFormatter.string(fromByteCount: Int64(clamping: parsed.totalWeightBytes), countStyle: .file)
                DispatchQueue.main.async {
                    self.index = parsed
                    self.store = StorageBackedWeightStore(index: parsed)
                    self.report = "\(parsed.formatDescription) · \(parsed.tensors.count.formatted()) tensors · \(parsed.layerIndices.count) layers · \(parsed.expertLocations.count) individually named expert groups · \(parsed.shardCount) shard(s) · \(weightSize) weights"
                    self.isScanning = false
                }
            } catch {
                DispatchQueue.main.async {
                    self.report = "Index failed: \(error.localizedDescription)"
                    self.isScanning = false
                }
            }
        }
    }

    func runLayerProbe() {
        guard let layer = index?.layerIndices.first, let store else { return }
        isProbing = true
        probeResult = "Streaming first indexed layer…"
        DispatchQueue.global(qos: .userInitiated).async {
            let start = Date()
            var bytes: UInt64 = 0
            var chunks = 0
            do {
                try store.streamLayer(layer, chunkBytes: 4 * 1024 * 1024) { _, data, _ in
                    bytes += UInt64(data.count)
                    chunks += 1
                }
                let elapsed = max(Date().timeIntervalSince(start), 0.001)
                let mib = Double(bytes) / 1_048_576
                let rate = mib / elapsed
                DispatchQueue.main.async {
                    self.probeResult = String(format: "Read %.1f MiB in %d chunks · %.1f MiB/s · max chunk 4 MiB", mib, chunks, rate)
                    self.isProbing = false
                }
            } catch {
                DispatchQueue.main.async {
                    self.probeResult = "Layer stream failed: \(error.localizedDescription)"
                    self.isProbing = false
                }
            }
        }
    }

    func prefetchFirstExpert() {
        guard let expert = index?.expertLocations.first, let store else {
            cacheResult = "No individually named expert groups were identified. Many GGUF MoE files pack all experts into larger tensors; this prototype does not yet slice those tensors by expert."
            return
        }
        cacheResult = "Paging expert \(expert.expert) from layer \(expert.layer)…"
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let data = try store.prefetchExpert(layer: expert.layer, expert: expert.expert)
                let stats = store.statistics
                let text: String
                if let data {
                    let bytes = data.values.reduce(UInt64(0)) { $0 &+ UInt64($1.count) }
                    text = "Expert paged: \(ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)) across \(data.count) tensors. Resident cache: \(ByteCountFormatter.string(fromByteCount: Int64(clamping: stats.residentCacheBytes), countStyle: .memory))."
                } else {
                    text = "This expert exceeds the 128 MiB cache cap; it remains available through chunk streaming."
                }
                DispatchQueue.main.async { self.cacheResult = text }
            } catch {
                DispatchQueue.main.async { self.cacheResult = "Expert paging failed: \(error.localizedDescription)" }
            }
        }
    }
}

struct StorageStreamingPanel: View {
    @StateObject private var model = StorageStreamingPanelModel()
    @State private var showImporter = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("STORAGE-BACKED ENGINE LAB", systemImage: "externaldrive.badge.timemachine")
                    .font(.system(size: 10, weight: .bold)).tracking(1.1)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("EXPERIMENTAL").font(.system(size: 9, weight: .bold)).foregroundStyle(.orange)
            }
            Text("Storage reader + bounded cache prototype")
                .font(.system(size: 18, weight: .bold, design: .rounded))
            Text("Inspect GGUF or SafeTensors checkpoints without loading all their weights. The reader streams indexed tensors in bounded chunks and exposes an experimental equal-slice byte reader for packed tensors. It does not identify routed experts, decode quantization, or execute those slices.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Button {
                showImporter = true
            } label: {
                Label("Inspect model checkpoint", systemImage: "folder.badge.plus")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isScanning || model.isProbing)
            if model.isScanning { ProgressView("Reading tensor index…").font(.caption) }
            Text(model.report).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            if let index = model.index {
                HStack(spacing: 8) {
                    metric("LAYERS", value: String(index.layerIndices.count))
                    metric("NAMED GROUPS", value: String(index.expertLocations.count))
                    metric("SHARDS", value: String(index.shardCount))
                }
                Button {
                    model.runLayerProbe()
                } label: {
                    HStack {
                        if model.isProbing { ProgressView().controlSize(.small) }
                        Text(model.isProbing ? "Streaming…" : "Stream first layer (4 MiB chunks)")
                    }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(model.isProbing || index.layerIndices.isEmpty)
                if let probe = model.probeResult {
                    Text(probe).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
                Button("Cache first individually indexed expert group") { model.prefetchFirstExpert() }
                    .font(.system(size: 11, weight: .semibold))
                    .disabled(index.expertLocations.isEmpty)
                if let result = model.cacheResult {
                    Text(result).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            Text("Important: this is the real storage reader and bounded cache prototype. It is not connected to the transformer decoder. The chat engine still uses llama.cpp mmap; this panel does not yet enable AirLLM-style dense-layer execution or Colibrì-style routed expert execution.")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.orange)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item, .folder], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { model.scan(url) }
            case .failure(let error):
                model.report = "Could not open checkpoint: \(error.localizedDescription)"
            }
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold, design: .rounded))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(9)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }
}
