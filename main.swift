import AppKit
import Darwin
import ServiceManagement

private final class DetailTrack: NSView {
    var remaining: Int? { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        track.fill()
        guard let remaining, remaining > 0 else { return }
        var fill = bounds
        fill.size.width *= CGFloat(remaining) / 100
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: fill, xRadius: min(radius, fill.width / 2), yRadius: radius).fill()
    }
}

private final class MenuHeader: NSView {
    override var isFlipped: Bool { true }
    private let title = NSTextField(labelWithString: "Weekly Codex allowance")
    private let amount = NSTextField(labelWithString: "")
    private let unit = NSTextField(labelWithString: "remaining")
    private let track = DetailTrack()
    private let firstLine = NSTextField(labelWithString: "")
    private let secondLine = NSTextField(labelWithString: "")

    private let divider = NSBox()
    private let balance = NSTextField(labelWithString: "")
    private let expiration = NSTextField(wrappingLabelWithString: "")
    private let coverage = NSTextField(labelWithString: "")

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 288, height: 190))
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = .secondaryLabelColor
        amount.font = .monospacedDigitSystemFont(ofSize: 32, weight: .semibold)
        unit.font = .systemFont(ofSize: 13, weight: .medium)
        unit.textColor = .secondaryLabelColor
        firstLine.font = .systemFont(ofSize: 12, weight: .regular)
        secondLine.font = .systemFont(ofSize: 11, weight: .regular)
        secondLine.textColor = .secondaryLabelColor
        divider.boxType = .separator
        balance.font = .systemFont(ofSize: 12, weight: .semibold)
        coverage.font = .systemFont(ofSize: 11)
        coverage.textColor = .secondaryLabelColor
        for view in [title, amount, unit, track, firstLine, secondLine, divider, balance, expiration, coverage] {
            addSubview(view)
        }
    }

    required init?(coder: NSCoder) { nil }

    func update(remaining: Int?, first: String, second: String, bank: BankDisplay) {
        amount.stringValue = remaining.map { "\($0)%" } ?? "—"
        unit.stringValue = remaining == nil ? "unavailable" : "remaining"
        track.remaining = remaining
        firstLine.stringValue = first
        secondLine.stringValue = second
        balance.stringValue = bank.heading
        expiration.stringValue = bank.expiringCount == 0 ? bank.detail : "•  " + bank.detail
        expiration.font = .systemFont(ofSize: 12, weight: bank.expiringCount == 0 ? .regular : .medium)
        expiration.textColor = bank.expiringCount == 0 ? .secondaryLabelColor : .labelColor
        coverage.stringValue = bank.coverage ?? ""
        let height = bank.detail.isEmpty ? 166 : 167 + expirationHeight
        setFrameSize(NSSize(width: frame.width, height: height + (bank.coverage == nil ? 0 : 17)))
        needsLayout = true
    }

    private var expirationHeight: CGFloat {
        let size = NSSize(width: bounds.width - 28, height: .greatestFiniteMagnitude)
        return ceil(expiration.cell?.cellSize(forBounds: NSRect(origin: .zero, size: size)).height ?? 17)
    }

    override func layout() {
        super.layout()
        let left: CGFloat = 14
        let width = bounds.width - 2 * left
        title.frame = NSRect(x: left, y: 8, width: width, height: 17)
        let numberWidth = ceil(amount.intrinsicContentSize.width)
        amount.frame = NSRect(x: left - 1, y: 28, width: numberWidth + 1, height: 41)
        unit.frame = NSRect(x: left + numberWidth + 4, y: 45, width: 110, height: 18)
        track.frame = NSRect(x: left + 2, y: 75, width: width - 4, height: 5)
        firstLine.frame = NSRect(x: left, y: 93, width: width, height: 17)
        secondLine.frame = NSRect(x: left, y: 111, width: width, height: 16)
        divider.frame = NSRect(x: left + 2, y: 133, width: width - 4, height: 1)
        balance.frame = NSRect(x: left, y: 144, width: width, height: 17)
        expiration.frame = NSRect(x: left, y: 163, width: width, height: expirationHeight)
        coverage.frame = NSRect(x: left, y: 164 + expirationHeight, width: width, height: 16)
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let reader = QuotaReader()
    private let header = MenuHeader()
    private let refreshItem = NSMenuItem(title: "Refresh Now", action: #selector(refresh), keyEquivalent: "r")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let isManaged = CommandLine.arguments.contains("--managed-login")
        || ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == "com.ensomniac.codex-meter"
    private var status: NSStatusItem!
    private var reading: AccountReading?
    private var problem: MeterError?
    private var fetching = false
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.autosaveName = "CodexMeter"
        if let button = status.button {
            button.imagePosition = .imageOnly
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        let info = NSMenuItem()
        info.view = header
        menu.addItem(info)
        menu.addItem(.separator())
        refreshItem.target = self
        menu.addItem(refreshItem)
        let options = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        let settings = NSMenu()
        settings.autoenablesItems = false
        loginItem.target = self
        settings.addItem(loginItem)
        let choose = NSMenuItem(title: "Choose Codex CLI…", action: #selector(chooseCLI), keyEquivalent: "")
        choose.target = self
        settings.addItem(choose)
        options.submenu = settings
        menu.addItem(options)
        let quit = NSMenuItem(title: "Quit Codex Meter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        status.menu = menu
        configureLogin()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        refresh()
    }

    private var installedInApplications: Bool {
        let location = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        return location.hasPrefix("/Applications/") || location.hasPrefix(
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path + "/")
    }

    private func configureLogin() {
        if !isManaged, installedInApplications, !UserDefaults.standard.bool(forKey: "ConfiguredLogin") {
            if SMAppService.mainApp.status == .notRegistered {
                try? SMAppService.mainApp.register()
            }
            UserDefaults.standard.set(true, forKey: "ConfiguredLogin")
        }
        updateLoginItem()
    }

    private func updateLoginItem() {
        let status = SMAppService.mainApp.status
        loginItem.title = status == .requiresApproval && !isManaged ? "Approve Launch at Login…" : "Launch at Login"
        loginItem.state = isManaged || status == .enabled ? .on : .off
        loginItem.isEnabled = !isManaged && installedInApplications
        loginItem.toolTip = isManaged ? "Managed by the service that started Codex Meter." : nil
    }

    @objc private func toggleLogin() {
        do {
            switch SMAppService.mainApp.status {
            case .enabled: try SMAppService.mainApp.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try SMAppService.mainApp.register()
            }
        } catch { NSAlert(error: error).runModal() }
        updateLoginItem()
    }

    @objc private func chooseCLI() {
        let panel = NSOpenPanel()
        panel.title = "Choose the Codex executable"
        panel.prompt = "Use Codex CLI"
        panel.showsHiddenFiles = true
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let file = panel.url else { return }
        guard FileManager.default.isExecutableFile(atPath: file.path) else {
            let alert = NSAlert()
            alert.messageText = "Choose an executable file"
            alert.informativeText = "In Terminal, run which codex to find the installed CLI."
            alert.runModal()
            return
        }
        UserDefaults.standard.set(file.path, forKey: "CodexCLIPath")
        reader.restart()
        refresh()
    }

    func menuWillOpen(_ menu: NSMenu) {
        updateLoginItem()
        render()
        if let reading, Date().timeIntervalSince(reading.checked) >= 60 { refresh() }
    }

    @objc private func refresh() {
        guard !fetching else { return }
        timer?.invalidate()
        fetching = true
        render()
        reader.read { [weak self] result in
            guard let self else { return }
            self.fetching = false
            switch result {
            case .success(let fresh):
                self.reading = fresh
                self.problem = nil
            case .failure(let error):
                self.problem = error
            }
            self.render()
            var delay: TimeInterval = 60
            if self.problem == nil, let reading = self.reading {
                let now = Date()
                let dates = reading.bank?.expirations(after: now) ?? []
                let thresholds = dates.map { $0.addingTimeInterval(-expirationNotice) }
                let boundaries = dates + thresholds + [reading.weekly?.reset].compactMap { $0 }
                if let next = boundaries.filter({ $0 > now }).min() {
                    delay = min(delay, max(0.1, next.timeIntervalSince(now)))
                }
            }
            let next = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.refresh() }
            self.timer = next
            RunLoop.main.add(next, forMode: .common)
        }
    }

    private func render() {
        let now = Date()
        let current = reading.flatMap { sample in
            now.timeIntervalSince(sample.checked) < 120 && problem == nil ? sample : nil
        }
        let weekly = current?.weekly.flatMap { $0.isCurrent(at: now) ? $0 : nil }
        let percentage = weekly?.remaining
        let resetIn = countdown(to: weekly?.reset, from: now)
        let bank = BankDisplay(current?.bank, at: now)
        let first: String
        let second: String
        if let current {
            first = weekly?.reset.map { "Resets " + $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) }
                ?? "Weekly reset time unavailable"
            second = fetching ? "Refreshing…" : "Updated " + current.checked.formatted(date: .omitted, time: .standard)
        } else {
            first = fetching ? "Checking your allowance…" : (problem?.message ?? "Waiting for Codex…")
            if let reading, let last = reading.weekly, last.isCurrent(at: now) {
                second = "Last reading \(last.remaining)% · " + reading.checked.formatted(.dateTime.month().day().hour().minute())
            } else {
                second = fetching ? "" : "Retrying automatically"
            }
        }
        header.update(remaining: percentage, first: first, second: second, bank: bank)
        refreshItem.isEnabled = !fetching
        let summary = percentage.map { "Weekly Codex allowance: \($0)% remaining" } ?? "Weekly Codex allowance unavailable"
        let description = [summary, first, bank.heading, bank.detail, bank.coverage ?? ""].filter { !$0.isEmpty }
        if let button = status.button {
            button.image = statusImage(remaining: percentage, resetIn: resetIn, bank: bank)
            button.toolTip = (description + [second]).filter { !$0.isEmpty }.joined(separator: "\n")
            button.setAccessibilityLabel(description.joined(separator: ". "))
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        reader.disconnect()
    }
}

if CommandLine.arguments.contains("--version") {
    print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development")
    exit(EXIT_SUCCESS)
}
signal(SIGPIPE, SIG_IGN)
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
private let delegate = AppDelegate()
application.delegate = delegate
application.run()
