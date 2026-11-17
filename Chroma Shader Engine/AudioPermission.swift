import AppKit
import Observation

/// The "System Audio Recording" permission the process tap needs.
///
/// macOS has no public call to ask for it ahead of time; the system prompts the first time a tap
/// reads audio. This uses the same private TCC calls that System Settings and other audio-capture apps use
/// so the setup screen can ask on purpose (fine for a directly distributed app, not for the App Store).
@MainActor @Observable
final class AudioPermission {
    enum State { case unknown, granted, denied }

    private(set) var state: State = .unknown

    init() { refresh() }

    func refresh() { state = Self.preflight() }

    /// Shows the system's permission dialog (once; afterwards the answer is remembered by macOS).
    func request() {
        Self.request { [weak self] granted in
            Task { @MainActor in self?.state = granted ? .granted : .denied }
        }
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: private TCC

    private static let service = "kTCCServiceAudioCapture" as CFString
    private static let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)

    private typealias PreflightFn = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias RequestFn = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private nonisolated static func preflight() -> State {
        guard let tcc, let sym = dlsym(tcc, "TCCAccessPreflight") else { return .unknown }
        let fn = unsafeBitCast(sym, to: PreflightFn.self)
        switch fn(service, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .unknown
        }
    }

    private nonisolated static func request(_ done: @escaping @Sendable (Bool) -> Void) {
        guard let tcc, let sym = dlsym(tcc, "TCCAccessRequest") else { done(false); return }
        let fn = unsafeBitCast(sym, to: RequestFn.self)
        fn(service, nil, { granted in done(granted) })
    }
}
