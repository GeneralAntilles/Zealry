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
        // Extension is at Zealry.app/Contents/PlugIns/ZealryThumbnail.appex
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

    func renderToPNG(zpl: String) throws -> Data {
        let binary = try binaryURL()

        let process = Process()
        process.executableURL = binary
        process.arguments = [
            "--width", String(widthInches),
            "--height", String(heightInches),
            "--dpi", String(dpi),
        ]

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        try process.run()

        let inputData = Data(zpl.utf8)
        stdinPipe.fileHandleForWriting.write(inputData)
        stdinPipe.fileHandleForWriting.closeFile()

        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let errorData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            let errorMessage = String(data: errorData, encoding: .utf8) ?? "Unknown error"
            throw ZPLRendererError.processError(errorMessage)
        }

        return stdoutPipe.fileHandleForReading.readDataToEndOfFile()
    }
}
