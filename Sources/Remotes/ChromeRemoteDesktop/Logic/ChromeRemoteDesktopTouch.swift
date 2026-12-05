// Chrome 远程桌面的手势整理：一个事件都不接，按键原样放行，手势交给手机端自己的触控模式。
// 不能像别家那样先扣按下、等抬起再补发：被控端发的事件类型是照系统此刻的按键状态推出来的，
// 按下被扣住、系统里左键一直没按下，之后的拖动又发成按下、抬起根本不发（12-05 iPhone 实测：
// 插在 Snug 前面录，Snug 扣着时 20 秒里 47 个按下、0 个拖动、0 个抬起；Snug 没扣时按下、拖动、抬起成对齐全）。
// 抬起不来，翻译器等不到点按的收尾，点什么都没反应。推断依据是这组录制，被控端源码未核对（未验证）。
// 原样放行时手机上点得动、拖得动，同次录到两指发的连续滚动（哪个触控模式发的未分辨）；手机端说明里「滑鼠模擬模式」长按是右键，由它自己发
// 试过把「滑鼠模擬模式」的单指滑换成滚动（fabaf7b，再加按帧平滑 eb09443）：手机端拖动来得不匀，换出来的滚动不跟手，
// 12-05 真机试用判定不可用，已撤回。滚动用手机端「觸控板模式」的两指滑，那是被控端直接发的连续滚动，Snug 不碰
import SnugCore

package struct ChromeRemoteDesktopTouch: TouchNormalizer {
    package static let consumes: Set<PointerEvent.Kind> = []

    package init() {}

    package mutating func normalize(_ event: PointerEvent) -> Normalized { .ignored }
}
