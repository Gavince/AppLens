import Foundation

@main
struct LocalServiceTests {
    static func main() {
        func item(_ port: Int, _ address: String = "*", _ name: String = "Python") -> PortItem {
            PortItem(port: port, pid: 123, processName: name, user: "test", bindAddress: address, isLocalOnly: false)
        }
        precondition(item(8188).service == .comfy)
        precondition(item(1234).probeURL?.absoluteString == "http://127.0.0.1:1234/v1/models")
        precondition(item(8888, "[::1]").endpoint == "http://[::1]:8888")
        precondition(item(11434, "192.168.1.10").probeURL == nil)
        precondition(item(11435, "*", "ollama").service == .ollama)
        precondition(item(443).endpoint == "https://127.0.0.1:443")
        precondition(item(5432).probeURL == nil)
        precondition(LocalService.ollama.interpret(Data(#"{"models":[{"name":"demo","size":1024}]}"#.utf8)).contains("demo"))
        precondition(LocalService.studio.interpret(Data(#"{"data":[{"id":"example"}]}"#.utf8)).contains("example"))
        precondition(LocalService.ollama.interpret(Data("<html>".utf8)).contains("未识别"))
        let control = item(5000, "*", "ControlCenter")
        precondition(control.kind == .system && control.serviceHint == nil && !control.isWebLike)
        precondition(item(3307, "127.0.0.1", "mysqld").database == "MySQL")
        precondition(item(11434, "*", "postgres").service == nil)
        var v4 = item(5432, "127.0.0.1", "postgres")
        v4.isLocalOnly = true
        var v6 = item(5432, "[::1]", "postgres")
        v6.isLocalOnly = true
        let merged = PortItem.grouped([v6, v4])
        precondition(merged.count == 1 && merged[0].addresses.count == 2 && merged[0].isLocalOnly)
        precondition(!PortItem.grouped([v4, item(5432)])[0].isLocalOnly)
        var restarted = v4
        restarted.birth = 5
        precondition(PortItem.grouped([v4, restarted]).count == 2)
        var timeline = ServiceTimeline()
        timeline.record(old: [], new: merged, readings: [:])
        precondition(timeline.events.isEmpty)
        timeline.record(old: merged, new: [v4], readings: [:])
        precondition(timeline.events.count == 1 && timeline.recent.isEmpty)
        timeline.record(old: [v4], new: [restarted], readings: [:])
        precondition(timeline.events.count == 3 && timeline.recent.contains(restarted.id))
        var dev = item(8000)
        dev.directory = "/example/dev/sub/src"
        precondition(dev.project(in: ["/example/dev","/example/dev/sub","/example/dev/sub/s"]) == "/example/dev/sub")
        precondition(dev.kind == .dev)
        dev.verifiedInterface = "OpenAI 兼容"
        precondition(dev.kind == .ai)
        print("Local service fixtures passed")
    }
}
