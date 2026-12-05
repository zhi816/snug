// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Snug",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "snug-release", targets: ["SnugRelease"]),
    ],
    dependencies: [
        // 权限引导：打开系统设置隐私页 + 拖拽授权悬浮面板（MIT，内置副本见 Vendor/PermissionFlow/VENDORED.md）
        .package(path: "Vendor/PermissionFlow"),
    ],
    targets: [
        // 纯逻辑：远控适配层的端口与会话判定、各家共用的推流日志解析与推流表、屏幕调度（ScreenPlan、ScreenSet、DeskSet、Desk）、手势翻译、持久化、日志、启动参数。
        // 只依赖 Foundation（含 os.Logger）和 CoreGraphics 的几何类型，不碰 AppKit、不调系统接口，全部可以用假的系统能力测试。
        // 不认识任何一家远控：SnugCore、SnugSystem 都不依赖 Remote* 目标
        .target(name: "SnugCore"),
        // 私有 API（CGVirtualDisplay）头文件
        .target(name: "CGVirtualDisplayBridge"),
        // 系统层：建屏撤屏、切模式、设主屏、搬窗口、发按键、事件监听、截图、盯推流日志（log 子进程）。实现 SnugCore 定义的系统能力
        .target(name: "SnugSystem", dependencies: ["SnugCore", "CGVirtualDisplayBridge"]),
        // 远控适配器，每家两个目标：Logic 是纯逻辑（只依赖 SnugCore，可以单独测），System 调系统、实现 RemoteAdapter。
        // 接一家新的远控照 UU 的样子加两个目标和一个测试目标，再在 Snug/App/Remotes.swift 登记（见 docs/remotes/README.md）
        // UU远程：三路信号怎么认、怎么算在场，抓屏方式，兼容自检的判定
        .target(name: "RemoteUU", dependencies: ["SnugCore"], path: "Sources/Remotes/UU/Logic"),
        // UU远程：读 UU 的界面（辅助功能）、看进程和覆盖窗口；--dump-remote、--check-remote 的实现
        .target(name: "RemoteUUSystem", dependencies: ["RemoteUU", "SnugCore", "SnugSystem"], path: "Sources/Remotes/UU/System"),
        // CrossDesk：电源断言判在场、手势整理（绝对鼠标的方言）、跟读日志推算各格推的屏、兼容自检的判定
        .target(name: "RemoteCrossDesk", dependencies: ["SnugCore"], path: "Sources/Remotes/CrossDesk/Logic"),
        // CrossDesk：查电源断言、读日志文件、看进程；--dump-remote、--check-remote 的实现
        .target(name: "RemoteCrossDeskSystem", dependencies: ["RemoteCrossDesk", "SnugCore", "SnugSystem"], path: "Sources/Remotes/CrossDesk/System"),
        // 连连控：浮窗加推流两路判在场、推流日志里连上时列出的屏推算这次连接选不到哪几块、兼容自检的判定
        .target(name: "RemoteAskLink", dependencies: ["SnugCore"], path: "Sources/Remotes/AskLink/Logic"),
        // 连连控：看进程和浮窗、盯推流日志（log 子进程）；--dump-remote、--check-remote 的实现
        .target(name: "RemoteAskLinkSystem", dependencies: ["RemoteAskLink", "SnugCore", "SnugSystem"], path: "Sources/Remotes/AskLink/System"),
        // RustDesk：IPC 回的连接数判在场、手势整理（按键位置纠正、长按右键）、跟读被控端日志认推流屏、兼容自检的判定
        .target(name: "RemoteRustDesk", dependencies: ["SnugCore"], path: "Sources/Remotes/RustDesk/Logic"),
        // RustDesk：问本机 IPC、读日志文件；--dump-remote、--check-remote 的实现
        .target(name: "RemoteRustDeskSystem", dependencies: ["RemoteRustDesk", "SnugCore", "SnugSystem"], path: "Sources/Remotes/RustDesk/System"),
        // Chrome 远程桌面：系统日志里「Client connected / disconnected」两句判在场、兼容自检的判定
        .target(name: "RemoteChromeRemoteDesktop", dependencies: ["SnugCore"], path: "Sources/Remotes/ChromeRemoteDesktop/Logic"),
        // Chrome 远程桌面：盯系统日志（log 子进程）、找被控端进程；--dump-remote、--check-remote 的实现
        .target(name: "RemoteChromeRemoteDesktopSystem", dependencies: ["RemoteChromeRemoteDesktop", "SnugCore", "SnugSystem"], path: "Sources/Remotes/ChromeRemoteDesktop/System"),
        // 程序坞不移入 Snug 屏幕：两个目标，照远控适配器的分法。核心、系统层不认识它，只由 App 接线（AppController）
        // 程序坞在底部拦哪几条底边、在两侧挪哪几块屏（纯逻辑，可以单独测）
        .target(name: "Dock", dependencies: ["SnugCore"], path: "Sources/Dock/Logic"),
        // HID 层的事件监听、盯程序坞换边、挪屏
        .target(name: "DockSystem", dependencies: ["Dock", "SnugCore"], path: "Sources/Dock/System"),
        .executableTarget(
            name: "Snug",
            dependencies: [
                "SnugCore",
                "SnugSystem",
                "RemoteUUSystem",
                "RemoteCrossDeskSystem",
                "RemoteAskLinkSystem",
                "RemoteRustDeskSystem",
                "RemoteChromeRemoteDesktopSystem",
                "DockSystem",
                .product(name: "PermissionFlow", package: "PermissionFlow"),
            ]
        ),
        // 发版工具（只由 snug release 调）：打更新包、写 update.json。和 App 共用 SnugCore 里的包格式
        .executableTarget(name: "SnugRelease", dependencies: ["SnugCore"]),
        .testTarget(name: "SnugCoreTests", dependencies: ["SnugCore"]),
        .testTarget(name: "DockTests", dependencies: ["Dock", "SnugCore"], path: "Tests/Dock"),
        .testTarget(name: "RemoteUUTests", dependencies: ["RemoteUU", "SnugCore"], path: "Tests/Remotes/UU", resources: [.copy("Fixtures")]),
        .testTarget(name: "RemoteCrossDeskTests", dependencies: ["RemoteCrossDesk", "SnugCore"], path: "Tests/Remotes/CrossDesk", resources: [.copy("Fixtures")]),
        .testTarget(name: "RemoteAskLinkTests", dependencies: ["RemoteAskLink", "SnugCore"], path: "Tests/Remotes/AskLink", resources: [.copy("Fixtures")]),
        .testTarget(name: "RemoteRustDeskTests", dependencies: ["RemoteRustDesk", "SnugCore"], path: "Tests/Remotes/RustDesk", resources: [.copy("Fixtures")]),
        .testTarget(name: "RemoteChromeRemoteDesktopTests", dependencies: ["RemoteChromeRemoteDesktop", "SnugCore"], path: "Tests/Remotes/ChromeRemoteDesktop", resources: [.copy("Fixtures")]),
        // 契约测试：每家远控一个驱动，跑同一组断言（接入新远控时的验收清单）
        .testTarget(name: "RemoteContractTests", dependencies: ["SnugCore", "RemoteUU", "RemoteCrossDesk", "RemoteAskLink", "RemoteRustDesk", "RemoteChromeRemoteDesktop"]),
    ]
)
