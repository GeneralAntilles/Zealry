import Cocoa
import Quartz

class PreviewViewController: NSViewController, QLPreviewingController {

    private let imageView = NSImageView()
    private let scrollView = NSScrollView()
    private let textView = NSTextView()

    override func loadView() {
        view = NSView()
        view.wantsLayer = true

        // Image view for rendered label
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.isHidden = true
        view.addSubview(imageView)

        // Scroll view with text for fallback
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor(white: 0.12, alpha: 1.0)
        scrollView.isHidden = true
        view.addSubview(scrollView)

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = true
        textView.backgroundColor = NSColor(white: 0.12, alpha: 1.0)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    func preparePreviewOfFile(at url: URL) async throws {
        let data = try Data(contentsOf: url)
        guard let source = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }

        let renderer = ZPLRenderer()
        do {
            let image = try await renderer.render(zpl: source)
            await MainActor.run {
                imageView.image = image
                imageView.isHidden = false
                scrollView.isHidden = true
            }
        } catch {
            // Fall back to showing ZPL source text
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                .foregroundColor: NSColor(white: 0.9, alpha: 1.0),
            ]
            let attributed = NSAttributedString(string: source, attributes: attributes)
            await MainActor.run {
                textView.textStorage?.setAttributedString(attributed)
                scrollView.isHidden = false
                imageView.isHidden = true
            }
        }
    }
}
