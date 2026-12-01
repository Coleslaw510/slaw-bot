// Standalone checks for the talker client. They need only Foundation, so they
// run on Linux with `swiftc Sources/Networking/TalkerClient.swift
// tests/swift/TalkerClientTests.swift`. iOS builds compile the client through
// GitHub Actions; this file is not part of the app target.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class FakeTransport: TalkerTransporting, @unchecked Sendable {
    var response: (Int, Data) = (200, Data())
    var failure: Error?
    private(set) var lastRequest: URLRequest?

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lastRequest = request
        if let failure { throw failure }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "http://talker")!,
            statusCode: self.response.0,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (self.response.1, response)
    }
}

var failures = 0

func check(_ name: String, _ condition: Bool) {
    if condition {
        print("ok   \(name)")
    } else {
        print("FAIL \(name)")
        failures += 1
    }
}

func makeClient(_ transport: FakeTransport) -> TalkerClient {
    TalkerClient(baseURL: URL(string: "http://100.123.198.55:8010")!, transport: transport)
}

func testEndpointDerivation() {
    check(
        "derives talker on port 8010",
        TalkerEndpoint.url(from: URL(string: "http://100.123.198.55:3000"))?.absoluteString
            == "http://100.123.198.55:8010"
    )
    check(
        "keeps the scheme",
        TalkerEndpoint.url(from: URL(string: "https://box.tailnet.ts.net:3000"))?.scheme == "https"
    )
    check(
        "replaces an existing port",
        TalkerEndpoint.url(from: URL(string: "http://host:1234/api"))?.port == 8010
    )
    check("nil base gives nil", TalkerEndpoint.url(from: nil) == nil)
}

func testRequestEncoding() async {
    let transport = FakeTransport()
    transport.response = (200, Data(#"{"reply":"Hi."}"#.utf8))
    _ = try? await makeClient(transport).chat("hello there")

    let request = transport.lastRequest
    check("POST used", request?.httpMethod == "POST")
    check("chat path used", request?.url?.path == "/chat")
    check("json content type", request?.value(forHTTPHeaderField: "Content-Type") == "application/json")
    check("no bearer token sent", request?.value(forHTTPHeaderField: "Authorization") == nil)

    let body = request?.httpBody ?? Data()
    let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
    check("message field encoded", object?["message"] as? String == "hello there")
}

func testResponseDecoding() async {
    let transport = FakeTransport()
    transport.response = (
        200,
        Data(
            #"{"reply":"Done.","task_started":true,"conversation_id":"abc123","task_id":7}"#.utf8
        )
    )
    let reply = try? await makeClient(transport).chat("do work")
    check("reply decoded", reply?.reply == "Done.")
    check("task_started decoded", reply?.taskStarted == true)
    check("conversation id decoded", reply?.conversationId == "abc123")
    check("task id decoded", reply?.taskId == 7)

    let minimal = FakeTransport()
    minimal.response = (200, Data(#"{"reply":"Sure."}"#.utf8))
    let simple = try? await makeClient(minimal).chat("hi")
    check("missing task fields default", simple?.taskStarted == false)
    check("missing task id is nil", simple?.taskId == nil)
    check("missing conversation id is empty", simple?.conversationId == "")

    let nulls = FakeTransport()
    nulls.response = (
        200,
        Data(#"{"reply":"Ok.","task_started":false,"conversation_id":"","task_id":null,"memory":{}}"#.utf8)
    )
    let tolerant = try? await makeClient(nulls).chat("hi")
    check("null task id tolerated", tolerant?.taskId == nil)
    check("extra memory field tolerated", tolerant?.reply == "Ok.")

    let stringId = FakeTransport()
    stringId.response = (200, Data(#"{"reply":"Ok.","task_id":"42"}"#.utf8))
    let parsed = try? await makeClient(stringId).chat("hi")
    check("string task id tolerated", parsed?.taskId == 42)
}

func testErrorHandling() async {
    let server = FakeTransport()
    server.response = (500, Data(#"{"detail":"talker exploded"}"#.utf8))
    do {
        _ = try await makeClient(server).chat("hi")
        check("server error thrown", false)
    } catch let error as TalkerError {
        check("server error surfaced", error == .server(status: 500, message: "talker exploded"))
        check("server error is readable", (error.errorDescription ?? "").contains("exploded"))
    } catch {
        check("server error typed", false)
    }

    let offline = FakeTransport()
    offline.failure = URLError(.cannotConnectToHost)
    do {
        _ = try await makeClient(offline).chat("hi")
        check("transport error thrown", false)
    } catch let error as TalkerError {
        check("transport error mapped", error.localizedDescription.contains("Tailscale"))
    } catch {
        check("transport error typed", false)
    }

    let garbage = FakeTransport()
    garbage.response = (200, Data("not json".utf8))
    do {
        _ = try await makeClient(garbage).chat("hi")
        check("decode error thrown", false)
    } catch let error as TalkerError {
        if case .decoding = error {
            check("decode error mapped", true)
        } else {
            check("decode error mapped", false)
        }
    } catch {
        check("decode error typed", false)
    }
}

@main
struct TestRunner {
    static func main() async {
        testEndpointDerivation()
        await testRequestEncoding()
        await testResponseDecoding()
        await testErrorHandling()
        if failures > 0 {
            print("\n\(failures) check(s) failed")
            exit(1)
        }
        print("\nall talker client checks passed")
    }
}
