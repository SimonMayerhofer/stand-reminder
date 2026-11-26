import SwiftUI
import AppKit
import ServiceManagement

struct Countdown {
    var remaining: Int
    /// Counts down one second unless the user is away. Returns true only on the tick that reaches zero.
    mutating func tick(idle: Double, idleLimit: Double) -> Bool {
        guard remaining > 0, idle < idleLimit else { return false }
        remaining -= 1
        return remaining == 0
    }
}

@MainActor final class Model: ObservableObject {
    static let shared = Model()
    @Published var intervalMinutes: Int { didSet { UserDefaults.standard.set(intervalMinutes, forKey: "interval"); restart() } }
    @Published var idleMinutes: Int { didSet { UserDefaults.standard.set(idleMinutes, forKey: "idle") } }
    @Published var countdown = Countdown(remaining: 0)
    @Published var isIdle = false
    @Published var glowWidth: Double { didSet { UserDefaults.standard.set(glowWidth, forKey: "glowWidth"); flash() } }
    @Published var glowColor: Color { didSet { UserDefaults.standard.set(glowColor.hex, forKey: "glowColor"); flash() } }
    /// On: keep glowing until "Done" is clicked. Off: glow maxGlows times and restart the timer by itself.
    @Published var requireConfirm: Bool { didSet { UserDefaults.standard.set(requireConfirm, forKey: "requireConfirm"); restart() } }
    @Published var maxGlows: Int { didSet { UserDefaults.standard.set(maxGlows, forKey: "maxGlows") } }
    @Published var paused = false { didSet { paused ? glow.hide() : restart() } }
    var due: Bool { countdown.remaining == 0 && !paused }

    private let glow = GlowController()
    private var timer: Timer?

    init() {
        let d = UserDefaults.standard
        intervalMinutes = d.object(forKey: "interval") as? Int ?? 30
        idleMinutes = d.object(forKey: "idle") as? Int ?? 5
        glowWidth = d.object(forKey: "glowWidth") as? Double ?? 10
        glowColor = Color(hex: d.string(forKey: "glowColor") ?? "") ?? .orange
        requireConfirm = d.bool(forKey: "requireConfirm")
        maxGlows = d.object(forKey: "maxGlows") as? Int ?? 2
        restart()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func tick() {
        // ~0 = kCGAnyInputEventType: seconds since the last keyboard/mouse/trackpad input
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let limit = Double(idleMinutes * 60)
        isIdle = idle >= limit
        guard !paused, countdown.tick(idle: idle, idleLimit: limit) else { return }
        if requireConfirm {
            glow.play(glows: nil)
        } else {
            glow.play(glows: maxGlows)
            countdown.remaining = intervalMinutes * 60
        }
    }

    func restart() { countdown.remaining = intervalMinutes * 60; glow.hide() }

    /// Preview button: one glow, dim -> full -> dim. Picks a waiting reminder back up afterwards.
    func preview() { glow.play(glows: 1) { [self] in resumeIfDue() } }

    /// Settings change: full at once, then fades out (full -> dim) after the last change.
    func flash() { glow.flash { [self] in resumeIfDue() } }

    private func resumeIfDue() { if due { glow.play(glows: nil) } }

    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled {
        didSet {
            guard launchAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do { try launchAtLogin ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            catch { NSLog("Launch at login failed: \(error)") }
            if launchAtLogin != (SMAppService.mainApp.status == .enabled) { launchAtLogin.toggle() } // reflect real state
        }
    }
}

@MainActor final class GlowController {
    private var windows: [NSWindow] = []

    private var runID = 0 // bumps on every new sequence so stale animation callbacks stop

    var isShowing: Bool { !windows.isEmpty }

    /// Glows `glows` times (nil = until hidden): each glow fades dim -> full -> dim.
    func play(glows: Int?, then done: @escaping @MainActor () -> Void = {}) {
        if !isShowing { show() }
        runID += 1
        let id = runID
        windows.forEach { $0.alphaValue = 0 }
        step(id, left: glows, done: done)
    }

    private func step(_ id: Int, left: Int?, done: @escaping @MainActor () -> Void) {
        guard id == runID else { return }
        if let left, left <= 0 { hide(); done(); return }
        fade(to: 1, duration: 1.8) { [self] in
            guard id == runID else { return }
            fade(to: 0, duration: 1.8) { [self] in step(id, left: left.map { $0 - 1 }, done: done) }
        }
    }

    /// Full strength now; 1 s after the last call it fades out over 1.2 s.
    func flash(then done: @escaping @MainActor () -> Void = {}) {
        if !isShowing { show() }
        runID += 1
        let id = runID
        fade(to: 1, duration: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            guard id == runID else { return }
            fade(to: 0, duration: 1.2) { [self] in
                guard id == runID else { return }
                hide()
                done()
            }
        }
    }

    private func show() {
        hide()
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true // click-through: never blocks work
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            w.contentView = NSHostingView(rootView: GlowView())
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            windows.append(w)
        }
    }

    private func fade(to alpha: CGFloat, duration: Double, then done: @escaping @MainActor () -> Void = {}) {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            windows.forEach { $0.animator().alphaValue = alpha }
        }, completionHandler: { MainActor.assumeIsolated { done() } })
    }

    func hide() { runID += 1; windows.forEach { $0.orderOut(nil) }; windows = [] }
}

struct GlowView: View {
    @ObservedObject var m = Model.shared
    var body: some View {
        Rectangle()
            .strokeBorder(m.glowColor, lineWidth: m.glowWidth)
            .blur(radius: m.glowWidth * 1.4)
            .ignoresSafeArea()
    }
}

private let glowColors: [(name: String, color: Color)] = [
    ("Orange", .orange), ("Red", .red), ("Pink", .pink), ("Purple", .purple), ("Blue", .blue),
    ("Teal", .teal), ("Green", .green), ("Yellow", .yellow), ("White", .white),
]

struct Panel: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if m.due {
                Text("Time to change position").font(.headline)
            } else {
                Text("Next change in \(m.countdown.remaining / 60 + 1) min").font(.headline)
            }
            if m.isIdle { Text("Timer paused: you're away").font(.caption).foregroundStyle(.secondary) }

            HStack {
                Button(m.due ? "Done, I switched" : "Reset timer") { m.restart() }
                    .keyboardShortcut(.defaultAction)
                Button("Preview glow") { m.preview() }
            }

            Toggle("Pause reminders", isOn: $m.paused)
            Toggle("Keep glowing until I click Done", isOn: $m.requireConfirm)
            if !m.requireConfirm {
                Stepper("Glow \(m.maxGlows)× per reminder", value: $m.maxGlows, in: 1...10)
            }
            Toggle("Open at login", isOn: $m.launchAtLogin)

            Divider()
            Stepper("Change every \(m.intervalMinutes) min", value: $m.intervalMinutes, in: 5...120, step: 5)
            Stepper("Pause when away \(m.idleMinutes) min", value: $m.idleMinutes, in: 1...30)
            Divider()
            HStack {
                Text("Glow size")
                Slider(value: $m.glowWidth, in: 4...60)
            }
            // Swatches instead of ColorPicker: the system color panel doesn't work from a menu bar panel.
            HStack(spacing: 8) {
                ForEach(glowColors, id: \.name) { c in
                    Button { m.glowColor = c.color } label: {
                        Circle().fill(c.color).frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: m.glowColor.hex == c.color.hex ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .help(c.name)
                    .accessibilityLabel(c.name)
                }
            }
            Divider()

            Button("Quit") { NSApp.terminate(nil) }
        }
        .padding()
        .frame(width: 280)
    }
}

/// Menu bar labels ignore font sizes, so the icon and its small minutes number are drawn into one template image.
@MainActor func menuBarIcon(symbol: String, minutes: Int?) -> NSImage {
    let r = ImageRenderer(content: HStack(spacing: 1) {
        Image(systemName: symbol).font(.system(size: 14))
        if let minutes { Text("\(minutes)").font(.system(size: 9, weight: .semibold)).monospacedDigit() }
    })
    r.scale = NSScreen.main?.backingScaleFactor ?? 2
    let img = r.nsImage ?? NSImage()
    img.isTemplate = true // follows light/dark menu bar
    return img
}

/// Opening the app again (Finder, Spotlight, `open`) shows the panel in a window, in case the menu bar icon is hidden.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    @MainActor func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: Panel(m: Model.shared)))
            w.title = "StandReminder"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            window = w
        }
        window?.center()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        return false
    }
}

@main
struct StandReminderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model.shared

    init() {
        if CommandLine.arguments.contains("--selftest") { selfTest(); exit(0) }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(m: model)
        } label: {
            Image(nsImage: menuBarIcon(symbol: model.due ? "figure.walk" : "figure.stand",
                                       minutes: model.due || model.paused ? nil : model.countdown.remaining / 60 + 1))
        }
        .menuBarExtraStyle(.window)
    }
}

func selfTest() {
    var c = Countdown(remaining: 2)
    precondition(!c.tick(idle: 0, idleLimit: 300))
    precondition(!c.tick(idle: 400, idleLimit: 300), "away: no progress")
    precondition(c.remaining == 1)
    precondition(c.tick(idle: 0, idleLimit: 300), "fires at zero")
    precondition(!c.tick(idle: 0, idleLimit: 300), "fires only once")
    precondition(Color(hex: "#FF8A3D")!.hex == "#FF8A3D", "hex round-trip")
    precondition(Color(hex: "nope") == nil)
    print("selftest ok")
}

extension Color {
    /// "#RRGGBB" in sRGB, for storing the glow color in UserDefaults.
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .orange
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }

    init?(hex: String) {
        guard hex.count == 7, hex.first == "#", let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(.sRGB, red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
