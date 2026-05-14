import SwiftUI

@main
struct ZealryApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: { ZPLDocument() }) { file in
            ContentView(document: file.document, fileURL: file.fileURL)
        }
    }
}
