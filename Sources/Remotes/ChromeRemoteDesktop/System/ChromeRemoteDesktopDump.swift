// --dump-remote chromeremotedesktop：打印从 Chrome 远程桌面读到的东西和此刻的屏幕。只读，不碰被控端、不碰屏幕
import AppKit
import RemoteChromeRemoteDesktop
import SnugCore
import SnugSystem

@MainActor
package enum ChromeRemoteDesktopDump {
    package static func run() -> Int32 {
        if let (url, version) = ChromeRemoteDesktopHost.installed() {
            print("Chrome 远程桌面被控端：\(url.path)（版本 \(version ?? "未知")，上次核对的是 \(ChromeRemoteDesktopRemote.verifiedVersion)）")
        } else {
            print("Chrome 远程桌面被控端：没装（按 \(ChromeRemoteDesktopRemote.bundleID) 和 \(ChromeRemoteDesktopRemote.hostPath) 都找不到）")
        }
        let pid = ChromeRemoteDesktopHost.pid()
        let started = pid.flatMap(RemoteCheckTools.processStart)
        print("主进程：" + (pid.map { "\($0)（启动于 \(started.map { $0.formatted(date: .abbreviated, time: .standard) } ?? "读不到")）" } ?? "没在运行"))
        // 运行时那条路的回看：从被控端启动时起，最多 72 小时
        let since = ChromeRemoteDesktopLogWatcher.replayStart(hostStartedAt: started, now: Date())
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let history: [ChromeRemoteDesktopLogRecord]
        do {
            let text = try SystemLog.show(["--start", f.string(from: since), "--predicate", ChromeRemoteDesktopLog.predicate])
            var lines = ChromeRemoteDesktopLogLineBuffer()
            history = lines.feed(Data(text.utf8)) + lines.finish()
        } catch {
            print("会话日志：读不出（\(error)）")
            return 1
        }
        print("会话日志（自 \(f.string(from: since))，\(history.count) 条）：")
        history.suffix(20).forEach { print("  " + ChromeRemoteDesktopCheckRun.describe($0)) }
        let clients = ChromeRemoteDesktopClients.resumed(history: history, live: [], process: pid)
        print("会话观测：\(ChromeRemoteDesktopRemote.observation(clients: pid == nil ? 0 : clients.count).evidence)")
        print("此刻的屏：")
        RemoteCheckTools.displayLines().forEach { print($0) }
        return 0
    }
}
