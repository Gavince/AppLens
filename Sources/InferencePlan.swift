import SwiftUI

struct InferencePlan: Identifiable {
    let id: String
    let weights: Double
    var architecture: String = ""
    var format = "Safetensors"
    var quantization: String?
    var parameters: String?
    var mlxHint = false

    static func hint(_ pattern:String, in name:String) -> String? {
        guard let range = name.range(of:pattern,options:[.regularExpression,.caseInsensitive]) else { return nil }
        return String(name[range]).uppercased()
    }
    mutating func identify(_ name:String) {
        let param = Self.hint(#"(?<![a-z0-9])(?:[0-9]+x)?[0-9]+(?:\.[0-9]+)?[bm](?![a-z0-9])"#,in:name)
        if parameters == nil, let param { parameters = param + "（名称）" }
        if quantization == nil, let q = Self.hint(#"(?<![a-z0-9])(?:i?q[0-9]+(?:_[a-z0-9]+)*|[248]bit|bf16|fp16)(?![a-z0-9])"#,in:name) {
            quantization = q + "（名称）"
        }
    }
    var limit: Int?
    var kv: Double?
    static let gib = 1073741824.0

    func estimate(tokens: Int, fallback: Double) -> (cache: Double, low: Double, high: Double) {
        let cache = (kv ?? fallback) * 1024 * Double(tokens) / Self.gib
        let base = weights + cache
        return (cache, base + max(0.5, base * 0.1), base + max(1.5, base * 0.25))
    }

    mutating func configure(_ fields: [String:Int], gguf: Bool) {
        func value(_ key: String, _ gg: String) -> Int? {
            guard let n = fields[gguf ? architecture + "." + gg : key], (1...16777216).contains(n) else { return nil }
            return n
        }
        limit = value("max_position_embeddings", "context_length")
        guard let layers = value("num_hidden_layers","block_count"),
              let heads = value("num_attention_heads","attention.head_count"),
              let hidden = value("hidden_size","embedding_length"),
              layers <= 1024, heads <= 4096, hidden <= 262144,
              !["deepseek2","deepseek_v2","deepseek_v3","qwen3next","qwen3_next","qwen3_5","qwen35"].contains(architecture) else { return }
        let groups = value("num_key_value_heads","attention.head_count_kv") ?? heads
        let key = value("head_dim","attention.key_length") ?? hidden / heads
        let val = value("head_dim","attention.value_length") ?? key
        guard groups <= heads, key > 0, key <= 4096, val <= 4096 else { return }
        kv = Double(layers * groups * (key + val) * 2) / 1024
    }

    private static func size(_ url: URL) -> Int64? {
        var s = stat()
        guard stat(url.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0 else { return nil }
        return s.st_size
    }
    private static func json(_ url: URL) -> [String:Any] {
        guard let n = size(url), n <= 4194304, let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String:Any] ?? [:]
    }
    static func read(_ item: LocalModelItem) -> [Self] {
        var plans = [Self]()
        func appendGG(_ file: URL, _ label: String) {
            guard let n = size(file), let handle = try? FileHandle(forReadingFrom: file) else { return }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 1048576), data.starts(with: "GGUF".utf8) else { return }
            var plan = Self(id: label, weights: Double(n) / gib)
            plan.format = "GGUF"
            plan.parseHeader(data)
            plan.identify(file.lastPathComponent + "/" + item.displayName)
            plans.append(plan)
        }
        if item.provider == .ollama {
            let layers = json(item.url)["layers"] as? [[String:Any]] ?? []
            let models = layers.filter { ($0["mediaType"] as? String)?.hasSuffix(".model") == true }
            guard models.count == 1, let digest = models.first?["digest"] as? String,
                  digest.range(of: #"^sha256:[a-f0-9]{64}$"#, options: .regularExpression) != nil else { return [] }
            var root = item.url
            for _ in 0..<5 { root.deleteLastPathComponent() }
            appendGG(root.appendingPathComponent("blobs/" + digest.replacingOccurrences(of: ":", with: "-")), "Ollama · GGUF")
            return plans
        }
        guard item.provider != .hfDataset, let files = FileManager.default.enumerator(at: item.url, includingPropertiesForKeys: nil, options: item.provider == .custom ? [.skipsHiddenFiles,.skipsSubdirectoryDescendants] : [.skipsHiddenFiles]) else { return [] }
        for case let file as URL in files {
            if Task.isCancelled { return [] }
            if item.provider == .custom && (try? file.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != false { continue }
            let name = file.lastPathComponent
            let label = String(file.path.dropFirst(item.url.path.count + 1))
            let dir = file.deletingLastPathComponent()
            if file.pathExtension.lowercased() == "gguf" {
                if !name.contains("-of-") && !name.lowercased().contains("mmproj") { appendGG(file, label) }
                continue
            }
            let parts: [URL]
            if name == "model.safetensors.index.json" {
                guard let map = json(file)["weight_map"] as? [String:String], !map.isEmpty,
                      map.values.allSatisfy({ !$0.contains("/") && $0.hasSuffix(".safetensors") }) else { continue }
                parts = Set(map.values).map { dir.appendingPathComponent($0) }
            } else if name.hasSuffix(".safetensors") && !name.contains("-of-") && !name.hasPrefix("adapter") {
                parts = [file]
            } else { continue }
            let sizes = parts.compactMap(size)
            guard sizes.count == parts.count else { continue }
            let config = json(dir.appendingPathComponent("config.json"))
            var plan = Self(id: label, weights: sizes.reduce(0) { $0 + Double($1) / gib })
            plan.architecture = config["model_type"] as? String ?? ""
            let quant = (config["quantization"] ?? config["quantization_config"]) as? [String:Any]
            if let bits = quant?["bits"] as? Int, (1...32).contains(bits) { plan.quantization = "\(bits) bit" }
            plan.mlxHint = item.displayName.lowercased().contains("mlx") || (config["quantization"] != nil && quant?["group_size"] != nil)
            plan.identify(name + "/" + item.displayName)
            plan.configure(config.compactMapValues { $0 as? Int }, gguf: false)
            plans.append(plan)
        }
        return plans.sorted { $0.id < $1.id }
    }

    // Bounded little-endian GGUF v2/v3 metadata. Stop before large tokenizer arrays.
    mutating func parseHeader(_ data: Data) {
        var offset = 4
        func number(_ bytes: Int) -> Int? {
            guard bytes <= data.count - offset else { return nil }
            var n: UInt64 = 0
            for i in 0..<bytes { n |= UInt64(data[offset+i]) << (8*i) }
            offset += bytes
            return Int(exactly: n)
        }
        func string() -> String? {
            guard let n = number(8), n <= data.count - offset else { return nil }
            defer { offset += n }
            return String(decoding: data[offset..<(offset+n)], as: UTF8.self)
        }
        guard let version = number(4), [2,3].contains(version), number(8) != nil, let count = number(8) else { return }
        var fields = [String:Int]()
        for _ in 0..<min(count, 2048) {
            guard let key = string(), let type = number(4) else { break }
            if type == 8 {
                guard let text = string() else { break }
                if key == "general.architecture" { architecture = text }
            } else {
                guard let width = [0:1,1:1,2:2,3:2,4:4,5:4,6:4,7:1,10:8,11:8,12:8][type],
                      let n = number(width) else { break }
                fields[key] = n
            }
        }
        if let count = fields["general.parameter_count"], count > 0 { parameters = count.formatted() }
        if let type = fields["general.file_type"] {
            quantization = [0:"F32",1:"F16",2:"Q4_0",3:"Q4_1",7:"Q8_0",12:"Q4_K_S",13:"Q4_K_M",14:"Q5_K_S",15:"Q5_K_M",16:"Q6_K"][type]
        }
        configure(fields, gguf: true)
    }
}

private final class PlanState: ObservableObject {
    @Published var plans: [InferencePlan]?
    @Published var index = 0
    @Published var context = 4
    @Published var fallback = 128.0
}

struct InferenceCard: View {
    let item: LocalModelItem
    @ObservedObject var monitor: SystemMonitor
    @StateObject private var state = PlanState()
    private let lengths = [1,2,4,8,16,32,64,128]
    private func gb(_ n: Double) -> String { String(format: "%.2f GiB", n) }

    var body: some View {
        SurfaceCard(padding: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("本机推理评估").font(.headline)
                    Spacer()
                    Button { monitor.tick() } label: { Image(systemName: "arrow.clockwise") }.help("更新整机内存")
                }
                if let plans = state.plans {
                    if plans.isEmpty {
                        Text("没有找到可评估的单文件 GGUF、Safetensors 或完整索引分片。请检查权重是否下载完整。")
                    } else {
                        if plans.count > 1 {
                            Picker("权重", selection: $state.index) {
                                ForEach(plans.indices, id: \.self) { i in Text(plans[i].id).tag(i) }
                            }.labelsHidden()
                        }
                        let plan = plans[state.index]
                        Text(plan.id).lineLimit(2).truncationMode(.middle).help(plan.id)
                        Grid(alignment:.leading,horizontalSpacing:14,verticalSpacing:5) {
                            GridRow { Text("文件格式"); Text(plan.format + (plan.mlxHint ? " · 疑似 MLX" : "")) }
                            GridRow { Text("模型架构"); Text(plan.architecture.isEmpty ? "未知" : plan.architecture) }
                            GridRow { Text("参数规模"); Text(plan.parameters ?? "未知") }
                            GridRow { Text("量化 / 精度"); Text(plan.quantization ?? "未知") }
                        }.textSelection(.enabled)
                        Divider()
                        assessment(plan)
                    }
                } else { ProgressView().controlSize(.small) }
            }.font(.caption)
        }
        .task {
            monitor.tick()
            let job = Task.detached(priority: .utility) { InferencePlan.read(item) }
            let plans = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
            if !Task.isCancelled { state.plans = plans }
        }
    }

    @ViewBuilder private func assessment(_ plan: InferencePlan) -> some View {
        let estimate = plan.estimate(tokens: state.context * 1024, fallback: state.fallback)
        let total = Double(monitor.memTotal) / InferencePlan.gib
        let free = max(0, total - Double(monitor.memUsed) / InferencePlan.gib)
        let over = (plan.limit ?? Int.max) < state.context * 1024
        let ready = monitor.memUsed > 0
        Picker("上下文", selection: $state.context) {
            ForEach(lengths, id: \.self) { n in Text("\(n)K").tag(n) }
        }
        if let limit = plan.limit { Text("配置上限 \(limit) tokens") }
        if plan.kv == nil {
            Text("结构信息不足。以下仅模拟自选缓存用量。").foregroundStyle(T.amber)
            Picker("每 token", selection: $state.fallback) {
                ForEach([32,64,128,256,512,1024], id: \.self) { n in Text("\(n) KiB").tag(Double(n)) }
            }
        }
        Text(over ? "超过模型配置上限" : !ready ? "等待内存采样" : estimate.low > total ? "预计超过物理内存" : estimate.low > free ? "当前余量不足" : estimate.high > free ? "内存可能吃紧" : "预计可容纳")
            .font(.subheadline.bold()).foregroundStyle(!over && ready && estimate.high <= free ? T.green : T.amber)
        Text(gb(estimate.low) + " – " + gb(estimate.high)).font(.title3.monospacedDigit())
        if ready {
            ProgressView(value: min(1, estimate.high / max(0.001, free))).tint(estimate.high > free ? T.amber : T.green)
            Text("当前估算余量 " + gb(free) + " / " + gb(total))
        }
        Text("权重 " + gb(plan.weights) + " · KV 缓存 " + gb(estimate.cache))
        if ready && !over && estimate.high > free, let best = lengths.last(where: {
            $0 < state.context && plan.estimate(tokens: $0 * 1024, fallback: state.fallback).high <= free
        }) {
            Button("改用 \(best)K 上下文") { state.context = best }
        }
        DisclosureGroup("计算依据与限制") {
            Text("单路文本推理，按权重文件长度和满上下文 FP16 KV 缓存估算。缓存按层数 × KV 头数 × 键值维度之和 × 2 字节 × tokens 计算。另预留 10%–25% 开销（下限至少 0.5、上限至少 1.5 GiB）。余量为物理内存减已用。已加载模型可能重复计入。混合架构、解量化和多模态可能偏差较大。仅评估容量，不保证速度或兼容性。")
                .foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
