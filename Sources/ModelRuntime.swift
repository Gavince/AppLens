import SwiftUI

struct ModelRuntime: Decodable, Equatable {
    struct Loaded: Decodable, Equatable {
        let name: String
        let digest: String?
        let size: Int64?
        let size_vram: Int64?
        let context_length: Int?
        let expires_at: String?

        var memory: String {
            guard let size, size > 0 else { return "未知" }
            return humanSize(size)
        }
    }

    let models: [Loaded]

    func match(_ item: LocalModelItem) -> Loaded? {
        guard let tag = item.ollamaTag, let digest = item.manifestDigest else { return nil }
        return models.first { $0.name == tag && $0.digest == digest }
    }

    var total: String {
        guard !models.isEmpty else { return "0 MB" }
        var sum: Int64 = 0
        for model in models {
            guard let bytes = model.size, bytes > 0, bytes <= Int64.max - sum else { return "未知" }
            sum += bytes
        }
        return humanSize(sum)
    }

    static func read(configuration: URLSessionConfiguration = .ephemeral) async throws -> Self {
        configuration.timeoutIntervalForResource = 3
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.connectionProxyDictionary = [:]
        let session = URLSession(configuration:configuration,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let url = URL(string:"http://127.0.0.1:11434/api/ps")!
        let (bytes,response) = try await session.bytes(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1048576 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try JSONDecoder().decode(Self.self,from:data)
    }
}

extension ContentView {
    func recoveryCandidate(_ item:LocalModelItem) -> Bool {
        guard let links = workspace.links, links.matches[item.id] == nil, item.scanIssue == nil, let digest = item.manifestDigest,
              let seen = ui.lastLoaded[digest], let runtime = ui.runtime,
              !runtime.models.contains(where: { $0.digest == digest || $0.name == item.ollamaTag }),
              (item.estimatedRemovalBytes ?? 0) > 0 else { return false }
        return ModelObservation.eligible(last:seen,days:ui.observationDays,now:Date())
    }

    var runtimeSummary: some View {
        HStack(spacing:8) {
            Image(systemName:"waveform.path.ecg").foregroundStyle(ui.runtime == nil ? Color.secondary : Color.teal)
            if let snapshot = ui.runtime {
                Text("Ollama · 已加载 \(snapshot.models.count) 个")
                if !snapshot.models.isEmpty {
                    Text("内存 " + snapshot.total).monospacedDigit().fontWeight(.medium)
                }
            } else {
                Text(ui.runtimeMessage).foregroundStyle(.secondary)
            }
            Spacer()
            Button { ui.runtimeRevision += 1 } label: { Image(systemName:"arrow.clockwise") }
                .buttonStyle(.plain).help("刷新本机 Ollama 加载状态")
        }.font(.callout)
    }

    @MainActor func observeModelRuntime() async {
        let onPage = ui.viewMode == .models
        guard onPage || observeOllamaInBackground else {
            ui.runtime = nil
            return
        }
        while !Task.isCancelled {
            let active = onPage && NSApp.isActive
            if active || observeOllamaInBackground {
                do {
                    let value = try await ModelRuntime.read()
                    try Task.checkCancellation()
                    if ui.runtime != value { ui.runtime = value }
                    let now = Date()
                    let days = ModelObservation.recentDays(ui.observationDays + [now],now:now)
                    if days != ui.observationDays {
                        ui.observationDays = days
                        UserDefaults.standard.set(days,forKey:"ollamaObservationDays")
                    }
                    var history = ui.lastLoaded
                    for model in value.models {
                        guard let digest = model.digest, digest.utf8.count == 64,
                              digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { continue }
                        if now.timeIntervalSince(history[digest] ?? .distantPast) >= 60 { history[digest] = now }
                    }
                    if history != ui.lastLoaded {
                        ui.lastLoaded = history
                        UserDefaults.standard.set(history,forKey:"modelLastLoaded")
                    }
                } catch {
                    guard !Task.isCancelled else { return }
                    let message = (error as? URLError)?.code == .cannotConnectToHost
                        ? "Ollama · 本机服务未连接" : "Ollama · 暂时无法读取加载状态"
                    if ui.runtime != nil { ui.runtime = nil }
                    if ui.runtimeMessage != message { ui.runtimeMessage = message }
                }
            }
            do { try await Task.sleep(for:.seconds(active || !observeOllamaInBackground ? 5 : 60)) } catch { return }
        }
    }

    @ViewBuilder var runtimeRail: some View {
        if let snapshot = ui.runtime, !snapshot.models.isEmpty {
            sectionTitle("Ollama 已加载")
            ForEach(Array(snapshot.models.enumerated()),id:\.offset) { _, model in
                HStack {
                    Image(systemName:"circle.fill").font(.caption2).foregroundStyle(.green)
                    Text(model.name).lineLimit(1).truncationMode(.middle).help(model.name)
                    Spacer()
                    Text(model.memory).monospacedDigit()
                }
            }
            Text("来自本机 11434 端口。已加载不代表正在生成，内存为服务报告值。").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder func runtimeDetail(_ item:LocalModelItem) -> some View {
        if let model = ui.runtime?.match(item) {
            SurfaceCard(padding:12) {
                VStack(alignment:.leading,spacing:7) {
                    Label("Ollama · 已加载",systemImage:"circle.fill").foregroundStyle(.green)
                    metaRow("服务报告内存",model.memory)
                    if let gpu = model.size_vram, gpu >= 0 {
                        metaRow("其中 GPU 使用",humanSize(gpu))
                    }
                    if let length = model.context_length, length > 0 {
                        metaRow("运行上下文",length.formatted() + " tokens")
                    }
                    if let expiry = model.expires_at, let date = try? Date(expiry,strategy:.iso8601),
                       date > Date(), date.timeIntervalSinceNow < 86400 {
                        metaRow("预计卸载",date.formatted(date:.omitted,time:.standard))
                    }
                    Text("GPU 使用量已包含在内存中。下方容量估算可能重复计入已加载权重。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if item.provider == .ollama, let snapshot = ui.runtime,
                  snapshot.models.contains(where: { $0.name == item.ollamaTag }) {
            Text("服务中有同名标签，摘要未匹配，无法确认是此模型。").foregroundStyle(T.amber)
        }
    }
}
