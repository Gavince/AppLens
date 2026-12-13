import Foundation
@main struct InferenceTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ name: String, _ text: String) throws {
            try Data(text.utf8).write(to: root.appendingPathComponent(name))
        }
        let item = LocalModelItem(displayName:"test", provider:.hfModel, url:root,size:100,modified:nil,ollamaTag:nil)
        try write("config.json", #"{"num_hidden_layers":32,"num_attention_heads":32,"num_key_value_heads":8,"hidden_size":4096,"max_position_embeddings":8192}"#)
        try write("model.safetensors.index.json", #"{"weight_map":{"a":"1-of-2.safetensors","b":"2-of-2.safetensors","c":"2-of-2.safetensors"}}"#)
        try write("1-of-2.safetensors","abc")
        precondition(InferencePlan.read(item).isEmpty)
        try write("2-of-2.safetensors","abc")
        let plan = InferencePlan.read(item)[0]
        precondition(plan.weights * InferencePlan.gib == 6 && plan.limit == 8192)
        precondition(plan.kv == 128 && plan.estimate(tokens:4096,fallback:0).cache == 0.5)
        var data = Data("GGUF".utf8)
        func put<T:FixedWidthInteger>(_ n:T) { withUnsafeBytes(of:n.littleEndian) { data.append(contentsOf:$0) } }
        func string(_ s:String) { put(UInt64(s.utf8.count)); data.append(contentsOf:s.utf8) }
        put(UInt32(3)); put(UInt64(1)); put(UInt64(5))
        string("general.architecture"); put(UInt32(8)); string("llama")
        for (key,n) in ["block_count":32,"attention.head_count":32,"attention.head_count_kv":8,"embedding_length":4096] {
            string("llama." + key); put(UInt32(4)); put(UInt32(n))
        }
        try data.write(to:root.appendingPathComponent("a.gguf"))
        let gg = InferencePlan.read(item)[0]
        precondition(gg.kv == 128 && gg.architecture == "llama")
        print("Inference tests passed")
    }
}
