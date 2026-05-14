import SwiftUI
import UniformTypeIdentifiers
import Combine

extension UTType {
    static let zplLabel = UTType("com.zebra.zpl-label")!
}

final class ZPLDocument: ReferenceFileDocument {
    typealias Snapshot = String

    @Published var text: String

    static var readableContentTypes: [UTType] { [.zplLabel] }
    static var writableContentTypes: [UTType] { [.zplLabel] }

    init() {
        self.text = ""
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let string = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = string
    }

    func snapshot(contentType: UTType) throws -> String {
        text
    }

    func fileWrapper(snapshot: String, configuration: WriteConfiguration) throws -> FileWrapper {
        let data = Data(snapshot.utf8)
        return FileWrapper(regularFileWithContents: data)
    }
}
