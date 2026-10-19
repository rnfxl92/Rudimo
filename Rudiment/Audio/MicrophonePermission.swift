import AVFoundation

enum MicrophonePermission {
    enum State {
        case undetermined, denied, granted
    }

    static var current: State {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        default: .undetermined
        }
    }

    static func request() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}
