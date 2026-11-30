// ip2pwa_probe.swift
//
// Un sondeo deliberadamente entero, compilado DENTRO de la app que se envía.
//
// No es lógica de producto: existe para poder afirmar algo verificable sobre el
// binario real, en vez de sobre un corpus sintético. Vive en ISyWebKitCore
// porque ese módulo compila en Linux (`swift test`) y en iOS (xtool), lo que
// permite comparar la misma fuente compilada por los dos toolchains.
//
// Requisitos que el sondeo respeta a propósito:
//   - sólo enteros: sin Foundation, sin asignación, sin llamadas externas,
//     así que en el binario es una función hoja (ningún `bl`).
//   - ABI C explícita (`@_cdecl`): x0,x1,x2 -> x0, que es lo que el runtime
//     ip2pwa sabe alimentar sin shims.
//   - aritmética envolvente (&+, &*, &-) para que no existan trampas.

/// Mezcla determinista de tres enteros. Ningún valor de entrada es especial.
@_cdecl("ip2pwa_probe")
public func ip2pwa_probe(_ a: Int64, _ b: Int64, _ c: Int64) -> Int64 {
    var acc = a &* 3 &+ b
    var i: Int64 = 0
    while i < 4 {
        acc = (acc << 2) ^ (acc >> 3)
        acc = acc &+ (c &* (i &+ 1))
        i &+= 1
    }
    if acc < 0 {
        acc = 0 &- acc
    }
    var u = UInt64(bitPattern: acc)
    u = (u >> 7) | (u << 57)
    if u > 0x1_2345_6789 {
        u ^= 0xdead_beef
    } else {
        u &+= 0x1000
    }
    return Int64(bitPattern: u % 1_000_003)
}

/// Segundo sondeo, con otra forma: FNV-1a sobre los 8 bytes de `a &+ b`.
/// Sirve como prueba diferencial independiente del primero (bucles, xor,
/// multiplicación envolvente y desplazamientos en vez de csel/cneg).
@_cdecl("ip2pwa_fold")
public func ip2pwa_fold(_ a: Int64, _ b: Int64) -> Int64 {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    var x = UInt64(bitPattern: a) &+ UInt64(bitPattern: b)
    var i: Int64 = 0
    while i < 8 {
        h = (h ^ (x & 0xff)) &* 0x100_0000_01b3
        x = x >> 8
        i &+= 1
    }
    return Int64(bitPattern: h & 0x7fff_ffff_ffff_ffff)
}
