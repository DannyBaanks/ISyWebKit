import Foundation

/// Plan de sesión de audio, independiente de AVFoundation para poder probarse en Linux.
///
/// Apple no permite que una app reproduzca audio en segundo plano sin declarar
/// `UIBackgroundModes: audio` **y** activar una sesión de audio de categoría `playback`.
/// Sin las dos cosas, al minimizar, WKWebView pausa el reproductor del sitio. Ese era
/// el síntoma: la música se cortaba al dejar la app.
///
/// Este tipo solo decide *qué* hacer; `AudioSessionController` (iOS) lo aplica.
public enum BackgroundAudioPolicy: String, Codable, CaseIterable, Sendable {
    /// Relanza la reproducción al volver a primer plano si sonaba al salir.
    case relaunchIfPlaying
    /// No toca nada: si el audio se cortó, se queda cortado.
    case off

    public var label: String {
        switch self {
        case .relaunchIfPlaying: return "Relanzar si estaba sonando"
        case .off: return "No relanzar"
        }
    }
}

/// Lo que la app observa de la página en el momento de irse a segundo plano.
public struct PlaybackProbe: Equatable, Sendable {
    /// La página confirma que hay audio sonando.
    public var isPlaying: Bool
    /// Hay un reproductor montado, aunque esté pausado.
    public var hasPlayer: Bool

    public init(isPlaying: Bool, hasPlayer: Bool) {
        self.isPlaying = isPlaying
        self.hasPlayer = hasPlayer
    }

    public static let unknown = PlaybackProbe(isPlaying: false, hasPlayer: false)
}

/// Decide si hay que relanzar al volver.
///
/// Regla del usuario: **si no hay audio, no se relanza nada**. No se reanuda por estar
/// en YouTube Music, ni por haber un reproductor montado, ni por haber estado cargando.
public func shouldRelaunchOnForeground(
    policy: BackgroundAudioPolicy,
    wasPlayingWhenLeaving: Bool
) -> Bool {
    guard policy == .relaunchIfPlaying else { return false }
    return wasPlayingWhenLeaving
}

/// Script que pregunta a la página si hay audio sonando de verdad.
///
/// Usa la misma verdad que el sitio: algún `<video>`/`<audio>` en estado *playing* y no
/// pausado. Devuelve JSON puro, sin datos del usuario ni de la sesión.
public enum AudioProbeScript {
    public static let status = """
    (function() {
      try {
        var nodes = Array.prototype.slice.call(document.querySelectorAll('video, audio'));
        var playing = false, hasPlayer = false;
        for (var i = 0; i < nodes.length; i++) {
          var n = nodes[i];
          hasPlayer = true;
          if (!n.paused && !n.ended && n.readyState > 2 && n.currentTime > 0) { playing = true; break; }
        }
        return JSON.stringify({ isPlaying: playing, hasPlayer: hasPlayer });
      } catch (e) {
        return JSON.stringify({ isPlaying: false, hasPlayer: false });
      }
    })();
    """

    /// Guardián de reproducción en segundo plano.
    ///
    /// Por qué hace falta: YouTube Music pausa su propio reproductor cuando detecta que la
    /// página ya no es visible (`visibilitychange`). Con `UIBackgroundModes:audio` y la sesión
    /// `.playback` el sistema deja sonar, pero el sitio se pausa solo: por eso había que bajar
    /// el Centro de Control y pulsar play a mano.
    ///
    /// El guardián no simula toques ni pulsa controles del sitio. Escucha el evento `pause`
    /// del elemento de medios y, **solo mientras está armado** (app minimizada con audio
    /// sonando), vuelve a llamar `play()` sobre ese mismo elemento. Desarmado no hace nada,
    /// así que pausar en primer plano sigue funcionando normal.
    public static func backgroundGuard(armed: Bool) -> String {
        let flag = armed ? "true" : "false"
        return """
        (function() {
          try {
            if (window.__isywebkitGuard) {
              window.__isywebkitGuard.armed = \(flag);
              return JSON.stringify({ armed: \(flag), installed: true });
            }
            var guard = { armed: \(flag) };
            window.__isywebkitGuard = guard;
            function media() {
              return Array.prototype.slice.call(document.querySelectorAll('video, audio'));
            }
            function resumeIfArmed(n) {
              if (!guard.armed || n.ended) { return; }
              var p = n.play();
              if (p && typeof p.catch === 'function') { p.catch(function() {}); }
            }
            document.addEventListener('pause', function(e) {
              var n = e.target;
              if (!n || (n.tagName !== 'VIDEO' && n.tagName !== 'AUDIO')) { return; }
              // Un tick de margen: deja que el sitio termine de pausar antes de reanudar.
              setTimeout(function() { resumeIfArmed(n); }, 250);
            }, true);
            document.addEventListener('visibilitychange', function() {
              if (!guard.armed || document.hidden) { return; }
              media().forEach(resumeIfArmed);
            });
            return JSON.stringify({ armed: guard.armed, installed: true });
          } catch (e) {
            return JSON.stringify({ armed: false, error: true });
          }
        })();
        """
    }

    /// Reanuda solo el elemento que ya estaba reproduciendo. No pulsa botones del sitio,
    /// no elige canción, no cambia de pista: continua lo mismo que sonaba.
    public static let resume = """
    (function() {
      try {
        var nodes = Array.prototype.slice.call(document.querySelectorAll('video, audio'));
        for (var i = 0; i < nodes.length; i++) {
          var n = nodes[i];
          if (n.paused && !n.ended && n.currentTime > 0) {
            var p = n.play();
            if (p && typeof p.catch === 'function') { p.catch(function() {}); }
            return JSON.stringify({ resumed: true });
          }
        }
        return JSON.stringify({ resumed: false });
      } catch (e) {
        return JSON.stringify({ resumed: false });
      }
    })();
    """
}
