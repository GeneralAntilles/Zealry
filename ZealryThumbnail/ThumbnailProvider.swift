import QuickLookThumbnailing
import AppKit

class ThumbnailProvider: QLThumbnailProvider {

    override func provideThumbnail(for request: QLFileThumbnailRequest, _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        let fileURL = request.fileURL
        let contextSize = request.maximumSize

        guard let data = try? Data(contentsOf: fileURL),
              let source = String(data: data, encoding: .utf8) else {
            handler(nil, CocoaError(.fileReadCorruptFile))
            return
        }

        let renderer = ZPLRenderer()
        if let pngData = try? renderer.renderToPNG(zpl: source),
           let image = NSImage(data: pngData) {
            // Render the label image as thumbnail
            handler(QLThumbnailReply(contextSize: contextSize, currentContextDrawing: {
                let imageSize = image.size
                let scale = min(contextSize.width / imageSize.width,
                                contextSize.height / imageSize.height)
                let drawWidth = imageSize.width * scale
                let drawHeight = imageSize.height * scale
                let drawRect = NSRect(
                    x: (contextSize.width - drawWidth) / 2,
                    y: (contextSize.height - drawHeight) / 2,
                    width: drawWidth,
                    height: drawHeight
                )

                NSColor.white.setFill()
                NSBezierPath.fill(NSRect(origin: .zero, size: contextSize))
                image.draw(in: drawRect)
                return true
            }), nil)
        } else {
            // Fallback: show source text
            let maxLines = 12
            let lines = source.components(separatedBy: .newlines)
            let preview = lines.prefix(maxLines).joined(separator: "\n")

            handler(QLThumbnailReply(contextSize: contextSize, currentContextDrawing: {
                let bgColor = NSColor(white: 0.12, alpha: 1.0)
                bgColor.setFill()
                NSBezierPath.fill(NSRect(origin: .zero, size: contextSize))

                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: max(contextSize.height / 20, 8), weight: .regular),
                    .foregroundColor: NSColor(white: 0.9, alpha: 1.0),
                ]
                let attributed = NSAttributedString(string: preview, attributes: attributes)
                let inset = contextSize.width * 0.06
                let textRect = NSRect(
                    x: inset, y: inset,
                    width: contextSize.width - inset * 2,
                    height: contextSize.height - inset * 2
                )
                attributed.draw(in: textRect)
                return true
            }), nil)
        }
    }
}
