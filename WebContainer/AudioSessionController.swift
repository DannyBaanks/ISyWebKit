#if canImport(AVFoundation)
import AVFoundation
import Foundation
import ISyWebKitCore

/// Sesión de audio de la app.
///
/// Dos requisitos de iOS para que el audio siga al minimizar, y **los dos** hacen falta:
///  1. `UIBackgroundModes: audio` en Info.plist (si falta, el sistema pausa al salir).
///  2. `AVAudioSession` con categoría `.playback` y activa.
///
/// Este controlador aplica el punto 2 y deja la política de relanzado a
/// `AudioSessionPlan` (probado en Linux).
@MainActor
public final class AudioSessionController {
    public private(set) var policy: BackgroundAudioPolicy
    private let diagnostics: PlaybackDiagnostics
    private var configured = false

    public init(policy: BackgroundAudioPolicy = .relaunchIfPlaying,
                diagnostics: PlaybackDiagnostics) {
        self.policy = policy
        self.diagnostics = diagnostics
    }

    public func setPolicy(_ new: BackgroundAudioPolicy) {
        guard new != policy else { return }
        policy = new
        diagnostics.log(.app, "política de audio en segundo plano → \(new.rawValue)")
        if new == .off {
            // No se desactiva la sesión: si el sitio sigue sonando en primer plano debe
            // seguir sonando. Solo se deja de relanzar al volver.
            diagnostics.log(.app, "audio en segundo plano: sin relanzado al volver")
        } else {
            configureIfNeeded()
        }
    }

    /// Configura la sesión. Idempotente: se puede llamar en cada arranque y transición.
    public func configureIfNeeded() {
        guard !configured else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            // `.playback` es la categoría que permite reproducir con la app en segundo plano
            // y con la pantalla bloqueada. `.mixWithOthers` evita cortar otras apps de audio.
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true, options: [])
            configured = true
            diagnostics.log(.app, "sesión de audio configurada (categoría playback)")
        } catch {
            // No se finge éxito: si falla, el audio en segundo plano no va a funcionar y
            // queda registrado para diagnóstico.
            diagnostics.log(.app, "sesión de audio falló: \(error.localizedDescription)")
        }
    }

    /// La app deja de estar activa. Solo se recuerda si había audio sonando.
    ///
    /// Ojo: esto **no** significa segundo plano. Abrir el Centro de Control también lo
    /// dispara; por eso aquí no se arma nada, solo se recuerda el estado.
    public func backgroundWillStart(probe: PlaybackProbe) -> Bool {
        configureIfNeeded()
        let playing = probe.isPlaying
        diagnostics.log(.app, "app inactiva · sonando=\(playing) · reproductor=\(probe.hasPlayer)")
        return playing
    }

    /// La app vuelve a estar activa tras un segundo plano real. Devuelve `true` si hay que
    /// relanzar el audio.
    public func foregroundDidStart(wasPlaying: Bool) -> Bool {
        let should = shouldRelaunchOnForeground(policy: policy, wasPlayingWhenLeaving: wasPlaying)
        diagnostics.log(.app, "primer plano · relanzar=\(should)")
        return should
    }
}
#endif
