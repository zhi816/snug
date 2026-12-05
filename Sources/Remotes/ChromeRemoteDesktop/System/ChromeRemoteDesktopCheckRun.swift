// --check-remote chromeremotedesktop [小时]：Chrome 远程桌面兼容自检（snug dev remote-check chromeremotedesktop 调）。收集事实交给 ChromeRemoteDesktopCheck 判定、打出报告，
// 并把原始材料写进 ~/Library/Logs/Snug-chromeremotedesktop-check/（每次覆盖，见 RemoteCheckTools）：这段时间被控端的会话日志和 Snug 的日志、
// 被控端程序里找没找到 Snug 认的两句、此刻的主进程、此刻的屏。只读：不碰被控端、不碰屏幕。
// 会话日志里的 id 带着控制端的 Google 账号，写进取证材料前换成「账号」二字：材料常被贴进 issue
import AppKit
import RemoteChromeRemoteDesktop
import SnugCore
import SnugSystem

@MainActor
package enum ChromeRemoteDesktopCheckRun {
    package static func run(hours: Int) -> Int32 {
        let now = Date()
        let since = now.addingTimeInterval(-TimeInterval(hours) * 3600)
        var files: [String: String] = [:]

        let installed = ChromeRemoteDesktopHost.installed()
        let sought = ChromeRemoteDesktopLog.phrases
        let scan = installed.map { RemoteCheckTools.scanBundle($0.url, for: sought.reduce(into: [:]) { $0[$1] = Data($1.utf8) }) }
        let pid = ChromeRemoteDesktopHost.pid()
        files["host-program.txt"] = ([installed.map { "被控端：\($0.url.path)（\($0.version ?? "版本未知")）" } ?? "被控端：没装"]
            + sought.map { "「\($0)」：\(scan?.hits[$0]?.joined(separator: "、") ?? "没找到")" }
            + ["主进程：\(pid.map(String.init) ?? "没在运行")"]).joined(separator: "\n")

        var records: [ChromeRemoteDesktopLogRecord]?
        do {
            let text = try SystemLog.show(["--last", "\(hours)h", "--predicate", ChromeRemoteDesktopLog.predicate])
            var lines = ChromeRemoteDesktopLogLineBuffer()
            records = lines.feed(Data(text.utf8)) + lines.finish()
            files["host-sessions.txt"] = (records ?? []).map(describe).joined(separator: "\n")
        } catch {
            FileHandle.standardError.write(Data("\(error)\n".utf8))
        }
        let snugLines = RemoteCheckTools.snugLog()
        files["snug.log"] = SnugLogDigest.recent(snugLines, since: since).joined(separator: "\n")
        files["displays.txt"] = RemoteCheckTools.displayLines().joined(separator: "\n")

        let facts = ChromeRemoteDesktopCheck.Facts(hours: hours, since: since, version: installed?.version, process: pid,
                                                   programs: scan?.programs ?? [], foundInProgram: Set(scan?.hits.keys.map { $0 } ?? []),
                                                   records: records, snugLog: snugLines.map(String.init))
        return RemoteCheckTools.conclude(ChromeRemoteDesktopCheck.evaluate(facts), remote: ChromeRemoteDesktopRemote.identity,
                                         hours: hours, at: now, files: files)
    }

    /// 一条会话日志，账号换掉，只留连接的 uuid
    static func describe(_ r: ChromeRemoteDesktopLogRecord) -> String {
        let (verb, id) = switch r.event {
        case .connected(let id): ("连入", id)
        case .disconnected(let id): ("断开", id)
        }
        let session = id.split(separator: "/").last.map(String.init) ?? id
        return "\(r.date.formatted(date: .numeric, time: .standard)) 进程 \(r.processID.map(String.init) ?? "-") \(verb) 账号/\(session)"
    }
}
