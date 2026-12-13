import Foundation
import CoreServices

struct SoftwarePathIdentity: Codable, Hashable {
    let device: dev_t
    let inode: ino_t
    let createdSeconds: Int
    let createdNanoseconds: Int

    init?(_ url: URL, directory: Bool) {
        var info = stat()
        let expected = directory ? S_IFDIR : S_IFREG
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == expected else { return nil }
        device = info.st_dev
        inode = info.st_ino
        createdSeconds = info.st_birthtimespec.tv_sec
        createdNanoseconds = info.st_birthtimespec.tv_nsec
    }
}

struct SoftwareDownload: Identifiable {
    let url: URL
    let bytes: Int64
    let origin: String?
    let isDirectory: Bool
    let identity: SoftwarePathIdentity

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var format: String { url.pathExtension.uppercased() }

    func looksRelated(to app: AppInfo) -> Bool {
        let stem = Inventory.normalizeName(url.deletingPathExtension().lastPathComponent)
        return app.softwareNames.contains {
            let name = Inventory.normalizeName($0)
            return name.count >= 4 && stem.hasPrefix(name)
        }
    }
}

struct BrewCaskEvidence: Codable, Hashable {
    let token: String
    let brewPath: String

    var uninstallCommand: String? {
        guard ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].contains(brewPath),
              !token.isEmpty, !token.hasPrefix("-"),
              token.utf8.allSatisfy({
                  (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                      || [43, 45, 46, 64, 95].contains($0)
              }) else { return nil }
        return "\(brewPath) uninstall --cask \(token)"
    }
}

struct BrewCaskIndex {
    var targets: [String: BrewCaskEvidence] = [:]
    var possibleTargets: Set<String> = []
}

struct SoftwareDiscovery {
    let apps: [URL]
    let downloads: [SoftwareDownload]
    let coverage: ScanCoverage
}

enum SoftwareRemovalRoute {
    case trash
    case homebrew(command: String)
    case vendor([URL])
    case package([String])
    case review(String)

    var canTrash: Bool {
        if case .trash = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .trash: return "通过废纸篓移除"
        case .homebrew: return "通过 Homebrew 卸载"
        case .vendor: return "查看厂商卸载工具"
        case .package: return "查阅软件的卸载说明"
        case .review: return "需要核对"
        }
    }
}

struct SoftwareRemovalPlan: Identifiable {
    let app: AppInfo
    let route: SoftwareRemovalRoute
    var id: String { app.id }
}

enum SoftwareRegistry {
    private static let mediaExtensions: Set<String> = ["dmg", "pkg", "mpkg", "xip"]
    private static let resourceKeys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey,
                                                         .isPackageKey, .totalFileAllocatedSizeKey,
                                                         .fileAllocatedSizeKey, .fileSizeKey]

    static func discover(roots: [URL], requiredRoots: [URL] = [], running: [URL] = []) -> SoftwareDiscovery {
        let roots = roots.map(ScanCoverage.canonical)
        let required = Set(requiredRoots.map { ScanCoverage.canonical($0).path })
        var coverage = ScanCoverage(roots)
        var apps: [String: URL] = [:]
        var downloads: [String: SoftwareDownload] = [:]
        var bestDepth: [String: Int] = [:]

        func addApp(_ url: URL) {
            let canonical = ScanCoverage.canonical(url)
            guard !isProtected(canonical), !canonical.path.contains("/AppTranslocation/"),
                  SoftwarePathIdentity(canonical, directory: true) != nil,
                  FileManager.default.fileExists(atPath: canonical.appendingPathComponent("Contents/Info.plist").path)
            else { return }
            apps[canonical.path] = canonical
        }

        func walk(_ directory: URL, depth: Int, root: Bool) {
            let path = directory.path
            guard depth <= 4, depth < (bestDepth[path] ?? Int.max) else { return }
            if isProtected(directory) {
                coverage.unreadable.insert(path)
                return
            }
            bestDepth[path] = depth
            guard let children = coverage.contents(directory, keys: resourceKeys, options: [.skipsHiddenFiles],
                                                  expected: !root || required.contains(path)) else { return }
            for url in children {
                let ext = url.pathExtension.lowercased()
                guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else {
                    coverage.unreadable.insert(url.path)
                    continue
                }
                guard values.isSymbolicLink == false else { continue }
                if ext == "app" {
                    if values.isDirectory == true { addApp(url) }
                    continue
                }
                if mediaExtensions.contains(ext) {
                    let directory = values.isDirectory == true
                    guard directory || values.isRegularFile == true,
                          let identity = SoftwarePathIdentity(url, directory: directory) else { continue }
                    let size = directory ? Inventory.directorySize(url)
                        : Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize ?? 0)
                    downloads[url.path] = SoftwareDownload(url: url, bytes: size, origin: downloadHost(for: url),
                                                           isDirectory: directory, identity: identity)
                    continue
                }
                if values.isDirectory == true, values.isPackage != true,
                   !["Library", "node_modules", "build", "target", "Pods"].contains(url.lastPathComponent) {
                    walk(url, depth: depth + 1, root: false)
                }
            }
        }

        for root in roots { walk(root, depth: 0, root: true) }
        for url in running where url.pathExtension.lowercased() == "app" { addApp(url) }
        return SoftwareDiscovery(
            apps: apps.values.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending },
            downloads: downloads.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
            coverage: coverage)
    }

    static func isProtected(_ url: URL) -> Bool {
        let path = url.path
        return path == "/System" || (path.hasPrefix("/System/") && !path.hasPrefix("/System/Volumes/Data/"))
    }

    static func isStandardAppLocation(_ url: URL, home: String = NSHomeDirectory()) -> Bool {
        let path = url.path
        return path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/")
    }

    static func downloadHost(for url: URL) -> String? {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let origins = MDItemCopyAttribute(item, kMDItemWhereFroms) as? [String] else { return nil }
        return originHost(origins)
    }

    static func originHost(_ candidates: [String]) -> String? {
        for candidate in candidates {
            guard let url = URLComponents(string: candidate), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let host = url.host, !host.isEmpty else { continue }
            return host.lowercased()
        }
        return nil
    }

    static func caskIndex(at caskrooms: [URL]) -> BrewCaskIndex {
        let fm = FileManager.default
        var index = BrewCaskIndex()
        var ambiguous: Set<String> = []
        for room in caskrooms {
            let brew = room.deletingLastPathComponent().appendingPathComponent("bin/brew").path
            guard let casks = try? fm.contentsOfDirectory(at: room, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles]) else { continue }
            for cask in casks {
                let token = cask.lastPathComponent
                let evidence = BrewCaskEvidence(token: token, brewPath: brew)
                index.possibleTargets.insert(Inventory.normalizeName(token))
                guard let versions = try? fm.contentsOfDirectory(at: cask, includingPropertiesForKeys: nil,
                                                                 options: [.skipsHiddenFiles]) else { continue }
                for version in versions {
                    guard let staged = try? fm.contentsOfDirectory(at: version, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                                                   options: [.skipsHiddenFiles]) else { continue }
                    for item in staged where item.pathExtension.lowercased() == "app" {
                        index.possibleTargets.insert(Inventory.normalizeName(item.deletingPathExtension().lastPathComponent))
                        let alias = (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
                        guard alias, let target = try? fm.destinationOfSymbolicLink(atPath: item.path) else { continue }
                        let base = URL(fileURLWithPath: version.path, isDirectory: true)
                        let destination = URL(fileURLWithPath: target, relativeTo: base).absoluteURL
                        let path = ScanCoverage.canonical(destination).path
                        if let previous = index.targets[path], previous != evidence { ambiguous.insert(path) }
                        index.targets[path] = evidence
                    }
                }
            }
        }
        for path in ambiguous { index.targets.removeValue(forKey: path) }
        return index
    }

    static func vendorUninstallers(for app: AppInfo) -> [URL] {
        let fm = FileManager.default
        let parent = app.path.deletingLastPathComponent()
        let appNames = Set(app.softwareNames.map(Inventory.normalizeName).filter { $0.count >= 2 })
        let internalDirectories = ["Contents/Resources", "Contents/Helpers", "Contents/SharedSupport"]
            .map { app.path.appendingPathComponent($0, isDirectory: true) }
        var result: [URL] = []
        for directory in internalDirectories + [parent] {
            let local = directory != parent || appNames.contains(Inventory.normalizeName(parent.lastPathComponent))
            let children = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey],
                                                        options: [.skipsHiddenFiles])) ?? []
            for entry in children where entry != app.path {
                guard ["app", "command", "sh"].contains(entry.pathExtension.lowercased()),
                      (try? entry.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { continue }
                let name = Inventory.normalizeName(entry.deletingPathExtension().lastPathComponent)
                let labeled = appNames.contains { stem in
                    ["uninstall" + stem, stem + "uninstaller", stem + "uninstall", "卸载" + stem].contains(name)
                }
                let generic = ["uninstall", "uninstaller", "卸载", "卸载程序"].contains(name)
                if labeled || (local && generic) { result.append(entry) }
            }
        }
        return result.sorted { $0.path < $1.path }
    }

    static func packageIDs(from output: String) -> [String] {
        guard let plist = try? PropertyListSerialization.propertyList(
            from: Data(output.utf8), options: [], format: nil) else { return [] }
        func ids(in value: Any) -> [String] {
            if let list = value as? [Any] { return list.flatMap(ids) }
            guard let dict = value as? [String: Any] else { return [] }
            return dict.flatMap { key, value -> [String] in
                if ["pkgid", "pkg-id", "package-id"].contains(key), let id = value as? String, !id.isEmpty {
                    return [id]
                }
                return ids(in: value)
            }
        }
        return Array(Set(ids(in: plist))).sorted()
    }

    static func removalRoute(for app: AppInfo) -> SoftwareRemovalRoute {
        guard app.isCurrentSoftwareCopy, !app.isSystem, !isProtected(app.path),
              ScanCoverage.canonical(app.path).path != ScanCoverage.canonical(Bundle.main.bundleURL).path else {
            return .review("请确认应用仍在原位置，并刷新软件清单。系统应用和当前运行的 MacLens 由系统管理。")
        }
        if (try? app.path.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            return .review("这个副本位于只读卷。可先在访达查看磁盘映像，或在软件管理中选择另一份副本。")
        }
        if let command = app.brewInstallation?.uninstallCommand { return .homebrew(command: command) }
        let tools = vendorUninstallers(for: app)
        if !tools.isEmpty { return .vendor(tools) }
        if app.source != .appStore {
            var pkgArguments: [String] = []
            if app.path.path.hasPrefix("/Volumes/"),
               let values = try? app.path.resourceValues(forKeys: [.volumeURLKey]),
               let volume = values.allValues[.volumeURLKey] as? URL {
                pkgArguments = ["--volume", volume.path]
            }
            let files = [app.path.path, app.path.appendingPathComponent("Contents/Info.plist").path]
            for path in files {
                let ids = packageIDs(from: Inventory.run("/usr/sbin/pkgutil", pkgArguments + ["--file-info-plist", path]))
                if !ids.isEmpty { return .package(ids) }
            }
        }
        if (app.possibleBrewInstall == true && isStandardAppLocation(app.path)) || app.source == .homebrew {
            return .review("发现名称相近的 Homebrew 记录。请先核对这个路径是否由 Homebrew 管理。")
        }
        return .trash
    }
}
