import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PulseBarCore

@Test func runnerFramesSortByTrailingNumber() {
    let names = ["cat-frame-10.png", "cat-frame-2.png", "cat-frame-0.png"]
    #expect(RunnerPack.sortedFrameNames(names) == ["cat-frame-0.png", "cat-frame-2.png", "cat-frame-10.png"])
}

@Test func runnerLibraryImportsGalleryZip() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("pulsebar-runner-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let source = root.appendingPathComponent("source", isDirectory: true)
    let frames = source.appendingPathComponent("frames", isDirectory: true)
    try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
    try writePNG(width: 56, height: 36, to: frames.appendingPathComponent("demo-frame-1.png"))
    try writePNG(width: 56, height: 36, to: frames.appendingPathComponent("demo-frame-0.png"))
    let metadata = """
    {"author":"Test","displayName":{"en":"Demo Cat"},"type":"monochrome"}
    """
    try metadata.write(to: source.appendingPathComponent("metadata.json"), atomically: true, encoding: .utf8)

    let zip = root.appendingPathComponent("demo.zip")
    try zipDirectory(source, to: zip)

    let library = RunnerLibrary(root: root.appendingPathComponent("library", isDirectory: true))
    let runner = try library.importItem(at: zip)
    #expect(runner.name == "Demo Cat")
    #expect(runner.author == "Test")
    #expect(runner.isTemplate)
    #expect(runner.frameCount == 2)
    #expect(runner.pixelWidth == 56)
    #expect(runner.pixelHeight == 36)
    #expect(runner.pointSize == CGSize(width: 28, height: 18))
    #expect(library.frameURLs(for: runner.id).map(\.lastPathComponent) == ["frame-00.png", "frame-01.png"])
}

@Test func runnerLibraryRejectsWrongFrameHeight() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("pulsebar-runner-bad-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let frame = root.appendingPathComponent("bad.png")
    try writePNG(width: 40, height: 20, to: frame)

    let library = RunnerLibrary(root: root.appendingPathComponent("library", isDirectory: true))
    #expect(throws: RunnerPackError.invalidFrame("bad.png")) {
        try library.importItem(at: frame)
    }
}

@Test func savedSettingsWithoutRunnerStillLoad() throws {
    let json = """
    {"showCPUPercent":false,"launchAtLogin":true,"grokTeamID":"team","sshHosts":[]}
    """
    let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    #expect(settings.showCPUPercent == false)
    #expect(settings.launchAtLogin)
    #expect(settings.grokTeamID == "team")
    #expect(settings.selectedRunnerID == "")
}

private func writePNG(width: Int, height: Int, to url: URL) throws {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ), let image = context.makeImage(),
       let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else {
        throw RunnerPackError.invalidFrame(url.lastPathComponent)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw RunnerPackError.invalidFrame(url.lastPathComponent)
    }
}

private func zipDirectory(_ directory: URL, to zip: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.arguments = ["-c", "-k", "--sequesterRsrc", directory.path, zip.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw RunnerPackError.archiveFailed }
}
