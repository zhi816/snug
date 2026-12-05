// Chrome 远程桌面兼容自检（snug dev remote-check chromeremotedesktop → Snug --check-remote chromeremotedesktop）：被控端一更新，把 Snug 依赖它的几处逐项核对。
// 这里只做判定，事实由系统部分（ChromeRemoteDesktopCheckRun）收集：被控端的安装与主进程、程序里还有没有 Snug 认的两句、一段时间内的会话日志和 Snug 自己的日志。
// 只看、不碰被控端，所以要先用手机照常连一次再回看
import Foundation
import SnugCore

package enum ChromeRemoteDesktopCheck {
    package struct Facts: Sendable {
        package var hours: Int
        /// 回看的起点（此刻往前 hours 小时）
        package var since: Date
        /// 被控端的版本；没装为 nil
        package var version: String?
        /// 被控端主进程；没在运行为 nil
        package var process: Int32?
        /// 包里的程序（包内路径）
        package var programs: [String]
        /// 在被控端的程序里找得到的句子（原文）
        package var foundInProgram: Set<String>
        /// 回看到的会话日志；读不出为 nil
        package var records: [ChromeRemoteDesktopLogRecord]?
        /// Snug 日志的原文（滚动过的旧日志在前）
        package var snugLog: [String]

        package init(hours: Int, since: Date, version: String?, process: Int32?, programs: [String], foundInProgram: Set<String>,
                     records: [ChromeRemoteDesktopLogRecord]?, snugLog: [String]) {
            self.hours = hours
            self.since = since
            self.version = version
            self.process = process
            self.programs = programs
            self.foundInProgram = foundInProgram
            self.records = records
            self.snugLog = snugLog
        }
    }

    package static func evaluate(_ f: Facts, in timeZone: TimeZone = .current) -> [RemoteCheck.Item] {
        let remote = ChromeRemoteDesktopRemote.identity
        guard let version = f.version else { return [RemoteCheck.notInstalled(remote, bundleID: ChromeRemoteDesktopRemote.bundleID)] }
        return [RemoteCheck.installed(remote, version: version, verified: ChromeRemoteDesktopRemote.verifiedVersion, scope: "最近 \(f.hours) 小时"),
                process(f), injector(f), phrases(f), sessions(f, in: timeZone)]
    }

    private static func process(_ f: Facts) -> RemoteCheck.Item {
        guard let pid = f.process else {
            return RemoteCheck.Item(status: .warn, title: "进程", detail: "被控端没在运行：在 Chrome 远程桌面网页上打开远程访问后，再用手机连一次")
        }
        return RemoteCheck.Item(status: .ok, title: "进程", detail: "在运行（进程 \(pid)）")
    }

    /// 手势只接管这个进程注入的事件：改名、注入挪进别的进程后手势全部退成原样放行，在场检测照样正常，别处看不出来
    private static func injector(_ f: Facts) -> RemoteCheck.Item {
        let source = ChromeRemoteDesktopRemote.identity.injector
        let found = f.programs.filter { source.matches(executablePath: $0) }
        guard !found.isEmpty else {
            return RemoteCheck.Item(status: .fail, title: "注入进程",
                                    detail: "包里没有叫 \(source.executableName) 的程序：手势只接管它发来的事件，改名后手势全部退成原样放行")
        }
        return RemoteCheck.Item(status: .ok, title: "注入进程", detail: "\(found.joined(separator: "、"))：手势按它认操作来源")
    }

    /// 判在场全靠这两句：程序里没了，连接检测就失效
    private static func phrases(_ f: Facts) -> RemoteCheck.Item {
        let missing = ChromeRemoteDesktopLog.phrases.filter { !f.foundInProgram.contains($0) }
        guard missing.isEmpty else {
            return RemoteCheck.Item(status: .fail, title: "会话信号",
                                    detail: "程序里找不到 \(missing.map { "「\($0)」" }.joined(separator: "、"))：日志改了写法，Snug 认不出远程（连接检测全部失效）")
        }
        return RemoteCheck.Item(status: .ok, title: "会话信号", detail: "程序里有「Client connected / disconnected」两句，Snug 按它们判在场")
    }

    /// 被控端每记一次连入，Snug 有没有记到连入
    private static func sessions(_ f: Facts, in timeZone: TimeZone) -> RemoteCheck.Item {
        guard let records = f.records else {
            return RemoteCheck.Item(status: .warn, title: "远程记录", detail: "读不出系统日志（log show 失败），远程记录无从核对")
        }
        let began = records.filter { if case .connected = $0.event { $0.date >= f.since } else { false } }.map(\.date)
        let detected = SnugLogDigest(lines: f.snugLog, since: f.since, remote: ChromeRemoteDesktopRemote.identity.logName).detections.map(\.date)
        return RemoteCheck.sessions(began: began, detected: detected, remote: ChromeRemoteDesktopRemote.identity, event: "Client connected",
                                    affects: "连接检测", retry: "用手机连一次", hours: f.hours, in: timeZone)
    }
}
