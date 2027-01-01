import SwiftUI
import LocalAuthentication
import AVFoundation

@MainActor @Observable final class Privacy {
    private(set) static var isCurrentlyLocked = false
    var locked = false {
        didSet {
            Self.isCurrentlyLocked = locked
            if locked != oldValue { ScreenOrientation.refreshSupportedOrientations() }
        }
    }
    var working = false
    var warning: String?
    private var curtain: UIWindow?
    private weak var previousKeyWindow: UIWindow?
    private var request: LAContext?
    private var hidden = false
    var isBackgrounded: Bool { hidden }

    init(enabled: Bool) {
        locked = enabled
        Self.isCurrentlyLocked = enabled
    }

    private var applicationScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.session.role == .windowApplication }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first
    }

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
            if previousKeyWindow == nil {
                previousKeyWindow = curtain.windowScene?.windows.first(where: { $0 !== curtain && !$0.isHidden && $0.isKeyWindow && $0.windowLevel == .normal })
            }
            curtain.rootViewController = cover
            curtain.isHidden = false
            return
        }
        guard let scene = applicationScene else { return }
        previousKeyWindow = scene.windows.first(where: { !$0.isHidden && $0.isKeyWindow && $0.windowLevel == .normal })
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
            if !(curtain.rootViewController is UIHostingController<UnlockView>) {
                curtain.rootViewController = UIHostingController(rootView: UnlockView(privacy: self))
            }
            curtain.makeKeyAndVisible()
        }
    }

    private func reveal() {
        let old = curtain
        let scene = old?.windowScene
        let preferred = previousKeyWindow
        previousKeyWindow = nil
        old?.isHidden = true
        curtain = nil
        if let preferred, preferred !== old, !preferred.isHidden, preferred.windowScene === scene {
            preferred.makeKey()
        } else {
            scene?.windows.first(where: { $0 !== old && !$0.isHidden && $0.windowLevel == .normal })?.makeKey()
        }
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

@MainActor final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if Privacy.isCurrentlyLocked {
            return ScreenOrientation.allowed == .portrait ? .portrait : .allButUpsideDown
        }
        return ScreenOrientation.allowed
    }
}

@MainActor enum ScreenOrientation {
    private(set) static var allowed: UIInterfaceOrientationMask = .portrait
    private static var savedAllowedBeforeScreenLock: UIInterfaceOrientationMask?
    private static var pendingTask: Task<Void, Never>?
    private static var deviceObserver: NSObjectProtocol?
    private static var generatingNotifications = false

    static var isLockedLandscape: Bool { allowed == .landscape }

    private static func beginOrientationNotifications() {
        guard !generatingNotifications else { return }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        generatingNotifications = true
    }

    private static func endOrientationNotifications() {
        guard generatingNotifications else { return }
        UIDevice.current.endGeneratingDeviceOrientationNotifications()
        generatingNotifications = false
    }

    static var isLandscape: Bool {
        guard let scene = activeScene else { return false }
        if #available(iOS 26.0, *) {
            return scene.effectiveGeometry.interfaceOrientation.isLandscape
        }
        return scene.interfaceOrientation.isLandscape
    }

    private static var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.session.role == .windowApplication }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
            ?? scenes.first
    }

    static func refreshSupportedOrientations() {
        if let scene = activeScene { notifySupportedOrientations(in: scene) }
    }

    private static func notifySupportedOrientations(in scene: UIWindowScene) {
        for window in scene.windows {
            var current = window.rootViewController
            while let controller = current {
                controller.setNeedsUpdateOfSupportedInterfaceOrientations()
                current = controller.presentedViewController
            }
        }
    }

    private static func cancelPending() {
        pendingTask?.cancel()
        pendingTask = nil
        if let observer = deviceObserver {
            NotificationCenter.default.removeObserver(observer)
            deviceObserver = nil
        }
    }

    private static func request(_ target: UIInterfaceOrientationMask, in scene: UIWindowScene) {
        notifySupportedOrientations(in: scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
    }

    static func lockCurrentOrientation() {
        guard savedAllowedBeforeScreenLock == nil else { return }
        cancelPending()
        savedAllowedBeforeScreenLock = allowed
        guard let scene = activeScene else { return }
        let current: UIInterfaceOrientation
        if #available(iOS 26.0, *) {
            current = scene.effectiveGeometry.interfaceOrientation
        } else {
            current = scene.interfaceOrientation
        }
        switch current {
        case .landscapeLeft: allowed = .landscapeLeft
        case .landscapeRight: allowed = .landscapeRight
        case .portraitUpsideDown: allowed = .portraitUpsideDown
        default: allowed = .portrait
        }
        notifySupportedOrientations(in: scene)
    }

    static func unlockOrientation() {
        guard let saved = savedAllowedBeforeScreenLock else { return }
        savedAllowedBeforeScreenLock = nil
        allowed = saved
        if let scene = activeScene { notifySupportedOrientations(in: scene) }
    }

    /// Keep Home and Settings firmly in portrait on iPhone so exiting playback
    /// never leaves the library stuck sideways or snaps back to landscape.
    static func lockPortrait() {
        savedAllowedBeforeScreenLock = nil
        cancelPending()
        endOrientationNotifications()
        allowed = .portrait
        guard let scene = activeScene else { return }
        request(.portrait, in: scene)
        pendingTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            guard !Task.isCancelled, allowed == .portrait, isLandscape, let current = activeScene else { return }
            request(.portrait, in: current)
        }
    }

    /// Enable portrait and both landscape orientations while the player is open.
    static func allowPlayerOrientations() {
        savedAllowedBeforeScreenLock = nil
        cancelPending()
        beginOrientationNotifications()
        guard allowed != .landscape else { return }
        allowed = .allButUpsideDown
        if let scene = activeScene { notifySupportedOrientations(in: scene) }
    }

    /// Release any forced landscape lock when switching to another video or
    /// encountering a playback failure inside Player.
    static func resetForNewVideo() {
        savedAllowedBeforeScreenLock = nil
        if allowed == .landscape {
            exitLandscapeToPortrait()
        } else {
            allowPlayerOrientations()
        }
    }

    static func enterLandscape() {
        savedAllowedBeforeScreenLock = nil
        cancelPending()
        beginOrientationNotifications()
        allowed = .landscape
        guard let scene = activeScene else { return }
        // UIDeviceOrientation.landscapeRight corresponds to UIInterfaceOrientation.landscapeLeft.
        let target: UIInterfaceOrientationMask = UIDevice.current.orientation == .landscapeRight
            ? .landscapeLeft : .landscapeRight
        request(target, in: scene)
    }

    /// Return to portrait while staying inside Player. Avoid snapping back to
    /// landscape if the user is still holding the phone horizontally, but allow
    /// recovery once turned upright or flipped to the opposite landscape side.
    static func exitLandscapeToPortrait() {
        savedAllowedBeforeScreenLock = nil
        cancelPending()
        beginOrientationNotifications()
        allowed = .portrait
        guard let scene = activeScene else { return }
        request(.portrait, in: scene)
        pendingTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
            guard !Task.isCancelled, allowed == .portrait else { return }
            if isLandscape, let current = activeScene { request(.portrait, in: current) }
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            guard !Task.isCancelled, allowed == .portrait else { return }
            let exitedPhysical = UIDevice.current.orientation
            if exitedPhysical == .landscapeLeft || exitedPhysical == .landscapeRight {
                deviceObserver = NotificationCenter.default.addObserver(
                    forName: UIDevice.orientationDidChangeNotification,
                    object: nil,
                    queue: .main
                ) { _ in
                    MainActor.assumeIsolated {
                        guard allowed == .portrait else { return }
                        let current = UIDevice.current.orientation
                        let returnedUpright = current == .portrait || current == .faceUp || current == .faceDown
                        let flippedOpposite = (exitedPhysical == .landscapeLeft && current == .landscapeRight)
                            || (exitedPhysical == .landscapeRight && current == .landscapeLeft)
                        if returnedUpright || flippedOpposite {
                            allowPlayerOrientations()
                        }
                    }
                }
            } else {
                allowPlayerOrientations()
            }
        }
    }
}

@main @MainActor struct SimplePlayerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
        let s = Session(p, db)
        s.setPlaybackAllowed(!p.lock)
        _session = State(initialValue: s)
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
                deferred = url
                resumeIfAccessible()
            }
            .onChange(of: privacy.locked) { _, locked in
                if !locked { resumeIfAccessible() }
            }
            .onChange(of: scene) { _, phase in
                if phase == .background { handleBackground() }
                if phase == .active {
                    privacy.foreground()
                    resumeIfAccessible()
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

    private func resumeIfAccessible() {
        guard scene == .active, !privacy.isBackgrounded, !privacy.locked else { return }
        if let url = deferred {
            deferred = nil
            session.resumeFromForeground(restoreBrightness: false)
            session.open(url)
            showing = true
        } else {
            session.resumeFromForeground()
        }
    }

    private func handleBackground() {
        guard !privacy.isBackgrounded else { return }
        session.suspendForBackground()
        privacy.background(prefs.lock)
    }
}
