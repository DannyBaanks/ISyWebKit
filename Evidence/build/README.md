# Evidencia de compilación — ISyWebKit V0

Generado (actualizado al commit final): 2026-11-29T02:53:52Z

## Entorno
```
Linux 7.0.0-43-generic x86_64
Swift version 6.4.2 (swift-6.4.2-RELEASE)
xtool xtool 1.24.0
Darwin SDK is installed
  Path: <redacted>
  Flavor: slim
  Version: epoch=4,darwinTools=1.1.0,oam=1.4.1
```

## Resultado
```
Build complete! (1.07 secs)
Info.plist: dev.isyco.isywebkit 0.1.0
IPA: /home/danny/Development/ISyCo Git/ISyWebKit/.build/ISyWebKit-unsigned.ipa
affa70eab06cf1d3c5f60924761ddfca7738d354844c94f99f7b6417ffd68997  /home/danny/Development/ISyCo Git/ISyWebKit/.build/ISyWebKit-unsigned.ipa
```

## Verificación del IPA
```
---------  ---------- -----   ----
        0  2026-11-28 20:53   Payload/
        0  2026-11-28 20:53   Payload/ISyWebKit.app/
   202463  (binario)   Payload/ISyWebKit.app/ISyWebKit
      922  2026-11-28 20:53   Payload/ISyWebKit.app/Info.plist
---------                     -------

ISyWebKit: Mach-O 64-bit arm64 executable, flags:<NOUNDEFS|DYLDLINK|TWOLEVEL|PIE>

Frameworks del sistema enlazados (LC_LOAD_DYLIB, sin dependencias de terceros):
  Foundation.framework/Foundation
  Combine.framework/Combine
  WebKit.framework/WebKit
  UIKit.framework/UIKit
  SwiftUI.framework/SwiftUI · SwiftUICore.framework/SwiftUICore
  + libswift_* del runtime (Concurrency, CoreAudio, Metal, …)
```

## Bloqueador de anuncios (solo YouTube)

Reglas declarativas `WKContentRuleListStore`, todas con `if-domain: ["*youtube.com"]`:
1 cosmética (oculta banners/overlays) + 6 de red (`doubleclick.net`, `googlesyndication.com`,
`googleadservices.com`, `googletagservices.com`, `moatads.com`, rutas `/pagead`, `/api/stats/ads`,
`/ptracking`, `/get_midroll_` de youtube.com). No tocan `googlevideo.com`, `ytimg.com`,
`gstatic.com`, `googleapis.com` ni `youtubei` (garantizado por `ContentRulesTests`).

## NO demostrado

Este IPA **no se ha firmado ni instalado en un iPhone**. La compilación demuestra que el
código es válido para ios-arm64 y enlaza contra WebKit/AVFoundation; no demuestra
comportamiento en dispositivo (Fase B) ni la extracción real de metadatos (Fase C en sitio real).
