// Chrome 远程桌面在本机的直接观测：被控端装在哪、什么版本、主进程
import AppKit
import RemoteChromeRemoteDesktop
import SnugSystem

@MainActor
enum ChromeRemoteDesktopHost {
    /// 被控端主进程的进程号；没在运行为 nil。同一个包里的看门狗（remoting_me2me_host_service）不是 App、不在这份列表里，仍按可执行文件名再筛一次。
    /// 每个登录用户各跑一份，这份列表只有本用户的
    static func pid() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: ChromeRemoteDesktopRemote.bundleID)
            .first { !$0.isTerminated && $0.executableURL?.lastPathComponent == ChromeRemoteDesktopRemote.injectorProcess }?
            .processIdentifier
    }

    /// 被控端装在哪、什么版本；没装为 nil。先问 LaunchServices，问不到看固定的安装位置
    static func installed() -> (url: URL, version: String?)? {
        if let found = RemoteCheckTools.installedApp(bundleID: ChromeRemoteDesktopRemote.bundleID) { return found }
        let url = URL(fileURLWithPath: ChromeRemoteDesktopRemote.hostPath)
        guard let bundle = Bundle(url: url), bundle.bundleIdentifier == ChromeRemoteDesktopRemote.bundleID else { return nil }
        return (url, bundle.infoDictionary?["CFBundleShortVersionString"] as? String)
    }
}
