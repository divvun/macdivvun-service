import AppKit
import OSLog
import Sentry

let log = Logger(subsystem: "no.divvun.MacDivvun", category: "service")

enum Service {
    private static let environment = ProcessInfo.processInfo.environment

    /// The name every language is offered to macOS under. An installed bundle's
    /// Info.plist has the same one as `NSSpellChecker`, or macOS does not see it.
    static let vendor = environment["MACDIVVUN_VENDOR"] ?? "MacDivvun"

    /// Whether this is a build being tried beside an installed MacDivvun, under
    /// a name of its own.
    static let isTrial = environment["MACDIVVUN_VENDOR"] != nil

    /// Where languages are looked for.
    static let folders = environment["MACDIVVUN_SERVICES"]
        .map { [URL(fileURLWithPath: $0, isDirectory: true)] } ?? ServicesFolder.all
}

// MacDivvunRunner is wired in via Info.plist's NSPrincipalClass key — that's how AppKit
// finds our custom NSApplication subclass when main.swift calls NSApplicationMain.
final class MacDivvunRunner: NSApplication {
    private let appDelegate = AppDelegate()

    override init() {
        super.init()
        self.delegate = appDelegate
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let server = NSSpellServer()
    private let proofers: Proofers
    private let delegate: SpellServerDelegate
    private var registered: Set<String> = []
    private var watcher: BundlesWatcher?
    private var prefsObserver: IgnoredRulesObserver?

    // Feedback surfaces
    private var statusItem: NSStatusItem?
    private var overlay: FeedbackOverlay?
    private var markObserver: MarkObserver?
    private var currentMark: AccessibilityClient.Mark?

    override init() {
        let ignoredRules = IgnoredRulesStore()
        proofers = Proofers(folders: Service.folders, ignoredErrors: ignoredRules.ignored(for:))
        delegate = SpellServerDelegate(proofers: proofers)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        startSentry()
        server.delegate = delegate

        log.info("Looking for languages in \(Service.folders.map(\.path), privacy: .public)")
        refreshLanguages()
        watcher = BundlesWatcher(folders: Service.folders) { [weak self] in self?.refreshLanguages() }
        watcher?.start()

        prefsObserver = IgnoredRulesObserver { [weak self] in self?.proofers.updateIgnoredErrors() }
        prefsObserver?.start()

        installStatusItem()
        if Feedback.endpoint != nil {
            installOverlay()
            installMarkObserver()
        }

        log.info("\(Service.vendor, privacy: .public) running")
        server.run()
    }

    /// A name stays registered once its language is gone, as `NSSpellServer`
    /// cannot take it back. macOS stops offering the language all the same, when
    /// its bundle goes, and until then nothing in it is found wrong.
    private func refreshLanguages() {
        proofers.refresh()
        for name in proofers.names.subtracting(registered).sorted() {
            if server.registerLanguage(name, byVendor: Service.vendor) {
                registered.insert(name)
            } else {
                log.error("macOS did not register \(name, privacy: .public); another \(Service.vendor, privacy: .public) may be running")
            }
        }
    }

    // MARK: - Feedback surfaces

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "a.book.closed",
                                     accessibilityDescription: Service.vendor)
        let menu = NSMenu()
        if Feedback.endpoint != nil {
            menu.addItem(withTitle: "Report a Suggestion…", action: #selector(reportFromStatus), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Open Preferences…", action: #selector(openPrefs), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MacDivvun", action: #selector(quit), keyEquivalent: "q").target = self
        item.menu = menu
        statusItem = item
    }

    private func installOverlay() {
        overlay = FeedbackOverlay()
        overlay?.bindAction { [weak self] in self?.openFeedback(from: self?.currentMark) }
    }

    private func installMarkObserver() {
        markObserver = MarkObserver { [weak self] mark in
            self?.applyMark(mark)
        }
        markObserver?.start()
    }

    private func applyMark(_ mark: AccessibilityClient.Mark?) {
        currentMark = mark
        if let mark = mark {
            overlay?.show(below: mark.screenBounds)
        } else {
            overlay?.hide()
        }
    }

    @objc private func reportFromStatus() {
        openFeedback(from: currentMark)
    }

    @objc private func openPrefs() {
        let url = URL(string: "macdivvun://open")!
        NSWorkspace.shared.open(url)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func openFeedback(from mark: AccessibilityClient.Mark?) {
        var prefill = FeedbackPrefill(kind: .suggestion)
        if let mark = mark {
            prefill.word = mark.word
            prefill.paragraph = mark.paragraph
            prefill.markKind = mark.kind
            prefill.appBundleID = mark.appBundleID
        } else {
            prefill.appBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
        NSWorkspace.shared.open(FeedbackURL.build(prefill))
    }

    func applicationWillTerminate(_ notification: Notification) {
        log.info("\(Service.vendor, privacy: .public) stopped")
    }

    private func startSentry() {
        guard !Service.isTrial, let dsn = Bundle.main.infoDictionary?["SENTRY_DSN"] as? String, !dsn.isEmpty else {
            log.notice("Crashes are not reported")
            return
        }
        SentrySDK.start { options in
            options.dsn = dsn
            options.enableAutoSessionTracking = true
        }
        log.info("Sentry started")
    }
}
