import Foundation
import CryptoKit

final class MockService: URLProtocol {
    static var digest = ""
    static var calls = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        precondition(url.host == "127.0.0.1")
        let body: String
        if url.path == "/api/ps" {
            precondition(request.httpMethod == "GET")
            body = #"{"models":[{"name":"test:latest","digest":"\#(Self.digest)","size":4000000000,"size_vram":3000000000,"context_length":4096}]}"#
        } else if url.path == "/api/tags" {
            body = #"{"models":[{"name":"test:latest","digest":"\#(Self.digest)"}]}"#
        } else {
            precondition(url.path == "/api/generate" && request.httpMethod == "POST")
            Self.calls += 1
            body = #"{"done":true,"eval_count":100,"eval_duration":2000000000}"#
        }
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url:url,statusCode:200,httpVersion:nil,headerFields:nil)!, cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self, didLoad: Data(body.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
}

@main struct ModelToolsTests {
    static func main() async throws {
        let scenario = DownloadScenario()
        precondition(abs(scenario.plan!.weights * InferencePlan.gib - 4.6e9) < 1)
        scenario.amount = "nan"
        precondition(scenario.plan == nil && InferenceSpeed.rate(10,0) == nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manifest = root.appendingPathComponent("manifests/registry.ollama.ai/library/test/latest")
        let sha = String(repeating:"a",count:64)
        let blob = root.appendingPathComponent("blobs/sha256-" + sha)
        for file in [manifest,blob] { try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true) }
        defer { try? FileManager.default.removeItem(at:root) }
        let raw = Data(#"{"layers":[{"mediaType":"application/vnd.ollama.image.model","digest":"sha256:\#(sha)"}]}"#.utf8)
        try raw.write(to:manifest)
        try Data("GGUF".utf8).write(to:blob)
        let item = LocalModelItem(displayName:"test",provider:.ollama,url:manifest,size:4,modified:nil,ollamaTag:"test:latest")
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockService.self]
        do { _ = try await ModelBenchmark.run(item,configuration:config); fatalError() } catch is ModelBenchmark.Failure {}
        precondition(MockService.calls == 0)
        MockService.digest = SHA256.hash(data:raw).map { String(format:"%02x",$0) }.joined()
        let snapshot = try await ModelRuntime.read(configuration:config)
        var scanned = item
        scanned.manifestDigest = "different"
        precondition(snapshot.match(scanned) == nil && MockService.calls == 0)
        scanned.manifestDigest = MockService.digest
        precondition(snapshot.match(scanned)?.context_length == 4096)
        precondition(snapshot.total == humanSize(4000000000))
        let result = try await ModelBenchmark.run(item,configuration:config)
        precondition(result.speed == 50 && MockService.calls == 1)
        print("Model tools tests passed")
    }
}
