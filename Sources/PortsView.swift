import SwiftUI

enum PortSort: String { case number = "端口", cpu = "CPU", memory = "内存 RSS" }
enum PortFilter: String, CaseIterable, Identifiable {
    case all = "全部", ai = "AI 服务", dev = "开发服务", database = "数据库", system = "系统服务"
    case local = "仅本机", exposed = "非回环监听"
    var id: String { rawValue }
    func accepts(_ item: PortItem) -> Bool {
        switch self {
        case .all: return true
        case .local: return item.isLocalOnly
        case .exposed: return !item.isLocalOnly
        default: return item.kind.rawValue == rawValue
        }
    }
}

extension ContentView {
    var serviceProjectPaths: [String] { development.snapshot.index.projects.values.map(\.id) }

    var filteredPorts: [PortItem] {
        let q = ui.query.trimmingCharacters(in: .whitespaces)
        let list = inv.ports.filter { item in
            guard (!ui.hideSystemServices || !item.systemService), ui.portFilter.accepts(item) else { return false }
            return q.isEmpty || ([String(item.port), String(item.pid), item.processName, item.verifiedInterface ?? item.serviceHint ?? "",
                                  item.directory ?? "", item.kind.rawValue] + item.addresses).contains { $0.localizedCaseInsensitiveContains(q) }
        }
        return list.sorted { lhs, rhs in
            let a = ui.portAscending ? lhs : rhs
            let b = ui.portAscending ? rhs : lhs
            switch ui.portSort {
            case .cpu:
                if (lhs.cpu == nil) != (rhs.cpu == nil) { return lhs.cpu != nil }
                if a.cpu != b.cpu { return (a.cpu ?? 0) < (b.cpu ?? 0) }
            case .memory:
                if (lhs.rss == nil) != (rhs.rss == nil) { return lhs.rss != nil }
                if a.rss != b.rss { return (a.rss ?? 0) < (b.rss ?? 0) }
            case .number: return (a.port,a.pid) < (b.port,b.pid)
            }
            return (lhs.port,lhs.pid) < (rhs.port,rhs.pid)
        }
    }

    var selectedPortItem: PortItem? {
        guard let id = ui.selectedPortID else { return nil }
        return filteredPorts.first { $0.id == id }
    }

    func focusPort(_ item: PortItem) {
        ui.query = ""
        ui.portFilter = .all
        ui.hideSystemServices = false
        ui.selectedPortID = item.id
        if ui.viewMode != .ports { navigate(.services) }
    }

    private func selectPortFilter(_ filter: PortFilter) {
        ui.portFilter = filter
        if filter == .system { ui.hideSystemServices = false }
        ui.selectedPortID = nil
    }

    var portsArea: some View {
        let rows = filteredPorts
        let paths = serviceProjectPaths
        return VStack(spacing: 0) {
            HStack {
                if inv.scanningPorts { ProgressView().controlSize(.small) }
                if inv.portScanFailed {
                    Text("采集失败 · 保留上次结果").foregroundStyle(T.amber)
                } else if let time = inv.serviceTimeline.updated {
                    Text("更新于 " + time.formatted(date: .omitted, time: .standard)).foregroundStyle(T.text2)
                    if !inv.serviceTimeline.recent.isEmpty {
                        Text("新增 \(inv.serviceTimeline.recent.count)").foregroundStyle(T.teal)
                    }
                }
                Spacer()
                Toggle("隐藏系统", isOn: $ui.hideSystemServices)
                    .onChange(of: ui.hideSystemServices) { _, hidden in
                        if hidden && ui.portFilter == .system { selectPortFilter(.all) }
                    }
                Toggle("每 5 秒刷新", isOn: $ui.automaticPorts).toggleStyle(.switch)
            }.font(.callout).controlSize(.small).padding(.horizontal,14).padding(.vertical,8)
            Divider()
            HStack(spacing: 8) {
                serviceCard(.all, "监听服务", "network", T.blue)
                serviceCard(.ai, "AI 服务候选", "brain.head.profile", T.purple)
                serviceCard(.local, "仅本机", "lock.shield", T.green)
                serviceCard(.exposed, "非回环监听", "globe", T.amber)
            }.padding(10)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PortFilter.allCases) { f in
                        Button { selectPortFilter(f) } label: {
                            Text(f.rawValue).font(.callout)
                                .foregroundStyle(ui.portFilter == f ? T.accent : T.text2)
                                .padding(.horizontal,8).padding(.vertical,4)
                                .background(ui.portFilter == f ? T.accent.opacity(0.14) : T.layer2, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal,12).padding(.bottom,8)
            }
            Divider()
            HStack(spacing: 8) {
                portSortButton(.number, 56)
                Text("服务 / 项目 · \(rows.count)").frame(maxWidth: .infinity, alignment: .leading)
                portSortButton(.cpu, 60)
                portSortButton(.memory, 82)
                Text("范围").frame(width: 60)
            }.font(.caption).foregroundStyle(T.text2).padding(.horizontal,16).padding(.vertical,7).background(T.layer1)
            Divider()
            if rows.isEmpty {
                ContentUnavailableView(inv.scanningPorts ? "正在采样…" : inv.portScanFailed ? "无法读取监听列表" : "没有匹配的 TCP 服务",
                                       systemImage: "network", description: Text("检查筛选条件或按 ⌘R 刷新"))
            } else {
                List(rows) { item in
                    serviceRow(item, project: item.project(in: paths))
                        .listRowInsets(EdgeInsets(top: 3, leading: 10, bottom: 3, trailing: 10))
                }.listStyle(.plain).scrollContentBackground(.hidden)
            }
        }.frame(minWidth: 520).background(T.bgBase)
        .task { await development.loadIfVisible() }
        .onAppear { if inv.serviceTimeline.updated == nil { inv.scanPorts() } }
        .task(id: ui.automaticPorts) {
            while ui.automaticPorts && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                if ui.viewMode == .ports { inv.scanPorts() }
            }
        }
    }

    private func serviceCard(_ filter: PortFilter, _ title: String, _ icon: String, _ color: Color) -> some View {
        let items = inv.ports.filter(filter.accepts)
        return Button {
            ui.hideSystemServices = false
            ui.query = ""
            selectPortFilter(filter)
        } label: {
            SurfaceCard(padding: 10, cornerRadius: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(title, systemImage: icon).foregroundStyle(color).font(.callout).lineLimit(1)
                    Text(String(items.count)).font(.title2.bold()).monospacedDigit()
                    Text(filter == .all ? "\(items.reduce(0) { $0 + $1.addresses.count }) 个地址" :
                         filter == .ai ? "\(items.filter { $0.verifiedInterface != nil }.count) 个接口已验证" :
                         filter == .local ? "回环地址" : "可能允许外部访问")
                        .font(.caption).foregroundStyle(T.text2).lineLimit(1).minimumScaleFactor(0.8)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.buttonStyle(.plain).help("查看全部匹配服务，清除搜索和隐藏条件")
    }

    private func portSortButton(_ key: PortSort, _ width: CGFloat) -> some View {
        Button {
            ui.portAscending = ui.portSort == key ? !ui.portAscending : key == .number
            ui.portSort = key
        } label: {
            Text(key.rawValue + (ui.portSort == key ? (ui.portAscending ? " ↑" : " ↓") : ""))
                .frame(width: width, alignment: key == .number ? .leading : .trailing)
        }.buttonStyle(.plain)
    }

    private func serviceRow(_ item: PortItem, project: String?) -> some View {
        let color = item.isLocalOnly ? T.green : T.amber
        let verified = item.verifiedInterface
        let title = project.map { URL(fileURLWithPath: $0).lastPathComponent } ?? item.kind.rawValue
        return HStack(spacing: 8) {
            Text(":" + String(item.port)).font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(T.blue).frame(width: 56, alignment: .leading)
            Image(systemName: item.kind.icon).foregroundStyle(item.kind == .ai ? T.purple : T.text2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(item.displayName).fontWeight(.medium)
                    if verified != nil { Image(systemName: "checkmark.seal.fill").foregroundStyle(T.green) }
                    if inv.serviceTimeline.recent.contains(item.id) { Text("新增").font(.caption).foregroundStyle(T.teal) }
                }
                Text([title, verified ?? (item.serviceHint != item.displayName ? item.serviceHint : nil), "PID \(item.pid)"]
                    .compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(T.text2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(item.cpuText).frame(width: 60, alignment: .trailing)
            Text(item.rss.map(liveBytes) ?? "—").frame(width: 82, alignment: .trailing)
            Text(item.isLocalOnly ? "仅本机" : "非回环").foregroundStyle(color).font(.caption)
                .padding(.vertical,3).frame(width: 60).background(color.opacity(0.11), in: Capsule())
        }.font(.callout).lineLimit(1).monospacedDigit().padding(6)
        .background(ui.selectedPortID == item.id ? T.accent.opacity(0.1) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle()).onTapGesture { ui.selectedPortID = item.id }
        .help(item.addresses.joined(separator: " · ") + " · " + (item.directory ?? item.processName))
        .contextMenu {
            Button("复制地址") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.endpoint, forType: .string) }
            if item.isWebLike, let url = URL(string: item.endpoint) { Button("浏览器打开") { NSWorkspace.shared.open(url) } }
            Button("查看进程") { inspectServiceProcess(item, pin: false) }
            if !item.systemService && !inv.portScanFailed && item.birth != nil { Button("停止服务") { confirmServiceStop(item, signal: SIGTERM) } }
        }
    }
}
