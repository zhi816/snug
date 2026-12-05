// Chrome 远程桌面的身份与观测（被控端 157.0.8103 实测，源码依据 Chromium remoting/host）。
// 判在场：被控端给每个控制端在系统日志里记一句「Client connected: <id>」「Client disconnected: <id>」（libremoting_core 的 os_log，默认级别、落盘），
// 盯着这两句记下此刻连着哪几个控制端（ChromeRemoteDesktopClients）。12-03 至 12-05 五次远程两句都成对，断网时 ICE 等 10 秒没重连才记断开。
// 电源断言「Chrome Remote Desktop connection active」不能用：它只在注入输入时建了立刻放（input_injector_mac.cc 的 WakeUpDisplay），手机不动就没有。
// 控制端：日志里的 id 是「账号/chromoting_ftl_<uuid>」，认不出是哪台设备，账号也不该写进 Snug 的日志，所以不报
import SnugCore

package enum ChromeRemoteDesktopRemote {
    package static let bundleID = "com.google.chromeremotedesktop.me2me-host"
    /// 装在「应用程序」里的卸载程序：放上 Snug 的屏没有意义，和被控端一起排除
    package static let uninstallerBundleID = "com.google.chromeremotedesktop.me2me-host-uninstaller"
    package static let verifiedVersion = "157.0.8103"
    /// 被控端装在这里，不在「应用程序」里：LaunchServices 不一定认得，找不到时按这个路径看
    package static let hostPath = "/Library/PrivilegedHelperTools/ChromeRemoteDesktopHost.app"
    /// 注入鼠标事件的进程：被控端主进程（input_injector_mac.cc，CGEventPost 投在 kCGSessionEventTap）。
    /// 同一个包里还有 remoting_me2me_host_service（看门狗）、remoting_agent_process_broker（root），都不发鼠标事件
    package static let injectorProcess = "remoting_me2me_host"
    /// 认屏时机未经真机验证：被控端注册了显示器配置变化的回调（CGDisplayRegisterReconfigurationCallback），按随时认先写
    package static let identity = RemoteIdentity(logName: "ChromeRemoteDesktop", displayName: "Chrome 远程桌面",
                                                bundleIDs: [bundleID, uninstallerBundleID],
                                                injector: InjectedEventSource(executableName: injectorProcess),
                                                normalizer: ChromeRemoteDesktopTouch.self, screenDiscovery: .anytime)

    /// clients：此刻连着的控制端个数；不知道为 nil（日志监听没在跑、还在回看），不算在场
    package static func observation(clients: Int?) -> RemoteObservation {
        RemoteObservation(present: (clients ?? 0) > 0, controllers: [], streamedDisplay: nil,
                          evidence: clients.map { "控制端=\($0)" } ?? "控制端=不知道")
    }
}
