import XCTest
@testable import XHX2API

// MARK: - URLProtocol 桩

final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

// MARK: - 客户端测试

final class APIClientTests: XCTestCase {
    private var client: APIClient!

    override func setUp() {
        super.setUp()
        client = makeClient(apiKey: "test-key")
        StubURLProtocol.handler = nil
        StubURLProtocol.lastRequest = nil
    }

    override func tearDown() {
        StubURLProtocol.handler = nil
        StubURLProtocol.lastRequest = nil
        super.tearDown()
    }

    private func makeClient(apiKey: String) -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        return APIClient(baseURL: URL(string: "https://panel.example.com")!, apiKey: apiKey, session: session)
    }

    private func stub(_ code: Int = 200, body: Data) {
        StubURLProtocol.handler = { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            return (response, body)
        }
    }

    func testSendsBearerTokenAndCorrectPath() async throws {
        stub(body: try Fixture.data("overview"))
        _ = try await client.overview()

        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        XCTAssertEqual(request.url?.path, "/panel/api/overview")
        XCTAssertEqual(request.httpMethod, "GET")
    }

    func testQueryItemsAreAppended() async throws {
        stub(body: try Fixture.data("errors"))
        _ = try await client.errors(top: 20)
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        let comps = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(comps?.queryItems?.first(where: { $0.name == "top" })?.value, "20")
    }

    func testUnauthorizedMapsToUnauthorizedError() async throws {
        stub(401, body: Data("{\"error\":\"invalid_api_key\"}".utf8))
        do {
            _ = try await client.overview()
            XCTFail("应当抛错")
        } catch let error as APIError {
            XCTAssertEqual(error, .unauthorized)
        }
    }

    func testServerErrorMessageSurfaces() async throws {
        stub(400, body: Data("{\"error\":\"账号不存在: u_9\"}".utf8))
        do {
            _ = try await client.accountAction("u_9", "pause")
            XCTFail("应当抛错")
        } catch let error as APIError {
            guard case .http(let code, let msg) = error else {
                return XCTFail("应为 .http，实际 \(error)")
            }
            XCTAssertEqual(code, 400)
            XCTAssertEqual(msg, "账号不存在: u_9")
        }
    }

    func testDecodingFailureIsReported() async throws {
        stub(body: Data("{\"unexpected\":true}".utf8))
        do {
            _ = try await client.overview()
            XCTFail("应当抛错")
        } catch let error as APIError {
            guard case .decoding = error else { return XCTFail("应为 .decoding，实际 \(error)") }
        }
    }

    func testPostActionPathAndMethod() async throws {
        stub(body: Data("{\"ok\":true}".utf8))
        _ = try await client.accountAction("uid 1", "pause")
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        // URL.path 是解码后的；absoluteString 里才是 %20
        XCTAssertEqual(request.url?.path, "/panel/api/accounts/uid 1/pause")
        XCTAssertTrue(request.url?.absoluteString.contains("uid%201") ?? false)
    }

    func testCheckinUsesLongTimeout() async throws {
        stub(body: Data("{\"uid\":\"u_1\",\"nickname\":\"n\",\"status\":\"ok\",\"credits\":10,\"message\":\"已签到\"}".utf8))
        let outcome = try await client.checkin(uid: "u_1")
        XCTAssertEqual(outcome.status, "ok")
        XCTAssertTrue(outcome.isOK)

        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.timeoutInterval, 200)
        XCTAssertEqual(request.url?.path, "/panel/api/accounts/u_1/checkin")
    }

    func testBatchWinterTimeoutIsLong() async throws {
        stub(body: Data("{\"job\":\"winter\",\"started_at\":\"t\",\"ended_at\":\"t\",\"ok\":1,\"failed\":0,\"skipped\":0}".utf8))
        _ = try await client.batch(BatchAction.winterAll.rawValue, timeout: BatchAction.winterAll.timeout)
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.timeoutInterval, 1300)
        XCTAssertEqual(request.url?.path, "/panel/api/winter_all")
    }

    func testBindDeviceAllPath() async throws {
        stub(body: Data("{\"ok\":0,\"results\":[]}".utf8))
        _ = try await client.batch(BatchAction.bindDeviceAll.rawValue, timeout: 300)
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/panel/api/accounts/bind-device-all")
    }

    func testConfigUsesPlainDecoder() async throws {
        stub(body: try Fixture.data("config"))
        let envelope = try await client.config()
        let config = try XCTUnwrap(envelope.config.objectValue)
        // getPlain 不转 snake_case：配置键原样保留
        XCTAssertEqual(config["api_key"]?.stringValue, "k_test")
        XCTAssertNil(config["apiKey"])
    }

    func testSaveConfigPassesReplaceModeQuery() async throws {
        stub(body: Data("{\"ok\":true,\"restart_required\":[\"listen\"]}".utf8))
        let result = try await client.saveConfig(.object(["listen": .string("0.0.0.0:7867")]), replace: true)
        XCTAssertTrue(result.needsRestart)
        XCTAssertEqual(result.restartRequired, ["listen"])

        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        let comps = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(comps?.queryItems?.first(where: { $0.name == "mode" })?.value, "replace")
        XCTAssertEqual(request.url?.path, "/panel/api/config")
        XCTAssertEqual(request.httpMethod, "POST")
    }

    func testMissingApiKeyOmitsHeader() async throws {
        let anonymous = makeClient(apiKey: "")
        stub(body: try Fixture.data("overview"))
        _ = try await anonymous.overview()
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
    }

    func testQRPNGReturnsRawData() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        stub(body: png)
        let data = try await client.qrPNG(id: "sess 1")
        XCTAssertEqual(data, png)
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.path, "/panel/api/login/qr/png")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
    }
}
