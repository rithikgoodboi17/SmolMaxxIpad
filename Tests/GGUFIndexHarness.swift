import Foundation

// Minimal protocol/types let the production GGUF index compile independently
// of SwiftUI and the iOS app target, so CI can exercise the real parser on macOS.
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

@main
struct GGUFIndexHarness {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("gguf-index-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let valid = try fixture(directory, name: "valid.gguf", tensors: [
            ("blk.0.weight", 1, 0)
        ], payloadBytes: 4)
        let index = try GGUFModelIndex.open(at: valid)
        precondition(index.tensors.count == 1, "valid fixture should index one tensor")
        precondition(index.totalWeightBytes == 4, "valid fixture should report four tensor bytes")

        try expectFailure(directory, name: "misaligned.gguf",
                          tensors: [("blk.0.weight", 1, 1)], payloadBytes: 5,
                          containing: "alignment boundary")
        try expectFailure(directory, name: "overlap.gguf",
                          tensors: [("blk.0.weight", 1, 0), ("blk.1.weight", 1, 0)],
                          payloadBytes: 4, containing: "overlaps")
        try expectFailure(directory, name: "oversized-dimension.gguf",
                          tensors: [("blk.0.weight", UInt64(Int.max) + 1, 0)],
                          payloadBytes: 0, containing: "unsupported dimensions")

        print("GGUF parser fixtures passed: valid index, misaligned offset, overlapping ranges, oversized dimension.")
    }

    private static func expectFailure(_ directory: URL, name: String,
                                      tensors: [(String, UInt64, UInt64)],
                                      payloadBytes: Int, containing phrase: String) throws {
        let url = try fixture(directory, name: name, tensors: tensors, payloadBytes: payloadBytes)
        do {
            _ = try GGUFModelIndex.open(at: url)
            fatalError("\(name) unexpectedly parsed successfully")
        } catch {
            guard error.localizedDescription.localizedCaseInsensitiveContains(phrase) else {
                fatalError("\(name) failed for the wrong reason: \(error.localizedDescription)")
            }
        }
    }

    private static func fixture(_ directory: URL, name: String,
                                tensors: [(String, UInt64, UInt64)],
                                payloadBytes: Int) throws -> URL {
        var data = Data("GGUF".utf8)
        append(UInt32(3), to: &data)
        append(UInt64(tensors.count), to: &data)
        append(UInt64(0), to: &data) // metadata count; default GGUF alignment is 32
        for (name, dimension, offset) in tensors {
            appendString(name, to: &data)
            append(UInt32(1), to: &data) // one dimension
            append(dimension, to: &data)
            append(UInt32(0), to: &data) // F32
            append(offset, to: &data)
        }
        while data.count % 32 != 0 { data.append(0) }
        data.append(Data(repeating: 0, count: payloadBytes))
        let url = directory.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private static func appendString(_ value: String, to data: inout Data) {
        let bytes = Data(value.utf8)
        append(UInt64(bytes.count), to: &data)
        data.append(bytes)
    }

    private static func append(_ value: UInt32, to data: inout Data) {
        for shift in stride(from: 0, to: 32, by: 8) {
            data.append(UInt8((value >> UInt32(shift)) & 0xff))
        }
    }

    private static func append(_ value: UInt64, to data: inout Data) {
        for shift in stride(from: 0, to: 64, by: 8) {
            data.append(UInt8((value >> UInt64(shift)) & 0xff))
        }
    }
}
