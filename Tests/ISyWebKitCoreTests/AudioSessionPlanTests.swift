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
