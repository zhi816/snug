// Chrome 远程桌面被控端的会话日志：每个控制端连上、断开各一句（libremoting_core 的 os_log，%s 原文，不打码），
// 系统日志按 ndjson 读（`log stream` / `log show --style ndjson`）。只认这两句的开头，别的行一律忽略。
// id 是「账号/chromoting_ftl_<uuid>」：每次连接一个新的 uuid，连上、断开同一个，靠它配对
import Foundation
import SnugCore

package enum ChromeRemoteDesktopLogEvent: Hashable, Sendable {
    case connected(String)
    case disconnected(String)
}

package struct ChromeRemoteDesktopLogRecord: Hashable, Sendable {
    package let date: Date
    package let event: ChromeRemoteDesktopLogEvent
    /// 打这条日志的进程号；读不到为 nil
    package let processID: pid_t?

    package init(date: Date, event: ChromeRemoteDesktopLogEvent, processID: pid_t?) {
        self.date = date
        self.event = event
        self.processID = processID
    }
}

package enum ChromeRemoteDesktopLog {
    static let connectedPrefix = "Client connected: "
    static let disconnectedPrefix = "Client disconnected: "
    /// 被控端程序里要找得到的两句（兼容自检核对）
    package static let phrases = [connectedPrefix, disconnectedPrefix]

    /// `log stream` / `log show` 的 --predicate：只要被控端主进程的这两句。远程协助（remote_assistance_host）也说同样的话，进程名不同，不收
    package static var predicate: String {
        "process == \"\(ChromeRemoteDesktopRemote.injectorProcess)\" AND ("
            + phrases.map { "eventMessage BEGINSWITH \"\($0)\"" }.joined(separator: " OR ") + ")"
    }

    /// 时间戳 → 时刻（log 的 ndjson 时间戳形如 2026-12-05 11:56:38.481000+0800）
    package static func date(_ stamp: String) -> Date? {
        ChromeRemoteDesktopLogParser().date(stamp)
    }

    /// 一行 ndjson → 记录（单独解析一行用；成批的走 ChromeRemoteDesktopLogLineBuffer，共用一个解析器）
    package static func parse(line: String) -> ChromeRemoteDesktopLogRecord? {
        ChromeRemoteDesktopLogParser().parse(line: line)
    }

    package static func classify(_ message: String) -> ChromeRemoteDesktopLogEvent? {
        func id(after prefix: String) -> String? {
            guard message.hasPrefix(prefix) else { return nil }
            let id = message.dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
            return id.isEmpty ? nil : id
        }
        if let id = id(after: connectedPrefix) { return .connected(id) }
        if let id = id(after: disconnectedPrefix) { return .disconnected(id) }
        return nil
    }
}

package struct ChromeRemoteDesktopLogParser {
    private let formatter: DateFormatter

    package init() {
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
    }

    func date(_ stamp: String) -> Date? {
        formatter.date(from: stamp)
    }

    /// 一行 ndjson → 记录；不是被控端主进程打的、认不出的、非 JSON 的都返回 nil
    package func parse(line: String) -> ChromeRemoteDesktopLogRecord? {
        guard line.hasPrefix("{"),
              let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let message = object["eventMessage"] as? String,
              let stamp = object["timestamp"] as? String,
              let path = object["processImagePath"] as? String,
              (path as NSString).lastPathComponent == ChromeRemoteDesktopRemote.injectorProcess,
              let event = ChromeRemoteDesktopLog.classify(message),
              let date = date(stamp) else { return nil }
        let processID = (object["processID"] as? Int).flatMap(pid_t.init(exactly:))
        return ChromeRemoteDesktopLogRecord(date: date, event: event, processID: processID)
    }
}

/// 把 log 子进程的输出切成行再解析：一行常被切在两块数据里，按字节攒到换行再解码（先解码会把切在中间的汉字解坏）
package struct ChromeRemoteDesktopLogLineBuffer {
    private var pending = Data()
    private let parser = ChromeRemoteDesktopLogParser()

    package init() {}

    package mutating func feed(_ data: Data) -> [ChromeRemoteDesktopLogRecord] {
        pending.append(data)
        var records: [ChromeRemoteDesktopLogRecord] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            if let r = parse(pending[pending.startIndex..<newline]) { records.append(r) }
            pending.removeSubrange(pending.startIndex...newline)
        }
        return records
    }

    /// 输出结束：最后一行可能没有换行
    package mutating func finish() -> [ChromeRemoteDesktopLogRecord] {
        defer { pending.removeAll() }
        return parse(pending).map { [$0] } ?? []
    }

    private func parse(_ line: Data) -> ChromeRemoteDesktopLogRecord? {
        parser.parse(line: String(decoding: line, as: UTF8.self))
    }
}
