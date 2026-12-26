import Foundation
import Observation
import Sparkle

@MainActor @Observable
final class SoftwareUpdate {
    static let releases = URL(string: "https://github.com/hereiswink/HotkeyRouter-Releases/releases")!

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    private(set) var canCheck = false
    private(set) var automaticChecks = false
    private(set) var automaticDownloads = false
    private(set) var failure: String?

    func start() {
        guard controller == nil else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else {
            failure = "开发版不连接发布渠道，请从源码重新构建。"
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil
        )
        let updater = controller.updater
        do {
            try updater.start()
        } catch {
            failure = "无法启动更新服务。\(error.localizedDescription)"
            return
        }
        self.controller = controller
        // Sparkle's own dialogs may also change these preferences.
        observations = [\SPUUpdater.canCheckForUpdates, \.automaticallyChecksForUpdates,
                        \.automaticallyDownloadsUpdates].map { key in
            updater.observe(key) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        refresh()
    }

    private func refresh() {
        guard let updater = controller?.updater else { return }
        canCheck = updater.canCheckForUpdates
        automaticChecks = updater.automaticallyChecksForUpdates
        automaticDownloads = updater.automaticallyDownloadsUpdates
    }

    func setChecks(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
        refresh()
    }

    func setDownloads(_ enabled: Bool) {
        controller?.updater.automaticallyDownloadsUpdates = enabled
        refresh()
    }

    func check() {
        guard let controller, controller.updater.canCheckForUpdates else { return }
        controller.checkForUpdates(nil)
    }
}
