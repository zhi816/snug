import CoreGraphics
import RemoteChromeRemoteDesktop
import SnugCore
import Testing

@Suite("Chrome 远程桌面的手势：被控端发的按键一律原样放行，Snug 不扣")
struct ChromeRemoteDesktopTouchTests {
    static let phone = TouchRegion(frame: CGRect(x: 0, y: 0, width: 540, height: 950), scale: 1)

    /// 12-05 iPhone 实测（Snug 还没建屏、没扣事件时）：点按是按下、约 200ms 后抬起；拖是按下、若干拖动、抬起
    static let recorded: [PointerEvent] = [
        PointerEvent(.leftDown, at: CGPoint(x: 271, y: 476), time: 10),
        PointerEvent(.leftUp, at: CGPoint(x: 271, y: 476), time: 10.2),
        PointerEvent(.leftDown, at: CGPoint(x: 150, y: 285), time: 11),
        PointerEvent(.leftDrag, at: CGPoint(x: 150, y: 300), time: 11.02),
        PointerEvent(.leftDrag, at: CGPoint(x: 150, y: 330), time: 11.04),
        PointerEvent(.leftUp, at: CGPoint(x: 150, y: 330), time: 11.3),
    ]

    @Test("在 Snug 屏里的按下、拖动、抬起都原样放行，不补发、不翻译")
    func passesEverything() {
        var pipeline = TouchPipeline(normalizers: [ChromeRemoteDesktopRemote.identity.normalizer])
        for event in Self.recorded {
            #expect(pipeline.take(event, from: 0, regions: [Self.phone]) == .pass, "\(event.kind) @\(event.time)")
        }
        #expect(pipeline.deadline == nil)
    }

    @Test("不要任何原始事件：手势翻译的监听掩码不因它多接一种")
    func consumesNothing() {
        #expect(ChromeRemoteDesktopRemote.identity.normalizer.consumes.isEmpty)
    }
}
