// 会话信号：起一个 `/usr/bin/log stream` 子进程，只看被控端主进程的「Client connected / disconnected」两句（ChromeRemoteDesktopLog.predicate）。
// 写法照 CaptureLogWatcher：每次（重新）启动先用 `log show` 回看，回看完成前连着几个报「不知道」；子进程挂了按退避重启，跑满 60s 算稳定。
// 回看从被控端进程启动时起、最多 72 小时：Chrome 远程桌面一次远程常挂十几个小时（12-03 22:26 连到 12-04 13:51），
// 远程中途打开 Snug 时回看不到那句连入，就要等下次连接才认得出。实测回看 72 小时约 4.5 秒，在后台做。
// 被控端进程换了（崩溃、看门狗重启），旧的表作废：它不会补记断开
import Foundation
import RemoteChromeRemoteDesktop
import SnugCore
import SnugSystem

@MainActor
final class ChromeRemoteDesktopLogWatcher {
    static let restartDelays: [TimeInterval] = [1, 2, 5, 10, 30, 60]
    static let stableAfter: TimeInterval = 60
    nonisolated static let replayLimit: TimeInterval = 72 * 3600

    private var process: Process?
    private var generation = 0
    private var failures = 0
    private var launchedAt = Date.distantPast
    private var wanted = false
    private var clients = ChromeRemoteDesktopClients(process: nil)
    /// 回看还没做完：这期间收到的实时记录先攒在这里
    private var buffered: [ChromeRemoteDesktopLogRecord]?

    private var isRunning: Bool { process?.isRunning ?? false }

    func start() {
        guard !wanted else { return }
        wanted = true
        launch()
    }

    func stop() {
        wanted = false
        generation += 1
        if let p = process, p.isRunning { p.terminate() }
        process = nil
    }

    /// 此刻连着几个控制端。监听没在跑、还在回看时不知道（nil）；被控端没在运行为 0
    func clientCount() -> Int? {
        guard isRunning, buffered == nil else { return nil }
        noteProcess()
        return clients.process == nil ? 0 : clients.count
    }

    /// 被控端进程换了（或没了），旧的表作废
    private func noteProcess() {
        let pid = ChromeRemoteDesktopHost.pid()
        guard pid != clients.process else { return }
        if clients.process != nil || clients.count > 0 {
            Log.warn("Chrome 远程桌面被控端进程变了（\(clients.process.map(String.init) ?? "-") → \(pid.map(String.init) ?? "没在运行")），连着的控制端重来")
        }
        clients = ChromeRemoteDesktopClients(process: pid)
    }

    private func launch() {
        generation += 1
        let gen = generation
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = ["stream", "--style", "ndjson", "--predicate", ChromeRemoteDesktopLog.predicate]
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        // readabilityHandler 不保证每次在同一个线程上回调
        let lines = Locked(ChromeRemoteDesktopLogLineBuffer())
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let records = lines.withLock { $0.feed(data) }
            guard !records.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.receive(records, generation: gen) }
            }
        }
        p.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            let stderr = String(decoding: err.fileHandleForReading.availableData.prefix(300), as: UTF8.self)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.exited(status: status, stderr: stderr, generation: gen) }
            }
        }
        do {
            try p.run()
        } catch {
            Log.error("Chrome 远程桌面会话日志监听启动失败：\(error)")
            process = nil
            scheduleRestart(generation: gen)
            return
        }
        process = p
        launchedAt = Date()
        let pid = ChromeRemoteDesktopHost.pid()
        clients = ChromeRemoteDesktopClients(process: pid)
        buffered = []
        let since = Self.replayStart(hostStartedAt: pid.flatMap(RemoteCheckTools.processStart), now: launchedAt)
        Log.info("Chrome 远程桌面会话日志监听已启动（log pid \(p.processIdentifier)\(failures > 0 ? "，第 \(failures) 次重启" : "")），"
            + "被控端 \(pid.map(String.init) ?? "没在运行")，回看自 \(since.formatted(date: .abbreviated, time: .standard))")
        replay(since: since, generation: gen)
    }

    /// 回看从被控端启动时起，最多 replayLimit；不知道它什么时候启动（没在运行、读不到）按上限
    nonisolated static func replayStart(hostStartedAt: Date?, now: Date) -> Date {
        max(hostStartedAt ?? .distantPast, now.addingTimeInterval(-replayLimit))
    }

    private func receive(_ records: [ChromeRemoteDesktopLogRecord], generation gen: Int) {
        guard gen == generation else { return }
        if buffered != nil {
            buffered?.append(contentsOf: records)
            return
        }
        noteProcess()
        for r in records {
            let before = clients.count
            clients.apply(r)
            if clients.count != before { Log.info("Chrome 远程桌面控制端 \(before) → \(clients.count)") }
        }
    }

    /// 回看启动前的日志（log show 要几秒，放在后台），做完接上这期间攒下的实时记录
    private func replay(since: Date, generation gen: Int) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let history = Self.readHistory(since: since)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finishReplay(history, generation: gen) }
            }
        }
    }

    /// 回看失败返回 nil：照常只靠实时日志
    nonisolated private static func readHistory(since: Date) -> [ChromeRemoteDesktopLogRecord]? {
        do {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH:mm:ss"
            let text = try SystemLog.show(["--start", f.string(from: since), "--predicate", ChromeRemoteDesktopLog.predicate])
            var lines = ChromeRemoteDesktopLogLineBuffer()
            return lines.feed(Data(text.utf8)) + lines.finish()
        } catch {
            Log.warn("Chrome 远程桌面会话日志回看失败：\(error)")
            return nil
        }
    }

    private func finishReplay(_ history: [ChromeRemoteDesktopLogRecord]?, generation gen: Int) {
        guard gen == generation, let live = buffered else { return }
        buffered = nil
        let pid = ChromeRemoteDesktopHost.pid()
        clients = ChromeRemoteDesktopClients.resumed(history: history ?? [], live: live, process: pid)
        // 只数当前进程的：上一个进程的记录不参与回放，日志里要看得出来
        let mine = history.map { h in h.filter { pid != nil && $0.processID == pid }.count }
        Log.info("Chrome 远程桌面会话日志回看完成（\(history.map { "\($0.count) 条，当前被控端的 \(mine ?? 0) 条" } ?? "失败，只看实时日志")）："
            + "此刻连着 \(clients.count) 个控制端")
    }

    private func exited(status: Int32, stderr: String, generation gen: Int) {
        guard gen == generation, wanted else { return }
        process = nil
        let ran = Date().timeIntervalSince(launchedAt)
        let detail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        Log.warn(String(format: "Chrome 远程桌面会话日志监听退出（状态 %d，跑了 %.0fs）", status, ran) + (detail.isEmpty ? "" : "：\(detail)"))
        scheduleRestart(generation: gen, ranFor: ran)
    }

    private func scheduleRestart(generation gen: Int, ranFor ran: TimeInterval = 0) {
        failures = ran >= Self.stableAfter ? 1 : failures + 1
        let delay = Self.restartDelays[min(failures, Self.restartDelays.count) - 1]
        Log.info("Chrome 远程桌面会话日志监听 \(Int(delay))s 后第 \(failures) 次重启")
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.wanted, self.generation == gen else { return }
                self.launch()
            }
        }
    }
}
