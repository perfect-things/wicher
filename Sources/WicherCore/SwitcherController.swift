import AppKit
import Carbon.HIToolbox

/// Where a session's windows come from: `WindowEnumerator`, or a fake in
/// tests. Scoped to `SwitcherController`'s needs.
protocol WindowSource: AnyObject {
    @MainActor func enumerate() -> Enumeration
    @MainActor func latestSnapshot() -> Enumeration?
    @MainActor func noteFrontmost(pid: pid_t)
}

extension WindowEnumerator: WindowSource {}

/// Orchestrates a switcher session: summon/advance (with an optional pre-show
/// delay), hold-to-repeat, event monitors, and commit-on-modifier-release —
/// all without an event tap.
///
/// What is on offer and what is selected lives in `SwitcherSession`; turning
/// that into views lives in the profile's `SwitcherContentView` (List or Icons). This class wires the two to
/// hot keys, monitors and the panel.
@MainActor
final class SwitcherController: NSObject, SwitcherRowViewDelegate {
    private let panel = SwitcherPanel()
    private let listView = SwitcherListView()
    private let gridView = SwitcherIconGridView()
    /// The view for the current (or last) session's layout.
    private var contentView: SwitcherContentView

    private let windows: WindowSource
    private let settings: Settings
    private let activate: @MainActor (WindowInfo) -> Void
    /// The modifier keys physically held now (`NSEvent.modifierFlags`).
    private let heldModifiers: @MainActor () -> NSEvent.ModifierFlags
    /// The frontmost app's pid when a session opens.
    private let frontmostPID: @MainActor () -> pid_t?

    /// Non-nil exactly while a session is active.
    private(set) var session: SwitcherSession?
    private var panelShown = false
    private var hoverGate = HoverGate(pointer: .zero)
    private var pendingShow: DispatchWorkItem?
    /// The screen the session opened on. Fixed for the session, so a live
    /// refresh resizes the panel in place instead of chasing the mouse.
    private var sessionScreen: NSScreen?

    /// Called for ⌘, in the panel, after the session is cancelled.
    var onOpenSettings: () -> Void = {}

    private var localMonitor: Any?
    private var globalMonitor: Any?
    /// Polls the real modifier state while a hot-key session is open. The
    /// monitors see a release only if they were installed before it happened
    /// and the event reached them; a summon that had to scan synchronously,
    /// or a busy main thread, can lose it and leave the panel up.
    private var releaseWatchdog: Timer?
    private let releaseWatchdogInterval: TimeInterval = 0.25

    // Auto-repeat while the trigger is held down.
    private var holdDirection: Int?
    private var holdTimer: Timer?
    private var holdStart = Date()
    private let holdInitialDelay: TimeInterval = 0.30
    private let holdRepeatInterval: TimeInterval = 0.05

    init(windows: WindowSource = WindowEnumerator.shared,
         settings: Settings = .shared,
         activate: @escaping @MainActor (WindowInfo) -> Void = WindowActivator.activate,
         heldModifiers: @escaping @MainActor () -> NSEvent.ModifierFlags = { NSEvent.modifierFlags },
         frontmostPID: @escaping @MainActor () -> pid_t? = {
             NSWorkspace.shared.frontmostApplication?.processIdentifier
         }) {
        self.windows = windows
        self.settings = settings
        self.activate = activate
        self.heldModifiers = heldModifiers
        self.frontmostPID = frontmostPID
        contentView = listView
        super.init()
        listView.rowDelegate = self
        gridView.rowDelegate = self
        panel.contentView = listView
        NotificationCenter.default.addObserver(self, selector: #selector(windowsRefreshed),
                                               name: WindowEnumerator.didRefresh, object: windows)
    }

    /// A background scan finished. If the panel is up, show the fresh state —
    /// new titles, windows opened or closed since summon — without losing the
    /// user's place. Not before the panel is shown: a quick tap must switch to
    /// exactly the window that was preselected.
    @objc private func windowsRefreshed() {
        guard panelShown, let latest = windows.latestSnapshot(),
              session?.update(enumeration: latest) == true else { return }
        renderRows()
        updateSelectionHighlight()
    }

    // MARK: - Entry points

    /// Builds and lays out everything a first session would — row and cell
    /// views, fonts, the glass, and the SwiftUI-hosted highlight — in the
    /// hidden panel, so the first ⌥Tab after launch costs what the second
    /// does. SwiftUI's first hosting view alone is tens of milliseconds, and
    /// that bill otherwise lands between the hot key and the panel.
    func warmUp() {
        guard session == nil else { return }
        let icon = NSApp.applicationIconImage
        let sample = (0..<2).map {
            WindowInfo(pid: 0, bundleID: nil, appName: "Wicher", appIcon: icon, title: "Warm-up \($0)",
                       axWindow: nil, isMinimized: false, isAppHidden: false)
        }
        let rows: [DisplayRow] = [.item(sample[0], []), .separator, .item(sample[1], [], note: "Minimized")]
        let screen = NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900)
        for view in [listView, gridView] as [SwitcherContentView] {
            panel.contentView = view
            view.beginSession(screenSize: screen)
            view.render(rows)
            panel.setFrame(NSRect(origin: .zero, size: view.preferredWindowSize), display: false)
            view.highlight(rowIndex: 0)
            view.layoutSubtreeIfNeeded()
            view.clear()
        }
        panel.contentView = contentView
    }

    /// Menu entry point: open the switcher (no hold behavior).
    func summon(profile: SwitcherProfile, forward: Bool) {
        if session != nil {
            advance(by: forward ? 1 : -1)
        } else {
            beginSession(profile: profile, forward: forward, held: false)
        }
    }

    /// Hot-key entry point. `pressed` is true on key-down, false on key-up, so
    /// we can auto-repeat while the key is held and stop when it is released.
    func hotKey(profile: SwitcherProfile, forward: Bool, pressed: Bool) {
        let dir = forward ? 1 : -1
        if pressed {
            // Guard against any OS-generated repeat presses: clamp, keep timer.
            if session != nil, holdDirection == dir {
                advance(by: dir, wrap: false)
                return
            }
            holdDirection = dir
            if session != nil {
                advance(by: dir, wrap: true) // a fresh discrete press wraps
                startHoldTimer()
            } else {
                beginSession(profile: profile, forward: forward, held: true)
            }
        } else {
            if holdDirection == dir {
                holdDirection = nil
                stopHoldTimer()
            }
        }
    }

    // MARK: - Session lifecycle

    /// `held`: opened by a hot key whose modifiers are being held, so their
    /// release commits. The menu entry point holds nothing.
    private func beginSession(profile: SwitcherProfile, forward: Bool, held: Bool) {
        sessionScreen = screenWithMouse() ?? NSScreen.main
        contentView = profile.layout == .icons ? gridView : listView
        if panel.contentView !== contentView { panel.contentView = contentView }
        contentView.beginSession(screenSize: screenFrame.size)
        let activeAppPID = frontmostPID()
        // Make sure the window currently in front is the most-recent one, so a
        // quick tap selects the genuine previous window (see SwitcherSession.init).
        if let pid = activeAppPID { windows.noteFrontmost(pid: pid) }
        session = SwitcherSession(profile: profile,
                                  enumeration: windows.enumerate(),
                                  activeAppPID: activeAppPID,
                                  display: displayLayout(),
                                  exceptions: ExceptionRules(settings.exceptionRules),
                                  forward: forward)
        if let session { settings.noteSeenApps(in: session.rows) }
        contentView.setQuery("")
        // Without Accessibility trust, every row comes from the CGWindowList
        // fallback, which has no titles — say so rather than silently listing
        // bare app names.
        contentView.setNotice(AXIsProcessTrusted()
            ? nil
            : "Accessibility access is off — window titles unavailable. Re-enable Wicher in System Settings.")

        panelShown = false
        startMonitors()
        if held {
            // Released while the snapshot was being built: commit now, as a
            // quick tap would.
            guard triggerHeld() else { commit(); return }
            startReleaseWatchdog()
        }

        let delay = settings.showDelayMs
        if delay <= 0 {
            showPanelNow()
        } else {
            let work = DispatchWorkItem { [weak self] in self?.showPanelNow() }
            pendingShow = work
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay), execute: work)
        }
    }

    private func showPanelNow() {
        guard session != nil, !panelShown else { return }
        // A refresh that finished during the show-delay was held back (see
        // `windowsRefreshed`); take it now — it is often the summon's own scan,
        // with the Dock's badges — keeping the selection by window.
        if let latest = windows.latestSnapshot() { _ = session?.update(enumeration: latest) }
        renderRows()
        panel.makeKeyAndOrderFront(nil)
        panelShown = true
        hoverGate = HoverGate(pointer: NSEvent.mouseLocation)
        updateSelectionHighlight()
        if holdDirection != nil { startHoldTimer() }
    }

    private func endSession() {
        pendingShow?.cancel()
        pendingShow = nil
        stopHoldTimer()
        holdDirection = nil
        stopMonitors()
        releaseWatchdog?.invalidate()
        releaseWatchdog = nil
        if panelShown { panel.orderOut(nil) }
        contentView.clear()
        session = nil
        sessionScreen = nil
        panelShown = false
    }

    private func commit() {
        guard let session else { return }
        let target = session.selectedWindow
        endSession()
        if let target { activate(target) }
    }

    private func cancel() { endSession() }

    // MARK: - Monitors

    private func startMonitors() {
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .scrollWheel]) { [weak self] event in
            self?.handleLocal(event) ?? event
        }
        // Global monitor: observes events routed to *other* apps. Needed while
        // the panel is not yet key (during the show-delay) to catch the trigger
        // modifier being released, and to dismiss on an outside click.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .flagsChanged]) { [weak self] event in
            guard let self else { return }
            if event.type == .flagsChanged {
                self.modifiersChanged(event.modifierFlags)
            } else {
                self.cancel()
            }
        }
    }

    private func stopMonitors() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }

    /// A modifier went down or up: releasing the active profile's trigger
    /// modifiers commits.
    func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
        guard let trigger = session?.profile.combo.eventModifierFlags, !trigger.isEmpty,
              !flags.contains(trigger) else { return }
        commit()
    }

    /// Whether the trigger's modifiers are physically held right now — read
    /// from the hardware state, not from an event that may never arrive.
    private func triggerHeld() -> Bool {
        guard let trigger = session?.profile.combo.eventModifierFlags, !trigger.isEmpty else { return true }
        return heldModifiers().contains(trigger)
    }

    private func startReleaseWatchdog() {
        let timer = Timer(timeInterval: releaseWatchdogInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {   // added to RunLoop.main
                guard let self, self.session != nil, !self.triggerHeld() else { return }
                self.commit()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseWatchdog = timer
    }

    private func handleLocal(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .flagsChanged:
            modifiersChanged(event.modifierFlags)
            return event
        case .scrollWheel:
            // Horizontal scrolling too, for the Icons layout's single row.
            let delta = event.deltaY != 0 ? event.deltaY : event.deltaX
            if panelShown, settings.selectOnScroll, delta != 0 {
                advance(by: delta < 0 ? 1 : -1)
                return nil
            }
            return event
        case .keyDown:
            handleKeyDown(event)
            return nil // swallow every key while a session is active (no beeps)
        default:
            return event
        }
    }

    private func handleKeyDown(_ event: NSEvent) {
        let command = SwitcherCommand.from(keyCode: Int(event.keyCode),
                                           modifiers: event.modifierFlags,
                                           trigger: session?.profile.combo.eventModifierFlags ?? [],
                                           chars: event.charactersIgnoringModifiers)
        if let command { perform(command) }
    }

    func perform(_ command: SwitcherCommand) {
        switch command {
        case .openSettings:
            cancel()
            onOpenSettings()
        case .cancelOrClear:
            if session?.clearQuery() == true { queryChanged() } else { cancel() }
        case .commit:
            commit()
        case let .advance(step):
            advance(by: step)
        case let .moveRows(step):
            moveRows(by: step)
        case .deleteBackward:
            if session?.deleteBackward() == true { queryChanged() }
        case let .type(character):
            session?.appendToQuery(character)
            queryChanged()
        }
    }

    // MARK: - Selection

    private func queryChanged() {
        guard let session else { return }
        contentView.setQuery(session.query)
        if panelShown {
            renderRows()
            updateSelectionHighlight()
        } else {
            showPanelNow()
        }
    }

    private func advance(by step: Int, wrap: Bool = true) {
        session?.advance(by: step, wrap: wrap)
        if panelShown { updateSelectionHighlight() }
    }

    /// Up/Down: to the nearest icon in the other row of the Icons layout;
    /// elsewhere, like Right/Left.
    private func moveRows(by step: Int) {
        guard let session, let current = session.selectedRowIndex,
              let target = contentView.rowIndex(from: current, movingRows: step) else {
            advance(by: step)
            return
        }
        guard target != current else { return }
        self.session?.select(rowIndex: target)
        if panelShown { updateSelectionHighlight() }
    }

    private func updateSelectionHighlight() {
        contentView.highlight(rowIndex: session?.selectedRowIndex)
    }

    // MARK: - Auto-repeat while held

    private func startHoldTimer() {
        guard panelShown, holdDirection != nil else { return }
        stopHoldTimer()
        holdStart = Date()
        holdTimer = Timer.scheduledTimer(withTimeInterval: holdRepeatInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {   // scheduled on the main run loop
                guard let self, self.panelShown, let dir = self.holdDirection else { return }
                // Honor an initial delay before the auto-repeat kicks in.
                if Date().timeIntervalSince(self.holdStart) < self.holdInitialDelay { return }
                // Auto-repeat clamps at the ends; explicit presses wrap.
                self.advance(by: dir, wrap: false)
            }
        }
    }

    private func stopHoldTimer() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    // MARK: - Panel

    /// Renders the session's rows, then sizes the panel to them and centers it
    /// on the screen with the mouse. Both dimensions come from the view: the
    /// Icons layout's width follows the number of icons.
    private func renderRows() {
        guard let session else { return }
        contentView.render(session.rows)

        let frame = screenFrame
        let size = contentView.preferredWindowSize
        let origin = NSPoint(x: frame.midX - size.width / 2,
                             y: frame.midY - size.height / 2)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        // The window shadow is cached from the previous opaque shape; without
        // this it keeps the old (or square) outline after a resize.
        panel.invalidateShadow()
    }

    private var screenFrame: NSRect {
        sessionScreen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    /// Every display's bounds in CG global coordinates — the ones CGWindowList
    /// bounds use, so no flipping from `NSScreen` frames — and the session's.
    private func displayLayout() -> DisplayLayout? {
        func bounds(_ screen: NSScreen) -> CGRect? {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            return (screen.deviceDescription[key] as? NSNumber).map { CGDisplayBounds($0.uint32Value) }
        }
        guard let sessionScreen, let current = bounds(sessionScreen) else { return nil }
        return DisplayLayout(displays: NSScreen.screens.compactMap(bounds), current: current)
    }

    private func screenWithMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    // MARK: - SwitcherRowViewDelegate

    /// The view is told about every real hover (the Icons layout titles the
    /// hovered window); it selects only with "Change selection on mouse hover".
    func rowHovered(displayIndex: Int) {
        guard hoverGate.accept(pointer: NSEvent.mouseLocation) else { return }
        contentView.setHovered(rowIndex: displayIndex)
        guard settings.selectOnHover, session?.select(rowIndex: displayIndex) == true else { return }
        updateSelectionHighlight()
    }

    func rowUnhovered(displayIndex: Int) {
        contentView.setHovered(rowIndex: nil, ifHovering: displayIndex)
    }

    func rowClicked(displayIndex: Int) {
        guard session?.select(rowIndex: displayIndex) == true else { return }
        commit()
    }
}

/// Tells a real hover from a row arriving under a still pointer.
///
/// `mouseEntered` also fires when the panel opens under the pointer, or a live
/// refresh re-lays out the rows beneath it; selecting then would jump the
/// selection without the user touching the mouse. So a hover counts only if
/// the pointer has moved since the last one (or since the panel opened).
struct HoverGate {
    private var pointer: NSPoint

    init(pointer: NSPoint) { self.pointer = pointer }

    mutating func accept(pointer new: NSPoint) -> Bool {
        defer { pointer = new }
        return new != pointer
    }
}
