import Foundation

/// Sequential little-endian reader for GGUF metadata and tensor descriptors.
/// Tensor payloads remain on disk and are never read while building the index.
private final class GGUFHeaderReader {
    private let handle: FileHandle
    let fileSize: UInt64
    private(set) var offset: UInt64 = 0

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize, size >= 0 else {
            try? handle.close()
            throw GGUFIndexError.fileSizeUnavailable
        }
        fileSize = UInt64(size)
    }

    deinit { try? handle.close() }

    func read(_ count: Int) throws -> Data {
        guard count >= 0, UInt64(count) <= fileSize - min(offset, fileSize) else {
            throw GGUFIndexError.truncatedHeader
        }
        guard let data = try handle.read(upToCount: count), data.count == count else {
            throw GGUFIndexError.truncatedHeader
        }
        offset += UInt64(count)
        return data
    }

    func readUInt8() throws -> UInt8 { try read(1)[0] }

    func readUInt16() throws -> UInt16 {
        let bytes = try read(2)
        return UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
    }

    func readUInt32() throws -> UInt32 {
        let bytes = try read(4)
        return bytes.enumerated().reduce(UInt32(0)) { $0 | (UInt32($1.element) << (UInt32($1.offset) * 8)) }
    }

    func readUInt64() throws -> UInt64 {
        let bytes = try read(8)
        return bytes.enumerated().reduce(UInt64(0)) { $0 | (UInt64($1.element) << (UInt64($1.offset) * 8)) }
    }

    func readUnsignedInteger(type: UInt32) throws -> UInt64? {
        switch type {
        case 0: return UInt64(try readUInt8())
        case 1:
            let value = Int8(bitPattern: try readUInt8())
            return value >= 0 ? UInt64(value) : nil
        case 2: return UInt64(try readUInt16())
        case 3:
            let bytes = try read(2)
            let value = Int16(bitPattern: UInt16(bytes[0]) | (UInt16(bytes[1]) << 8))
            return value >= 0 ? UInt64(value) : nil
        case 4: return UInt64(try readUInt32())
        case 5:
            let value = Int32(bitPattern: try readUInt32())
            return value >= 0 ? UInt64(value) : nil
        case 10: return try readUInt64()
        case 11:
            let value = Int64(bitPattern: try readUInt64())
            return value >= 0 ? UInt64(value) : nil
        default: return nil
        }
    }

    func readString(maxBytes: UInt64 = 16 * 1024 * 1024) throws -> String {
        let length = try readUInt64()
        guard length <= maxBytes, length <= UInt64(Int.max) else {
            throw GGUFIndexError.invalidStringLength
        }
        let data = try read(Int(length))
        guard let value = String(data: data, encoding: .utf8) else {
            throw GGUFIndexError.invalidUTF8
        }
        return value
    }

    func skip(_ count: UInt64) throws {
        guard count <= fileSize, offset <= fileSize - count else {
            throw GGUFIndexError.truncatedHeader
        }
        offset += count
        try handle.seek(toOffset: offset)
    }

    func skipMetadataValue(type: UInt32) throws {
        switch type {
        case 0, 1, 7: try skip(1)
        case 2, 3: try skip(2)
        case 4, 5, 6: try skip(4)
        case 8: // string
            let count = try readUInt64()
            guard count <= 16 * 1024 * 1024 else { throw GGUFIndexError.invalidStringLength }
            try skip(count)
        case 9: // array
            let elementType = try readUInt32()
            let count = try readUInt64()
            guard count <= 100_000_000 else { throw GGUFIndexError.invalidArrayLength }
            if let width = Self.primitiveWidth(elementType) {
                guard count <= UInt64.max / width else { throw GGUFIndexError.invalidArrayLength }
                try skip(count * width)
            } else if elementType == 8 {
                // String arrays have a length prefix per member.
                for _ in 0..<count {
                    let length = try readUInt64()
                    guard length <= 16 * 1024 * 1024 else { throw GGUFIndexError.invalidStringLength }
                    try skip(length)
                }
            } else {
                throw GGUFIndexError.unsupportedMetadataType(elementType)
            }
        case 10, 11, 12: try skip(8)
        default: throw GGUFIndexError.unsupportedMetadataType(type)
        }
    }

    static func primitiveWidth(_ type: UInt32) -> UInt64? {
        switch type {
        case 0, 1, 7: return 1
        case 2, 3: return 2
        case 4, 5, 6: return 4
        case 10, 11, 12: return 8
        default: return nil
        }
    }
}

private struct GGUFShardHeader {
    let version: UInt32
    let tensors: [StreamingTensorRecord]
    let splitCount: Int
    let splitIndex: Int?
}

/// GGUF v2/v3 tensor index with split-file support. Reads metadata and tensor
/// descriptors only; each tensor remains an offset into its original shard.
final class GGUFModelIndex: StreamingCheckpointIndex {
    let sourceURL: URL
    let tensors: [String: StreamingTensorRecord]
    let shardCount: Int
    let totalWeightBytes: UInt64
    let version: UInt32

    var formatDescription: String { "GGUF v\(version)" }
    var layerIndices: [Int] {
        Array(Set(tensors.values.compactMap(\.layerIndex))).sorted()
    }
    var expertLocations: [(layer: Int, expert: Int)] {
        let keys = Set(tensors.values.compactMap { tensor -> String? in
            guard let layer = tensor.layerIndex, let expert = tensor.expertIndex else { return nil }
            return "\(layer):\(expert)"
        })
        return keys.compactMap { key in
            let parts = key.split(separator: ":")
            guard parts.count == 2, let layer = Int(parts[0]), let expert = Int(parts[1]) else { return nil }
            return (layer, expert)
        }.sorted { ($0.layer, $0.expert) < ($1.layer, $1.expert) }
    }

    private init(sourceURL: URL, records: [String: StreamingTensorRecord], shardCount: Int, version: UInt32) throws {
        self.sourceURL = sourceURL
        self.tensors = records
        self.shardCount = shardCount
        self.version = version
        var total: UInt64 = 0
        for record in records.values {
            let (next, overflow) = total.addingReportingOverflow(record.byteCount)
            guard !overflow else { throw GGUFIndexError.totalWeightSizeOverflow }
            total = next
        }
        self.totalWeightBytes = total
    }

    func tensors(inLayer layer: Int) -> [StreamingTensorRecord] {
        tensors.values.filter { $0.layerIndex == layer }.sorted { $0.id < $1.id }
    }

    func tensors(inLayer layer: Int, expert: Int) -> [StreamingTensorRecord] {
        tensors.values.filter { $0.layerIndex == layer && $0.expertIndex == expert }.sorted { $0.id < $1.id }
    }

    static func open(at inputURL: URL) throws -> GGUFModelIndex {
        guard inputURL.pathExtension.lowercased() == "gguf" else {
            throw GGUFIndexError.notGGUF
        }
        let first = try readShard(inputURL)
        let paths = try splitShardURLs(firstCount: first.splitCount, firstURL: inputURL)
        var all: [String: StreamingTensorRecord] = [:]
        var version = first.version

        for (ordinal, path) in paths.enumerated() {
            let shard = ordinal == 0 ? first : try readShard(path)
            if shard.version != version { throw GGUFIndexError.inconsistentShardVersion }
            guard shard.splitCount == first.splitCount else {
                throw GGUFIndexError.inconsistentSplitCount
            }
            if first.splitCount > 1 {
                guard shard.splitIndex == ordinal else {
                    throw GGUFIndexError.unexpectedSplitIndex(expected: ordinal, actual: shard.splitIndex)
                }
            }
            for tensor in shard.tensors {
                guard all[tensor.id] == nil else { throw GGUFIndexError.duplicateTensor(tensor.id) }
                all[tensor.id] = tensor
            }
        }
        guard !all.isEmpty else { throw GGUFIndexError.noTensors }
        return try GGUFModelIndex(sourceURL: inputURL, records: all, shardCount: paths.count, version: version)
    }

    private static func splitShardURLs(firstCount: Int, firstURL: URL) throws -> [URL] {
        guard firstCount > 0, firstCount <= 9999 else { throw GGUFIndexError.invalidSplitCount }
        guard firstCount > 1 else { return [firstURL] }
        let filename = firstURL.lastPathComponent
        let pattern = #"-(\d{5})-of-(\d{5})\.gguf$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: filename, range: NSRange(filename.startIndex..., in: filename)),
              let range = Range(match.range(at: 1), in: filename),
              let totalRange = Range(match.range(at: 2), in: filename) else {
            throw GGUFIndexError.invalidSplitFilename
        }
        guard Int(filename[range]) == 1 else { throw GGUFIndexError.expectedFirstSplit }
        guard Int(filename[totalRange]) == firstCount else {
            throw GGUFIndexError.filenameSplitCountMismatch
        }
        var paths: [URL] = []
        for part in 1...firstCount {
            var name = filename
            name.replaceSubrange(range, with: String(format: "%05d", part))
            let path = firstURL.deletingLastPathComponent().appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: path.path) else {
                throw GGUFIndexError.missingSplit(name)
            }
            paths.append(path)
        }
        return paths
    }

    private static func readShard(_ url: URL) throws -> GGUFShardHeader {
        let reader = try GGUFHeaderReader(url: url)
        let magic = try reader.read(4)
        guard String(data: magic, encoding: .ascii) == "GGUF" else { throw GGUFIndexError.notGGUF }
        let version = try reader.readUInt32()
        guard version == 2 || version == 3 else { throw GGUFIndexError.unsupportedVersion(version) }
        let tensorCount = try reader.readUInt64()
        let metadataCount = try reader.readUInt64()
        guard tensorCount <= 16_777_216, metadataCount <= 1_048_576 else {
            throw GGUFIndexError.implausibleHeader
        }

        var alignment: UInt64 = 32
        var splitCount = 1
        var splitIndex: Int?
        for _ in 0..<metadataCount {
            let key = try reader.readString()
            let type = try reader.readUInt32()
            if key == "general.alignment" {
                guard let value = try reader.readUnsignedInteger(type: type) else {
                    throw GGUFIndexError.invalidAlignment
                }
                alignment = value
            } else if key == "split.count" {
                guard let value = try reader.readUnsignedInteger(type: type), value > 0, value <= 9999 else {
                    throw GGUFIndexError.invalidSplitCount
                }
                splitCount = Int(value)
            } else if key == "split.no" {
                guard let value = try reader.readUnsignedInteger(type: type), value <= 9998 else {
                    throw GGUFIndexError.invalidSplitIndex
                }
                splitIndex = Int(value)
            } else {
                try reader.skipMetadataValue(type: type)
            }
        }
        guard alignment > 0, alignment <= 1_048_576, alignment & (alignment - 1) == 0 else {
            throw GGUFIndexError.invalidAlignment
        }

        var descriptors: [(name: String, dimensions: [UInt64], type: UInt32, relativeOffset: UInt64, byteCount: UInt64)] = []
        descriptors.reserveCapacity(Int(tensorCount))
        for _ in 0..<tensorCount {
            let name = try reader.readString()
            let dimensionsCount = try reader.readUInt32()
            guard (1...4).contains(dimensionsCount) else { throw GGUFIndexError.invalidTensorDimensions(name) }
            var dimensions: [UInt64] = []
            for _ in 0..<dimensionsCount {
                let dimension = try reader.readUInt64()
                guard dimension > 0 else { throw GGUFIndexError.invalidTensorDimensions(name) }
                dimensions.append(dimension)
            }
            let type = try reader.readUInt32()
            let relativeOffset = try reader.readUInt64()
            guard dimensions.allSatisfy({ $0 <= UInt64(Int.max) }) else {
                throw GGUFIndexError.invalidTensorDimensions(name)
            }
            guard relativeOffset % alignment == 0 else {
                throw GGUFIndexError.misalignedTensorOffset(name)
            }
            let bytes = try tensorByteCount(type: type, dimensions: dimensions, name: name)
            descriptors.append((name, dimensions, type, relativeOffset, bytes))
        }

        // Tensor payload ranges in one shard must be disjoint. GGUF may leave
        // padding between tensors, but overlapping ranges indicate corrupt metadata.
        let orderedDescriptors = descriptors.sorted { $0.relativeOffset < $1.relativeOffset }
        for pair in zip(orderedDescriptors, orderedDescriptors.dropFirst()) {
            let (end, overflow) = pair.0.relativeOffset.addingReportingOverflow(pair.0.byteCount)
            guard !overflow else { throw GGUFIndexError.offsetOverflow }
            guard end <= pair.1.relativeOffset else {
                throw GGUFIndexError.overlappingTensorRanges(pair.1.name)
            }
        }

        guard reader.offset <= UInt64.max - (alignment - 1) else { throw GGUFIndexError.offsetOverflow }
        let dataStart = ((reader.offset + alignment - 1) / alignment) * alignment
        guard dataStart <= reader.fileSize else { throw GGUFIndexError.truncatedHeader }
        var records: [StreamingTensorRecord] = []
        records.reserveCapacity(descriptors.count)
        for descriptor in descriptors {
            guard descriptor.relativeOffset <= UInt64.max - dataStart else { throw GGUFIndexError.offsetOverflow }
            let absolute = dataStart + descriptor.relativeOffset
            guard absolute <= reader.fileSize,
                  descriptor.byteCount <= reader.fileSize - absolute else {
                throw GGUFIndexError.tensorOutsideFile(descriptor.name)
            }
            records.append(StreamingTensorRecord(
                id: descriptor.name,
                shardURL: url,
                dtype: "GGML type \(descriptor.type)",
                shape: descriptor.dimensions.map { Int($0) },
                dataOffset: absolute,
                byteCount: descriptor.byteCount,
                layerIndex: captureIndex(in: descriptor.name, pattern: #"(?:layers|layer|blocks|block|blk|h)\.(\d+)"#),
                expertIndex: captureIndex(in: descriptor.name, pattern: #"(?:experts?|expert)\.(\d+)"#)
            ))
        }
        return GGUFShardHeader(version: version, tensors: records, splitCount: splitCount, splitIndex: splitIndex)
    }

    private static func tensorByteCount(type: UInt32, dimensions: [UInt64], name: String) throws -> UInt64 {
        let layout: (block: UInt64, bytes: UInt64)
        switch type {
        case 0: layout = (1, 4)       // F32
        case 1: layout = (1, 2)       // F16
        case 2: layout = (32, 18)     // Q4_0
        case 3: layout = (32, 20)     // Q4_1
        case 6: layout = (32, 22)     // Q5_0
        case 7: layout = (32, 24)     // Q5_1
        case 8: layout = (32, 34)     // Q8_0
        case 9: layout = (32, 36)     // Q8_1
        case 10: layout = (256, 84)   // Q2_K
        case 11: layout = (256, 110)  // Q3_K
        case 12: layout = (256, 144)  // Q4_K
        case 13: layout = (256, 176)  // Q5_K
        case 14: layout = (256, 210)  // Q6_K
        case 15: layout = (256, 292)  // Q8_K
        case 16: layout = (256, 66)   // IQ2_XXS
        case 17: layout = (256, 74)   // IQ2_XS
        case 18: layout = (256, 98)   // IQ3_XXS
        case 19: layout = (256, 50)   // IQ1_S
        case 20: layout = (32, 18)    // IQ4_NL
        case 21: layout = (256, 110)  // IQ3_S
        case 22: layout = (256, 82)   // IQ2_S
        case 23: layout = (256, 136)  // IQ4_XS
        case 24: layout = (1, 1)      // I8
        case 25: layout = (1, 2)      // I16
        case 26: layout = (1, 4)      // I32
        case 27: layout = (1, 8)      // I64
        case 28: layout = (1, 8)      // F64
        case 29: layout = (256, 56)   // IQ1_M
        case 30: layout = (1, 2)      // BF16
        case 34: layout = (256, 54)  // TQ1_0
        case 35: layout = (256, 66)  // TQ2_0
        case 39: layout = (32, 17)   // MXFP4
        case 40: layout = (64, 36)   // NVFP4
        case 41: layout = (128, 18)  // Q1_0
        case 42: layout = (64, 18)   // Q2_0
        case 43: layout = (32, 33)   // MXFP8
        default: throw GGUFIndexError.unsupportedTensorType(type, name)
        }

        let first = dimensions[0]
        guard first % layout.block == 0 else { throw GGUFIndexError.invalidTensorDimensions(name) }
        let rows = dimensions.dropFirst().reduce(UInt64(1)) { partial, value in
            guard partial <= UInt64.max / value else { return UInt64.max }
            return partial * value
        }
        let blocksPerRow = first / layout.block
        guard rows != UInt64.max,
              blocksPerRow == 0 || layout.bytes <= UInt64.max / blocksPerRow else {
            throw GGUFIndexError.tensorSizeOverflow(name)
        }
        let bytesPerRow = blocksPerRow * layout.bytes
        guard rows == 0 || bytesPerRow <= UInt64.max / rows else {
            throw GGUFIndexError.tensorSizeOverflow(name)
        }
        return bytesPerRow * rows
    }

    private static func captureIndex(in value: String, pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: value) else { return nil }
        return Int(value[range])
    }
}

private enum GGUFIndexError: LocalizedError {
    case notGGUF
    case unsupportedVersion(UInt32)
    case implausibleHeader
    case truncatedHeader
    case invalidStringLength
    case invalidArrayLength
    case invalidUTF8
    case unsupportedMetadataType(UInt32)
    case invalidSplitCount
    case invalidSplitFilename
    case filenameSplitCountMismatch
    case expectedFirstSplit
    case missingSplit(String)
    case inconsistentShardVersion
    case inconsistentSplitCount
    case invalidSplitIndex
    case unexpectedSplitIndex(expected: Int, actual: Int?)
    case duplicateTensor(String)
    case invalidAlignment
    case invalidTensorDimensions(String)
    case misalignedTensorOffset(String)
    case overlappingTensorRanges(String)
    case tensorOutsideFile(String)
    case offsetOverflow
    case unsupportedTensorType(UInt32, String)
    case tensorSizeOverflow(String)
    case fileSizeUnavailable
    case totalWeightSizeOverflow
    case noTensors

    var errorDescription: String? {
        switch self {
        case .notGGUF: return "The selected file is not a GGUF model."
        case .unsupportedVersion(let version): return "GGUF version \(version) is not supported; expected v2 or v3."
        case .implausibleHeader: return "GGUF header declares an implausible number of tensors or metadata entries."
        case .truncatedHeader: return "The GGUF header or tensor data range is truncated."
        case .invalidStringLength: return "GGUF header contains an unsafe string length."
        case .invalidArrayLength: return "GGUF metadata array is too large or invalid."
        case .invalidUTF8: return "GGUF header contains invalid UTF-8 text."
        case .unsupportedMetadataType(let type): return "GGUF metadata type \(type) is not supported by the header scanner."
        case .invalidSplitCount: return "GGUF split count is invalid."
        case .invalidSplitFilename: return "This split GGUF must use the NAME-00001-of-000NN.gguf naming format."
        case .filenameSplitCountMismatch: return "GGUF filename shard count does not match the metadata-declared split count."
        case .expectedFirstSplit: return "Choose the first shard, ending in 00001-of-000NN.gguf."
        case .missingSplit(let name): return "Missing GGUF shard: \(name). Keep all shards in the same folder."
        case .inconsistentShardVersion: return "GGUF split files use different format versions."
        case .inconsistentSplitCount: return "GGUF split files declare different total shard counts."
        case .invalidSplitIndex: return "GGUF split index is invalid."
        case .unexpectedSplitIndex(let expected, let actual):
            return "GGUF shard order is invalid: expected split index \(expected), found \(actual.map(String.init) ?? "missing")."
        case .duplicateTensor(let name): return "Duplicate tensor name in split GGUF: \(name)."
        case .invalidAlignment: return "GGUF declares invalid tensor alignment."
        case .invalidTensorDimensions(let name): return "Tensor \(name) has unsupported dimensions."
        case .misalignedTensorOffset(let name): return "Tensor \(name) does not start at the GGUF-declared alignment boundary."
        case .overlappingTensorRanges(let name): return "Tensor \(name) overlaps the preceding tensor's data range."
        case .tensorOutsideFile(let name): return "Tensor \(name) points beyond the end of its shard."
        case .offsetOverflow: return "GGUF tensor offset exceeds the supported file range."
        case .unsupportedTensorType(let type, let name): return "Tensor \(name) uses unsupported GGML type \(type)."
        case .tensorSizeOverflow(let name): return "Tensor \(name) has a size that overflows the supported range."
        case .fileSizeUnavailable: return "Could not determine GGUF shard size."
        case .totalWeightSizeOverflow: return "Total GGUF tensor size exceeds the supported 64-bit file-size range."
        case .noTensors: return "No tensor descriptors were found in this GGUF model."
        }
    }
}
