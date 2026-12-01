import Foundation
import SwiftUI
import WebKit
import ISyWebKitCore

/// Comandos que la barra de herramientas emite hacia el contenedor web.
public enum NavigationCommand { case back, forward, reload }

/// Contenedor nativo ligero sobre `WKWebView`. Delega todo el trabajo pesado en WebKit.
public struct WebContainer: UIViewRepresentable {
    public let configuration: BrowserConfiguration
    public let policy: NavigationPolicy
    public let bridge: ProviderBridge
    public let diagnostics: PlaybackDiagnostics
    /// Callbacks hacia la UI (estado de carga, URL actual, errores).
    public let onStateChange: @Sendable (WebContainerState) -> Void
    /// Sesión de audio y política de relanzado al volver del segundo plano.
    /// Opcional: sin él, el contenedor funciona igual (útil en pruebas y en Linux).
    public let audioSession: AudioSessionController?
    /// Avisa del desplazamiento para apartar los controles flotantes. Opcional.
    public let onScrollActivity: (@Sendable (Bool) -> Void)?
    /// Comando de navegación pendiente; el contenedor lo ejecuta y lo limpia.
    public let navigationCommand: Binding<NavigationCommand?>
    /// Bumped cuando cambia la configuración (p. ej. modo de contenido) para recrear el contenedor.
    public let generation: Int

    public init(
        configuration: BrowserConfiguration,
        policy: NavigationPolicy = .v0,
        bridge: ProviderBridge,
        diagnostics: PlaybackDiagnostics,
        navigationCommand: Binding<NavigationCommand?>,
        generation: Int,
        audioSession: AudioSessionController? = nil,
        onScrollActivity: (@Sendable (Bool) -> Void)? = nil,
        onStateChange: @escaping @Sendable (WebContainerState) -> Void
    ) {
        self.configuration = configuration
        self.policy = policy
        self.bridge = bridge
        self.diagnostics = diagnostics
        self.navigationCommand = navigationCommand
        self.generation = generation
        self.audioSession = audioSession
        self.onScrollActivity = onScrollActivity
        self.onStateChange = onStateChange
    }

    public func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: context.coordinator.makeWebViewConfiguration())
        webView.customUserAgent = configuration.userAgent
        // Los gestos de atrás/adelante del sistema se quedan dentro del borde izquierdo y
        // **competían** con los carruseles horizontales del sitio ("no paso a otra canción",
        // visto en dispositivo 2026-11-29): al empezar el arrastre cerca del canto, WebKit
        // se quedaba el gesto para navegar. La navegación sigue en la barra flotante.
        webView.allowsBackForwardNavigationGestures = false
        // Sin retardo de 150 ms al entregar el toque: el sitio (carruseles, botones del
        // reproductor) responde al primer contacto y no al "soltar".
        webView.scrollView.delaysContentTouches = false
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.attach(webView)
        context.coordinator.observeScroll(webView, reporting: onScrollActivity)
        // Sin una sesión de audio activa, iOS pausa el reproductor al minimizar.
        audioSession?.configureIfNeeded()
        context.coordinator.observeLifecycle(audioSession: audioSession)
        diagnostics.log(.app, "WKWebView creado · modo=\(configuration.contentMode.rawValue) · sesión persistente=\(configuration.persistsSession)")
        // La carga espera a que el bloqueador esté instalado: si se carga antes, el primer
        // arranque (sin lista cacheada) navega sin reglas y los anuncios se cuelan.
        context.coordinator.installContentRules(into: webView.configuration.userContentController) {
            DispatchQueue.main.async {
                webView.load(URLRequest(url: BrowserConfiguration.providerHome))
            }
        }
        diagnostics.mark(PlaybackDiagnostics.milestoneAppReady)
        return webView
    }

    public func updateUIView(_ uiView: WKWebView, context: Context) {
        if let command = navigationCommand.wrappedValue {
            switch command {
            case .back: if uiView.canGoBack { uiView.go(to: uiView.backForwardList.backItem!) }
            case .forward: if uiView.canGoForward { uiView.go(to: uiView.backForwardList.forwardItem!) }
            case .reload: uiView.reloadFromOrigin()
            }
            Task { @MainActor in navigationCommand.wrappedValue = nil }
        }
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(configuration: configuration, policy: policy, bridge: bridge, diagnostics: diagnostics, onStateChange: onStateChange)
    }

    // MARK: - Estado visible para la UI

    public struct WebContainerState: Equatable, Sendable {
        public var isLoading: Bool
        public var canGoBack: Bool
        public var canGoForward: Bool
        public var url: URL?
        public var estimatedProgress: Double
        public var lastError: String?
        /// Reglas de bloqueo de anuncios que WebKit tiene aplicadas en este contenedor.
        public var contentRuleCount: Int
        /// Bloqueos de anuncios contados en esta sesión: cortes en la política y popups.
        /// Sirve para ver que el bloqueador trabaja aunque el sitio no muestre nada.
        public var adBlockCount: Int
        /// Hosts bloqueados con su número de cortes, para cazar patrones de anuncios.
        public var blockedAdHosts: [String: Int] = [:]

        public static let idle = WebContainerState(isLoading: false, canGoBack: false, canGoForward: false, url: nil, estimatedProgress: 0, lastError: nil, contentRuleCount: 0, adBlockCount: 0, blockedAdHosts: [:])
    }

    // MARK: - Coordinator

    public final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let configuration: BrowserConfiguration
        private let policy: NavigationPolicy
        private let bridge: ProviderBridge
        private let diagnostics: PlaybackDiagnostics
        private let onStateChange: @Sendable (WebContainerState) -> Void
        private weak var webView: WKWebView?
        private var state = WebContainerState.idle {
            didSet { onStateChange(state) }
        }
        /// Evita relanzar la extracción si el sitio cambia el DOM sin cambiar de pista.
        private var lastSignature: String?
        private var timeoutWorkItem: DispatchWorkItem?

        init(
            configuration: BrowserConfiguration,
            policy: NavigationPolicy,
            bridge: ProviderBridge,
            diagnostics: PlaybackDiagnostics,
            onStateChange: @escaping @Sendable (WebContainerState) -> Void
        ) {
            self.configuration = configuration
            self.policy = policy
            self.bridge = bridge
            self.diagnostics = diagnostics
            self.onStateChange = onStateChange
            super.init()
            bridge.setSink { [weak self] event in
                self?.diagnostics.log(.bridge, event.kind.rawValue + (event.detail.map { " · \($0)" } ?? ""))
            }
        }

        func attach(_ webView: WKWebView) {
            self.webView = webView
            webView.addObserver(self, forKeyPath: #keyPath(WKWebView.estimatedProgress), options: .new, context: nil)
            webView.addObserver(self, forKeyPath: #keyPath(WKWebView.url), options: .new, context: nil)
            webView.addObserver(self, forKeyPath: #keyPath(WKWebView.canGoBack), options: .new, context: nil)
            webView.addObserver(self, forKeyPath: #keyPath(WKWebView.canGoForward), options: .new, context: nil)
        }

        deinit {
            webView?.removeObserver(self, forKeyPath: #keyPath(WKWebView.estimatedProgress))
            webView?.removeObserver(self, forKeyPath: #keyPath(WKWebView.url))
            webView?.removeObserver(self, forKeyPath: #keyPath(WKWebView.canGoBack))
            webView?.removeObserver(self, forKeyPath: #keyPath(WKWebView.canGoForward))
        }

        // MARK: Configuración de WebKit

        func makeWebViewConfiguration() -> WKWebViewConfiguration {
            let config = WKWebViewConfiguration()
            // Persistencia de cookies y almacenamiento del sitio mediante el mecanismo oficial.
            if configuration.persistsSession {
                config.websiteDataStore = .default()
            } else {
                config.websiteDataStore = .nonPersistent()
            }
            config.allowsInlineMediaPlayback = configuration.allowsInlineMediaPlayback
            config.mediaTypesRequiringUserActionForPlayback = configuration.allowsAutoplay ? [] : .all
            config.defaultWebpagePreferences.allowsContentJavaScript = true
            // Necesario para que Google pueda abrir su ventana de inicio de sesión: sin esto
            // WKWebView no invoca createWebViewWith y el popup del OAuth muere en silencio.
            // No convierte la app en un navegador: la política sigue decidiendo qué se abre.
            config.preferences.javaScriptCanOpenWindowsAutomatically = true
            #if DEBUG
            config.preferences.setValue(true, forKey: "developerExtrasEnabled")
            #endif

            // Puente de mensajes: la página puede avisar cambios sin polling continuo.
            let handler = ScriptMessageHandler { [weak self] message in
                self?.handleScriptMessage(message)
            }
            config.userContentController.add(handler, name: "isywebkit")
            // Observa mutaciones del DOM del reproductor y avisa solo cuando algo relevante cambia.
            let observerScript = WKUserScript(
                source: Self.pageObserverScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
            config.userContentController.addUserScript(observerScript)
            // Marca del canal: el sitio la dibuja fuera del vídeo; aquí se centra en la
            // banda negra superior. Se inyecta al final del documento y se recoloca sola.
            if configuration.centersChannelMark {
                config.userContentController.addUserScript(WKUserScript(
                    source: PageScript.channelMark,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                ))
            }
            return config
        }

        /// Hosts únicos bloqueados en esta sesión, para cazar patrones de anuncios.
        private var blockedAdHosts: [String: Int] = [:]

        /// Registra un bloqueo de publicidad. No genera error de usuario: es lo esperado.
        ///
        /// El registro guarda el host y el prefijo de su primer componente (`tpc` en
        /// `tpc.googlesyndication.com`) y lo lista en Diagnóstico: así se ve qué patrón
        /// usan las llamadas de anuncios y se pueden añadir reglas con evidencia, no a ojo.
        private func noteAdBlocked(host: String, kind: String) {
            state.adBlockCount += 1
            blockedAdHosts[host, default: 0] += 1
            state.blockedAdHosts = blockedAdHosts
            let prefix = host.split(separator: ".").first.map(String.init) ?? host
            let total = blockedAdHosts.count
            diagnostics.log(
                .navigation,
                "anuncio bloqueado (\(kind)) · host=\(host) · prefijo=\(prefix) · distintos=\(total)"
            )
        }

        // MARK: Bloqueo de anuncios (solo youtube.com)

        /// Compila (o reutiliza) la lista de reglas de `ContentRules` y la instala en el
        /// controlador de contenido. Es el mecanismo público de WebKit (`WKContentRuleListStore`);
        /// la lista se cachea por identificador entre ejecuciones.
        /// Instala las reglas **antes** de cargar la página.
        ///
        /// Antes se llamaba desde `makeWebViewConfiguration`, pero la compilación es
        /// asíncrona y `makeUIView` cargaba el sitio de inmediato: en el primer arranque
        /// (sin lista cacheada) YouTube Music empezaba a cargar sin bloqueador. Por eso
        /// parecía que "no venía metido desde la compilación". Ahora la carga espera.
        func installContentRules(into controller: WKUserContentController,
                                 completion: @escaping @Sendable () -> Void) {
            guard configuration.blockYouTubeAds else {
                diagnostics.log(.page, "bloqueo de anuncios: desactivado")
                completion()
                return
            }
            guard let store = WKContentRuleListStore.default() else {
                diagnostics.log(.page, "bloqueo de anuncios: WKContentRuleListStore no disponible")
                completion()
                return
            }
            // Preferencia: las reglas que el build embebió en el bundle. Si no están
            // (tests, ejecución sin bundle), se generan desde el código como respaldo.
            let embedded = ContentRules.embeddedRules()
            let rules = embedded ?? ContentRules.youtubeAds
            let source = embedded == nil ? "runtime" : "bundle"
            guard let json = (try? ContentRules.jsonData(for: rules))
                    .flatMap({ String(data: $0, encoding: .utf8) }) else {
                diagnostics.log(.page, "bloqueo de anuncios: no se pudieron serializar las reglas")
                completion()
                return
            }
            let identifier = ContentRules.youtubeAdsIdentifier
            let ruleCount = rules.count
            let install: @Sendable (WKContentRuleList?) -> Void = { [weak self] list in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let list { controller.add(list) }
                    self.state.contentRuleCount = list == nil ? 0 : ruleCount
                    if list == nil {
                        self.diagnostics.log(.page, "bloqueo de anuncios: no se pudo compilar la lista")
                    } else {
                        self.diagnostics.log(.page, "bloqueo de anuncios activo: \(ruleCount) reglas (\(source)), solo youtube.com")
                    }
                    completion()
                }
            }
            store.lookUpContentRuleList(forIdentifier: identifier) { [weak self] cached, _ in
                if let cached { install(cached); return }
                store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
                    if let error { self?.diagnostics.log(.page, "compilacion de reglas fallo: \(error.localizedDescription)") }
                    install(list)
                }
            }
        }

        // MARK: Navegación

        public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel); return
            }
            // `targetFrame == nil` significa ventana nueva (popup) o subrecurso sin frame.
            // Ojo: antes se juzgaba solo con `allowsResource`, y eso dejaba pasar popups a
            // redes de anuncios (`tc.googlesyndication.com`) porque estaban en la lista de
            // subrecursos. Un popup solo se abre si es navegación principal legítima.
            if navigationAction.targetFrame == nil {
                let isPopup = navigationAction.navigationType == .linkActivated
                    || navigationAction.navigationType == .other
                if isPopup {
                    if policy.decideMainNavigation(to: url) == .block {
                        if policy.isAdNetwork(url) {
                            noteAdBlocked(host: url.host ?? "?", kind: "popup")
                        } else {
                            diagnostics.log(.navigation, "popup bloqueado", url: url.absoluteString)
                        }
                        decisionHandler(.cancel)
                    } else {
                        decisionHandler(.allow)
                    }
                } else {
                    let allowed = policy.allowsResource(url)
                    decisionHandler(allowed ? .allow : .cancel)
                    if !allowed {
                        if policy.isAdNetwork(url) {
                            noteAdBlocked(host: url.host ?? "?", kind: "recurso")
                        } else {
                            diagnostics.log(.navigation, "subrecurso bloqueado", url: url.absoluteString)
                        }
                    }
                }
                return
            }
            switch policy.decideMainNavigation(to: url) {
            case .allow, .allowMain:
                decisionHandler(.allow)
            case .block:
                if policy.isAdNetwork(url) {
                    // Bloqueo intencional de publicidad: NO es un fallo y no debe mostrarse
                    // como error. Antes salía "Dominio fuera del proveedor:
                    // tpc.googlesyndication.com" con un botón Reintentar, que confundía:
                    // el bloqueo funcionaba, pero parecía un fallo de la app.
                    noteAdBlocked(host: url.host ?? "?", kind: "navegación")
                } else {
                    diagnostics.log(.navigation, "navegación bloqueada", url: url.absoluteString)
                    bridge.reportError("navigation.blocked \(url.host ?? url.absoluteString)")
                    state.lastError = "Dominio fuera del proveedor: \(url.host ?? "?")"
                }
                decisionHandler(.cancel)
            }
        }

        public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            state.isLoading = true
            state.lastError = nil
            diagnostics.log(.navigation, "cargando", url: webView.url?.absoluteString)
            startTimeout()
        }

        public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            state.isLoading = false
            state.url = webView.url
            state.canGoBack = webView.canGoBack
            state.canGoForward = webView.canGoForward
            cancelTimeout()
            diagnostics.log(.navigation, "cargada", url: webView.url?.absoluteString)
            diagnostics.mark(PlaybackDiagnostics.milestoneProviderLoaded)
            bridge.markReady(detail: webView.url?.host)
            // Primera lectura tras cargar; las siguientes llegan por eventos del DOM.
            extractMetadata()
        }

        public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleFailure(error, url: webView.url)
        }

        public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleFailure(error, url: webView.url)
        }

        public func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                            completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            // No se almacenan ni se capturan credenciales: se rechazan desafíos de autenticación HTTP.
            diagnostics.log(.navigation, "desafío de autenticación rechazado", url: challenge.protectionSpace.host)
            completionHandler(.performDefaultHandling, nil)
        }

        private func handleFailure(_ error: Error, url: URL?) {
            state.isLoading = false
            cancelTimeout()
            let nsError = error as NSError
            let message = "navigation.failed dominio=\(nsError.domain) código=\(nsError.code) \(nsError.localizedDescription)"
            state.lastError = nsError.localizedDescription
            diagnostics.log(.navigation, message, url: url?.absoluteString)
            bridge.reportError(message)
        }

        private func startTimeout() {
            cancelTimeout()
            let seconds = configuration.navigationTimeoutSeconds
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.state.isLoading else { return }
                self.state.isLoading = false
                self.state.lastError = "Tiempo de espera agotado (\(seconds) s)"
                self.diagnostics.log(.navigation, "timeout de carga", url: self.webView?.url?.absoluteString)
                self.bridge.reportError("navigation.timeout")
            }
            timeoutWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + .init(seconds), execute: item)
        }

        private func cancelTimeout() {
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
        }

        // MARK: Ventanas emergentes y enlaces externos

        public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                            for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            // target="_blank" del proveedor (y la ventana de login de Google) se abre en el
            // mismo contenedor si es un flujo legítimo. La política es la única autoridad:
            // fuera de YouTube y del flujo de Google, se bloquea.
            guard let url = navigationAction.request.url else { return nil }
            switch policy.decideMainNavigation(to: url) {
            case .allow, .allowMain:
                if policy.isGoogleSignIn(url) {
                    diagnostics.log(.navigation, "inicio de sesión de Google en el contenedor", url: url.absoluteString)
                }
                webView.load(URLRequest(url: url))
            case .block:
                diagnostics.log(.navigation, "ventana emergente bloqueada", url: url.absoluteString)
                bridge.reportError("popup.blocked \(url.host ?? url.absoluteString)")
            }
            return nil
        }

        // MARK: Observación de la página

        override public func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
            guard let webView else { return }
            switch keyPath {
            case #keyPath(WKWebView.estimatedProgress)?:
                state.estimatedProgress = webView.estimatedProgress
            case #keyPath(WKWebView.url)?:
                state.url = webView.url
                state.canGoBack = webView.canGoBack
                state.canGoForward = webView.canGoForward
                // El cambio de URL (watch?v=...) es la señal más fiable de cambio de pista.
                if !state.isLoading { extractMetadata() }
            case #keyPath(WKWebView.canGoBack)?:
                state.canGoBack = webView.canGoBack
            case #keyPath(WKWebView.canGoForward)?:
                state.canGoForward = webView.canGoForward
            default:
                break
            }
        }

        private func handleScriptMessage(_ message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let event = body["event"] as? String else { return }
            switch event {
            case "isywebkit.extract":
                // La página solo avisa que algo cambió; la lectura la hace Swift para que el
                // script de extracción viva en el binario y se pueda actualizar sin tocar el sitio.
                extractMetadata()
            case "isywebkit.ready":
                diagnostics.log(.page, "observador de página instalado")
            default:
                break
            }
        }

        // MARK: Desplazamiento (para apartar los controles flotantes)

        private var scrollIdle: DispatchWorkItem?

        /// Avisa "desplazando" mientras el usuario mueve la página y "quieto" al parar.
        /// Se usa para apartar la barra y devolverla sola: no hace falta tocar nada.
        func observeScroll(_ webView: WKWebView, reporting: (@Sendable (Bool) -> Void)?) {
            guard let reporting else { return }
            scrollReporting = reporting
            webView.scrollView.delegate = self
        }

        private var scrollReporting: (@Sendable (Bool) -> Void)?

        /// Marca actividad de scroll y programa el aviso de "quieto" tras 0.45 s sin mover.
        private func noteScrollActivity() {
            guard let reporting = scrollReporting else { return }
            reporting(true)
            scrollIdle?.cancel()
            let item = DispatchWorkItem { reporting(false) }
            scrollIdle = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
        }

        // MARK: Ciclo de vida y audio en segundo plano

        /// `true` si había audio sonando cuando la app dejó de estar activa.
        private var wasPlayingWhenLeaving = false
        /// `true` solo si la app llegó a estar **de verdad** en segundo plano.
        /// Sacar el Centro de Control también dispara `willResignActive`; eso no es
        /// segundo plano, y tratarlo como tal era el bug de "pauso desde el panel y se
        /// vuelve a poner play".
        private var wentToBackground = false
        private var lifecycleObservers: [NSObjectProtocol] = []

        /// Observa el ciclo de vida para que la música no muera al minimizar.
        ///
        /// iOS pausa el audio de un WKWebView al pasar a segundo plano salvo que la app
        /// declare `UIBackgroundModes: audio` y tenga la sesión activa. Con ambas cosas el
        /// audio sigue; al volver, se relanza **solo si sonaba** (`AudioSessionPlan`).
        func observeLifecycle(audioSession: AudioSessionController?) {
            guard let audioSession, lifecycleObservers.isEmpty else { return }
            let center = NotificationCenter.default

            // 1) Se recuerda si sonaba. Aquí la página todavía está viva y visible.
            let resign = center.addObserver(
                forName: UIApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.probePlayback { probe in
                    Task { @MainActor in
                        self.wasPlayingWhenLeaving = audioSession.backgroundWillStart(probe: probe)
                    }
                }
            }

            // 2) Segundo plano real: solo aquí se arma el guardián. Abrir el Centro de
            //    Control no llega hasta aquí, así que ya no pelea con la pausa del usuario.
            let background = center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.wentToBackground = true
                self.setBackgroundGuard(armed: self.wasPlayingWhenLeaving)
            }

            // 3) Vuelta: se relanza una sola vez y solo si hubo segundo plano y sonaba.
            let become = center.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    let cameBack = self.wentToBackground
                    let wasPlaying = self.wasPlayingWhenLeaving
                    self.wentToBackground = false
                    self.wasPlayingWhenLeaving = false
                    let shouldResume = cameBack
                        && audioSession.foregroundDidStart(wasPlaying: wasPlaying)
                    if shouldResume { self.resumePlayback() }
                    self.disarmGuardSoon()
                }
            }

            lifecycleObservers = [resign, background, become]
        }

        /// Desarma el guardián al volver a primer plano, con un margen corto: el sitio se
        /// pausa solo justo al hacerse visible y hay que cubrir ese hueco. Después queda
        /// desarmado, así que pausar a mano funciona normal.
        private func disarmGuardSoon() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.setBackgroundGuard(armed: false)
            }
        }

        /// Pregunta a la página si hay audio sonando. Si el script falla, se asume que no:
        /// nunca se relanza a ciegas.
        private func probePlayback(_ completion: @escaping @Sendable (PlaybackProbe) -> Void) {
            guard let webView else { completion(.unknown); return }
            webView.evaluateJavaScript(AudioProbeScript.status) { result, _ in
                guard let json = result as? String,
                      let data = json.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Bool]
                else {
                    completion(.unknown)
                    return
                }
                completion(PlaybackProbe(
                    isPlaying: object["isPlaying"] ?? false,
                    hasPlayer: object["hasPlayer"] ?? false
                ))
            }
        }

        /// Arma o desarma el guardián de reproducción en segundo plano.
        private func setBackgroundGuard(armed: Bool) {
            guard let webView else { return }
            webView.evaluateJavaScript(AudioProbeScript.backgroundGuard(armed: armed)) { [weak self] result, error in
                guard let self else { return }
                if let error {
                    self.diagnostics.log(.app, "guardián de audio falló: \(error.localizedDescription)")
                    return
                }
                self.diagnostics.log(.app, "guardián de audio → \(result as? String ?? "?")")
            }
        }

        /// Continúa el audio que ya estaba sonando. No elige canción ni pulsa controles del sitio.
        private func resumePlayback() {
            guard let webView else { return }
            webView.evaluateJavaScript(AudioProbeScript.resume) { [weak self] result, error in
                guard let self else { return }
                if let error {
                    self.diagnostics.log(.app, "relanzado de audio falló: \(error.localizedDescription)")
                    return
                }
                self.diagnostics.log(.app, "audio relanzado al volver: \(result as? String ?? "?")")
            }
        }

        /// Lanza la extracción puntual. El resultado llega por `isywebkit.extract`.
        func extractMetadata() {
            guard let webView else { return }
            // Se evalúa en el frame principal; el script devuelve JSON puro (sin información sensible).
            webView.evaluateJavaScript(PageScript.extraction) { [weak self] result, scriptError in
                guard let self else { return }
                if let scriptError {
                    self.diagnostics.log(.metadata, "script falló: \(scriptError.localizedDescription)")
                    return
                }
                do {
                    try MetadataExtractor().apply(result, to: self.bridge)
                    self.diagnostics.mark(PlaybackDiagnostics.milestoneFirstMetadata)
                } catch {
                    self.diagnostics.log(.metadata, "extracción falló: \(error)")
                }
            }
        }

        /// Inyectado al final del documento: observa el reproductor y pide una extracción
        /// cuando el título/el vídeo cambian (sin polling continuo).
        static let pageObserverScript = """
        (function() {
          if (window.__isywebkitObserver) { return; }
          window.__isywebkitObserver = true;
          var lastTitle = null, lastHref = null;
          function notify() {
            try { window.webkit.messageHandlers.isywebkit.postMessage({ event: 'isywebkit.extract' }); } catch (e) {}
          }
          function check() {
            var t = document.querySelector('.title.ytmusic-player-bar, ytmusic-player-bar .title');
            var title = t ? (t.textContent || '').trim() : null;
            var href = location.href;
            if (title !== lastTitle || href !== lastHref) {
              lastTitle = title; lastHref = href;
              notify();
            }
          }
          var target = document.querySelector('ytmusic-player-bar') || document.body;
          if (target) {
            var mo = new MutationObserver(function() { check(); });
            mo.observe(target, { childList: true, subtree: true, characterData: true, attributes: true });
          }
          window.addEventListener('popstate', check);
          window.addEventListener('hashchange', check);
          check();
          try { window.webkit.messageHandlers.isywebkit.postMessage({ event: 'isywebkit.ready' }); } catch (e) {}
        })();
        """
    }
}

/// Recibe los mensajes `window.webkit.messageHandlers.isywebkit.postMessage(...)`.
final class ScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private let handler: (WKScriptMessage) -> Void
    init(_ handler: @escaping (WKScriptMessage) -> Void) { self.handler = handler }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        handler(message)
    }
}

// El contenedor ya es delegado de navegación; aquí se suma el de scroll del `scrollView`.
// Se separa en una extensión para no mezclar el ciclo de WebKit con el de UIKit.
extension WebContainer.Coordinator: UIScrollViewDelegate {
    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        noteScrollActivity()
    }

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        noteScrollActivity()
    }
}
