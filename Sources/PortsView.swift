import SwiftUI
import AppKit

enum PortFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case ai = "AI 服务"
    case local = "仅本机 (localhost)"
    case exposed = "非回环监听"
    case known = "常见开发 / AI 服务"
    var id: String { rawValue }
}

extension ContentView {
    var filteredPorts: [PortItem] {
        var list = inv.ports
        switch ui.portFilter {
        case .all:     break
        case .ai: list = list.filter { $0.service != nil }
        case .local:   list = list.filter { $0.isLocalOnly }
        case .exposed: list = list.filter { !$0.isLocalOnly }
        case .known:   list = list.filter { $0.serviceHint != nil }
        }
        guard !ui.query.isEmpty else { return list }
        let q = ui.query.lowercased()
        return list.filter {
            String($0.port).contains(q)
                || $0.processName.lowercased().contains(q)
                || ($0.serviceHint?.lowercased().contains(q) ?? false)
                || String($0.pid).contains(q)
        }
    }

    var selectedPortItem: PortItem? {
        guard let id = ui.selectedPortID else { return nil }
        return filteredPorts.first { $0.id == id }
    }

    var portsArea: some View {
        VStack(spacing: 0) {
            portsTopBar
            Divider().overlay(T.border1)
            portsSummaryCards
            Divider().overlay(T.border1)
            portsFilterBar
            Divider().overlay(T.border1)

            if filteredPorts.isEmpty {
                ContentUnavailableView(
                    inv.scanningPorts ? "正在扫描本地监听端口…" : (inv.ports.isEmpty ? "当前没有监听中的 TCP 端口" : "没有匹配的端口"),
                    systemImage: "network",
                    description: Text(inv.ports.isEmpty ? "启动本地开发服务器、数据库或 Ollama 后按 ⌘R 刷新" : "试试搜索端口号或切换筛选条件"))
            } else {
                List(filteredPorts) { item in
                    portRow(item)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private var portsTopBar: some View {
        HStack(spacing: 9) {
            Text("服务与端口").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Text("选择服务查看进程、地址和接口响应")
                .font(.system(size: 11)).foregroundStyle(T.text3)
            Spacer()
            if inv.scanningPorts { ProgressView().controlSize(.mini) }
            Button { inv.scanPorts() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(inv.scanningPorts)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var portsSummaryCards: some View {
        let localCount = inv.ports.filter { $0.isLocalOnly }.count
        let exposedCount = inv.ports.filter { !$0.isLocalOnly }.count
        let knownCount = inv.ports.filter { $0.service != nil }.count
        return HStack(spacing: 10) {
            portMetric(icon: "network", tint: T.blue, title: "监听中端口",
                       value: "\(inv.ports.count) 个", subtitle: "含 \(knownCount) 个 AI 服务候选")
            portMetric(icon: "lock.shield.fill", tint: T.green, title: "仅本机监听",
                       value: "\(localCount) 个", subtitle: "绑定 127.0.0.1 / ::1，局域网不可见")
            portMetric(icon: "globe", tint: exposedCount > 0 ? T.amber : T.text3, title: "非回环监听",
                       value: "\(exposedCount) 个", subtitle: "可能接受非本机连接")
        }
        .padding(12)
    }

    private func portMetric(icon: String, tint: Color, title: String, value: String, subtitle: String) -> some View {
        SurfaceCard(padding: 12, cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 20, height: 20)
                        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(T.text2)
                }
                Text(value).font(.system(size: 16, weight: .bold)).monospacedDigit().foregroundStyle(T.text1)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(T.text3).lineLimit(1)
            }
        }
    }

    private var portsFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(PortFilter.allCases) { f in
                    let active = ui.portFilter == f
                    Button { ui.portFilter = f } label: {
                        Text(f.rawValue)
                            .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? T.accent : T.text2)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(active ? T.accent.opacity(0.14) : T.layer2, in: Capsule())
                            .overlay(Capsule().strokeBorder(active ? T.accent.opacity(0.35) : T.border1, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .background(T.layer1)
    }

    private func portRow(_ item: PortItem) -> some View {
        let isInspecting = ui.selectedPortID == item.id
        let isHover = ui.hovered == item.id

        return HStack(spacing: 11) {
            Text(":\(String(item.port))")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(item.serviceHint != nil ? T.blue : T.text1)
                .frame(width: 68, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.processName)
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.text1)
                        .lineLimit(1)
                    if let hint = item.serviceHint {
                        Text(hint)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(T.purple)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(T.purple.opacity(0.12), in: Capsule())
                    }
                }
                Text("PID #\(String(item.pid)) · 用户 \(item.user) · \(item.bindAddress)")
                    .font(.system(size: 10)).foregroundStyle(T.text3)
            }

            Spacer(minLength: 8)

            if isHover {
                HStack(spacing: 5) {
                    if item.isWebLike {
                        Button("浏览器打开") {
                            if let u = URL(string: item.endpoint) {
                                NSWorkspace.shared.open(u)
                            }
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(T.blue)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(T.blue.opacity(0.10), in: Capsule())
                        .buttonStyle(.plain)
                    }
                    Button("停止") {
                        confirmServiceStop(item, signal: SIGTERM)
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(T.red)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(T.red.opacity(0.10), in: Capsule())
                    .buttonStyle(.plain)
                }
            }

            Text(item.isLocalOnly ? "仅本机" : "对外")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(item.isLocalOnly ? T.green : T.amber)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background((item.isLocalOnly ? T.green : T.amber).opacity(0.12), in: Capsule())
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { h in
            ui.hovered = h ? item.id : (ui.hovered == item.id ? nil : ui.hovered)
        }
        .onTapGesture { ui.selectedPortID = item.id }
        .contextMenu {
            Button("复制 \(item.endpoint)") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("\(item.endpoint)", forType: .string)
                showToast("已复制 \(item.endpoint)")
            }
            if item.isWebLike {
                Button("在浏览器中打开") {
                    if let u = URL(string: item.endpoint) { NSWorkspace.shared.open(u) }
                }
            }
            Divider()
            Button("发送 SIGINT (Ctrl+C)") {
                confirmServiceStop(item, signal: SIGINT)
            }
            Button("强制结束 (SIGKILL)") {
                confirmServiceStop(item, signal: SIGKILL)
            }
        }
    }
}
