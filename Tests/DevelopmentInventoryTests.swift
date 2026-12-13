import Foundation

// Compile alongside Sources/*.swift except Main.swift.
@main
struct DevelopmentInventoryTests {
    static func main() throws {
        let fm = FileManager.default
        let home = ScanCoverage.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        func file(_ name: String, _ body: String = "") throws {
            let url = home.appendingPathComponent(name)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try body.write(to: url, atomically: true, encoding: .utf8)
        }
        for name in ["Developer/lab's project", "Custom/lab's project"] {
            try file(name + "/pyproject.toml")
            try file(name + "/.venv/pyvenv.cfg", "version_info = 3.12.1\nuv = 0.5.0\n")
            try file(name + "/.venv/bin/activate", "exit 1")
            try file(name + "/.venv/lib/python3.12/site-packages/torch-2.5.0.dist-info/METADATA")
            try file(name + "/.venv/lib/python3.12/site-packages/other-1.0.dist-info/METADATA")
            try fm.createSymbolicLink(atPath: home.path + "/" + name + "/.venv/bin/python3", withDestinationPath: "/usr/bin/true")
        }
        try file("Developer/orphan/.venv/pyvenv.cfg")
        try file("Developer/node_modules/hidden/pyvenv.cfg")
        try file("miniconda3/envs/vision/conda-meta/history")
        try file("prefix/Cellar/foo/1.0/INSTALL_RECEIPT.json")
        try file("prefix/lib/node_modules/@vendor/demo/package.json", #"{"name":"@vendor/demo","version":"2.0"}"#)
        try file("prefix/lib/node_modules/bad/package.json", #"{"name":"wrong"}"#)
        try file(".local/share/pipx/venvs/black/pipx_metadata.json")
        try file(".local/share/uv/tools/ruff/uv-receipt.toml")
        try fm.createSymbolicLink(atPath: home.path + "/Developer/link", withDestinationPath: home.path + "/Custom")
        var scanner = DevelopmentScanner(home: home, prefixes: [home.appendingPathComponent("prefix")], path: "")
        let snapshot = scanner.scan(extra: [home.path + "/Custom", home.path + "/Developer"],
            processes: [(123, home.path + "/Developer/lab's project/.venv/bin/python3")])
        let labs = snapshot.entries.filter { $0.name == "lab's project" }
        precondition(snapshot.index.environments.count == 3)
        for lab in labs {
            precondition(snapshot.index.environments[lab.url]?.bytes == lab.bytes)
            precondition(snapshot.index.projects[lab.project!.path]?.sizes[.environment] == lab.bytes)
        }
        precondition(labs.count == 2 && labs.allSatisfy { $0.matches("TORCH") && $0.frameworks == ["torch 2.5.0"] })
        precondition(labs.allSatisfy { $0.version == "3.12.1" && $0.source == "uv" && $0.command?.contains("'\\''") == true })
        precondition(labs.contains { $0.pids == [123] && $0.removable == nil }, "\(labs)")
        precondition(labs.filter { $0.removable != nil }.count == 1, "\(labs)")
        precondition(snapshot.entries.first { $0.name == "vision" }?.source == "Conda")
        precondition(!snapshot.entries.contains { $0.name == "hidden" || $0.name == "bad" })
        precondition(snapshot.entries.filter { $0.name == ".venv" }.allSatisfy { $0.removable == nil })
        for tool in ["@vendor/demo", "ruff", "black", "foo"] {
            precondition(snapshot.entries.contains { $0.name == tool && $0.kind == .tool && $0.command != nil })
        }
        if CommandLine.arguments.contains("--check-process") {
            precondition(DevelopmentScanner.processPaths().contains { $0.0 == getpid() })
        }
        print("Development inventory fixtures passed")
    }
}
