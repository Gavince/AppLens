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
        print("Local service fixtures passed")
    }
}
