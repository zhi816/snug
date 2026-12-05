import Foundation
import RemoteChromeRemoteDesktop
import Testing

@Suite("Chrome 远程桌面的会话日志：认「Client connected / disconnected」两句")
struct ChromeRemoteDesktopLogTests {
    static let host = "/Library/PrivilegedHelperTools/ChromeRemoteDesktopHost.app/Contents/MacOS/remoting_me2me_host"

    static func line(_ message: String, at stamp: String = "2026-12-05 11:56:38.481000+0800", pid: Int = 5932, path: String = host) -> String {
        let object: [String: Any] = ["timestamp": stamp, "processID": pid, "processImagePath": path, "eventMessage": message]
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    static func fixture() throws -> Data {
        let url = try #require(Bundle.module.url(forResource: "host-157-sessions", withExtension: "ndjson", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    @Test("真机日志（157.0.8103，12-03 至 12-05）：五次连入五次断开，按时间成对，别的行一概不认")
    func fixture() throws {
        var buffer = ChromeRemoteDesktopLogLineBuffer()
        let records = buffer.feed(try Self.fixture()) + buffer.finish()
        #expect(records.count == 10)
        #expect(records.allSatisfy { $0.processID == 5932 })
        for pair in stride(from: 0, to: records.count, by: 2) {
            guard case .connected(let a) = records[pair].event, case .disconnected(let b) = records[pair + 1].event else {
                Issue.record("第 \(pair) 条起不是一连一断：\(records[pair].event)、\(records[pair + 1].event)")
                continue
            }
            #expect(a == b)
            #expect(a.hasPrefix("user@example.com/chromoting_ftl_"))
        }
        #expect(records.first?.date == ChromeRemoteDesktopLog.date("2026-12-03 21:38:13.604277+0800"))
    }

    @Test("只认两句开头：id 为空、只是提到 client 的、别的措辞都不算")
    func classify() {
        #expect(ChromeRemoteDesktopLog.classify("Client connected: a@b.c/chromoting_ftl_1") == .connected("a@b.c/chromoting_ftl_1"))
        #expect(ChromeRemoteDesktopLog.classify("Client disconnected: a@b.c/chromoting_ftl_1") == .disconnected("a@b.c/chromoting_ftl_1"))
        #expect(ChromeRemoteDesktopLog.classify("Client connected: ") == nil)
        #expect(ChromeRemoteDesktopLog.classify("Channel IP for client: a@b.c/chromoting_ftl_1 ip='unknown'") == nil)
        #expect(ChromeRemoteDesktopLog.classify("No connected remote desktop client was found.") == nil)
    }

    @Test("不是被控端主进程打的不认：远程协助（RemoteAssistanceHost）、别的程序转述同一句都不算")
    func otherProcess() {
        let assist = "/Library/PrivilegedHelperTools/ChromeRemoteDesktopHost.app/Contents/MacOS/RemoteAssistanceHost.app/Contents/MacOS/remote_assistance_host"
        #expect(ChromeRemoteDesktopLog.parse(line: Self.line("Client connected: x/chromoting_ftl_1", path: assist)) == nil)
        #expect(ChromeRemoteDesktopLog.parse(line: Self.line("Client connected: x/chromoting_ftl_1", path: "/usr/bin/grep")) == nil)
        #expect(ChromeRemoteDesktopLog.parse(line: Self.line("Client connected: x/chromoting_ftl_1")) != nil)
    }

    @Test("非 JSON、缺时间戳的行（log 的提示、收尾那行）跳过")
    func junk() {
        #expect(ChromeRemoteDesktopLog.parse(line: "Filtering the log data using \"process == …\"") == nil)
        #expect(ChromeRemoteDesktopLog.parse(line: "{\"count\":10,\"finished\":1}") == nil)
    }

    @Test("一行切在两块数据里、切在汉字中间也照样拼回来；最后一行没换行靠 finish 收")
    func split() {
        let text = Self.line("Client connected: 张三/chromoting_ftl_1") + "\n" + Self.line("Client disconnected: 张三/chromoting_ftl_1", at: "2026-12-05 11:58:18.801000+0800")
        let bytes = Data(text.utf8)
        let cut = bytes.firstIndex(of: Array("张".utf8)[0])! + 1
        var buffer = ChromeRemoteDesktopLogLineBuffer()
        #expect(buffer.feed(bytes[..<cut]).isEmpty)
        #expect(buffer.feed(bytes[cut...]).map(\.event) == [.connected("张三/chromoting_ftl_1")])
        #expect(buffer.finish().map(\.event) == [.disconnected("张三/chromoting_ftl_1")])
    }
}

@Suite("Chrome 远程桌面此刻连着谁：回看加实时，只认当前被控端进程")
struct ChromeRemoteDesktopClientsTests {
    typealias Record = ChromeRemoteDesktopLogRecord

    static func at(_ seconds: TimeInterval, _ event: ChromeRemoteDesktopLogEvent, pid: pid_t? = 5932) -> Record {
        Record(date: Date(timeIntervalSince1970: 1_800_000_000 + seconds), event: event, processID: pid)
    }

    @Test("真机日志回看到底：最后一次已断开，此刻没人")
    func fixture() throws {
        var buffer = ChromeRemoteDesktopLogLineBuffer()
        let history = buffer.feed(try ChromeRemoteDesktopLogTests.fixture()) + buffer.finish()
        #expect(ChromeRemoteDesktopClients.resumed(history: history, live: [], process: 5932).count == 0)
        #expect(ChromeRemoteDesktopClients.resumed(history: Array(history.dropLast()), live: [], process: 5932).count == 1)
    }

    @Test("回看和实时重叠的那段不重复算：实时先收到断开、回看里又有连入，以时间为准")
    func overlap() {
        let connect = Self.at(1, .connected("a")), leave = Self.at(9, .disconnected("a"))
        #expect(ChromeRemoteDesktopClients.resumed(history: [connect], live: [connect, leave], process: 5932).count == 0)
        #expect(ChromeRemoteDesktopClients.resumed(history: [connect, leave], live: [leave], process: 5932).count == 0)
        #expect(ChromeRemoteDesktopClients.resumed(history: [connect], live: [], process: 5932).count == 1)
    }

    @Test("两台同时连着，走一台还剩一台；断开没记过的连入不出错")
    func several() {
        var clients = ChromeRemoteDesktopClients(process: 5932)
        clients.apply(Self.at(1, .connected("a")))
        clients.apply(Self.at(2, .connected("b")))
        clients.apply(Self.at(3, .disconnected("a")))
        #expect(clients.count == 1)
        clients.apply(Self.at(4, .disconnected("zzz")))
        #expect(clients.count == 1)
        clients.apply(Self.at(5, .connected("b")))
        #expect(clients.count == 1)
    }

    @Test("上一个被控端进程的连入不算：它崩溃、重启时不会补记断开")
    func otherProcess() {
        var clients = ChromeRemoteDesktopClients(process: 7000)
        clients.apply(Self.at(1, .connected("a"), pid: 5932))
        clients.apply(Self.at(2, .connected("b"), pid: nil))
        #expect(clients.count == 0)
        clients.apply(Self.at(3, .connected("c"), pid: 7000))
        #expect(clients.count == 1)
        #expect(ChromeRemoteDesktopClients.resumed(history: [Self.at(1, .connected("a"))], live: [], process: nil).count == 0)
    }

    @Test("信号快照只写个数，不写账号")
    func evidence() {
        #expect(ChromeRemoteDesktopRemote.observation(clients: 2).evidence == "控制端=2")
        #expect(ChromeRemoteDesktopRemote.observation(clients: 2).present)
        #expect(!ChromeRemoteDesktopRemote.observation(clients: 0).present)
        #expect(ChromeRemoteDesktopRemote.observation(clients: nil).evidence == "控制端=不知道")
        #expect(!ChromeRemoteDesktopRemote.observation(clients: nil).present)
    }
}
