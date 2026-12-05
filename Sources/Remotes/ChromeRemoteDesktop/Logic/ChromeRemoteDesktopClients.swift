// 此刻连着 Chrome 远程桌面被控端的控制端：按日志里的连入、断开记一张表。
// 只认当前被控端进程打的：它崩溃、被看门狗重启时不会补记断开，上一个进程的连入留着就会一直以为有人。
// 回看（log show）和实时（log stream）有一段重叠，同一条会收到两次：合起来去重、按时间排了再过一遍
import Foundation

package struct ChromeRemoteDesktopClients: Equatable, Sendable {
    /// 这张表是哪个被控端进程的；不知道（没在运行）时谁的都不认
    package let process: pid_t?
    private var connected: Set<String> = []

    package init(process: pid_t?) {
        self.process = process
    }

    package var count: Int { connected.count }

    package mutating func apply(_ record: ChromeRemoteDesktopLogRecord) {
        guard let process, record.processID == process else { return }
        switch record.event {
        case .connected(let id): connected.insert(id)
        case .disconnected(let id): connected.remove(id)
        }
    }

    /// 回看到的加上回看期间实时收到的，重叠的只算一次
    package static func resumed(history: [ChromeRemoteDesktopLogRecord], live: [ChromeRemoteDesktopLogRecord], process: pid_t?) -> Self {
        var clients = Self(process: process)
        Set(history + live).sorted { $0.date < $1.date }.forEach { clients.apply($0) }
        return clients
    }
}
