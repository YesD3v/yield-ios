// SPDX-FileCopyrightText: 2026 YesD3v
// SPDX-License-Identifier: LicenseRef-Yield-1.0

#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// What goes from one device to another over the Wi-Fi is for nobody else: the two agree on keys (P-256), show the same number so nobody can
/// stand between them, and everything after that is sealed (AES-256-GCM). The desktop's `seal.rs` and Android's `Seal.kt` do the very same.
final class Seal {
    private let key: SymmetricKey
    private var count: UInt64 = 0
    init(_ key: Data) { self.key = SymmetricKey(data: key) }

    private func nonce() throws -> AES.GCM.Nonce {
        defer { count += 1 }
        return try AES.GCM.Nonce(data: Data(count: 4) + withUnsafeBytes(of: count.bigEndian) { Data($0) })
    }
    func close(_ plain: Data) throws -> Data {
        let b = try AES.GCM.seal(plain, using: key, nonce: nonce())
        var out = Data(capacity: plain.count + 16) // (a piece of its own: what comes out of there counts from the middle of something larger)
        out.append(b.ciphertext)
        out.append(b.tag)
        return out
    }
    /// Fails if anything about it was changed, or if it isn't the next one.
    func open(_ sealed: Data) throws -> Data {
        guard sealed.count >= 16 else { throw other("too short") }
        return try AES.GCM.open(AES.GCM.SealedBox(nonce: nonce(), ciphertext: sealed.dropLast(16), tag: sealed.suffix(16)), using: key)
    }

    /// One device's half of what's agreed on, used once.
    struct Key {
        private let half = P256.KeyAgreement.PrivateKey()
        var open: Data { half.publicKey.x963Representation }
        /// (A point beside the curve, which would tell something about our half, is refused.)
        func with(_ theirs: Data) throws -> Data {
            guard theirs.count == Seal.OPEN, theirs.first == 4 else { throw other("that's no key") }
            return try half.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(x963Representation: theirs)).withUnsafeBytes { Data($0) }
        }
    }

    /// What's said by the one that spoke first, what's said by the other, and the number both show.
    struct Agreed { let first: Seal, second: Seal, number: String }

    static let OPEN = 65
    static func random(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) }
    static func sha256(_ parts: Data...) -> Data { var h = SHA256(); for p in parts { h.update(data: p) }; return Data(h.finalize()) }
    private static func hmac(_ key: Data, _ data: Data) -> Data { Data(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key))) }
    static func derive(_ salt: Data, _ secret: Data, _ what: String) -> Data { hmac(hmac(salt, secret), Data(what.utf8) + [1]) }

    /// Said before its key is shown, so nobody can pick one that makes the numbers fit.
    static func promise(_ key: Data, _ nonce: Data) -> Data { sha256(Data("yield promise".utf8), key, nonce) }

    static func agree(_ mine: Key, _ theirs: Data, first: (key: Data, nonce: Data), second: (key: Data, nonce: Data)) throws -> Agreed {
        let secret = try mine.with(theirs), all = sha256(Data("yield data 1".utf8), first.key, first.nonce, second.key, second.nonce)
        let n = derive(all, secret, "number").prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) } % 1_000_000
        return Agreed(first: Seal(derive(all, secret, "first")), second: Seal(derive(all, secret, "second")), number: String(format: "%03d %03d", Int(n / 1000), Int(n % 1000)))
    }

    /// Shows that somebody has this key, without showing it.
    static func tag(_ key: Data, _ parts: Data...) -> Data { hmac(key, parts.reduce(Data(), +)) }
    /// Two that know each other (they have the key `pair`) agree on new ones for this once. The first seal is for the one that began.
    static func agreeAgain(_ mine: Key, _ theirs: Data, _ pair: Data, first: (key: Data, nonce: Data), second: (key: Data, nonce: Data)) throws -> (Seal, Seal) {
        let secret = try mine.with(theirs) + pair, all = sha256(Data("yield sync 1".utf8), first.key, first.nonce, second.key, second.nonce)
        return (Seal(derive(all, secret, "first")), Seal(derive(all, secret, "second")))
    }

    /// As it's written in a text: the web's base64, without the signs that fill it up.
    static func text(_ b: Data) -> String { b.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    static func bytes(_ s: String) -> Data? {
        let plain = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "=", with: "")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.utf8.count % 4) % 4))
    }
    /// The same? Takes as long whether it is or not.
    static func same(_ a: Data, _ b: Data) -> Bool { a.count == b.count && zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0 }
}
