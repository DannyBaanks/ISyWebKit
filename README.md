# ISyWebKit V0 — micronavegador WebKit para YouTube Music en iOS

ISyWebKit es un contenedor nativo ligero sobre `WKWebView` (el WebKit que iOS proporciona),
especializado exclusivamente en YouTube Music. No es un navegador general ni un motor de
reproducción propio: carga `https://music.youtube.com`, deja que la interfaz original del
proveedor haga su trabajo, y ofrece además una **representación estructurada** de los
metadatos que la página publica, a través de un contrato JSON independiente de WebKit.

## Estado

| Fase | Estado | Evidencia |
|---|---|---|
| A — Micronavegador funcional | Código completo (con bloqueador de anuncios solo-YouTube); compilado para iOS; **sin ejecutar en dispositivo** | `Evidence/build/` |
| B — Paridad observable con Safari | **PENDIENTE** (plantilla y protocolo listos) | `Evidence/parity-matrix.md` |
| C — Parser de metadatos | Implementado y probado con fixtures sintéticos; **sin validar contra el sitio real** | `swift test` |
| D — Contrato de integración | Implementado; exportación JSON local en la vista Diagnóstico | `Evidence/contract-examples/` |
| E — Rendimiento | Instrumentación lista (hitos y registro); **sin mediciones** | `Diagnostics/` |

Este repositorio se produjo en **Linux** (Ubuntu 24.04, Swift 6.4.2, xtool 1.24 con SDK
Darwin). No se dispone de macOS, Xcode, Apple ID en xtool ni un iPhone conectado durante el
desarrollo, por lo que **no se afirma que la app se haya ejecutado en iOS**. Todo lo que
depende del dispositivo está marcado como pendiente.

## Estructura

```
ISyWebKit/
├── App/                 # Ejecutable iOS: SwiftUI (AppModel, ContentView, DiagnosticsView)
│   └── WebContainer.swift -> ../WebContainer/WebContainer.swift (symlink, ver abajo)
├── WebContainer/        # WKWebView + delegados de navegación + observación de la página (iOS)
├── Browser/             # BrowserConfiguration, NavigationPolicy, ContentRules (puros, en Core)
├── Metadata/            # TrackMetadata, MetadataExtractor, PageScript (puros, en Core)
├── Bridge/              # ProviderBridge, ProviderEvent (contrato music-provider.v1)
├── Diagnostics/         # PlaybackDiagnostics (registro e hitos)
├── Core/                # Symlinks a las carpetas anteriores: una sola fuente de verdad
├── Tests/               # XCTest + fixtures sintéticos (corren en Linux)
├── Evidence/            # Matriz de paridad, ejemplos JSON, logs de build
├── Package.swift        # Core (Linux/iOS) + ejecutable iOS con ISY_WEBKIT_IOS=1
├── xtool.yml            # Paquete para xtool (Linux → ios-arm64)
├── Info.plist
└── scripts/build-ipa.sh
```

Separación deliberada:

- **Core** (`ISyWebKitCore`) no importa UIKit ni WebKit. Contrato, parser, política y
  configuración se prueban con `swift test` en cualquier plataforma.
- **App + WebContainer** (`ISyWebKit`) solo existen para iOS. Traducen el Core a WebKit.

## Compilar y probar

### En Linux (o macOS) — tests del Core

```bash
swift test
```

### En Linux — IPA para iOS con xtool

Requisitos: `xtool` con el SDK Darwin instalado (`xtool sdk status`), Swift 6, `python3`,
`unzip`, `zip`.

```bash
scripts/build-ipa.sh                # → .build/ISyWebKit-unsigned.ipa
```

El script compila con `xtool dev build -c release --ipa`, resuelve las variables `$(...)`
del `Info.plist` y empaqueta un IPA **sin firmar**.

### Firmar e instalar (requiere Apple ID; no realizado en este entorno)

```bash
xtool auth login                     # Apple ID (cuenta gratuita sirve 7 días)
xtool install .build/ISyWebKit-unsigned.ipa   # con el iPhone conectado por USB
```

En macOS con Xcode, abre el paquete con `xtool dev generate-xcode-project` o crea un proyecto
que use `Package.swift` como paquete Swift; el ejecutable es `ISyWebKit`.

## Cómo funciona

### Navegación restringida (`NavigationPolicy`)

Solo se permite navegación principal hacia `music.youtube.com`, `youtube.com`,
`accounts.youtube.com` (inicio de sesión de Google). Los subrecursos se limitan a dominios
del proveedor (`googlevideo.com`, `ytimg.com`, `gstatic.com`, `googleapis.com`, …). Cualquier
otro dominio se bloquea y se registra en el diagnóstico. No se oculta la naturaleza del
cliente: el User-Agent es el de Safari/WebKit y la app no intenta hacerse pasar por otro.

### Sesión (`BrowserConfiguration`)

Las cookies y el almacenamiento del sitio se guardan con `WKWebsiteDataStore.default()` (el
mecanismo oficial de WebKit). No se almacenan contraseñas ni se capturan credenciales; los
desafíos de autenticación HTTP se rechazan (`performDefaultHandling`).

### Metadatos (`MetadataExtractor` + `PageScript`)

Un script inyectado en la página lee **solo lo que la página publica**: `location.href`
(`watch?v=<id>`), los textos de la barra del reproductor (`ytmusic-player-bar`), etiquetas
`<meta>` y, si existe, el elemento `<video>`. No lee cookies, `localStorage`, tokens ni
respuestas de red. Para cada campo prueba varios selectores conocidos; el primero que exista
gana, y `matchedSelectors` indica qué camino funcionó, para que un cambio del sitio se
detecte como "campo perdido" y no como fallo total.

Swift valida lo recibido: un `videoId` que no cumple el formato de YouTube se descarta, una
URL de portada inválada se descarta, un estado no reconocido es `unknown`. Nunca se inventa
información.

### Bloqueo de anuncios — solo YouTube

ISyWebKit incluye un bloqueador **acotado a YouTube** (YouTube Music incluido), construido con
el mecanismo público de WebKit `WKContentRuleListStore`: reglas declarativas que WebKit compila
y cachea. Nada global: **todas** las reglas llevan `if-domain: ["*youtube.com"]`, así que solo
se aplican cuando el documento cargado es de `youtube.com` o un subdominio; en cualquier otro
sitio el contenedor se comporta como si no hubiera bloqueador.

- **Cosmética**: oculta banners, overlays del reproductor, slots de anuncios y la barra
  promo de Premium (`#masthead-ad`, `.ytp-ad-module`, `ytd-ad-slot-renderer`,
  `ytmusic-mealbar-promo-renderer`, …).
- **Red**: bloquea peticiones a `doubleclick.net`, `googlesyndication.com`,
  `googleadservices.com`, `googletagservices.com`, `moatads.com` y a las rutas de anuncios de
  youtube.com (`/pagead`, `/api/stats/ads`, `/ptracking`, `/get_midroll_`).
- **Nunca toca** el stream (`googlevideo.com`), las miniaturas (`ytimg.com`), los recursos
  estáticos (`gstatic.com`, `googleapis.com`) ni la API del reproductor (`youtubei`). Los tests
  lo garantizan (`ContentRulesTests`).

Límite honesto: los anuncios *in-stream* insertados por el servidor dentro del propio vídeo no
se eliminan con reglas declarativas; hacerlo requeriría parchear el reproductor con scripts,
que es frágil y es lo que dispara el aviso anti-bloqueadores de YouTube. V0 no lo hace. Si
YouTube muestra ese aviso, el bloqueador se **desactiva desde Diagnóstico** (interruptor
"Bloquear anuncios de YouTube") y la reproducción vuelve a funcionar.

### Sin polling continuo

La página instala un `MutationObserver` sobre `ytmusic-player-bar` y avisa a Swift por
`window.webkit.messageHandlers.isywebkit` **solo cuando cambia el título o la URL**. Swift
entonces evalúa el script de extracción y actualiza el contrato.

### Contrato (`ProviderBridge`)

```json
{
  "schema": "music-provider.v1",
  "provider": "youtube_music",
  "track": { "id": null, "title": null, "artist": null, "album": null,
             "artwork_url": null, "canonical_url": null, "duration_ms": null },
  "playback": { "owner": "external_provider", "state": "unknown", "position_ms": null },
  "capabilities": { "search": true, "metadata": true, "play": false, "pause": false,
                    "seek": false, "next": false, "previous": false }
}
```

Los campos desconocidos aparecen como `null` (no se omiten). Las capacidades solo son
`true` si están verificadas: en V0 solo `search` (la caja de búsqueda del proveedor existe) y
`metadata` (el contenedor expone lo que obtiene). Eventos: `provider.ready`, `provider.error`,
`track.changed`, `metadata.updated`, `playback.changed`, `capabilities.changed`.

La aplicación consumidora (en el futuro ISyMusic) solo necesita este JSON; nada del DOM ni de
WebKit aparece en él.

### Vista de diagnóstico

Icono de onda en la barra inferior: contrato en vivo, pista, estado de reproducción,
capacidades, registro de eventos y **Exportar JSON local** (Documentos de la app). Sirve para
producir la evidencia de la Fase B sin conectar un depurador.

## Limitaciones conocidas (V0)

- **Sin reproducción propia ni en segundo plano garantizada.** El audio vive dentro de
  WebKit. Si la página usa Media Session y iOS lo expone, puede aparecer en el Centro de
  control; si no, no. No se ha verificado en dispositivo.
- **Inicio de sesión de Google en WebView** puede ser rechazado por Google ("Este navegador o
  app no puede ser seguro"). Si ocurre, se documenta como limitación; no se elude.
- **La extracción depende del DOM del proveedor**, que cambia sin aviso. El parser degrada
  campo a campo y lo evidencia con `matchedSelectors`; los fixtures de `Tests/` simulan un
  sitio cambiado.
- **Sin servidor HTTP, WebSocket, MCP ni comunicación remota** (fuera de alcance en V0).

## Fuera de alcance

Integración directa con ISyMusic, navegador general, importación del catálogo personal,
motor multimedia propio, descarga de contenido protegido, reproductores ocultos,
infraestructura multiagente, sistema de permisos personalizado.

## Licencia

Uso interno del ecosistema ISyCo. Respeta los términos de YouTube Music y de Google.
