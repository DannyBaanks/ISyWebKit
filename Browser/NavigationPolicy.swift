import Foundation

/// Decisión sobre una navegación solicitada por la página o por el usuario.
public enum NavigationDecision: Equatable, Sendable {
    /// Navegación permitida dentro del proveedor.
    case allow
    /// Permitida y además cuenta como navegación principal (actualiza URL visible).
    case allowMain
    /// Bloqueada por estar fuera de los dominios del proveedor.
    case block
}

/// Dominios y rutas que ISyWebKit acepta. Todo lo demás se bloquea.
///
/// Objetivo: permitir los flujos legítimos de YouTube Music (catálogo, búsqueda,
/// reproducción, inicio de sesión de Google, recursos estáticos) sin convertirse en un
/// navegador general. La lista es datos, no código: se puede auditar y probar.
public struct NavigationPolicy: Sendable {
    /// Hosts exactos permitidos para navegación principal.
    public let mainHosts: Set<String>
    /// Sufijos permitidos para navegación principal (coincide `host == suffix` o `host` termina en `.suffix`).
    public let mainHostSuffixes: Set<String>
    /// Hosts permitidos solo para subrecursos (imágenes, scripts, fuentes, XHR del proveedor).
    public let resourceHostSuffixes: Set<String>

    public init(
        mainHosts: Set<String>,
        mainHostSuffixes: Set<String>,
        resourceHostSuffixes: Set<String>
    ) {
        self.mainHosts = mainHosts
        self.mainHostSuffixes = mainHostSuffixes
        self.resourceHostSuffixes = resourceHostSuffixes
    }

    /// Política V0. Los flujos de autenticación de Google (`accounts.google.com`) se
    /// incluyen porque el inicio de sesión legítimo los requiere; si Google rechaza
    /// autenticar dentro de WKWebView, se documenta como limitación, no se elude.
    public static let v0 = NavigationPolicy(
        mainHosts: ["music.youtube.com", "www.youtube.com", "m.youtube.com", "youtube.com", "accounts.youtube.com"],
        mainHostSuffixes: [],
        resourceHostSuffixes: [
            "google.com", "googleusercontent.com", "gstatic.com", "googleapis.com", "ytimg.com",
            "youtube.com", "ggpht.com", "googlevideo.com", "youtubekids.com", "google-analytics.com",
            "doubleclick.net", "googlesyndication.com", "googletagmanager.com", "crashlytics.com",
        ]
    )

    public func host(of url: URL) -> String? {
        url.host?.lowercased()
    }

    private func matches(_ host: String, suffix: String) -> Bool {
        host == suffix || host.hasSuffix("." + suffix)
    }

    /// Navegación principal (lo que el usuario ve como página).
    public func decideMainNavigation(to url: URL) -> NavigationDecision {
        guard let scheme = url.scheme?.lowercased() else { return .block }
        guard scheme == "https" || scheme == "about" else { return .block }
        guard scheme == "https" else { return .allow }
        guard let host = host(of: url) else { return .block }
        if mainHosts.contains(host) { return .allowMain }
        if mainHostSuffixes.contains(where: { matches(host, suffix: $0) }) { return .allowMain }
        return .block
    }

    /// Subrecurso cargado por la página ya permitida.
    public func allowsResource(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "wss",
              let host = host(of: url) else { return false }
        if mainHosts.contains(host) || mainHostSuffixes.contains(where: { matches(host, suffix: $0) }) {
            return true
        }
        return resourceHostSuffixes.contains(where: { matches(host, suffix: $0) })
    }

    /// Dominio de destino de un enlace externo (p. ej. `target="_blank"`). ISyWebKit no
    /// abre nada fuera del proveedor; la UI ofrece copiar la URL como única salida.
    public func isExternal(_ url: URL) -> Bool {
        decideMainNavigation(to: url) == .block
    }
}
