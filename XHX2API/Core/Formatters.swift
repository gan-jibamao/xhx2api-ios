import Foundation

/// 展示层格式化：所有「给人看的字符串」都从这里出，便于单测。
enum Fmt {
    // MARK: 数字

    static func credits(_ value: Int64?) -> String {
        guard let value else { return "—" }
        if abs(value) >= 10_000 {
            return String(format: "%.1fk", Double(value) / 1000)
        }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func compact(_ value: Int64?) -> String {
        guard let value else { return "—" }
        switch value {
        case 1_000_000...: return String(format: "%.1fM", Double(value) / 1_000_000)
        case 1_000...: return String(format: "%.1fk", Double(value) / 1000)
        default: return "\(value)"
        }
    }

    static func tokens(_ value: Int64?) -> String {
        guard let value else { return "—" }
        if value == 0 { return "0" }
        if value >= 1_000_000 { return String(format: "%.2fM", Double(value) / 1_000_000) }
        if value >= 1_000 { return String(format: "%.1fk", Double(value) / 1000) }
        return "\(value)"
    }

    /// 后端已经是 0–100 的百分数（如 cache_hit_rate = 97.5）。
    static func rate(_ value: Double?, digits: Int = 1) -> String {
        guard let value else { return "—" }
        return String(format: "%.\(digits)f%%", value)
    }

    static func latency(_ ms: Int64?) -> String {
        guard let ms else { return "—" }
        if ms >= 1000 { return String(format: "%.1fs", Double(ms) / 1000) }
        return "\(ms)ms"
    }

    static func rpm(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f", value)
    }

    // MARK: 时间

    /// 后端时间可能是 RFC3339（带纳秒/时区）或 "2006-01-02 15:04:05"。
    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        // 后端时间戳带 9 位纳秒（2026-12-18T03:12:12.930859243+08:00），
        // ISO8601DateFormatter 只认 3 位小数——先截断，否则解析失败。
        let normalized = trimFraction(raw)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: normalized) { return d }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: normalized) { return d }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        for pattern in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            df.dateFormat = pattern
            if let d = df.date(from: normalized) { return d }
        }
        return nil
    }

    /// 把小数秒截到 3 位：`.930859243` → `.930`。
    static func trimFraction(_ raw: String) -> String {
        raw.replacingOccurrences(
            of: #"\.(\d{3})\d+"#,
            with: ".$1",
            options: .regularExpression
        )
    }

    /// 相对时间：刚刚 / 3 分钟前 / 2 小时前 / 昨天 / 10-21
    static func ago(_ raw: String?, now: Date = Date()) -> String {
        guard let date = parse(raw) else { return "—" }
        return ago(date: date, now: now)
    }

    static func ago(date: Date, now: Date = Date()) -> String {
        let delta = now.timeIntervalSince(date)
        if delta < 0 { return "刚刚" }
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta / 60)) 分钟前" }
        if delta < 86_400 { return "\(Int(delta / 3600)) 小时前" }
        if delta < 172_800 { return "昨天" }
        let df = DateFormatter()
        df.dateFormat = "MM-dd"
        return df.string(from: date)
    }

    /// unix 秒 → 相对时间。0 表示「无」→ 返回「—」。
    static func ago(unix: Int64, now: Date = Date()) -> String {
        guard unix > 0 else { return "—" }
        return ago(date: Date(timeIntervalSince1970: TimeInterval(unix)), now: now)
    }

    /// 倒计时：45 秒 / 4 分 32 秒 / 2 小时 5 分
    static func countdown(until date: Date, now: Date = Date()) -> String? {
        let delta = date.timeIntervalSince(now)
        guard delta > 0 else { return nil }
        if delta < 60 { return "\(Int(delta)) 秒" }
        if delta < 3600 { return "\(Int(delta / 60)) 分 \(Int(delta.truncatingRemainder(dividingBy: 60))) 秒" }
        if delta < 86_400 { return "\(Int(delta / 3600)) 小时 \(Int((delta.truncatingRemainder(dividingBy: 3600)) / 60)) 分" }
        return "\(Int(delta / 86_400)) 天 \(Int((delta.truncatingRemainder(dividingBy: 86_400)) / 3600)) 小时"
    }

    static func countdown(unix: Int64, now: Date = Date()) -> String? {
        guard unix > 0 else { return nil }
        return countdown(until: Date(timeIntervalSince1970: TimeInterval(unix)), now: now)
    }

    static func countdown(until raw: String?, now: Date = Date()) -> String? {
        guard let date = parse(raw) else { return nil }
        return countdown(until: date, now: now)
    }

    static func clock(_ raw: String?) -> String {
        guard let date = parse(raw) else { return "—" }
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: date)
    }

    static func datetime(_ raw: String?) -> String {
        guard let date = parse(raw) else { return raw ?? "—" }
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm"
        return df.string(from: date)
    }

    static func day(_ raw: String?) -> String {
        guard let date = parse(raw) else { return raw ?? "—" }
        let df = DateFormatter()
        df.dateFormat = "MM-dd"
        return df.string(from: date)
    }

    static func date(unix: Int64) -> String {
        guard unix > 0 else { return "—" }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df.string(from: Date(timeIntervalSince1970: TimeInterval(unix)))
    }

    static func uptime(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "—" }
        let d = seconds / 86_400
        let h = (seconds % 86_400) / 3600
        let m = (seconds % 3600) / 60
        if d > 0 { return "\(d) 天 \(h) 小时" }
        if h > 0 { return "\(h) 小时 \(m) 分" }
        return "\(m) 分"
    }

    // MARK: 状态

    static func accountState(_ account: Account, now: Date = Date()) -> String {
        if account.disabled { return "已禁用" }
        if account.paused { return "已暂停" }
        if account.cooldownUntil > 0, let left = countdown(unix: account.cooldownUntil, now: now) {
            return "冷却中 · \(left)后恢复"
        }
        if account.sessionDead > 0 { return "登录态失效" }
        return "可用"
    }

    /// 剩余 token 天数（expires_at 是 unix 秒）。
    static func expiryDays(_ expiresAt: Int64, now: Date = Date()) -> Int? {
        guard expiresAt > 0 else { return nil }
        let delta = TimeInterval(expiresAt) - now.timeIntervalSince1970
        return Int(delta / 86_400)
    }
}
