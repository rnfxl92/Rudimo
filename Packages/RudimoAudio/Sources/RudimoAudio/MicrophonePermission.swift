import AVFoundation

#if os(iOS)

public enum MicrophonePermission {
    public enum State {
        case undetermined, denied, granted
    }

    public static var current: State {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .undetermined
        }
    }

    public static func request() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}
#endif
