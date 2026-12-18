import SwiftUI

enum LocalService: String {
    case compatible = "OpenAI 兼容", web = "HTTP"
    case ollama = "Ollama", studio = "LM Studio", jupyter = "Jupyter", comfy = "ComfyUI"
    case gradio = "Gradio", streamlit = "Streamlit", llama = "llama.cpp", mlx = "MLX"

    var route: String {
        switch self {
        case .web: return "/"
        case .ollama: return "/api/ps"
        case .compatible, .studio, .mlx, .llama: return "/v1/models"
        case .jupyter: return "/api"
        case .comfy: return "/system_stats"
        case .gradio: return "/config"
        case .streamlit: return "/_stcore/health"
        }
    }

    func interpret(_ data: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        switch self {
        case .web: return "HTTP 已响应"
        case .ollama:
            if let models = json?["models"] as? [[String: Any]], models.allSatisfy({ $0["name"] is String }) {
                let names = models.prefix(30).map { model in
                    (model["name"] as? String ?? "") + ((model["size"] as? Int64).map { " · " + humanSize($0) } ?? "")
                }
                return (["Ollama 兼容接口 · 已加载 \(models.count) 个模型"] + names).joined(separator: "\n")
            }
        case .compatible, .studio, .mlx, .llama:
            if let models = json?["data"] as? [[String: Any]], models.allSatisfy({ $0["id"] is String }) {
                return (["OpenAI 兼容接口 · 可用模型 \(models.count) 个"] + models.prefix(30).compactMap { $0["id"] as? String }).joined(separator: "\n")
            }
        case .comfy:
            if json?["devices"] is [Any], json?["system"] is [String: Any] { return "ComfyUI 系统接口响应正常" }
        case .jupyter:
            if let version = json?["version"] as? String { return "版本接口响应 · \(version)" }
        case .gradio:
            if json?["components"] is [Any] { return "组件配置接口响应正常" }
        case .streamlit:
            if String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "ok" { return "健康检查返回 ok" }
        }
        return "HTTP 已响应，未识别预期的接口格式"
    }
}

extension PortItem {
    var namedService: LocalService? {
        let name = processName.lowercased()
        if ["lm studio","lm-studio","lms"].contains(name) { return .studio }
        if name == "comfyui" { return .comfy }
        if name == "gradio" { return .gradio }
        if name == "vllm" { return .compatible }
        if name == "ollama" { return .ollama }
        if name.hasPrefix("jupyter") { return .jupyter }
        if name == "llama-server" { return .llama }
        if name == "mlx_lm.server" { return .mlx }
        if name == "streamlit" { return .streamlit }
        return nil
    }
    var service: LocalService? {
        guard !systemService, database == nil else { return nil }
        if let namedService { return namedService }
        switch port {
        case 11434: return .ollama
        case 1234: return .studio
        case 8188: return .comfy
        case 8888, 8889: return .jupyter
        case 7860: return .gradio
        case 8501: return .streamlit
        default: return nil
        }
    }
    var endpoint: String {
        let host = ["*", "0.0.0.0"].contains(bindAddress) ? "127.0.0.1" : bindAddress == "[::]" ? "[::1]" : bindAddress
        let scheme = isWebLike ? ([443,8443].contains(port) && service == nil ? "https://" : "http://") : ""
        return "\(scheme)\(host):\(port)"
    }
    var probeURL: URL? {
        guard let service = service ?? (isWebLike ? .web : nil), ["127.0.0.1", "[::1]", "*", "0.0.0.0", "[::]"].contains(bindAddress) else { return nil }
        return URL(string: endpoint + service.route)
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private final class ServiceStatus: ObservableObject {
    @Published var result = ""
    @Published var models: [String] = []
    @Published var checking = false
    @Published var task: Task<Void, Never>?

}

struct ServiceCheck: View {
    let item: PortItem
    let checked: (String?) -> Void
    let openModel: (String) -> Void
    @StateObject private var state = ServiceStatus()
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.namedService != nil ? "按进程名称识别" : item.serviceHint == nil ? "可手动检查本机兼容接口" : "端口推测 · 以实际响应为准").foregroundStyle(T.text2)
            Text(item.endpoint).textSelection(.enabled)
            if let url = item.probeURL {
                checkButton(url, item.service ?? .web)
            } else { Text("仅检查本机回环接口").foregroundStyle(T.text2) }
            if item.service == nil && item.kind == .dev && ["127.0.0.1", "[::1]", "*", "0.0.0.0", "[::]"].contains(item.bindAddress),
               let base = URL(string: item.isWebLike ? item.endpoint : "http://" + item.endpoint) {
                checkButton(base.appendingPathComponent("v1/models"), .compatible)
            }
            if !state.result.isEmpty { Text(state.result).textSelection(.enabled).lineLimit(32) }
            ForEach(Array(Set(state.models)).sorted(), id: \.self) { model in
                Button("在模型管理中查找 · " + model) { openModel(model) }.lineLimit(1)
            }
        }.font(.callout).onDisappear { state.task?.cancel() }
    }

    private func checkButton(_ url: URL, _ service: LocalService) -> some View {
        Button(state.checking ? "正在检查…" : "检查本机接口 " + service.route) {
                    checked(nil)
                    state.models = []
                    state.checking = true
                    state.result = ""
                    state.task = Task {
                        defer { state.checking = false }
                        let config = URLSessionConfiguration.ephemeral
                        config.httpShouldSetCookies = false
                        config.urlCredentialStorage = nil
                        config.timeoutIntervalForResource = 5
                        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
                        defer { session.invalidateAndCancel() }
                        do {
                            let (bytes, response) = try await session.bytes(from: url)
                            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                            guard status == 200 else {
                                state.result = [401,403].contains(status) ? "接口需要授权（HTTP \(status)）" : "HTTP \(status) · 未确认接口状态"
                                return
                            }
                            if service == .web {
                                state.result = "HTTP 200 · 已响应"
                                checked("HTTP")
                                return
                            }
                            var data = Data()
                            for try await byte in bytes {
                                guard data.count < 524288 else { state.result = "响应过大，已停止读取"; return }
                                data.append(byte)
                            }
                            guard !Task.isCancelled else { return }
                            state.result = service.interpret(data)
                            if !state.result.contains("未识别") {
                                let compatible = service.route == "/v1/models"
                                checked(compatible ? "OpenAI 兼容" : service.rawValue)
                                if compatible || service == .ollama,
                                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                                   let models = json[compatible ? "data" : "models"] as? [[String: Any]] {
                                    state.models = models.prefix(30).compactMap { $0[compatible ? "id" : "name"] as? String }
                                }
                            }
                        } catch { state.result = "检查未完成 · " + error.localizedDescription }
                    }
        }.disabled(state.checking)
    }
}

extension ProcessIdentity {
    var birthKey: UInt64 { startedSeconds * 1_000_000 + startedMicroseconds }
}

extension ContentView {
    func confirmServiceStop(_ item: PortItem, signal: Int32) {
        guard !item.systemService, !inv.portScanFailed else { return }
        let alert = NSAlert()
        alert.messageText = signal == SIGKILL ? "强制结束 \(item.processName)？" : "停止 \(item.processName)？"
        alert.informativeText = "PID \(item.pid) 的所有服务都会受到影响。未保存的训练或笔记本进度可能丢失。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "确认")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        guard let birth = item.birth, item.pid > 1, item.pid != getpid(),
              ProcessReading.read(pid: item.pid)?.identity.birthKey == birth else {
            showToast("进程身份无法确认，请刷新后重试", isWarning: true)
            inv.scanPorts()
            return
        }
        guard inv.ports.contains(where: { $0.id == item.id }) else {
            showToast("监听已变化，请刷新后重试", isWarning: true)
            return
        }
        let ok = signal == SIGINT ? SystemMonitor.sendInterrupt(pid: item.pid)
            : SystemMonitor.sendTerminate(pid: item.pid, force: signal == SIGKILL)
        if ok { inv.serviceTimeline.requestedStops.insert(birth) }
        showToast(ok ? "已发送信号，正在复查端口" : "信号发送失败", isWarning: !ok)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { inv.scanPorts() }
    }
}
