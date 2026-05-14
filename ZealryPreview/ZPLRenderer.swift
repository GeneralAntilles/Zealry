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

    private func binaryURL() throws -> URL {
        // Extension is at Zealry.app/Contents/PlugIns/ZealryPreview.appex
        // Binary is at Zealry.app/Contents/MacOS/zpl-render
        let extensionURL = Bundle.main.bundleURL
        let appContents = extensionURL
            .deletingLastPathComponent() // PlugIns/
            .deletingLastPathComponent() // Contents/
        let binaryURL = appContents
            .appendingPathComponent("MacOS")
            .appendingPathComponent("zpl-render")
        if FileManager.default.isExecutableFile(atPath: binaryURL.path) {
            return binaryURL
        }
        throw ZPLRendererError.binaryNotFound
    }

    func render(zpl: String) async throws -> NSImage {
        let binary = try binaryURL()
        let args = [
            "--width", String(widthInches),
            "--height", String(heightInches),
            "--dpi", String(dpi),
        ]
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
                        let errorData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        let errorMessage = String(data: errorData, encoding: .utf8) ?? "Unknown error"
                        continuation.resume(throwing: ZPLRendererError.processError(errorMessage))
                        return
                    }

                    continuation.resume(returning: stdoutData)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }

        guard let image = NSImage(data: pngData) else {
            throw ZPLRendererError.invalidImageData
        }
        return image
    }
}
