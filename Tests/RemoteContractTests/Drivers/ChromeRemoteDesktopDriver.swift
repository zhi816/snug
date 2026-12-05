import CoreGraphics
import Foundation
import RemoteChromeRemoteDesktop
import SnugCore

/// Chrome 远程桌面：连着几个控制端从被控端的会话日志认（这里写成日志原文，经它自己的解析和配对）。
/// 推流屏、控制端名字都报不了。手势按 12-05 iPhone 实测写（Snug 没扣时）：点按是按下、约 200ms 后抬起，拖是按下、拖动、抬起，
/// 长按的右键是手机端自己发的、不写。按下、抬起原样放行（扣住按下被控端就不发抬起，见 ChromeRemoteDesktopTouch），滑出防抖的拖动换成滚动
struct ChromeRemoteDesktopDriver: RemoteDriver {
    let identity = ChromeRemoteDesktopRemote.identity
    let namesControllers = false
    let reportsStreamedDisplay = false
    let injectorPath = ChromeRemoteDesktopRemote.hostPath + "/Contents/MacOS/" + ChromeRemoteDesktopRemote.injectorProcess
    let appBundleID = ChromeRemoteDesktopRemote.bundleID

    static let pid: Int32 = 5932

    /// 一句会话日志的 ndjson 原文
    static func line(_ message: String, at stamp: String) -> String {
        let object: [String: Any] = ["timestamp": stamp, "processID": Int(pid),
                                     "processImagePath": ChromeRemoteDesktopRemote.hostPath + "/Contents/MacOS/remoting_me2me_host", "eventMessage": message]
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    static func observe(_ lines: [String]) -> RemoteObservation {
        var buffer = ChromeRemoteDesktopLogLineBuffer()
        let records = buffer.feed(Data(lines.joined(separator: "\n").utf8)) + buffer.finish()
        let clients = ChromeRemoteDesktopClients.resumed(history: records, live: [], process: pid)
        return ChromeRemoteDesktopRemote.observation(clients: clients.count)
    }

    static let session = "user@example.com/chromoting_ftl_59eac124-77bf-43cd-a550-f126640fe428"

    func idle() -> RemoteObservation {
        Self.observe([Self.line("Client connected: \(Self.session)", at: "2026-12-05 11:56:38.481000+0800"),
                      Self.line("Client disconnected: \(Self.session)", at: "2026-12-05 11:58:18.801000+0800")])
    }

    func unreadable() -> RemoteObservation { ChromeRemoteDesktopRemote.observation(clients: nil) }

    func connected(controllers: [String]) -> RemoteObservation {
        Self.observe([Self.line("Client connected: \(Self.session)", at: "2026-12-05 11:56:38.481000+0800")])
    }

    func streaming(_ display: DisplayID) -> RemoteObservation { connected(controllers: []) }

    func reaching(listed: Set<DisplayID>, online: Set<DisplayID>) -> RemoteObservation? { nil }

    func touchEvents(_ gesture: FingerGesture) -> [PointerEvent] {
        let p = CGPoint(x: 200, y: 400)
        let down = PointerEvent(.leftDown, at: p, time: 10)
        let drags = { (start: Double) in (1...6).map { PointerEvent(.leftDrag, at: CGPoint(x: 200, y: 400 + Double($0) * 15), time: start + Double($0) * 0.016) } }
        return switch gesture {
        case .tap: [down, PointerEvent(.leftUp, at: p, time: 10.2)]
        case .holdRelease: []
        case .holdDrag: [down] + drags(10.6) + [PointerEvent(.leftUp, at: CGPoint(x: 200, y: 490), time: 10.8)]
        case .slide: [down] + drags(10) + [PointerEvent(.leftUp, at: CGPoint(x: 200, y: 490), time: 10.1)]
        }
    }

    /// 点按原样放行：点击是被控端自己的事件直接到 App，不经翻译器补发，这里数不到。
    /// 按住再拖：按下已经放行，拖出防抖和单指滑一样换成滚动，做不成选择（手机端按住再拖实际发什么未录制，未验证）
    func outcome(_ gesture: FingerGesture) -> GestureOutcome {
        switch gesture {
        case .tap, .holdRelease: GestureOutcome()
        case .holdDrag, .slide: GestureOutcome(scrolls: 1)
        }
    }
}
