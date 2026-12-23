import XCTest
@testable import XHX2API

// MARK: - 夹具加载

private final class BundleToken {}

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let bundle = Bundle(for: BundleToken.self)
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            throw XCTSkip("缺少夹具 \(name).json")
        }
        return try Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, from name: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data(name))
    }
}

// MARK: - 模型解码

final class ModelDecodingTests: XCTestCase {
    func testOverviewDecodesAccountsAndCounts() throws {
        let overview = try Fixture.decode(OverviewResponse.self, from: "overview")
        XCTAssertEqual(overview.counts.total, 2)
        XCTAssertEqual(overview.counts.available, 1)
        XCTAssertEqual(overview.counts.inFlight, 0)
        XCTAssertEqual(overview.accountList.count, 1)

        let account = try XCTUnwrap(overview.accountList.first)
        XCTAssertEqual(account.uid, "u_1")
        XCTAssertEqual(account.credits, 1234)
        XCTAssertEqual(account.deviceBound, "bound")
        XCTAssertTrue(account.hasRefresh)
        XCTAssertEqual(account.phone, "138****0000")
        XCTAssertEqual(account.dailyTokens, 1234)
        XCTAssertEqual(account.displayName, "小号一号")
    }

    func testOverviewSchedulerDecodes() throws {
        let overview = try Fixture.decode(OverviewResponse.self, from: "overview")
        let scheduler = try XCTUnwrap(overview.scheduler)
        XCTAssertEqual(scheduler.resultList.count, 1)
        let job = try XCTUnwrap(scheduler.resultList.first)
        XCTAssertEqual(job.job, "checkin")
        XCTAssertEqual(job.ok, 2)
        XCTAssertEqual(job.failed, 0)
    }

    func testModelsDecodeDefaultFlagAndOrphans() throws {
        let response = try Fixture.decode(ModelsResponse.self, from: "models")
        XCTAssertEqual(response.count, 2)
        XCTAssertEqual(response.defaultModel, "raccoon-090dd3")
        XCTAssertEqual(response.modelList.count, 2)

        let first = try XCTUnwrap(response.modelList.first)
        XCTAssertTrue(first.isDefault, "JSON 的 default 键应解到 isDefault")
        XCTAssertEqual(first.credits, "x1")
        XCTAssertEqual(first.aliases, ["gpt-4o", "claude-sonnet-4-20250514"])

        let second = try XCTUnwrap(response.modelList.last)
        XCTAssertFalse(second.isDefault)
        XCTAssertTrue(second.vision)
        XCTAssertTrue(second.unlisted)
        XCTAssertEqual(second.billingStatus, "limited_free")
        XCTAssertEqual(second.baseCredits, "x2")

        XCTAssertEqual(response.orphanList.first?.alias, "gpt-5")
        XCTAssertEqual(response.imageList, ["raccoon-image-gen"])
    }

    func testUsageSnapshotDecodes() throws {
        let snapshot = try Fixture.decode(UsageSnapshot.self, from: "usage")
        XCTAssertEqual(snapshot.lifetime.requests, 10)
        XCTAssertEqual(snapshot.lifetime.totalTokens, 150)
        XCTAssertEqual(snapshot.accountList.count, 1)
        XCTAssertEqual(snapshot.modelList.first?.model, "raccoon-090dd3")
        XCTAssertEqual(snapshot.dayList.first?.date, "2026-12-18")
        XCTAssertEqual(snapshot.recentList.count, 1)

        let event = try XCTUnwrap(snapshot.recentList.first)
        XCTAssertEqual(event.proto, "chat")
        XCTAssertEqual(event.totalTokens, 15)
    }

    func testErrorSnapshotDecodes() throws {
        let snapshot = try Fixture.decode(ErrorSnapshot.self, from: "errors")
        XCTAssertEqual(snapshot.totalFailures, 3)
        XCTAssertEqual(snapshot.distinct, 1)
        XCTAssertEqual(snapshot.byKind?["upstream_rate"], 3)
        XCTAssertEqual(snapshot.byStatus?["429"], 3)
        XCTAssertEqual(snapshot.kindList.first?.key, "upstream_rate")

        let bucket = try XCTUnwrap(snapshot.bucketList.first)
        XCTAssertEqual(bucket.kind, "upstream_rate")
        XCTAssertEqual(bucket.count, 3)
        XCTAssertEqual(bucket.models?.first?.model, "raccoon-090dd3")
        XCTAssertEqual(bucket.lastRequestId, "ev_1")
    }

    func testRequestsResponseDecodes() throws {
        let response = try Fixture.decode(RequestsResponse.self, from: "requests")
        let metrics = try XCTUnwrap(response.metrics)
        XCTAssertEqual(metrics.total, 10)
        XCTAssertEqual(metrics.failure, 1)
        XCTAssertEqual(metrics.cacheHitRate, 20.0)
        XCTAssertEqual(metrics.byStatus?["200"], 9)
        XCTAssertEqual(metrics.successRate ?? 0, 90.0, accuracy: 0.001)

        let event = try XCTUnwrap(response.eventList.first)
        XCTAssertEqual(event.proto, "chat")
        XCTAssertEqual(event.method, "POST")
        XCTAssertEqual(event.status, 200)
        XCTAssertEqual(event.clientIp, "1.2.3.4")
        XCTAssertEqual(event.egressIp, "5.6.7.8")
    }

    func testConfigPlainDecodePreservesSnakeKeys() throws {
        // config 用 plain decoder：键名必须原样保留，不能被转成 camelCase
        let data = try Fixture.data("config")
        let envelope = try JSONDecoder().decode(ConfigEnvelope.self, from: data)
        XCTAssertEqual(envelope.path, "./config.json")
        let config = try XCTUnwrap(envelope.config.objectValue)
        XCTAssertEqual(config["api_key"]?.stringValue, "k_test")
        XCTAssertEqual(config["default_model"]?.stringValue, "raccoon-090dd3")
        XCTAssertEqual(config["pool"]?.objectValue?["max_in_flight"]?.intValue, 10)
        XCTAssertEqual(config["models"]?.objectValue?["redirect"]?.objectValue?["gpt-4o"]?.stringValue, "raccoon-090dd3")
    }

    func testJSONValueKeysIgnoreSnakeStrategy() throws {
        // 实测：JSONValue 走 singleValueContainer 的字典解码，不受 keyDecodingStrategy 影响。
        // 也就是说 config 用共享 decoder 也不会把 api_key 转成 apiKey（实测 CI 第 1 轮）
        let data = try Fixture.data("config")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let envelope = try decoder.decode(ConfigEnvelope.self, from: data)
        let config = try XCTUnwrap(envelope.config.objectValue)
        XCTAssertEqual(config["api_key"]?.stringValue, "k_test")
        XCTAssertNil(config["apiKey"])
    }

    func testPointsDecodes() throws {
        let response = try Fixture.decode(PointsResponse.self, from: "points")
        XCTAssertEqual(response.rows.count, 2)

        let row = try XCTUnwrap(response.rows.first)
        let audit = try XCTUnwrap(row.audit)
        XCTAssertEqual(audit.remain, 1234)
        XCTAssertEqual(audit.dailyClaim?.status, "claimed")
        XCTAssertEqual(audit.spent7D, 120)
        XCTAssertEqual(audit.daysLeft, 72.2, accuracy: 0.001)
        XCTAssertEqual(audit.tasks?.newUserList.first?.key, "register_pack")
        XCTAssertEqual(audit.tasks?.invite?.inviteCode, "ABC123")
        XCTAssertEqual(audit.sourceList.first?.key, "daily")

        let failed = try XCTUnwrap(response.rows.last)
        XCTAssertNil(failed.audit)
        XCTAssertEqual(failed.error, "上游超时")
    }
}
