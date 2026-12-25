import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

let env = ProcessInfo.processInfo.environment
let tag = CommandLine.arguments[1]
let version = tag.dropFirst()
let build = CommandLine.arguments[2]
let output = URL(fileURLWithPath: "build/release/\(version)", isDirectory: true)
let archive = output.appendingPathComponent("PalStats-\(version)-Universal.zip")
let repository = "https://github.com/vzina/PalStats/releases"
let base = env["SPARKLE_DOWNLOAD_BASE_URL"] ?? "\(repository)/download/\(tag)"
guard let url = URL(string: base), url.host != nil,
      url.scheme == "https" || (url.scheme == "http" && url.host == "127.0.0.1"),
      url.query == nil, url.fragment == nil, url.user == nil, url.password == nil else {
    fail("无效的下载地址")
}
let download = url.appendingPathComponent(archive.lastPathComponent).absoluteString
    .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
guard let rawKey = Data(base64Encoded: env["SPARKLE_PUBLIC_KEY"] ?? ""),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey),
      let secret = readLine(), !secret.isEmpty, secret.utf8.count < 256,
      Data(base64Encoded: secret) != nil else { fail("Sparkle 密钥格式无效") }

func sign(_ file: URL) throws -> String {
    let tool = Process(), input = Pipe(), output = Pipe()
    tool.executableURL = URL(fileURLWithPath: ".build/sparkle-tools/bin/sign_update")
    tool.arguments = ["--ed-key-file", "-", "-p", "--disable-signing-warning", file.path]
    tool.standardInput = input
    tool.standardOutput = output
    tool.standardError = FileHandle.nullDevice
    try tool.run()
    input.fileHandleForWriting.write(Data("\(secret)\n".utf8))
    input.fileHandleForWriting.closeFile()
    let result = output.fileHandleForReading.readDataToEndOfFile()
    tool.waitUntilExit()
    guard tool.terminationStatus == 0 else { fail("Sparkle 签名失败：\(file.lastPathComponent)") }
    return String(decoding: result, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

func verify(_ signature: String, _ bytes: Data) {
    guard let data = Data(base64Encoded: signature), key.isValidSignature(data, for: bytes) else {
        fail("Sparkle 验签失败，请检查签名密钥和应用内的公钥是否配对")
    }
}

func generate() throws {
    let signature = try sign(archive)
    let zip = try Data(contentsOf: archive, options: .mappedIfSafe)
    guard !zip.isEmpty else { fail("更新包为空") }
    verify(signature, zip)
    let xml = """
    <?xml version="1.0" encoding="utf-8"?>
    <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
      <channel>
        <title>PalStats</title>
        <item>
          <title>PalStats \(version)</title>
          <sparkle:version>\(build)</sparkle:version>
          <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>
          <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
          <description><![CDATA[macOS 13+ · Apple Silicon &amp; Intel<br/><a href="\(repository)/tag/\(tag)">查看更新说明 / Release notes</a>]]></description>
          <enclosure url="\(download)" length="\(zip.count)" type="application/octet-stream" sparkle:edSignature="\(signature)"/>
        </item>
      </channel>
    </rss>

    """
    let feed = output.appendingPathComponent("appcast.xml")
    let temp = output.appendingPathComponent(".\(UUID()).xml")
    defer { try? FileManager.default.removeItem(at: temp) }
    try xml.write(to: temp, atomically: true, encoding: .utf8)
    _ = try sign(temp)
    // Sparkle 2.11.1 在原文后追加签名注释；校验长度和原文，拒绝额外内容。
    let signed = try Data(contentsOf: temp)
    let prefix = Data("\(xml)<!-- sparkle-signatures:\nedSignature: ".utf8)
    let suffix = Data("\nlength: \(xml.utf8.count)\n-->\n".utf8)
    guard signed.starts(with: prefix), signed.suffix(suffix.count) == suffix else {
        fail("appcast.xml 签名格式错误")
    }
    let encoded = signed.dropFirst(prefix.count).dropLast(suffix.count)
    verify(String(decoding: encoded, as: UTF8.self), Data(xml.utf8))
    try signed.write(to: feed, options: .atomic)
}

do { try generate() } catch { fail("无法生成 appcast.xml：\(error.localizedDescription)") }
