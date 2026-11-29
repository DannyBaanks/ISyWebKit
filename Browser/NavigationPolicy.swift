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

    /// Política V0. El inicio de sesión de Google es el ÚNICO flujo externo al proveedor
    /// que se admite como navegación principal, y se limita a los hosts exactos que Google
    /// usa para autenticar. Todo lo demás fuera de YouTube se bloquea: no se convierte en un
    /// navegador general.
    ///
    /// Si Google rechaza autenticar dentro de WKWebView, se documenta como limitación
    /// (`NOT_DEMONSTRATED`/`UNSUPPORTED`), no se elude.
    ///
    /// Nota: `accounts.google.com` faltaba en V0 aunque el comentario lo daba por incluido;
    /// sin él, `decideMainNavigation` bloqueaba el login y el OAuth era imposible.
    public static let v0 = NavigationPolicy(
        mainHosts: [
            // Proveedor.
            "music.youtube.com", "www.youtube.com", "m.youtube.com", "youtube.com",
            // Salto interno de YouTube hacia el login.
            "accounts.youtube.com",
            // Flujo de autenticación de Google (login de YouTube Music).
            "accounts.google.com", "accounts.google.co", "accounts.google.com.mx",
        ],
        mainHostSuffixes: [],
        resourceHostSuffixes: [
            "google.com", "googleusercontent.com", "gstatic.com", "googleapis.com", "ytimg.com",
            "youtube.com", "ggpht.com", "googlevideo.com", "youtubekids.com", "google-analytics.com",
            "doubleclick.net", "googlesyndication.com", "googletagmanager.com", "crashlytics.com",
        ]
    )

    /// Hosts del flujo de inicio de sesión de Google, admitidos como navegación principal
    /// aunque no pertenezcan al proveedor. Es la única excepción fuera de YouTube.
    public static let googleSignInHosts: Set<String> = [
        "accounts.google.com",
        "accounts.google.co",
        "accounts.google.com.mx",
        "accounts.youtube.com",
    ]

    /// `true` si la URL es parte del flujo de autenticación de Google.
    public func isGoogleSignIn(_ url: URL) -> Bool {
        guard let host = host(of: url) else { return false }
        return Self.googleSignInHosts.contains(host)
    }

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
