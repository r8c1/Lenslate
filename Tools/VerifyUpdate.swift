// Validate using only the app's pinned public key. Verification must never
// prompt the person publishing a release to unlock a signing key.
import CryptoKit
import Foundation

func reject(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
let args = CommandLine.arguments
guard args.count == 5, let rawKey = Data(base64Encoded: args[1]),
      let packageSignature = Data(base64Encoded: args[4]) else { reject("缺少更新验证参数。") }
let key = try Curve25519.Signing.PublicKey(rawRepresentation: rawKey)
let xml = try Data(contentsOf: URL(fileURLWithPath: args[2]))
let archive = try Data(contentsOf: URL(fileURLWithPath: args[3]), options: .mappedIfSafe)
guard let marker = xml.range(of: Data("<!-- sparkle-signatures:".utf8), options: .backwards),
      let trailer = String(data: xml[marker.lowerBound...], encoding: .utf8) else {
    reject("更新清单没有 Sparkle 签名。")
}
let lines = trailer.split(separator: "\n").map(String.init)
guard lines.count == 4, lines[0] == "<!-- sparkle-signatures:", lines[3] == "-->",
      lines[1].hasPrefix("edSignature: "), lines[2] == "length: \(marker.lowerBound)",
      let signature = Data(base64Encoded: String(lines[1].dropFirst("edSignature: ".count))),
      key.isValidSignature(signature, for: xml.prefix(marker.lowerBound)) else {
    reject("更新清单签名验证失败。")
}
guard key.isValidSignature(packageSignature, for: archive) else { reject("DMG 更新签名验证失败。") }
print("已用应用公钥验证更新清单和 DMG。")
