import XCTest
@testable import XHX2API

final class FormatterTests: XCTestCase {
    func testTrimFractionKeepsThreeDigits() {
        XCTAssertEqual(
            Fmt.trimFraction("2026-12-18T03:12:12.930859243+08:00"),
            "2026-12-18T03:12:12.930+08:00"
        )
        XCTAssertEqual(Fmt.trimFraction("2026-12-18T03:12:12+08:00"), "2026-12-18T03:12:12+08:00")
    }

    func testParseHandlesNanosecondsAndSpaceFormat() throws {
        let iso = try XCTUnwrap(Fmt.parse("2026-12-18T03:12:12.930859243+08:00"))
        XCTAssertEqual(iso.timeIntervalSince1970, 1797534732.93, accuracy: 0.01)
        XCTAssertNotNil(Fmt.parse("2026-12-18 10:00:00"))
        XCTAssertNotNil(Fmt.parse("2026-12-18"))
        XCTAssertNil(Fmt.parse(""))
        XCTAssertNil(Fmt.parse(nil))
    }

    func testTokenAndCreditFormatting() {
        XCTAssertEqual(Fmt.tokens(0), "0")
        XCTAssertEqual(Fmt.tokens(1500), "1.5k")
        XCTAssertEqual(Fmt.tokens(1_234_567), "1.23M")
        XCTAssertEqual(Fmt.compact(999), "999")
        XCTAssertEqual(Fmt.compact(1500), "1.5k")
        XCTAssertEqual(Fmt.rate(97.5), "97.5%")
        XCTAssertEqual(Fmt.rate(nil), "—")
        XCTAssertEqual(Fmt.latency(900), "900ms")
        XCTAssertEqual(Fmt.latency(1500), "1.5s")
    }

    func testUptimeFormatting() {
        XCTAssertEqual(Fmt.uptime(45), "0 分")
        XCTAssertEqual(Fmt.uptime(3600), "1 小时 0 分")
        XCTAssertEqual(Fmt.uptime(90_000), "1 天 1 小时")
        XCTAssertEqual(Fmt.uptime(nil), "—")
    }

    func testCountdownAndExpiry() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(Fmt.countdown(unix: 1_000_000 + 125, now: now), "2 分 5 秒")
        XCTAssertEqual(Fmt.countdown(unix: 1_000_000 + 45, now: now), "45 秒")
        XCTAssertNil(Fmt.countdown(unix: 0, now: now))
        XCTAssertNil(Fmt.countdown(unix: 999_000, now: now))
        XCTAssertEqual(Fmt.expiryDays(Int64(1_000_000 + 3 * 86_400), now: now), 3)
        XCTAssertNil(Fmt.expiryDays(0, now: now))
    }

    func testAccountStatePriority() {
        let account = makeAccount(disabled: true)
        XCTAssertEqual(Fmt.accountState(account), "已禁用")

        let paused = makeAccount(paused: true)
        XCTAssertEqual(Fmt.accountState(paused), "已暂停")

        let cooling = makeAccount(cooldownUntil: Int64(Date().timeIntervalSince1970) + 3600)
        XCTAssertTrue(Fmt.accountState(cooling).hasPrefix("冷却中"))

        let healthy = makeAccount()
        XCTAssertEqual(Fmt.accountState(healthy), "可用")
    }

    func testAccountDisplayNameFallbacks() {
        XCTAssertEqual(makeAccount(nickname: "阿浣").displayName, "阿浣")
        XCTAssertEqual(makeAccount(nickname: "", phone: "13800000000").displayName, "13800000000")
        XCTAssertEqual(makeAccount(nickname: "", phone: nil).displayName, "u_12345678")
    }

    func testFilterMatches() {
        let now = Date()
        XCTAssertTrue(AccountFilter.all.matches(makeAccount(), now: now))
        XCTAssertFalse(AccountFilter.healthy.matches(makeAccount(disabled: true), now: now))
        XCTAssertTrue(AccountFilter.disabled.matches(makeAccount(disabled: true), now: now))
        XCTAssertTrue(AccountFilter.unbound.matches(makeAccount(deviceBound: "unbound"), now: now))
        XCTAssertFalse(AccountFilter.unbound.matches(makeAccount(deviceBound: "bound"), now: now))
        let cooling = makeAccount(cooldownUntil: Int64(now.timeIntervalSince1970) + 600)
        XCTAssertTrue(AccountFilter.cooling.matches(cooling, now: now))
    }

    // MARK: 构造

    private func makeAccount(
        uid: String = "u_12345678",
        nickname: String = "小号",
        disabled: Bool = false,
        paused: Bool = false,
        cooldownUntil: Int64 = 0,
        deviceBound: String? = "bound",
        phone: String? = nil
    ) -> Account {
        Account(
            uid: uid,
            nickname: nickname,
            disabled: disabled,
            paused: paused,
            cooldownUntil: cooldownUntil,
            cooldownKind: nil,
            cooldownNote: nil,
            breakerUntil: 0,
            degradeUntil: 0,
            failCount: 0,
            inFlight: 0,
            credits: 100,
            creditAt: nil,
            checkedIn: "",
            lastError: nil,
            lastUsed: 0,
            lastSuccess: 0,
            total: 0,
            success: 0,
            fail: 0,
            avgLatencyMs: 0,
            dailyRequests: nil,
            dailyTokens: nil,
            sessionDead: 0,
            weight: 1,
            expiresAt: 0,
            importedAt: nil,
            hasRefresh: true,
            deviceBound: deviceBound,
            hasPassword: false,
            hasPhone: phone != nil,
            phone: phone,
            paid: false,
            paidUntil: nil,
            autoDisabled: nil,
            realm: nil
        )
    }
}
