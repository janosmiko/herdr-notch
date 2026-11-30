import AppKit
import SwiftUI

// The borderless window that carries the notch, and the pointer tracking that opens and closes it.

// MARK: - Window

final class Panel: NSPanel {
    /// True only while the hotkey holds the panel open. A click must not take the keyboard from the terminal.
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: Panel!
    var geo = Geometry(notchWidth: 190, notchHeight: 32)
    var screen: NSScreen!
    var windowLarge = false
    var leftAt: Date?          // when the pointer left the open panel
    var enteredAt: Date?       // when the pointer entered the closed notch
    var closedAt: Date?        // when the panel started closing
    var armed = true           // false after a click-through, until the pointer leaves the notch
    var keyboard = false       // the hotkey opened the panel, so the pointer leaving it does not close it
    var returnTo: NSRunningApplication?
    var lastWidth: CGFloat = 0
    var resizedAt: Date?
    var settings: NSWindow?
    let pinned = ProcessInfo.processInfo.environment["HERDR_NOTCH_OPEN"] != nil   // testing: stay open

    func applicationDidFinishLaunching(_ n: Notification) {
        layoutForScreen()
        panel = Panel(contentRect: smallFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: RootView(store: store, geo: geo))
        panel.orderFrontRegardless()
        store.start()
        if pinned { open() }
        Keys.register { [weak self] in self?.hotkey() }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            // Not `self?.key(e) ?? e`: that turns "consumed" (nil) back into the event, and AppKit beeps for it.
            guard let self else { return e }
            return self.key(e)
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            // A click in another app took the keyboard back.
            if let self, self.keyboard, self.store.expanded { self.store.expanded = false }
        }
        let t = Timer(timeInterval: 1.0 / 40, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        store.fullscreen = Fullscreen.on(screen)
        // NSWorkspace posts space changes on its own center, not on NotificationCenter.default.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let now = Fullscreen.on(self.screen)
            if now != self.store.fullscreen { withAnimation(Motion.open) { self.store.fullscreen = now } }
        }
        // The settings window writes the bar size to UserDefaults, so the notch follows each slider step.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let hide = UserDefaults.standard.bool(forKey: "hideWhenIdle")
            if hide != self.store.hideWhenIdle { withAnimation(Motion.open) { self.store.hideWhenIdle = hide } }
            let old = self.geo
            self.layoutForScreen()
            guard self.geo != old else { return }
            (self.panel.contentView as? NSHostingView<RootView>)?.rootView = RootView(store: self.store, geo: self.geo)
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.layoutForScreen()
            self.panel.contentView = NSHostingView(rootView: RootView(store: self.store, geo: self.geo))
            self.panel.setFrame(self.windowLarge ? self.largeFrame : self.smallFrame, display: true)
        }
    }

    func layoutForScreen() {
        // NSScreen.main is the screen with the focused window, so it moves. screens[0] is the menu-bar screen.
        screen = NSScreen.screens[0]
        let top = screen.safeAreaInsets.top
        if top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            geo = Geometry(notchWidth: screen.frame.width - l.width - r.width, notchHeight: top)
        } else {
            geo = Geometry(notchWidth: Geometry.headlineWidth, notchHeight: max(24, screen.frame.maxY - screen.visibleFrame.maxY),
                           hasNotch: false)
        }
        geo.applyBar(.standard)
    }

    func topRect(width: CGFloat, height: CGFloat) -> NSRect {
        NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
    }
    /// The window while closed: just the notch and its two counters.
    var smallFrame: NSRect {
        topRect(width: geo.closedWidth(ear: Geometry.wideEar) + 16, height: geo.notchHeight + Geometry.announceHeight + 10)
    }
    /// The window while open: the panel, a detail card's width on each side so the panel stays centred, and shadow room.
    var largeFrame: NSRect {
        topRect(width: Geometry.traceWidth + 2 * (Geometry.cardGap + Geometry.cardWidth + Geometry.margin),
                height: geo.detach + Geometry.maxPanelHeight + Geometry.margin)
    }
    /// Where the detail card sits, including the gap back to the panel so the pointer can cross it.
    var cardRect: NSRect {
        NSRect(x: screen.frame.midX + store.panelWidth / 2, y: screen.frame.maxY - geo.detach - store.cardHeight,
               width: Geometry.cardGap + Geometry.cardWidth, height: store.cardHeight)
    }

    func open() {
        closedAt = nil; leftAt = nil
        lastWidth = store.panelWidth; resizedAt = nil
        store.announcement = nil
        windowLarge = true
        panel.setFrame(largeFrame, display: true)
        // Re-centre the closed notch in the bigger window now. Otherwise the open animation slides it in from the left.
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.ignoresMouseEvents = false
        store.poll()
        DispatchQueue.main.async { self.store.expanded = true }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    func showSettings() {
        if settings == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 150), styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
            w.title = "Herdr Notch"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: BarSettings(notchHeight: geo.notchHeight))
            w.center()
            settings = w
        }
        // An accessory app does not come to the front by itself, so the window would open behind the terminal.
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    func hotkey() {
        if store.expanded { closeFromKeyboard(); return }
        returnTo = NSWorkspace.shared.frontmostApplication
        keyboard = true
        panel.takesKeys = true
        open()
        panel.makeKey()
        DispatchQueue.main.async { self.store.moveSelection(by: 0) }
    }

    /// Closes the panel and gives the keyboard back to the app that had it.
    func closeFromKeyboard() {
        store.expanded = false
        if keyboard { returnTo?.activate() }
    }

    func key(_ e: NSEvent) -> NSEvent? {
        guard keyboard, panel.isKeyWindow else { return e }
        switch Keys.action(chars: e.charactersIgnoringModifiers ?? "", keyCode: e.keyCode, control: e.modifierFlags.contains(.control)) {
        case .down: store.moveSelection(by: 1)
        case .up: store.moveSelection(by: -1)
        case .open: store.openSelected()
        case .close: closeFromKeyboard()
        case .pick(let n): store.openRow(n)
        case .toggleView: store.toggleView()
        case nil: break
        }
        return nil
    }

    func tick() {
        let m = NSEvent.mouseLocation
        let notch = topRect(width: store.middleWidth(geo) + 2 * (store.hasEars ? store.earWidth : 0), height: geo.notchHeight)

        if store.expanded {
            if pinned { return }
            // Includes the strip between the notch and the floating panel, so the pointer can travel down into it.
            let body = topRect(width: store.panelWidth, height: geo.detach + store.panelHeight(geo))
            let onCard = store.hoveredID != nil && cardRect.insetBy(dx: -6, dy: -10).contains(m)
            let inside = body.insetBy(dx: -14, dy: -14).contains(m) || onCard
            // Clicks outside the drawn shapes go to whatever is underneath.
            panel.ignoresMouseEvents = !(body.contains(m) || onCard)
            if store.panelWidth != lastWidth { lastWidth = store.panelWidth; resizedAt = Date() }
            if keyboard || inside || NSEvent.pressedMouseButtons != 0 { leftAt = nil; return }
            if leftAt == nil { leftAt = Date() }
            let delay = Motion.closeDelay(sinceResize: resizedAt.map { Date().timeIntervalSince($0) })
            if Date().timeIntervalSince(leftAt!) > delay { leftAt = nil; store.expanded = false }
            return
        }

        if windowLarge {                       // closing: let the animation finish, then give the screen back
            if closedAt == nil {
                closedAt = Date(); panel.ignoresMouseEvents = true; armed = !notch.contains(m)
                keyboard = false; panel.takesKeys = false; panel.resignKey()
                store.clearHover()
                store.markLooked()
            }
            if Date().timeIntervalSince(closedAt!) > 0.45 {
                windowLarge = false; closedAt = nil
                panel.setFrame(smallFrame, display: true)
            }
        }

        if !notch.contains(m) { armed = true; enteredAt = nil; return }
        guard armed, NSEvent.pressedMouseButtons == 0 else { return }
        if enteredAt == nil { enteredAt = Date() }
        if Date().timeIntervalSince(enteredAt!) > 0.07 { enteredAt = nil; open() }   // a short dwell, so passing over doesn't open it
    }
}
