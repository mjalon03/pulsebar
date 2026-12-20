import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct ImportedRunner: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var author: String
    public var isTemplate: Bool
    public var frameCount: Int
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(
        id: String,
        name: String,
        author: String,
        isTemplate: Bool,
        frameCount: Int,
        pixelWidth: Int,
        pixelHeight: Int
    ) {
        self.id = id
        self.name = name
        self.author = author
        self.isTemplate = isTemplate
        self.frameCount = frameCount
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    /// RunCat stores Retina pixels. A 36 px frame is shown at 18 pt in the menu bar.
    public var pointSize: CGSize {
        CGSize(width: CGFloat(pixelWidth) / 2, height: CGFloat(pixelHeight) / 2)
    }
}

public enum RunnerPackError: Error, LocalizedError, Equatable {
    case unsupportedItem
    case missingFrames
    case frameCount
    case invalidFrame(String)
    case mismatchedSize
    case archiveFailed

    public var errorDescription: String? {
        switch self {
        case .unsupportedItem:
            return "Choose a RunCat runner zip, a folder of PNG frames, or PNG files."
        case .missingFrames:
            return "No PNG frames were found."
        case .frameCount:
            return "A runner needs 1 to 50 PNG frames."
        case .invalidFrame(let name):
            return "\(name) must be a PNG that is 36 px tall and 10 to 100 px wide."
        case .mismatchedSize:
            return "Every frame in a runner must be the same size."
        case .archiveFailed:
            return "The runner zip could not be opened."
        }
    }
}

public enum RunnerPack {
    public static let frameHeight = 36
    public static let frameWidth = 10 ... 100
    public static let maxFrames = 50

    public static func frameSortKey(_ name: String) -> (Int, String) {
        let stem = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
        let digits = stem.reversed().prefix(while: \.isNumber).reversed()
        if let number = Int(String(digits)) {
            return (number, stem)
        }
        return (Int.max, stem)
    }

    public static func sortedFrameNames(_ names: [String]) -> [String] {
        names.sorted { lhs, rhs in
            let left = frameSortKey(lhs)
            let right = frameSortKey(rhs)
            if left.0 != right.0 { return left.0 < right.0 }
            return left.1.localizedStandardCompare(right.1) == .orderedAscending
        }
    }

    public static func inspectPNG(at url: URL) throws -> (width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else {
            throw RunnerPackError.invalidFrame(url.lastPathComponent)
        }
        guard image.height == frameHeight, frameWidth.contains(image.width) else {
            throw RunnerPackError.invalidFrame(url.lastPathComponent)
        }
        return (image.width, image.height)
    }
}

public final class RunnerLibrary: @unchecked Sendable {
    private let root: URL
    private let fileManager: FileManager

    public init(root: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let root {
            self.root = root
        } else {
            let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.root = base.appendingPathComponent("PulseBar/Runners", isDirectory: true)
        }
    }

    public func list() -> [ImportedRunner] {
        guard let ids = try? fileManager.contentsOfDirectory(atPath: root.path) else { return [] }
        return ids.compactMap { id in
            let manifest = root.appendingPathComponent(id).appendingPathComponent("runner.json")
            guard let data = try? Data(contentsOf: manifest) else { return nil }
            return try? JSONDecoder().decode(ImportedRunner.self, from: data)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func runner(id: String) -> ImportedRunner? {
        list().first { $0.id == id }
    }

    public func frameURLs(for id: String) -> [URL] {
        let frames = root.appendingPathComponent(id).appendingPathComponent("frames", isDirectory: true)
        let names = (try? fileManager.contentsOfDirectory(atPath: frames.path)) ?? []
        return RunnerPack.sortedFrameNames(names.filter { $0.lowercased().hasSuffix(".png") })
            .map { frames.appendingPathComponent($0) }
    }

    public func importItem(at url: URL) throws -> ImportedRunner {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw RunnerPackError.unsupportedItem
        }

        if url.pathExtension.lowercased() == "zip" {
            let extracted = try extractZip(url)
            defer { try? fileManager.removeItem(at: extracted) }
            return try importDirectory(extracted, fallbackName: url.deletingPathExtension().lastPathComponent)
        }
        if isDirectory.boolValue {
            return try importDirectory(url, fallbackName: url.lastPathComponent)
        }
        if url.pathExtension.lowercased() == "png" {
            return try importFrames([url], name: url.deletingPathExtension().lastPathComponent, author: "", isTemplate: true)
        }
        throw RunnerPackError.unsupportedItem
    }

    public func importFrames(_ urls: [URL], name: String, author: String, isTemplate: Bool) throws -> ImportedRunner {
        let pngs = urls.filter { $0.pathExtension.lowercased() == "png" }
        guard !pngs.isEmpty else { throw RunnerPackError.missingFrames }
        guard (1 ... RunnerPack.maxFrames).contains(pngs.count) else { throw RunnerPackError.frameCount }

        let ordered = RunnerPack.sortedFrameNames(pngs.map(\.lastPathComponent))
        let byName = Dictionary(uniqueKeysWithValues: pngs.map { ($0.lastPathComponent, $0) })
        var width: Int?
        var height: Int?
        for fileName in ordered {
            guard let file = byName[fileName] else { throw RunnerPackError.missingFrames }
            let size = try RunnerPack.inspectPNG(at: file)
            if let width, let height, width != size.width || height != size.height {
                throw RunnerPackError.mismatchedSize
            }
            width = size.width
            height = size.height
        }

        let id = UUID().uuidString
        let directory = root.appendingPathComponent(id, isDirectory: true)
        let framesDirectory = directory.appendingPathComponent("frames", isDirectory: true)
        try fileManager.createDirectory(at: framesDirectory, withIntermediateDirectories: true)
        for (index, fileName) in ordered.enumerated() {
            guard let file = byName[fileName] else { continue }
            let destination = framesDirectory.appendingPathComponent(String(format: "frame-%02d.png", index))
            try fileManager.copyItem(at: file, to: destination)
        }

        let runner = ImportedRunner(
            id: id,
            name: name,
            author: author,
            isTemplate: isTemplate,
            frameCount: ordered.count,
            pixelWidth: width ?? 0,
            pixelHeight: height ?? 0
        )
        let data = try JSONEncoder().encode(runner)
        try data.write(to: directory.appendingPathComponent("runner.json"), options: .atomic)
        return runner
    }

    public func remove(id: String) {
        let directory = root.appendingPathComponent(id, isDirectory: true)
        try? fileManager.removeItem(at: directory)
    }

    private func importDirectory(_ directory: URL, fallbackName: String) throws -> ImportedRunner {
        let metadataURL = directory.appendingPathComponent("metadata.json")
        let framesDirectory = directory.appendingPathComponent("frames", isDirectory: true)
        var name = fallbackName
        var author = ""
        var isTemplate = true

        if let data = try? Data(contentsOf: metadataURL),
           let metadata = try? JSONDecoder().decode(RunnerMetadataFile.self, from: data) {
            name = metadata.displayName["en"] ?? metadata.displayName.values.first ?? fallbackName
            author = metadata.author
            isTemplate = metadata.type != "color"
        }

        let searchRoot = fileManager.fileExists(atPath: framesDirectory.path) ? framesDirectory : directory
        let names = (try? fileManager.contentsOfDirectory(atPath: searchRoot.path)) ?? []
        let frames = names
            .filter { $0.lowercased().hasSuffix(".png") && !$0.hasPrefix(".") }
            .map { searchRoot.appendingPathComponent($0) }
        return try importFrames(frames, name: name, author: author, isTemplate: isTemplate)
    }

    private func extractZip(_ zip: URL) throws -> URL {
        let destination = fileManager.temporaryDirectory.appendingPathComponent("pulsebar-runner-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, destination.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw RunnerPackError.archiveFailed
        }
        guard process.terminationStatus == 0 else { throw RunnerPackError.archiveFailed }

        let children = (try? fileManager.contentsOfDirectory(at: destination, includingPropertiesForKeys: nil)) ?? []
        if children.count == 1, children[0].hasDirectoryPath {
            return children[0]
        }
        return destination
    }
}

private struct RunnerMetadataFile: Decodable {
    var author: String
    var displayName: [String: String]
    var type: String
}
