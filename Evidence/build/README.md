# Evidencia de compilación — ISyWebKit V0

Generado: 2026-11-29T02:53:52Z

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
   701296  2026-11-28 20:53   Payload/ISyWebKit.app/ISyWebKit
      922  2026-11-28 20:53   Payload/ISyWebKit.app/Info.plist
---------                     -------

ISyWebKit: Mach-O 64-bit arm64 executable, flags:<NOUNDEFS|DYLDLINK|TWOLEVEL|PIE>

Frameworks del sistema enlazados (LC_LOAD_DYLIB):
/System/Library/Frameworks/Combine.framework/Combine
/System/Library/Frameworks/Foundation.framework/Foundation
/System/Library/Frameworks/SwiftUICore.framework/SwiftUICore
/System/Library/Frameworks/SwiftUI.framework/SwiftUI
/System/Library/Frameworks/UIKit.framework/UIKit
/System/Library/Frameworks/WebKit.framework/WebKit
/usr/lib/dyld
/usr/lib/libobjc.A.dylib
/usr/lib/libSystem.B.dylib
/usr/lib/swift
/usr/lib/swift/libswift_Concurrency.dylib
/usr/lib/swift/libswiftCoreAudio.dylib
/usr/lib/swift/libswiftCore.dylib
/usr/lib/swift/libswiftCoreFoundation.dylib
/usr/lib/swift/libswiftCoreImage.dylib
/usr/lib/swift/libswiftCoreLocation.dylib
/usr/lib/swift/libswiftDarwin.dylib
/usr/lib/swift/libswiftDispatch.dylib
/usr/lib/swift/libswiftMetal.dylib
/usr/lib/swift/libswiftObjectiveC.dylib
/usr/lib/swift/libswiftos.dylib
/usr/lib/swift/libswiftOSLog.dylib
/usr/lib/swift/libswiftQuartzCore.dylib
/usr/lib/swift/libswiftsimd.dylib
/usr/lib/swift/libswiftSpatial.dylib
/usr/lib/swift/libswiftUIKit.dylib
/usr/lib/swift/libswiftUniformTypeIdentifiers.dylib
/usr/lib/swift/libswiftXPC.dylib
```

## NO demostrado

Este IPA **no se ha firmado ni instalado en un iPhone**. La compilación demuestra que el
código es válido para ios-arm64 y enlaza contra WebKit/AVFoundation; no demuestra
comportamiento en dispositivo (Fase B) ni la extracción real de metadatos (Fase C en sitio real).
