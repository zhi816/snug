// Chrome 远程桌面的手势整理：按下、抬起原样放行，只把滑出防抖的拖动换成滚动。
// 不能像别家那样先扣按下、等抬起再补发：被控端发的事件类型是照系统此刻的按键状态推出来的，
// 按下被扣住、系统里左键一直没按下，之后的拖动又发成按下、抬起根本不发（12-05 iPhone 实测：
// 插在 Snug 前面录，Snug 扣着时 20 秒里 47 个按下、0 个拖动、0 个抬起；Snug 没扣时按下、拖动、抬起成对齐全）。
// 推断依据是这组录制，被控端源码未核对（未验证）。所以这里只能让按下先到 App，代价是每次滑动 App 都先收到一个按下。
// - 点按（「滑鼠模擬模式」）：按下、约 200ms 后抬起，原样放行
// - 单指滑：按下放行，防抖内的拖动放行；滑出防抖时补一个按下（在原按下处、原时刻）并认出滑动，之后的拖动吞掉换成滚动；
//   抬起补给翻译器收尾滚动，原事件照样放行（被控端要看到系统里左键松开，不然下一下又乱）
// - 长按的右键、「觸控板模式」两指的滚动是手机端自己发的，不接（两指滚动同次实测 411 条，原样可用）
// 拖动来得不匀（Snug 没扣时实测间隔多在 8～28ms，夹着 39～120ms 的空档），一次拖动滚一次就一顿一顿，滚动按帧平滑送出
import Foundation
import SnugCore

package struct ChromeRemoteDesktopTouch: TouchNormalizer {
    package static let consumes: Set<PointerEvent.Kind> = [.leftDown, .leftDrag, .leftUp]
    package static let smoothsScroll = true

    private enum Press {
        /// 按下了，还在防抖内：按下在哪、什么时候
        case down(at: CGPoint, time: TimeInterval)
        /// 滑出了防抖，交给翻译器滚动
        case sliding
    }

    private var press: Press?

    package init() {}

    package mutating func normalize(_ event: PointerEvent) -> Normalized {
        switch (event.kind, press) {
        case (.leftDown, _):
            press = .down(at: event.location, time: event.time)
            return .ignored
        case (.leftDrag, .down(let origin, let time)):
            guard hypot(event.location.x - origin.x, event.location.y - origin.y) >= TouchTranslator.slop else { return .ignored }
            press = .sliding
            return Normalized(before: [TouchInput(.press, at: origin, time: time), TouchInput(.recognized(.slide), at: origin, time: time)],
                              current: TouchInput(.drag, at: event.location, time: event.time))
        case (.leftDrag, .sliding):
            return Normalized(current: TouchInput(.drag, at: event.location, time: event.time))
        case (.leftUp, .sliding):
            press = nil
            return Normalized(before: [TouchInput(.release, at: event.location, time: event.time)], current: nil)
        case (.leftUp, _):
            press = nil
            return .ignored
        case (.leftDrag, nil), (.move, _), (.rightDown, _), (.rightUp, _):
            return .ignored
        }
    }
}
