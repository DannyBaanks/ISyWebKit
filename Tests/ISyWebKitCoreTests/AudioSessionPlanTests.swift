import Foundation
import XCTest
@testable import ISyWebKitCore

/// Pruebas de la política de audio en segundo plano.
/// La regla del usuario: si no hay audio sonando, no se relanza nada.
final class AudioSessionPlanTests: XCTestCase {

    func testRelaunchesWhenAudioWasPlaying() {
        XCTAssertTrue(shouldRelaunchOnForeground(policy: .relaunchIfPlaying, wasPlayingWhenLeaving: true))
    }

    /// Lo importante: sin audio no hay relanzado, aunque haya reproductor montado.
    func testDoesNotRelaunchWhenNothingWasPlaying() {
        XCTAssertFalse(shouldRelaunchOnForeground(policy: .relaunchIfPlaying, wasPlayingWhenLeaving: false))
    }

    func testOffNeverRelaunches() {
        XCTAssertFalse(shouldRelaunchOnForeground(policy: .off, wasPlayingWhenLeaving: true))
        XCTAssertFalse(shouldRelaunchOnForeground(policy: .off, wasPlayingWhenLeaving: false))
    }

    /// `Probe.unknown` no debe interpretarse como "sonando".
    func testUnknownProbeIsNotPlaying() {
        let probe = PlaybackProbe.unknown
        XCTAssertFalse(probe.isPlaying)
        XCTAssertFalse(probe.hasPlayer)
    }

    func testPausedPlayerHasPlayerButDoesNotPlay() {
        // Un reproductor montado y pausado: hay player, no hay audio.
        let paused = PlaybackProbe(isPlaying: false, hasPlayer: true)
        XCTAssertFalse(paused.isPlaying)
        XCTAssertFalse(shouldRelaunchOnForeground(policy: .relaunchIfPlaying,
                                                  wasPlayingWhenLeaving: paused.isPlaying))
    }

    func testPoliciesHaveLabels() {
        XCTAssertFalse(BackgroundAudioPolicy.relaunchIfPlaying.label.isEmpty)
        XCTAssertFalse(BackgroundAudioPolicy.off.label.isEmpty)
        XCTAssertEqual(BackgroundAudioPolicy.allCases.count, 2)
    }

    /// El script de sonda no debe tocar datos del usuario ni de la sesión.
    func testProbeScriptIsReadOnlyAndDoesNotLeakSessionData() {
        let script = AudioProbeScript.status
        XCTAssertTrue(script.contains("isPlaying"))
        XCTAssertTrue(script.contains("hasPlayer"))
        XCTAssertFalse(script.contains("cookie"))
        XCTAssertFalse(script.contains("localStorage"))
        XCTAssertFalse(script.contains("token"))
        XCTAssertFalse(script.contains("password"))
    }

    /// El relanzado continúa lo que sonaba; no elige canción ni pulsa controles del sitio.
    func testResumeScriptContinuesTheSameElement() {
        let script = AudioProbeScript.resume
        XCTAssertTrue(script.contains("currentTime > 0"), "solo reanuda algo ya iniciado")
        XCTAssertTrue(script.contains(".play()"))
        XCTAssertFalse(script.contains("querySelector('.next"))
        XCTAssertFalse(script.contains(".click()"), "no pulsa controles del sitio")
    }

    /// Los scripts deben ser JSON válido y no romper si la página cambia.
    func testScriptsAreWrappedInTryCatch() {
        for script in [AudioProbeScript.status, AudioProbeScript.resume] {
            XCTAssertTrue(script.contains("try {"), "sin try/catch un cambio del sitio rompería la sonda")
            XCTAssertTrue(script.contains("catch (e)"))
        }
    }
}

/// Guardián de segundo plano: devuelve el play que el sitio se quita al ocultarse,
/// pero SOLO mientras está armado.
final class BackgroundGuardTests: XCTestCase {

    func testGuardIsDisarmedByDefaultWhenAsked() {
        let armed = AudioProbeScript.backgroundGuard(armed: true)
        let off = AudioProbeScript.backgroundGuard(armed: false)
        XCTAssertTrue(armed.contains("armed: true"))
        XCTAssertTrue(off.contains("armed: false"))
    }

    /// Desarmado no debe reanudar: si el usuario pausa en primer plano, se respeta.
    func testDisarmedGuardDoesNotResume() {
        let script = AudioProbeScript.backgroundGuard(armed: false)
        // La comprobación existe en el script y depende de `guard.armed`.
        XCTAssertTrue(script.contains("if (!guard.armed || n.ended) { return; }"))
        XCTAssertTrue(script.contains("armed: false"))
    }

    func testGuardListensToPauseAndVisibilityChanges() {
        let script = AudioProbeScript.backgroundGuard(armed: true)
        XCTAssertTrue(script.contains("addEventListener('pause'"))
        XCTAssertTrue(script.contains("addEventListener('visibilitychange'"))
    }

    /// El guardián no simula toques ni pulsa botones del sitio: solo llama play().
    func testGuardDoesNotSimulateTapsOrClickSiteControls() {
        let script = AudioProbeScript.backgroundGuard(armed: true)
        XCTAssertTrue(script.contains(".play()"))
        XCTAssertFalse(script.contains(".click()"), "no debe pulsar controles")
        XCTAssertFalse(script.contains("dispatchEvent(new MouseEvent"))
        XCTAssertFalse(script.contains("TouchEvent"))
    }

    /// Es idempotente: se puede llamar en cada transición sin apilar listeners.
    func testGuardIsIdempotent() {
        let script = AudioProbeScript.backgroundGuard(armed: true)
        XCTAssertTrue(script.contains("if (window.__isywebkitGuard)"))
    }

    func testGuardNeverResumesFinishedTrack() {
        let script = AudioProbeScript.backgroundGuard(armed: true)
        XCTAssertTrue(script.contains("n.ended"), "no debe reanudar algo terminado")
    }
}
