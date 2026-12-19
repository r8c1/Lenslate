import AppKit
import Sparkle

/// Share one update session between the application and status menus.
@MainActor
final class UpdateMenu: NSObject, NSMenuItemValidation {
    private let controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil
    )

    func start() {
        // The public release feed currently distributes only Apple Silicon builds.
        #if arch(arm64)
        controller.startUpdater()
        #endif
    }

    func addItems(to menu: NSMenu) {
        #if arch(arm64)
        let check = menu.addItem(withTitle: "检查更新…",
            action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        check.target = controller
        let automatic = menu.addItem(withTitle: "每天自动检查更新",
            action: #selector(toggleChecks(_:)), keyEquivalent: "")
        automatic.target = self
        automatic.toolTip = "发现新版本时先显示更新说明，确认后才会下载并安装。"
        automatic.state = controller.updater.automaticallyChecksForUpdates ? .on : .off
        menu.addItem(.separator())
        #endif
    }

    @objc private func toggleChecks(_ sender: NSMenuItem) {
        controller.updater.automaticallyChecksForUpdates.toggle()
        sender.state = controller.updater.automaticallyChecksForUpdates ? .on : .off
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.state = controller.updater.automaticallyChecksForUpdates ? .on : .off
        return true
    }
}
