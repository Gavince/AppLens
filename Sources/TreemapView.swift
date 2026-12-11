import SwiftUI
import AppKit

extension ContentView {
    struct Tile: Identifiable {
        let id: String
        let name: String
        let size: Int64
        let app: AppInfo?
        let aggregate: Bool
        var usage: UsageBucket { app.map { bucket(for: $0.lastUsed) } ?? .never }
    }

    var focusedApp: AppInfo? {
        guard let id = ui.focusedAppID else { return nil }
        return inv.apps.first { $0.id == id }
    }

    func enterAppFocus(_ app: AppInfo) {
        ui.selection = app.id
        ui.focusedAppID = app.id
        ui.focusedBreakdown = Inventory.breakdownTiles(for: app)
    }

    func exitAppFocus() {
        ui.focusedAppID = nil
        ui.focusedBreakdown = []
    }

    /// Multi-level paginated treemap: each page shows `limit` tiles,
    /// and the remaining long tail sits in a compact footer bar with next-page drill-down.
    private var treemapPageCount: Int {
        let limit = max(6, treemapLimit)
        return max(1, (filteredApps.count + limit - 1) / limit)
    }

    private var clampedTreemapPage: Int {
        min(max(0, ui.treemapPage), treemapPageCount - 1)
    }

    var tiles: [Tile] {
        let apps = filteredApps
        let limit = max(6, treemapLimit)
        let offset = clampedTreemapPage * limit
        guard offset < apps.count else { return [] }
        return Array(apps.dropFirst(offset).prefix(limit)).map {
            Tile(id: $0.id, name: $0.name, size: $0.size, app: $0, aggregate: false)
        }
    }

    private var tailApps: [AppInfo] {
        let apps = filteredApps
        let limit = max(6, treemapLimit)
        let nextOffset = (clampedTreemapPage + 1) * limit
        return apps.count > nextOffset ? Array(apps.dropFirst(nextOffset)) : []
    }

    var treemapArea: some View {
        VStack(spacing: 0) {
            treemapTopBar
            Divider().overlay(T.border1)

            if let app = focusedApp {
                focusedBreakdownCanvas(app)
            } else {
                appsTreemapCanvas
            }
        }
        .frame(minWidth: 420)
        .background(T.layer1.opacity(0.65))
        .animation(.snappy(duration: 0.22), value: ui.focusedAppID)
    }

    private var appsTreemapCanvas: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let items = tiles
                let visibleTotal = max(items.reduce(0) { $0 + $1.size }, 1)
                let bounds = CGRect(origin: .zero, size: geo.size).insetBy(dx: 12, dy: 12)
                let rects = squarify(values: items.map { Double(max($0.size, 1)) }, in: bounds)
                ZStack(alignment: .topLeading) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, tile in
                        cell(tile, rects[i].insetBy(dx: 3.5, dy: 3.5), visibleTotal: visibleTotal)
                    }
                    if items.isEmpty {
                        if inv.scanning {
                            scanningPlaceholder
                        } else {
                            ContentUnavailableView(
                                ui.query.isEmpty && ui.bucketFilter == nil ? "还没有读到 App" : "没有匹配的 App",
                                systemImage: ui.query.isEmpty && ui.bucketFilter == nil ? "square.grid.2x2" : "magnifyingglass",
                                description: Text(ui.query.isEmpty && ui.bucketFilter == nil
                                                  ? "点右上角刷新重新扫描"
                                                  : "换个关键词或清除筛选试试"))
                        }
                    }
                }
            }

            if !tailApps.isEmpty {
                let tailTotal = tailApps.reduce(0) { $0 + $1.size }
                Divider().overlay(T.border1)
                HStack(spacing: 10) {
                    Image(systemName: "square.grid.3x3")
                        .font(.system(size: 11)).foregroundStyle(T.text3)
                    Text("还有 \(tailApps.count) 个较小应用 · 共 \(humanSize(tailTotal))")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text2)
                    Spacer()
                    Button("展开下一页 (\(min(tailApps.count, max(6, treemapLimit))) 个)") {
                        ui.treemapPage = clampedTreemapPage + 1
                    }
                    .buttonStyle(GhostButtonStyle())
                    Button("在列表中查看全部") { ui.viewMode = .list }
                        .buttonStyle(GhostButtonStyle())
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(T.layer1)
            }
        }
    }

    // MARK: - Focused App Breakdown Treemap

    private func focusedBreakdownCanvas(_ app: AppInfo) -> some View {
        let items = ui.focusedBreakdown
        let total = max(items.reduce(0) { $0 + $1.size }, 1)
        return VStack(spacing: 0) {
            GeometryReader { geo in
                let bounds = CGRect(origin: .zero, size: geo.size).insetBy(dx: 12, dy: 12)
                let rects = squarify(values: items.map { Double(max($0.size, 1)) }, in: bounds)
                ZStack(alignment: .topLeading) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        breakdownCell(item, rects[i].insetBy(dx: 3.5, dy: 3.5), total: total)
                    }
                }
            }

            Divider().overlay(T.border1)
            HStack(spacing: 10) {
                Image(nsImage: IconCache.icon(forPath: app.path.path))
                    .resizable().frame(width: 16, height: 16)
                Text("点击数据/缓存块可勾选清理，右键可在访达中定位 · 按 Esc 返回总览")
                    .font(.system(size: 11)).foregroundStyle(T.text3)
                Spacer()
                if !app.cacheLeftovers.isEmpty {
                    Button("仅清理缓存 (\(humanSize(app.cacheSize)))") {
                        ui.pendingCacheApp = app
                        ui.confirmCacheCleanup = true
                    }
                    .buttonStyle(PrimaryButtonStyle(tint: T.green))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(T.layer1)
        }
    }

    private func breakdownColor(_ kind: BreakdownKind) -> Color {
        switch kind {
        case .appBundle:   return T.blue
        case .data:        return T.amber
        case .cache:       return T.green
        case .internalDir: return T.teal
        }
    }

    private func breakdownLabel(_ kind: BreakdownKind) -> String {
        switch kind {
        case .appBundle:   return "应用本体"
        case .data:        return "应用数据"
        case .cache:       return "可清缓存"
        case .internalDir: return "内部目录"
        }
    }

    private func breakdownCell(_ item: BreakdownTile, _ r: CGRect, total: Int64) -> some View {
        let accent = breakdownColor(item.kind)
        let isHover = ui.hovered == item.id
        let isChecked = item.leftoverID.map { ui.checked.contains($0) } ?? false
        let pct = Double(item.size) / Double(max(total, 1)) * 100

        return ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(T.layer2)
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [accent.opacity(isHover ? 0.20 : 0.12), accent.opacity(isHover ? 0.08 : 0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            if r.width > 120 && r.height > 72 {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(T.text1)
                                .lineLimit(1)
                            Text(item.subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(T.text3)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            if isChecked {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(T.accent)
                            }
                            Text(breakdownLabel(item.kind))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(accent.opacity(0.14), in: Capsule())
                        }
                    }
                    Spacer(minLength: 4)
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(humanSize(item.size))
                            .font(.system(size: r.width > 200 ? 18 : 14, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(T.text1)
                        Text(String(format: "%.1f%%", pct))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(T.text3)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if r.width > 64 && r.height > 32 {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(T.text1)
                        .lineLimit(1)
                    Text(humanSize(item.size))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(T.text2)
                }
                .padding(7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isChecked ? T.accent : accent.opacity(isHover ? 0.65 : 0.32),
                    lineWidth: isChecked ? 2.2 : (isHover ? 1.4 : 1)
                )
        )
        .shadow(color: Color.black.opacity(isHover ? 0.10 : 0.04), radius: isHover ? 6 : 2, x: 0, y: isHover ? 2 : 1)
        .frame(width: max(r.width, 0), height: max(r.height, 0))
        .position(x: r.midX, y: r.midY)
        .onHover { h in
            ui.hovered = h ? item.id : (ui.hovered == item.id ? nil : ui.hovered)
        }
        .onTapGesture {
            if let loID = item.leftoverID {
                if ui.checked.contains(loID) { ui.checked.remove(loID) } else { ui.checked.insert(loID) }
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
        }
        .contextMenu {
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            if let loID = item.leftoverID {
                Button(ui.checked.contains(loID) ? "取消勾选" : "勾选用于清理") {
                    if ui.checked.contains(loID) { ui.checked.remove(loID) } else { ui.checked.insert(loID) }
                }
            }
        }
        .help("\(item.name)\n\(item.subtitle) · \(humanSize(item.size)) (\(String(format: "%.1f%%", pct)))")
    }

    // MARK: - Top Bar

    private var treemapTopBar: some View {
        let page = clampedTreemapPage
        let totalPages = treemapPageCount
        return HStack(spacing: 8) {
            if let app = focusedApp {
                Button {
                    exitAppFocus()
                } label: {
                    Label("返回体积图", systemImage: "chevron.left")
                }
                .buttonStyle(GhostButtonStyle())

                Image(nsImage: IconCache.icon(forPath: app.path.path))
                    .resizable().frame(width: 18, height: 18)
                Text(app.name)
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(T.text1)
                Text("空间构成 · 总计 \(humanSize(app.size + app.leftoverSize))")
                    .font(.system(size: 11)).foregroundStyle(T.text3)
            } else if page > 0 {
                Button {
                    ui.treemapPage = max(0, page - 1)
                } label: {
                    Label("上一页", systemImage: "chevron.left")
                }
                .buttonStyle(GhostButtonStyle())
                if page > 1 {
                    Button("返回首页") { ui.treemapPage = 0 }
                        .buttonStyle(GhostButtonStyle())
                }
                Text("第 \(page + 1) / \(totalPages) 页")
                    .font(.system(size: 11, weight: .medium)).monospacedDigit()
                    .foregroundStyle(T.text2)
            } else {
                Text("体积图")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(T.text1)
                Text("单击选中聚焦，再次点击或双击拆解内部空间")
                    .font(.system(size: 11))
                    .foregroundStyle(T.text3)
            }
            Spacer()
            if focusedApp == nil, let sel = selectedApp {
                Button {
                    enterAppFocus(sel)
                } label: {
                    Label("聚焦拆解「\(sel.name)」", systemImage: "scope")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            if focusedApp == nil, let bf = ui.bucketFilter {
                HStack(spacing: 5) {
                    Circle().fill(bucketColor(bf)).frame(width: 7, height: 7)
                    Text("仅显示：\(bucketLabel(bf))")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(T.text1)
                    Button { ui.bucketFilter = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11)).foregroundStyle(T.text3)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(T.layer2, in: Capsule())
                .overlay(Capsule().strokeBorder(T.border1, lineWidth: 1))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    // MARK: - App Tile Cell

    private func cell(_ tile: Tile, _ r: CGRect, visibleTotal: Int64) -> some View {
        let isSel = tile.app.map { ui.selection == $0.id } ?? false
        let isHover = ui.hovered == tile.id
        let hasFocus = (ui.hovered != nil) || (ui.selection != nil)
        let isDimmed = hasFocus && !isHover && !isSel
        let accent = bucketColor(tile.usage)
        let pct = Double(tile.size) / Double(max(visibleTotal, 1)) * 100

        return ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tile.aggregate ? T.layer3.opacity(isHover ? 0.95 : 0.78) : T.layer2)
            if !tile.aggregate {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(isHover || isSel ? 0.18 : 0.11), accent.opacity(isHover || isSel ? 0.08 : 0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            tileContent(tile, r, pct: pct, accent: accent)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isSel ? T.accent : accent.opacity(isHover ? 0.62 : 0.30),
                    lineWidth: isSel ? 2.2 : (isHover ? 1.4 : 1)
                )
        )
        .shadow(color: Color.black.opacity(isHover || isSel ? 0.10 : 0.04), radius: isHover || isSel ? 6 : 2, x: 0, y: isHover || isSel ? 2 : 1)
        .scaleEffect(isHover ? 1.008 : 1.0)
        .opacity(isDimmed ? 0.62 : 1.0)
        .animation(.snappy(duration: 0.16), value: isHover)
        .animation(.snappy(duration: 0.16), value: isDimmed)
        .frame(width: max(r.width, 0), height: max(r.height, 0))
        .position(x: r.midX, y: r.midY)
        .onHover { h in
            ui.hovered = h ? tile.id : (ui.hovered == tile.id ? nil : ui.hovered)
        }
        .onTapGesture(count: 2) {
            if let app = tile.app {
                enterAppFocus(app)
            }
        }
        .onTapGesture(count: 1) {
            if let app = tile.app {
                if ui.selection == app.id {
                    enterAppFocus(app)
                } else {
                    ui.selection = app.id
                }
            } else {
                ui.viewMode = .list
            }
        }
        .contextMenu {
            if let app = tile.app {
                Button("聚焦拆解内部空间") { enterAppFocus(app) }
                Button("查看详情") { ui.selection = app.id }
                Button("打开") { NSWorkspace.shared.open(app.path) }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.path]) }
                if !app.cacheLeftovers.isEmpty {
                    Button("仅清理缓存 (\(humanSize(app.cacheSize)))") {
                        ui.pendingCacheApp = app
                        ui.confirmCacheCleanup = true
                    }
                }
                Divider()
                Button("移到废纸篓") {
                    ui.selection = app.id
                    ui.pending = app
                    ui.confirmDelete = true
                }
                .disabled(app.isSystem)
            } else {
                Button("在列表中查看全部") { ui.viewMode = .list }
            }
        }
        .help(tile.aggregate
              ? "\(tile.name) · 点击切换到列表查看"
              : "\(tile.name)\n\(humanSize(tile.size)) (\(String(format: "%.1f%%", pct))) · \(bucketLabel(tile.usage))\n再点一次或双击拆解内部空间")
    }

    @ViewBuilder
    private func tileContent(_ tile: Tile, _ r: CGRect, pct: Double, accent: Color) -> some View {
        if let app = tile.app {
            if r.width > 155 && r.height > 105 {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(nsImage: IconCache.icon(forPath: app.path.path))
                            .resizable()
                            .frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(T.text1)
                                .lineLimit(1)
                            if r.width > 200 {
                                Text("v\(app.version) · \(app.arch.rawValue)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(T.text3)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        if r.width > 210 {
                            Text(bucketLabel(tile.usage))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(accent.opacity(0.14), in: Capsule())
                        }
                    }
                    Spacer(minLength: 6)
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(humanSize(tile.size))
                            .font(.system(size: r.width > 220 ? 18 : 15, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(T.text1)
                        Text(String(format: "%.1f%%", pct))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(T.text3)
                        Spacer(minLength: 4)
                        if app.cacheSize > 50 * 1024 * 1024 && r.width > 190 {
                            Text("缓存 \(humanSize(app.cacheSize))")
                                .font(.system(size: 9.5))
                                .foregroundStyle(T.green)
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(T.green.opacity(0.12), in: Capsule())
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if r.width > 88 && r.height > 54 {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(nsImage: IconCache.icon(forPath: app.path.path))
                            .resizable().frame(width: 18, height: 18)
                        Text(app.name)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(T.text1)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    HStack(spacing: 4) {
                        Circle().fill(accent).frame(width: 6, height: 6)
                        Text(humanSize(tile.size))
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(T.text2)
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if r.width > 56 && r.height > 26 {
                HStack(spacing: 4) {
                    Circle().fill(accent).frame(width: 5, height: 5)
                    Text(tile.name)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(T.text1)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6)
            }
        }
    }
}
