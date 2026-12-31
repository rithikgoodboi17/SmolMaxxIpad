import Foundation

@main
struct SafeTensorsHarness {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("safetensors-tests-\\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let valid = try fixture(directory, name: "valid.safetensors", tensors: [
            ("model.layers.0.weight", [1], "F32", [0, 4]),
            ("model.layers.0.bias", [1], "F32", [4, 8])
        ], payload: Data(repeating: 0x2a, count: 8))
        let index = try SafetensorsModelIndex.open(at: valid)
        precondition(index.tensors.count == 2, "valid fixture should index both tensors")
        precondition(index.totalWeightBytes == 8, "valid fixture should total eight bytes")
        let store = StorageBackedWeightStore(index: index, cacheLimitBytes: 0)
        var streamed = Data()
        try store.streamTensor(named: "model.layers.0.weight", chunkBytes: 4) { chunk, _ in
            streamed.append(chunk)
        }
        precondition(streamed == Data(repeating: 0x2a, count: 4), "stream should return the selected tensor bytes")

        try expectFailure(directory, name: "overlap.safetensors", tensors: [
            ("a", [1], "F32", [0, 4]), ("b", [1], "F32", [0, 4])
        ], payload: Data(repeating: 0, count: 4), phrase: "Invalid byte range")
        try expectFailure(directory, name: "out-of-bounds.safetensors", tensors: [
            ("a", [2], "F32", [0, 8])
        ], payload: Data(repeating: 0, count: 4), phrase: "outside its shard")
        try expectFailure(directory, name: "byte-count.safetensors", tensors: [
            ("a", [2], "F32", [0, 4])
        ], payload: Data(repeating: 0, count: 4), phrase: "does not match its declared shape")

        print("SafeTensors fixtures passed: valid index, bounded tensor stream, overlapping ranges, out-of-bounds range, shape/byte mismatch.")
    }

    private static func expectFailure(_ directory: URL, name: String,
                                      tensors: [(String, [Int], String, [Int])],
                                      payload: Data, phrase: String) throws {
        let url = try fixture(directory, name: name, tensors: tensors, payload: payload)
        do {
            _ = try SafetensorsModelIndex.open(at: url)
            fatalError("\\(name) unexpectedly parsed successfully")
        } catch {
            guard error.localizedDescription.localizedCaseInsensitiveContains(phrase) else {
                fatalError("\\(name) failed for the wrong reason: \\(error.localizedDescription)")
            }
        }
    }

    private static func fixture(_ directory: URL, name: String,
                                tensors: [(String, [Int], String, [Int])],
                                payload: Data) throws -> URL {
        var entries: [String: Any] = [:]
        for (tensor, shape, dtype, offsets) in tensors {
            entries[tensor] = ["dtype": dtype, "shape": shape, "data_offsets": offsets]
        }
        let json = try JSONSerialization.data(withJSONObject: entries, options: [.sortedKeys])
        var header = json
        while header.count % 8 != 0 { header.append(0x20) }
        var file = Data()
        let length = UInt64(header.count)
        for shift in stride(from: 0, to: 64, by: 8) {
            file.append(UInt8((length >> UInt64(shift)) & 0xff))
        }
        file.append(header)
        file.append(payload)
        let url = directory.appendingPathComponent(name)
        try file.write(to: url)
        return url
    }
}
