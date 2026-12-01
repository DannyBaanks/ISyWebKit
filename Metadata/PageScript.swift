import Foundation

/// Script que se inyecta en la página para leer **solo** lo que YouTube Music ya publica
/// en el DOM y en `document`. No lee cookies, localStorage, tokens ni respuestas de red.
///
/// Estrategia de degradación: para cada campo se prueban varios selectores conocidos; el
/// primero que exista gana. `matchedSelectors` devuelto indica qué camino funcionó, para
/// que un cambio de sitio se detecte como "campo perdido" y no como fallo total.
public enum PageScript {
    public static let extraction: String = """
    (function() {
      function text(selector) {
        var nodes = document.querySelectorAll(selector);
        for (var i = 0; i < nodes.length; i++) {
          var t = (nodes[i].textContent || '').trim();
          if (t.length > 0) { return { value: t, selector: selector }; }
        }
        return null;
      }
      function attr(selector, name) {
        var el = document.querySelector(selector);
        if (!el) { return null; }
        var v = el.getAttribute(name);
        if (!v || !v.length) { return null; }
        return { value: v, selector: selector };
      }
      function pick(candidates) {
        for (var i = 0; i < candidates.length; i++) {
          var r = candidates[i]();
          if (r) { return r; }
        }
        return null;
      }
      var matched = [];
      function keep(hit) { if (hit) { matched.push(hit.selector); } return hit ? hit.value : null; }

      // Identificador de contenido: primero la URL actual, luego el reproductor.
      var videoId = null;
      var m = location.href.match(/[?&]v=([A-Za-z0-9_-]{11})/);
      if (m) { videoId = m[1]; }
      if (!videoId) {
        var player = document.querySelector('#movie_player, ytmusic-player');
        if (player && player.getVideoData) {
          try { var d = player.getVideoData(); if (d && d.video_id) { videoId = d.video_id; } } catch (e) {}
        }
      }

      var title = keep(pick([
        function() { return text('.title.ytmusic-player-bar .yt-formatted-string'); },
        function() { return text('ytmusic-player-bar .title'); },
        function() { return attr('meta[property="og:title"]', 'content'); },
        function() { return text('ytmusic-player-page[player-page-state="PLAYER_PAGE_STATE_OPEN"] .title'); }
      ]));
      var artist = keep(pick([
        function() { return text('.byline.ytmusic-player-bar .yt-formatted-string'); },
        function() { return text('ytmusic-player-bar .byline'); },
        function() { return attr('meta[name="twitter:audio:artist_name"]', 'content'); }
      ]));
      var album = keep(pick([
        function() { return text('.ytmusic-player-bar .subtitle .yt-formatted-string[href*="browse/MPREb_"]'); },
        function() { return attr('meta[name="twitter:player"]', 'content'); }
      ]));
      if (album && album.indexOf('http') === 0) { album = null; }

      var artwork = keep(pick([
        function() { return attr('ytmusic-player-bar .image.style-scope.ytmusic-player-bar img', 'src'); },
        function() { return attr('.ytmusic-player-bar image.thumbnail-image-wrapper image', 'href'); },
        function() { return attr('ytmusic-player-bar image', 'href'); },
        function() { return attr('meta[property="og:image"]', 'content'); }
      ]));

      var durationSeconds = null;
      var durationText = keep(pick([
        function() { return text('#progress-bar .time-container #duration-text'); },
        function() { return text('ytmusic-player-bar #duration-text'); },
        function() { return attr('meta[property="og:duration"], meta[itemprop="duration"]', 'content'); }
      ]));
      if (durationText) {
        var parts = durationText.split(':');
        if (parts.length >= 2 && parts.length <= 3) {
          var secs = 0, ok = true;
          for (var i = 0; i < parts.length; i++) {
            var n = parseInt(parts[i], 10);
            if (isNaN(n)) { ok = false; break; }
            secs = secs * 60 + n;
          }
          if (ok) { durationSeconds = secs; }
        } else {
          var iso = durationText.match(/PT(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?/);
          if (iso) {
            durationSeconds = (parseInt(iso[1] || '0', 10) * 3600) + (parseInt(iso[2] || '0', 10) * 60) + parseInt(iso[3] || '0', 10);
          }
        }
      }

      var playerState = null;
      var positionSeconds = null;
      var media = document.querySelector('video, audio');
      if (media) {
        if (!videoId) { /* el <video> no expone id; se deja null */ }
        if (!durationSeconds && isFinite(media.duration)) { durationSeconds = media.duration; }
        if (isFinite(media.currentTime)) { positionSeconds = media.currentTime; }
        playerState = media.paused ? '2' : (media.ended ? '0' : '1');
        matched.push('video, audio');
      } else {
        var p = document.querySelector('#movie_player, ytmusic-player');
        if (p && typeof p.getPlayerState === 'function') {
          try { playerState = String(p.getPlayerState()); } catch (e) {}
        }
      }

      return JSON.stringify({
        videoId: videoId,
        title: title,
        artist: artist,
        album: album,
        artworkUrl: artwork,
        durationSeconds: durationSeconds,
        playerState: playerState,
        positionSeconds: positionSeconds,
        matchedSelectors: matched
      });
    })();
    """

    /// Centra la marca de canal que YouTube dibuja **fuera** del vídeo.
    ///
    /// Síntoma en dispositivo (2026-11-29): en el reproductor, la marca del canal
    /// (`.ytp-watermark`: "ROOZE", "NOXI", el avatar del autor…) queda anclada abajo a la
    /// derecha y sobresale del vídeo, encima, al lado o debajo de él según la carátula.
    /// Danny la quiere centrada en la banda negra que queda por encima del vídeo.
    ///
    /// La posición no se adivina: se mide el `<video>` real y se coloca la marca en el
    /// centro de la franja negra inmediatamente superior (`bandTop = videoTop - 96`).
    /// Si no hay banda (vídeo a sangre, p. ej. pantalla completa) no se toca nada: se deja
    /// la posición del sitio.
    ///
    /// Se recoloca al girar, al redimensionar, al cambiar de pista (mutación del DOM) y al
    /// navegar con el botón Atrás; no sondea con temporizador.
    public static let channelMark: String = """
    (function() {
      if (window.__isyChannelMark) { return 'present'; }
      var BAND = 96;   // px CSS de banda negra medidos desde el borde superior del vídeo
      function put(el, prop, value) { try { el.style.setProperty(prop, value, 'important'); } catch (e) {} }
      function place() {
        try {
          var video = document.querySelector('video');
          if (!video) { return 'no-video'; }
          var mark = document.querySelector('.ytp-watermark');
          if (!mark) { return 'no-mark'; }
          var r = video.getBoundingClientRect();
          // Sin banda superior (pantalla completa o vídeo a sangre) se respeta el sitio.
          if (r.height < 40 || r.top < 24) { return 'no-band'; }
          var band = Math.min(BAND, r.top);
          var cy = r.top - band / 2;
          put(mark, 'position', 'fixed');
          put(mark, 'left', '50%');
          put(mark, 'top', cy.toFixed(1) + 'px');
          put(mark, 'right', 'auto');
          put(mark, 'bottom', 'auto');
          put(mark, 'transform', 'translate(-50%, -50%)');
          put(mark, 'pointer-events', 'none');
          put(mark, 'z-index', '3');
          return 'centered';
        } catch (e) { return 'error'; }
      }
      window.__isyChannelMark = place;
      var pending = null;
      function schedule() {
        if (pending) { return; }
        pending = setTimeout(function() { pending = null; place(); }, 250);
      }
      window.addEventListener('resize', schedule);
      window.addEventListener('orientationchange', schedule);
      window.addEventListener('popstate', schedule);
      window.addEventListener('hashchange', schedule);
      function observe() {
        var player = document.querySelector('ytmusic-player') || document.body;
        if (!player) { return; }
        try {
          new MutationObserver(schedule).observe(player, { childList: true, subtree: true });
        } catch (e) {}
      }
      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', function() { schedule(); observe(); });
      } else {
        schedule(); observe();
      }
      return 'installed';
    })();
    """
}
