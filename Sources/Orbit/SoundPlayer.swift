import AppKit

/// Short UI sounds using built-in macOS system sounds (nothing bundled).
/// Sounds are loaded on first use only, so with sounds off they cost nothing.
final class SoundPlayer {
    enum Cue { case hover, select }

    private var cache: [Cue: NSSound] = [:]

    func play(_ cue: Cue) {
        guard Settings.shared.soundsEnabled, let sound = sound(for: cue) else { return }
        if sound.isPlaying { sound.stop() } // rapid hovers: restart instead of stacking
        sound.play()
    }

    private func sound(for cue: Cue) -> NSSound? {
        if let s = cache[cue] { return s }
        let (name, volume): (String, Float) = switch cue {
        case .hover: ("Tink", 0.15)
        case .select: ("Pop", 0.25)
        }
        guard let s = NSSound(named: NSSound.Name(name)) else { return nil }
        s.volume = volume
        cache[cue] = s
        return s
    }
}
