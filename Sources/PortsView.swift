import SwiftUI
import AppKit

enum PortFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case local = "仅本机 (localhost)"
    case exposed = "对外监听 (*)"
    case known = "常见开发 / AI 服务"
    var id: String { rawValue }
}

extension ContentView {
    var filteredPorts: [PortItem] {
        var list = inv.ports
        switch ui.portFilter {
        case .all:     break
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
        return inv.ports.first { $0.id == id }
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
                    description: Text(inv.ports.isEmpty ? "启动本地开发服务器、数据库或 Ollama 后将自动显示" : "试试搜索端口号或切换筛选条件"))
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
            Text("本地端口占用").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Text("实时透视 TCP LISTEN 端口，一键打开或释放端口占用")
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
        let knownCount = inv.ports.filter { $0.serviceHint != nil }.count
        return HStack(spacing: 10) {
            portMetric(icon: "network", tint: T.blue, title: "监听中端口",
                       value: "\(inv.ports.count) 个", subtitle: "当前活跃的 TCP 监听服务")
            portMetric(icon: "lock.shield.fill", tint: T.green, title: "仅本机监听",
                       value: "\(localCount) 个", subtitle: "绑定 127.0.0.1 / ::1，局域网不可见")
            portMetric(icon: "globe", tint: exposedCount > 0 ? T.amber : T.text3, title: "对外监听 (*)",
                       value: "\(exposedCount) 个", subtitle: "其中 \(knownCount) 个为常见开发/AI 服务")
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
            Text(":\(item.port)")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(item.serviceHint != nil ? T.blue : T.text1)
                .frame(width: 66, alignment: .leading)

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
                Text("PID #\(item.pid) · 用户 \(item.user) · \(item.bindAddress)")
                    .font(.system(size: 10)).foregroundStyle(T.text3)
            }

            Spacer(minLength: 8)

            if isHover {
                HStack(spacing: 5) {
                    if item.isWebLike {
                        Button("浏览器打开") {
                            if let u = URL(string: "http://localhost:\(item.port)") {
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
                        let ok = SystemMonitor.sendTerminate(pid: item.pid, force: false)
                        showToast(ok ? "已向 #\(item.pid) (\(item.processName)) 发送停止信号" : "停止失败（可能需要管理员权限）", isWarning: !ok)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { inv.scanPorts() }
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
            Button("复制 http://localhost:\(item.port)") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("http://localhost:\(item.port)", forType: .string)
                showToast("已复制 http://localhost:\(item.port)")
            }
            if item.isWebLike {
                Button("在浏览器中打开") {
                    if let u = URL(string: "http://localhost:\(item.port)") { NSWorkspace.shared.open(u) }
                }
            }
            Divider()
            Button("发送 SIGINT (Ctrl+C)") {
                let ok = SystemMonitor.sendInterrupt(pid: item.pid)
                showToast(ok ? "已向 #\(item.pid) 发送 SIGINT" : "发送失败", isWarning: !ok)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { inv.scanPorts() }
            }
            Button("强制结束 (SIGKILL)") {
                let ok = SystemMonitor.sendTerminate(pid: item.pid, force: true)
                showToast(ok ? "已强制结束 #\(item.pid)" : "结束失败（可能需要管理员权限）", isWarning: !ok)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { inv.scanPorts() }
            }
        }
    }
}
