import Foundation

/// Modo de contenido que se solicita al proveedor.
///
/// YouTube Music sirve dos interfaces distintas según el User-Agent. ISyWebKit puede
/// pedir una u otra; **cuál funciona mejor en WKWebView es una pregunta empírica** que la
/// matriz de paridad (Fase B) debe responder. V0 arranca en escritorio porque la interfaz
/// de escritorio es la que el proyecto quiere observar, y permite cambiar.
public enum SiteContentMode: String, Codable, CaseIterable, Sendable {
    case mobile
    case desktop

    /// Etiqueta corta para la UI de diagnóstico.
    public var label: String {
        switch self {
        case .mobile: return "Móvil"
        case .desktop: return "Escritorio"
        }
    }
}

/// Configuración declarativa del contenedor web. No depende de WebKit para que sus reglas
/// (user agent, límites, dominio inicial) se puedan probar en Linux.
public struct BrowserConfiguration: Equatable, Sendable, Codable {
    public static let providerHome = URL(string: "https://music.youtube.com")!

    public var contentMode: SiteContentMode
    /// Identificador persistente del almacén de cookies/sitio (WebsiteDataStore).
    public var dataStoreIdentifier: String
    /// Si `true`, el contenedor persiste cookies y almacenamiento del sitio entre sesiones.
    public var persistsSession: Bool
    /// Habilita el reproductor multimedia inline (requerido para reproducción visible).
    public var allowsInlineMediaPlayback: Bool
    /// Permite autoplay sin gesto cuando la política del sitio lo autoriza.
    public var allowsAutoplay: Bool
    /// Segundos máximos sin que la página termine de cargar antes de reportar error.
    public var navigationTimeoutSeconds: Int
    /// Habilita el menú de inspección (solo en builds de diagnóstico).
    public var developerExtrasEnabled: Bool
    /// Bloquea anuncios de YouTube con reglas declarativas de WebKit acotadas a youtube.com
    /// (`ContentRules`). No afecta a ningún otro dominio. Activado por defecto; se puede
    /// desactivar desde Diagnóstico si YouTube muestra el aviso anti-bloqueadores.
    public var blockYouTubeAds: Bool
    /// Centra la marca del canal (`.ytp-watermark`) en la banda negra sobre el vídeo
    /// (`PageScript.channelMark`). El sitio la ancla abajo a la derecha y en el reproductor
    /// de iOS queda fuera del vídeo. Solo afecta a music.youtube.com.
    public var centersChannelMark: Bool

    public init(
        contentMode: SiteContentMode = .desktop,
        dataStoreIdentifier: String = "dev.isyco.isywebkit.default",
        persistsSession: Bool = true,
        allowsInlineMediaPlayback: Bool = true,
        allowsAutoplay: Bool = true,
        navigationTimeoutSeconds: Int = 45,
        developerExtrasEnabled: Bool = false,
        blockYouTubeAds: Bool = true,
        centersChannelMark: Bool = true
    ) {
        self.contentMode = contentMode
        self.dataStoreIdentifier = dataStoreIdentifier
        self.persistsSession = persistsSession
        self.allowsInlineMediaPlayback = allowsInlineMediaPlayback
        self.allowsAutoplay = allowsAutoplay
        self.navigationTimeoutSeconds = navigationTimeoutSeconds
        self.developerExtrasEnabled = developerExtrasEnabled
        self.blockYouTubeAds = blockYouTubeAds
        self.centersChannelMark = centersChannelMark
    }

    /// User-Agent que se presenta al proveedor. Se declara como Safari iOS porque **es** un
    /// WebView de iOS; no se oculta la naturaleza del cliente ni se finge otro sistema.
    public var userAgent: String {
        switch contentMode {
        case .mobile:
            // Igual que Safari iOS: la interfaz móvil del proveedor.
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
        case .desktop:
            // Interfaz de escritorio; sigue siendo WebKit y se declara como tal.
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"
        }
    }
}
