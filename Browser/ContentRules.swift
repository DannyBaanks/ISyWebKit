import Foundation

/// Regla de bloqueo de contenido en el formato declarativo que compila WebKit
/// (`WKContentRuleListStore`). Ver "Content Blocker Rules" en la documentación de WebKit.
public struct ContentRule: Codable, Equatable, Sendable {
    public struct Trigger: Codable, Equatable, Sendable {
        /// Expresión regular que se aplica sobre la URL completa.
        public var urlFilter: String
        /// Dominios del **documento** en los que aplica la regla. `*youtube.com` cubre el
        /// dominio y sus subdominios (`music.youtube.com`, `www.youtube.com`).
        public var ifDomain: [String]?

        enum CodingKeys: String, CodingKey {
            case urlFilter = "url-filter"
            case ifDomain = "if-domain"
        }

        public init(urlFilter: String, ifDomain: [String]? = nil) {
            self.urlFilter = urlFilter
            self.ifDomain = ifDomain
        }
    }

    public struct Action: Codable, Equatable, Sendable {
        /// `block` (impide la petición) o `css-display-none` (oculta el elemento).
        public var type: String
        /// Lista de selectores CSS separados por coma; solo para `css-display-none`.
        public var selector: String?

        public init(type: String, selector: String? = nil) {
            self.type = type
            self.selector = selector
        }
    }

    public var trigger: Trigger
    public var action: Action

    public init(trigger: Trigger, action: Action) {
        self.trigger = trigger
        self.action = action
    }
}

/// Reglas de bloqueo de anuncios **acotadas a YouTube**.
///
/// Principio: nada global. Toda regla lleva `if-domain: ["*youtube.com"]`, así WebKit solo
/// la aplica cuando el documento cargado es de YouTube (incluye YouTube Music). En cualquier
/// otro sitio el contenedor se comporta como si no hubiera bloqueador.
///
/// Límite conocido: los anuncios *in-stream* insertados por el servidor en el propio vídeo
/// no se eliminan con reglas declarativas; eso requeriría parchear el reproductor con
/// scripts, que es frágil y es justo lo que detecta el aviso anti-bloqueadores de YouTube.
/// Por eso V0 no incluye scripts: solo reglas declarativas, con un interruptor para
/// recuperar la reproducción si YouTube muestra el aviso.
public enum ContentRules {
    /// Identificador con el que WebKit cachea la lista compilada entre ejecuciones.
    public static let youtubeAdsIdentifier = "dev.isyco.isywebkit.youtube-ads"
    /// Ámbito de todas las reglas: documentos de youtube.com y subdominios.
    public static let youtubeScope = ["*youtube.com"]

    /// Elementos publicitarios y promocionales de la interfaz de YouTube y YouTube Music:
    /// banners, overlays del reproductor, slots de anuncios y la barra promo de Premium.
    /// Solo selectores simples: el motor de reglas de WebKit no admite pseudo-clases.
    public static let cosmeticSelectors: [String] = [
        "#masthead-ad",
        "#player-ads",
        "#panels-full-width-ads",
        ".video-ads",
        ".ytp-ad-module",
        ".ytp-ad-player-overlay",
        ".ytp-ad-player-overlay-layout",
        ".ytp-ad-player-overlay-instream-info",
        ".ytp-ad-image-overlay",
        ".ytp-ad-text",
        ".ytp-ad-progress",
        ".ytp-ad-progress-list",
        ".ytp-ad-survey",
        ".ytp-ad-overlay-container",
        ".ytp-ad-preview-container",
        ".ytp-ad-player-overlay-flyout-cta",
        "ytd-ad-slot-renderer",
        "ytd-in-feed-ad-layout-renderer",
        "ytd-banner-promo-renderer",
        "ytd-banner-ad-renderer",
        "ytd-statement-banner-renderer",
        "ytd-video-masthead-ad-v3-renderer",
        "ytd-display-ad-renderer",
        "ytd-promoted-sparkles-web-renderer",
        "ytd-promoted-video-renderer",
        "ytd-compact-promoted-video-renderer",
        "ytd-promoted-sparkles-text-search-renderer",
        "ytd-ads-engagement-panel-content-renderer",
        "ytd-companion-slot-renderer",
        "ytd-player-legacy-desktop-watch-ads-renderer",
        "ytmusic-mealbar-promo-renderer",
        "ytmusic-statement-banner-renderer",
    ]

    /// Filtros de URL de servidores y rutas de anuncios de Google/YouTube, anclados al
    /// inicio de la URL y con subdominio opcional. Se aplican únicamente en documentos de
    /// youtube.com. Nunca tocan `googlevideo.com` (stream), `ytimg.com`, `gstatic.com`,
    /// `googleapis.com` ni la API `youtubei` del reproductor (los tests lo garantizan).
    public static let networkFilters: [String] = [
        #"^[^:]+://+([^:/]+\.)?doubleclick\.net[:/].*"#,
        #"^[^:]+://+([^:/]+\.)?googlesyndication\.com[:/].*"#,
        #"^[^:]+://+([^:/]+\.)?googleadservices\.com[:/].*"#,
        #"^[^:]+://+([^:/]+\.)?googletagservices\.com[:/].*"#,
        #"^[^:]+://+([^:/]+\.)?moatads\.com[:/].*"#,
        #"^[^:]+://+([^:/]+\.)?youtube\.com/(pagead|api/stats/ads|ptracking|get_midroll_).*"#,
    ]

    /// Lista completa: una regla cosmética (oculta elementos) + una regla `block` por filtro.
    public static var youtubeAds: [ContentRule] {
        var rules = [ContentRule(
            trigger: .init(urlFilter: ".*", ifDomain: youtubeScope),
            action: .init(type: "css-display-none", selector: cosmeticSelectors.joined(separator: ", "))
        )]
        rules += networkFilters.map {
            ContentRule(trigger: .init(urlFilter: $0, ifDomain: youtubeScope), action: .init(type: "block"))
        }
        return rules
    }

    /// Nombre del recurso que el build copia al bundle (`scripts/build-ipa.sh`).
    public static let embeddedResourceName = "content-rules.json"

    /// Reglas tal como viajan en el bundle, si el build las embebió.
    ///
    /// El build compila esta lista desde `cosmeticSelectors`/`networkFilters` y la copia
    /// al `.app`, de modo que el primer arranque no depende de generarlas en runtime.
    /// Devuelve `nil` cuando no existe el recurso (tests en Linux, ejecución sin bundle).
    public static func embeddedRules(in bundle: Bundle = .main) -> [ContentRule]? {
        guard let url = bundle.url(forResource: "content-rules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rules = try? JSONDecoder().decode([ContentRule].self, from: data),
              !rules.isEmpty
        else { return nil }
        return rules
    }

    /// JSON que recibe `WKContentRuleListStore.compileContentRuleList`.
    public static func jsonData(for rules: [ContentRule] = youtubeAds) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(rules)
    }
}
