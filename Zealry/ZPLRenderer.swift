import AppKit
import Foundation

enum ZPLRendererError: LocalizedError {
    case binaryNotFound
    case processError(String)
    case invalidImageData

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "zpl-render binary not found in app bundle"
        case .processError(let message):
            return "Render failed: \(message)"
        case .invalidImageData:
            return "Invalid PNG data returned from renderer"
        }
    }
}

struct ZPLRenderer {
    var widthInches: Float = 4.0
    var heightInches: Float = 6.0
    var dpi: Int = 203
    var fontMapPath: String?

    /// Locates the zpl-render binary. Checks the app bundle's MacOS directory first,
    /// then falls back to the parent bundle (for use from Quick Look extensions).
    private func binaryURL() throws -> URL {
        // Main app bundle
        if let url = Bundle.main.url(forAuxiliaryExecutable: "zpl-render") {
            return url
        }
        // Quick Look extension: binary is in the host app's MacOS directory
        // Extension is at Zealry.app/Contents/PlugIns/Ext.appex
        // Binary is at Zealry.app/Contents/MacOS/zpl-render
        let extensionURL = Bundle.main.bundleURL
        let appContents = extensionURL
            .deletingLastPathComponent() // PlugIns/
            .deletingLastPathComponent() // Contents/
        let parentBinaryURL = appContents
            .appendingPathComponent("MacOS")
            .appendingPathComponent("zpl-render")
        if FileManager.default.isExecutableFile(atPath: parentBinaryURL.path) {
            return parentBinaryURL
        }
        throw ZPLRendererError.binaryNotFound
    }

    func render(zpl: String) async throws -> NSImage {
        let binary = try binaryURL()
        var args = [
            "--width", String(widthInches),
            "--height", String(heightInches),
            "--dpi", String(dpi),
        ]
        if let fontMapPath {
            args += ["--font-map", fontMapPath]
        }
        let inputData = Data(zpl.utf8)

        let pngData: Data = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let process = Process()
                    process.executableURL = binary
                    process.arguments = args

                    let stdinPipe = Pipe()
                    let stdoutPipe = Pipe()
                    let stderrPipe = Pipe()
                    process.standardInput = stdinPipe
                    process.standardOutput = stdoutPipe
                    process.standardError = stderrPipe

                    try process.run()

                    stdinPipe.fileHandleForWriting.write(inputData)
                    stdinPipe.fileHandleForWriting.closeFile()

                    // Read stdout on a separate thread to avoid pipe buffer deadlock.
                    // The process blocks if the pipe buffer fills before we read.
                    var stdoutData = Data()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }

                    process.waitUntilExit()
                    group.wait()

                    guard process.terminationStatus == 0 else {
                        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        let errorMessage = String(data: stderrData, encoding: .utf8) ?? "Unknown error"
                        continuation.resume(throwing: ZPLRendererError.processError(errorMessage))
                        return
                    }

                    continuation.resume(returning: stdoutData)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        guard let image = NSImage(data: pngData),
              let rep = image.representations.first else {
            throw ZPLRendererError.invalidImageData
        }
        // Set size so pixels map 1:1 to physical screen pixels on Retina
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        image.size = NSSize(
            width: CGFloat(rep.pixelsWide) / scale,
            height: CGFloat(rep.pixelsHigh) / scale
        )
        return image
    }
}
