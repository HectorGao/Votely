// Maintainer tool only. This file is outside the app target. The production
// key is created once in the login Keychain. No key data is exported.
import CryptoKit
import Foundation
import Security

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

typealias SigningKey = Curve25519.Signing.PrivateKey
let identity: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "io.github.HectorGao.Votely.ReleaseSigning",
    kSecAttrAccount as String: "sparkle-ed25519-v1"
]

func initialize() throws {
    let key = SigningKey()
    var item = identity
    item[kSecAttrLabel as String] = "Votely · Sparkle Release Signing"
    item[kSecValueData as String] = key.rawRepresentation
    let status = SecItemAdd(item as CFDictionary, nil)
    guard status == errSecSuccess else { throw Failure("Cannot create signing key (\(status)). No item was replaced.") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
}

func releaseKey() throws -> SigningKey {
    var query = identity
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess, let seed = result as? Data else {
        throw Failure("Votely release key unavailable (\(status)). Do not replace the key of an existing release.")
    }
    return try SigningKey(rawRepresentation: seed)
}

func makeFeed(in directory: URL) throws {
    let plist = directory.appendingPathComponent("Votely.app/Contents/Info.plist")
    let root = "https://github.com/HectorGao/Votely/releases"
    guard let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any],
          info["CFBundleIdentifier"] as? String == "io.github.HectorGao.Votely",
          info["SUFeedURL"] as? String == "\(root)/latest/download/appcast.xml",
          info["SURequireSignedFeed"] as? Bool == true,
          info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
          let version = info["CFBundleShortVersionString"] as? String,
          let build = info["CFBundleVersion"] as? String,
          let minimum = info["LSMinimumSystemVersion"] as? String,
          Int(build) ?? 0 > 0,
          [version, minimum].allSatisfy({ $0.range(of: #"^[0-9]+(\.[0-9]+)+$"#, options: .regularExpression) != nil })
    else { throw Failure("Unexpected release bundle or update configuration.") }

    let archive = "Votely-\(version)-macOS-arm64.zip"
    let output = directory.appendingPathComponent("appcast.xml")
    let zip = try Data(contentsOf: directory.appendingPathComponent(archive))
    guard !zip.isEmpty else { throw Failure("Empty archive") }
    let key = try releaseKey()
    guard key.publicKey.rawRepresentation.base64EncodedString() == info["SUPublicEDKey"] as? String else {
        throw Failure("The release key does not match the app's embedded public key.")
    }
    func signature(_ bytes: Data) throws -> String {
        let signed = try key.signature(for: bytes)
        guard key.publicKey.isValidSignature(signed, for: bytes) else { throw Failure("Invalid Ed25519 signature") }
        return signed.base64EncodedString()
    }
    // Windows checks a separate, platform-bound manifest before it stages a
    // portable update. The Mac Sparkle feed and enclosure remain unchanged.
    let executable = "Votely-\(version)-Windows-x64.exe"
    let windowsURL = directory.appendingPathComponent(executable)
    if FileManager.default.fileExists(atPath: windowsURL.path) {
        let windows = try Data(contentsOf: windowsURL, options: .mappedIfSafe)
        let publicKey = try String(contentsOfFile: "Windows/Votely/ReleasePublicKey.txt", encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard publicKey == key.publicKey.rawRepresentation.base64EncodedString(),
              windows.starts(with: [0x4d, 0x5a]), windows.count > 1_000_000 else {
            throw Failure("Unexpected Windows key or executable.")
        }
        let digest = SHA256.hash(data: windows).map { String(format: "%02x", $0) }.joined()
        let checksum = try String(contentsOf: windowsURL.appendingPathExtension("sha256"), encoding: .utf8)
        guard checksum.trimmingCharacters(in: .whitespacesAndNewlines) == "\(digest)  \(executable)" else {
            throw Failure("Windows binary differs from the tested executable.")
        }
        let body = "Votely/Windows/x64/v1\n\(version)\n\(windows.count)\n\(digest)\n"
        let envelope = body + (try signature(Data(body.utf8))) + "\n"
        try envelope.write(to: directory.appendingPathComponent("windows-update.txt"), atomically: true, encoding: .utf8)
        print("Signed \(executable) metadata")
    }
    let stamp = DateFormatter()
    stamp.locale = Locale(identifier: "en_US_POSIX")
    stamp.timeZone = TimeZone(secondsFromGMT: 0)
    stamp.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
    let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel>
            <title>Votely</title>
            <item>
              <title>Votely \(version)</title>
              <link>\(root)/tag/v\(version)</link>
              <pubDate>\(stamp.string(from: Date()))</pubDate>
              <sparkle:version>\(build)</sparkle:version>
              <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>
              <sparkle:minimumSystemVersion>\(minimum)</sparkle:minimumSystemVersion>
              <enclosure url="\(root)/download/v\(version)/\(archive)" type="application/octet-stream" length="\(zip.count)" sparkle:edSignature="\(try signature(zip))"/>
            </item>
          </channel>
        </rss>

        """
    // Sparkle's signed feed format covers the exact bytes before the trailer.
    let data = Data(xml.utf8)
    let trailer = "<!-- sparkle-signatures:\nedSignature: \(try signature(data))\nlength: \(data.count)\n-->\n"
    try (xml + trailer).write(to: output, atomically: true, encoding: .utf8)
    print("Signed \(archive) and appcast.xml for build \(build)")
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["--initialize"] { try initialize() }
    else if args.count == 2, args[0] == "--sign" { try makeFeed(in: URL(fileURLWithPath: args[1], isDirectory: true)) }
    else { throw Failure("Usage: ReleaseFeed --sign <release-directory>") }
} catch {
    FileHandle.standardError.write(Data("Release signing failed: \(error)\n".utf8))
    exit(1)
}
