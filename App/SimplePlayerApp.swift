import SwiftUI
import LocalAuthentication
import AVFoundation

@MainActor @Observable final class Privacy {
    var locked = false
    var working = false
    var warning: String?
    private var curtain: UIWindow?
    private var request: LAContext?
    private var hidden = false
    var isBackgrounded: Bool { hidden }

    init(enabled: Bool) { locked = enabled }

    func background(_ enabled: Bool) {
        hidden = true
        request?.invalidate()
        request = nil
        working = false
        warning = nil
        locked = enabled
        let cover = UIViewController()
        cover.view.backgroundColor = .systemBackground
        if let curtain {
            curtain.rootViewController = cover
            curtain.isHidden = false
            return
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = cover
        window.windowLevel = .alert + 5
        window.isHidden = false
        curtain = window
    }

    func foreground() {
        hidden = false
        if !locked { reveal(); return }
        if let curtain {
            curtain.rootViewController = UIHostingController(rootView: UnlockView(privacy: self))
            curtain.makeKeyAndVisible()
        }
    }

    private func reveal() {
        let scene = curtain?.windowScene
        curtain?.isHidden = true
        curtain = nil
        scene?.windows.first(where: { !$0.isHidden })?.makeKey()
    }

    func verify(_ done: @escaping () -> Void) {
        guard !working else { return }
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            warning = "请先在系统设置中启用设备密码或 Face ID。"
            return
        }
        request = context
        working = true
        warning = nil
        Task {
            let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "确认身份以访问本地播放器")) == true
            guard request === context, !hidden else { return }
            working = false
            request = nil
            if ok {
                locked = false
                reveal()
                done()
            } else { warning = "认证未完成，请重试。" }
        }
    }
}

struct UnlockView: View {
    let privacy: Privacy
    var body: some View {
        ContentUnavailableView {
            Label("播放器已锁定", systemImage: "lock.fill")
        } description: {
            if let message = privacy.warning { Text(message) }
        } actions: {
            Button("解锁") { privacy.verify { privacy.locked = false } }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(privacy.working)
        }
        .background(Color(uiColor: .systemBackground))
    }
}

@main @MainActor struct SimplePlayerApp: App {
    @Environment(\.scenePhase) private var scene
    @State private var prefs: Preferences
    @State private var library: Library
    @State private var session: Session
    @State private var privacy: Privacy
    @State private var showing = false
    @State private var deferred: URL?

    init() {
        #if DEBUG && targetEnvironment(simulator)
        let environment = ProcessInfo.processInfo.environment
        let testing = environment["SYNTHETIC_UI"] == "1" || environment["SYNTHETIC_VIDEO"] != nil
        let db = Library(inMemory: testing)
        let p: Preferences
        if testing {
            let domain = "SimplePlayer.SyntheticUITests"
            guard let isolated = UserDefaults(suiteName: domain) else {
                preconditionFailure("Cannot isolate simulator preferences")
            }
            isolated.removePersistentDomain(forName: domain)
            p = Preferences(defaults: isolated)
        } else {
            p = Preferences()
        }
        #else
        let p = Preferences()
        let db = Library()
        #endif
        _prefs = State(initialValue: p)
        _library = State(initialValue: db)
        _session = State(initialValue: Session(p, db))
        _privacy = State(initialValue: Privacy(enabled: p.lock))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Home(session: session, privacy: privacy, showing: $showing)
                    .opacity(privacy.locked ? 0 : 1)
                    .accessibilityHidden(privacy.locked)
                    .allowsHitTesting(!privacy.locked)
                if privacy.locked { UnlockView(privacy: privacy) }
            }
            .onOpenURL { url in
                guard url.isFileURL else { return }
                if privacy.locked { deferred = url }
                else { session.open(url); showing = true }
            }
            .onChange(of: privacy.locked) { _, locked in
                if !locked, let deferred {
                    session.open(deferred)
                    showing = true
                    self.deferred = nil
                }
            }
            .onChange(of: scene) { _, phase in
                if phase == .background { handleBackground() }
                if phase == .active {
                    privacy.foreground()
                    session.syncBrightness()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                handleBackground()
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
                if (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue {
                    session.interruption()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
                if (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    session.pause()
                }
            }
        }
    }

    private func handleBackground() {
        guard !privacy.isBackgrounded else { return }
        session.pause()
        privacy.background(prefs.lock)
    }
}
