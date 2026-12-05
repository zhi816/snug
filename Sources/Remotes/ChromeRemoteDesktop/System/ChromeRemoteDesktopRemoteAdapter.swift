// Chrome 远程桌面的适配器：盯被控端的会话日志（ChromeRemoteDesktopLogWatcher），每拍交此刻连着几个控制端
import Foundation
import RemoteChromeRemoteDesktop
import SnugCore

@MainActor
package final class ChromeRemoteDesktopRemoteAdapter: RemoteAdapter {
    package static let identity = ChromeRemoteDesktopRemote.identity
    private let watcher = ChromeRemoteDesktopLogWatcher()

    package init() {}

    package func start() { watcher.start() }
    package func stop() { watcher.stop() }

    package func sample(wallClock: Date) -> RemoteObservation {
        ChromeRemoteDesktopRemote.observation(clients: watcher.clientCount())
    }
}
