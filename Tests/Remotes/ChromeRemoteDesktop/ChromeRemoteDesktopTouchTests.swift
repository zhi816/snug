import CoreGraphics
import RemoteChromeRemoteDesktop
import SnugCore
import Testing

@Suite("Chrome 远程桌面的手势：按下、抬起原样放行，滑出防抖的拖动换成按帧平滑的滚动")
struct ChromeRemoteDesktopTouchTests {
    static let phone = TouchRegion(frame: CGRect(x: 0, y: 0, width: 540, height: 950), scale: 1)

    static func pipeline() -> TouchPipeline { TouchPipeline(normalizers: [ChromeRemoteDesktopRemote.identity.normalizer]) }

    static func scrolls(_ step: TouchStep) -> [ScrollStep] {
        step.actions.compactMap { if case .perform(.scroll(let s), _) = $0 { s } else { nil } }
    }

    /// 12-05 iPhone「滑鼠模擬模式」实测：点按是按下、约 200ms 后抬起
    @Test("点按：按下、抬起都原样放行，什么都不补")
    func tap() {
        var pipeline = Self.pipeline()
        #expect(pipeline.take(PointerEvent(.leftDown, at: CGPoint(x: 271, y: 476), time: 10), from: 0, regions: [Self.phone]) == .pass)
        #expect(pipeline.take(PointerEvent(.leftUp, at: CGPoint(x: 271, y: 476), time: 10.2), from: 0, regions: [Self.phone]) == .pass)
        #expect(pipeline.deadline == nil)
    }

    @Test("单指滑：按下放行；防抖内的拖动放行；滑出防抖起吞掉拖动、换成滚动；抬起放行（被控端要看到抬起，见 ChromeRemoteDesktopTouch），滚动收尾")
    func slide() {
        var pipeline = Self.pipeline()
        let take = { (kind: PointerEvent.Kind, y: Double, t: Double) in
            pipeline.take(PointerEvent(kind, at: CGPoint(x: 150, y: y), time: t), from: 0, regions: [Self.phone])
        }
        #expect(take(.leftDown, 300, 11) == .pass)
        #expect(take(.leftDrag, 304, 11.02) == .pass)

        // 被控端的拖动来得不匀（12-05 实测间隔 8～120ms），滚动按帧平滑送出（见 ChromeRemoteDesktopTouch.smoothsScroll）
        let out = take(.leftDrag, 330, 11.04)
        #expect(!out.passOriginal)
        #expect(Self.scrolls(out).map(\.phase) == [.began])
        #expect(pipeline.isCoasting)
        var sent = 0.0
        while let frame = pipeline.momentumFrame() { sent += frame.deltaY }
        #expect(abs(sent - 30) < 1e-9)

        let more = take(.leftDrag, 360, 11.06)
        #expect(!more.passOriginal)
        #expect(Self.scrolls(more).isEmpty)

        let up = take(.leftUp, 360, 11.3)
        #expect(up.passOriginal)
        #expect(Self.scrolls(up).map(\.phase) == [.changed, .ended])
        #expect(Self.scrolls(up).first?.deltaY == 30)
        #expect(!up.actions.contains(.holdOriginal))

        // 滑完再点：照常放行
        #expect(take(.leftDown, 500, 12) == .pass)
        #expect(take(.leftUp, 500, 12.2) == .pass)
    }

    @Test("Snug 屏外的滑动：一律原样放行，不滚动")
    func outsideRegion() {
        var pipeline = Self.pipeline()
        let take = { (kind: PointerEvent.Kind, y: Double, t: Double) in
            pipeline.take(PointerEvent(kind, at: CGPoint(x: 1200, y: y), time: t), from: 0, regions: [Self.phone])
        }
        for step in [take(.leftDown, 300, 11), take(.leftDrag, 340, 11.02), take(.leftDrag, 380, 11.04), take(.leftUp, 380, 11.3)] {
            #expect(step.passOriginal)
            #expect(Self.scrolls(step).isEmpty)
        }
    }

    @Test("只接左键三种：两指的滚动（触控板模式）、移动不接")
    func consumes() {
        #expect(ChromeRemoteDesktopRemote.identity.normalizer.consumes == [.leftDown, .leftDrag, .leftUp])
    }
}
