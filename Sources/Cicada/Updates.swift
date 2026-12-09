import AppKit
@preconcurrency import UserNotifications

@MainActor
final class Updates: ObservableObject {
    enum Check { case idle, checking, upToDate, failed }

    @Published private(set) var update: UpdateChecker.Update?
    @Published private(set) var check = Check.idle
    @Published private(set) var lastChecked: Date?
    @Published private(set) var progress: Double?
    @Published var failure: String?
    @Published private(set) var waiting = false
    private(set) var installing = false
    private(set) var download: Task<Void, Never>?
    private var requested: UpdateChecker.Update?
    private var staged: URL?
    typealias Prepare = @MainActor (UpdateChecker.Update, @escaping (Double) -> Void) async throws -> URL
    private let prepare: Prepare
    private let apply: @MainActor (URL) throws -> Void

    init(prepare: @escaping Prepare = Updater.prepare, apply: @escaping @MainActor (URL) throws -> Void = Updater.apply) {
        self.prepare = prepare
        self.apply = apply
    }

    private(set) lazy var checker: UpdateChecker = UpdateChecker { [weak self] in
        guard let self else { return }
        self.update = self.requested ?? $0
        self.lastChecked = self.checker.lastChecked
        self.notifyIfDue()
    }
    var busy: () -> Bool = { false }
    private var started = false

    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    func start() {
        lastChecked = checker.lastChecked
        guard !DevBuild.isDev || UpdateChecker.customFeed != nil else { return }
        started = true
        checker.start()
    }

    func panelOpened() {
        guard started, check != .checking else { return }
        Task { await checker.checkIfDue(after: UpdateChecker.stale) }
    }

    static func checkedAgo(_ date: Date, now: Date = Date()) -> String {
        let s = max(0, now.timeIntervalSince(date))
        if s < 60 { return L("刚刚查过") }
        if s < 3600 { return L("\(Int(s / 60)) 分钟前查过") }
        if s < 86_400 { return L("\(Int(s / 3600)) 小时前查过") }
        return L("\(Int(s / 86_400)) 天前查过")
    }

    private var notified: String? {
        get { UserDefaults.standard.string(forKey: "updateNotified") }
        set { UserDefaults.standard.set(newValue, forKey: "updateNotified") }
    }

    nonisolated static func shouldNotify(_ version: String, notified: String?, busy: Bool) -> Bool {
        !busy && version != notified
    }

    func notifyIfDue() {
        let center = UNUserNotificationCenter.current()
        guard let update else {
            center.removeDeliveredNotifications(withIdentifiers: ["update"])
            return
        }
        guard requested == nil, Self.shouldNotify(update.version, notified: notified, busy: busy()) else {
            debugLog("update: \(update.version) not notified (told \(notified ?? "-"), busy \(busy()))")
            return
        }
        notified = update.version
        let content = UNMutableNotificationContent()
        content.title = L("Thoth 有新版本 \(update.version)")
        content.body = L("点按安装，完成后自动重新打开")
        content.userInfo = ["update": update.version]
        let request = UNNotificationRequest(identifier: "update", content: content, trigger: nil)
        let version = update.version
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { debugLog("update: notification not allowed"); return }
            UNUserNotificationCenter.current().add(request) { error in
                debugLog(error.map { "update: notification not shown: \($0)" } ?? "update: notified \(version)")
            }
        }
    }

    func checkNow() {
        guard check != .checking else { return }
        check = .checking
        Task {
            let reached = await checker.check()
            check = update != nil ? .idle : reached ? .upToDate : .failed
            try? await Task.sleep(for: .seconds(4))
            if check != .checking { check = .idle }
        }
    }

    func install() {
        if let update { request(update) }
    }

    func request(_ update: UpdateChecker.Update) {
        guard requested == nil else { return }
        requested = update
        failure = nil
        resumeIfReady()
    }

    func resumeIfReady() {
        guard let update = requested, !installing, download == nil else { return }
        if busy() {
            if !waiting { waiting = true }
            return
        }
        waiting = false
        if let staged {
            installing = true
            do { try apply(staged) } catch { failed(error, update) }
            return
        }
        progress = 0
        download = Task {
            do {
                let work = try await prepare(update) { [weak self] fraction in
                    if self?.progress != nil { self?.progress = fraction }
                }
                guard requested != nil else { try? FileManager.default.removeItem(at: work); return }
                staged = work
                progress = nil
                download = nil
                resumeIfReady()
            } catch {
                failed(error, update)
            }
        }
    }

    private func failed(_ error: Error, _ update: UpdateChecker.Update) {
        debugLog("update install failed: \(error.localizedDescription)")
        if let staged { try? FileManager.default.removeItem(at: staged) }
        staged = nil
        requested = nil
        download = nil
        installing = false
        progress = nil
        failure = error.localizedDescription
        NSWorkspace.shared.open(update.url)
    }

    func appWillQuit() {
        guard !installing else { return }
        requested = nil
        if let staged { try? FileManager.default.removeItem(at: staged) }
        staged = nil
    }
}
