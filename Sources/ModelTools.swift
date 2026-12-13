import SwiftUI
import CryptoKit

final class DownloadScenario: ObservableObject {
    @Published var open = false
    @Published var exact = false
    @Published var amount = "8"
    @Published var bits = 4
    @Published var cache = 128

    static func parameterPlan(_ billions:Double, bits:Int) -> InferencePlan {
        let bytes = billions * 1e9 * Double(bits) / 8 * (bits < 8 ? 1.15 : 1)
        return InferencePlan(id:"manual",weights:bytes/InferencePlan.gib)
    }

    var plan: InferencePlan? {
        guard let n = Double(amount.trimmingCharacters(in: .whitespaces)), n.isFinite, n > 0, n <= 10000 else { return nil }
        if !exact { return Self.parameterPlan(n,bits:bits) }
        let bytes = n * 1e9
        return InferencePlan(id: "manual", weights: bytes / InferencePlan.gib)
    }
}

struct DownloadPlanner: View {
    @ObservedObject var monitor: SystemMonitor
    @StateObject private var scenario = DownloadScenario()
    private func format(_ n: Double) -> String { String(format: "%.2f", n) }

    var body: some View {
        Button("下载前评估", systemImage: "calculator") {
            monitor.tick()
            scenario.open = true
        }
        .buttonStyle(GhostButtonStyle())
        .sheet(isPresented: $scenario.open) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("下载前评估").font(.title2.bold())
                    Spacer()
                    Button("完成") { scenario.open = false }.keyboardShortcut(.defaultAction)
                }
                Picker("参考数据", selection: $scenario.exact) {
                    Text("参数量与精度").tag(false)
                    Text("已知权重大小").tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                HStack {
                    Text(scenario.exact ? "权重大小" : "总参数量")
                    TextField("输入数值", text: $scenario.amount).frame(width: 78)
                    Text(scenario.exact ? "GB" : "B（十亿）")
                    if !scenario.exact {
                        Picker("位宽", selection: $scenario.bits) {
                            ForEach([2,3,4,5,6,8,16,32], id: \.self) { Text("\($0) bit") }
                        }.frame(width: 134)
                    }
                    Spacer()
                }
                Picker("每 token 的 KV 缓存", selection: $scenario.cache) {
                    ForEach([32,64,128,256,512,1024], id: \.self) { Text("\($0) KiB") }
                }
                if let plan = scenario.plan {
                    comparison(plan)
                } else { Text("请输入大于 0 且不超过 10000 的数值。").foregroundStyle(T.amber) }
                Text("按单路文本推理模拟。默认 128 KiB 仅为示例，请根据模型调整。低于 8 bit 时额外计入 15% 的量化开销。运行时再预留 10%–25%（至少 0.5–1.5 GiB）。优先使用实际文件大小。结果不验证上下文上限或运行兼容性。")
                    .font(.caption).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
            }.padding(24).frame(width: 510)
        }
    }

    private func comparison(_ plan: InferencePlan) -> some View {
        let free = Double(max(0, monitor.memTotal - monitor.memUsed)) / InferencePlan.gib
        let ready = monitor.memUsed > 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("权重约 " + format(plan.weights) + " GiB")
                Spacer()
                Text(ready ? "当前余量 " + format(free) + " GiB" : "等待内存采样")
                Button { monitor.tick() } label: { Image(systemName: "arrow.clockwise") }
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 9) {
                GridRow { Text("上下文"); Text("缓存"); Text("预计总需求 · GiB"); Text("当前余量") }.foregroundStyle(T.text2)
                ForEach([2,4,8,16,32,64,128], id: \.self) { k in
                    let r = plan.estimate(tokens: k*1024, fallback: Double(scenario.cache))
                    GridRow {
                        Text("\(k)K")
                        Text(format(r.cache))
                        Text(format(r.low) + " – " + format(r.high))
                        Text(!ready ? "—" : free >= r.high ? "可容纳" : free < r.low ? "不足" : "吃紧")
                            .foregroundStyle(!ready ? T.text2 : free >= r.high ? T.green : T.amber)
                    }
                }
            }.monospacedDigit()
        }
    }
}

struct InferenceSpeed: Decodable {
    let done: Bool
    let eval_count: Int
    let eval_duration: Double
    let prompt_eval_count: Int?
    let prompt_eval_duration: Double?
    let load_duration: Double?
    let total_duration: Double?

    static func rate(_ tokens: Int?, _ nanos: Double?) -> Double? {
        guard let tokens, let nanos, tokens > 0, nanos > 0 else { return nil }
        return Double(tokens) * 1e9 / nanos
    }
    var speed: Double? { done ? Self.rate(eval_count, eval_duration) : nil }
}

enum ModelBenchmark {
    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }
    static func run(_ item: LocalModelItem, configuration: URLSessionConfiguration = .ephemeral) async throws -> InferenceSpeed {
        guard let name = item.ollamaTag, item.provider == .ollama,
              let size = try item.url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 4194304 else {
            throw Failure(reason: "无法读取本地模型清单")
        }
        let raw = try Data(contentsOf: item.url)
        guard let manifest = try JSONSerialization.jsonObject(with: raw) as? [String:Any],
              let layers = manifest["layers"] as? [[String:Any]],
              layers.contains(where: { ($0["mediaType"] as? String)?.hasSuffix(".model") == true }),
              !InferencePlan.read(item).isEmpty else { throw Failure(reason: "未找到本机 GGUF 权重，无法测速") }
        let digest = SHA256.hash(data: raw).map { String(format: "%02x", $0) }.joined()
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 120
        let session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        func request(_ route: String, body: [String:Any]? = nil) async throws -> Data {
            var req = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/" + route)!)
            if let body {
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
            }
            let (bytes, response) = try await session.bytes(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw Failure(reason: "本机 Ollama 请求失败，请检查服务和模型")
            }
            var result = Data()
            for try await b in bytes {
                guard result.count < 4194304 else { throw Failure(reason: "响应过大") }
                result.append(b)
            }
            return result
        }
        let tags = try await request("tags")
        guard let list = try JSONSerialization.jsonObject(with: tags) as? [String:Any],
              let models = list["models"] as? [[String:Any]],
              models.contains(where: { ($0["name"] as? String) == name && ($0["digest"] as? String) == digest && $0["remote_host"] == nil }) else {
            throw Failure(reason: "本机 Ollama 未匹配到同名、同摘要的本地模型")
        }
        try Task.checkCancellation()
        let data = try await request("generate", body: ["model":name,"stream":false,
            "prompt":"Explain how a transformer processes text, step by step, in 200 words.",
            "options":["num_predict":128,"num_ctx":2048,"temperature":0,"seed":42]])
        let result = try JSONDecoder().decode(InferenceSpeed.self, from: data)
        guard result.speed != nil else { throw Failure(reason: "本次未返回有效生成计时") }
        return result
    }
}

private final class SpeedState: ObservableObject {
    @Published var job: Task<Void,Never>?
    static var measurements: [String:(InferenceSpeed, Date)] = [:]
    @Published var result: InferenceSpeed?
    @Published var measuredAt: Date?
    @Published var error = ""
}

struct BenchmarkCard: View {
    let item: LocalModelItem
    @StateObject private var state = SpeedState()
    var body: some View {
        SurfaceCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Ollama 推理测速").font(.headline)
                    Spacer()
                    if let date = state.measuredAt {
                        Text("上次实测 " + date.formatted(date:.abbreviated,time:.shortened)).foregroundStyle(.secondary)
                    }
                }
                Text("本机 11434 · 2K 上下文 · 最多生成 128 tokens。会加载模型并占用算力，缓存和其他任务会影响结果。").foregroundStyle(T.text2)
                if let r = state.result, let speed = r.speed {
                    Text(String(format: "%.1f tokens/s", speed)).font(.title2.monospacedDigit())
                    Text("本次生成 \(r.eval_count) tokens")
                    if let prompt = InferenceSpeed.rate(r.prompt_eval_count, r.prompt_eval_duration) {
                        Text(String(format: "提示词处理 %.1f tokens/s", prompt))
                    }
                    if let load = r.load_duration { Text(String(format: "加载 %.2f 秒", load / 1e9)) }
                    if let total = r.total_duration { Text(String(format: "服务端总耗时 %.2f 秒", total / 1e9)) }
                }
                if !state.error.isEmpty { Text(state.error).foregroundStyle(T.amber) }
                if let task = state.job {
                    HStack { ProgressView().controlSize(.small); Button("取消测速") { task.cancel() } }
                } else {
                    Button("开始本机测速") {
                        state.error = ""
                        state.job = Task {
                            defer { state.job = nil }
                            do {
                                let result = try await ModelBenchmark.run(item)
                                try Task.checkCancellation()
                                let date = Date()
                                state.result = result
                                state.measuredAt = date
                                if let digest = item.manifestDigest { SpeedState.measurements[digest] = (result,date) }
                            }
                            catch { state.error = Task.isCancelled ? "已取消" : error.localizedDescription }
                        }
                    }
                }
            }.font(.caption)
        }.onAppear {
            if let digest = item.manifestDigest, let last = SpeedState.measurements[digest] {
                state.result = last.0
                state.measuredAt = last.1
            }
        }.onDisappear { state.job?.cancel() }
    }
}
