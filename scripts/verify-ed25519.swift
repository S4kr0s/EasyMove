import CryptoKit
import Foundation
let a = CommandLine.arguments
guard a.count == 4, let kd = Data(base64Encoded: a[1]), let k = try? Curve25519.Signing.PublicKey(rawRepresentation: kd),
      let sig = Data(base64Encoded: a[3]), let file = FileManager.default.contents(atPath: a[2]) else {
    FileHandle.standardError.write(Data("verify-ed25519: bad public key, signature or file\n".utf8)); exit(2)
}
exit(k.isValidSignature(sig, for: file) ? 0 : 1)
