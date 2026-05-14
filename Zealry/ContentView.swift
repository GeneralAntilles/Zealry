import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var document: ZPLDocument
    let fileURL: URL?
    @StateObject private var fontStore = FontMappingStore()
    @State private var renderedImage: NSImage?
    @State private var renderError: String?
    @State private var isRendering = false
    @State private var renderTask: Task<Void, Never>?
    @State private var showFontPanel = false
    @State private var detectedFonts: Set<String> = []
    @State private var fileWatcher: DispatchSourceFileSystemObject?
    @State private var showCrosshairs = true
    @State private var hoverDot: CGPoint?
    @State private var hoverViewPoint: CGPoint?
    @State private var previewScale: Double = 100
    @State private var fitToViewport = true
    @State private var previewViewportSize: CGSize = .zero
    private static let scalePresets = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 125, 150, 200, 300]

    @AppStorage("labelWidth") private var labelWidth: Double = 4.0
    @AppStorage("labelHeight") private var labelHeight: Double = 6.0
    @AppStorage("printDensity") private var printDensity: Int = 203

    private let debounceInterval: Duration = .milliseconds(500)
    private static let densityOptions = [
        (label: "6 dpmm (152 dpi)", dpi: 152),
        (label: "8 dpmm (203 dpi)", dpi: 203),
        (label: "12 dpmm (300 dpi)", dpi: 300),
        (label: "24 dpmm (600 dpi)", dpi: 600),
    ]

    var body: some View {
        HSplitView {
            editorPane
                .frame(minWidth: 300)

            previewPane
                .frame(minWidth: 300)
        }
        .frame(minWidth: 700, minHeight: 500)
        .onChange(of: document.text) {
            detectedFonts = ZPLFontScanner.fontIdentifiers(in: document.text)
            scheduleRender()
        }
        .onChange(of: labelWidth) { scheduleRender() }
        .onChange(of: labelHeight) { scheduleRender() }
        .onChange(of: printDensity) { scheduleRender() }
        .onChange(of: fontStore.globalMappings) { scheduleRender() }
        .onAppear {
            detectedFonts = ZPLFontScanner.fontIdentifiers(in: document.text)
            scheduleRender()
            startFileWatcher()
        }
        .onDisappear {
            fileWatcher?.cancel()
            fileWatcher = nil
        }
        .popover(isPresented: $showFontPanel, arrowEdge: .bottom) {
            FontMappingView(store: fontStore, detectedFonts: detectedFonts)
        }
    }

    private var editorPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("ZPL Source", systemImage: "doc.text")
                .font(.headline)
                .padding(8)

            Divider()

            ZPLTextEditor(text: $document.text)
        }
    }

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsBar
            Divider()
            previewContent
                .background(.background)
        }
    }

    private var settingsBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label("Label Preview", systemImage: "printer")
                    .font(.headline)

                Spacer()

                if isRendering {
                    ProgressView()
                        .controlSize(.small)
                }

                Toggle(isOn: $showCrosshairs) {
                    Image(systemName: "scope")
                }
                .toggleStyle(.button)
                .controlSize(.small)
                .help("Toggle crosshairs")

                Button {
                    showFontPanel.toggle()
                } label: {
                    Label("Fonts", systemImage: "textformat")
                }
                .controlSize(.small)

                Button {
                    savePNG()
                } label: {
                    Label("Save PNG", systemImage: "square.and.arrow.down")
                }
                .controlSize(.small)
                .disabled(renderedImage == nil)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            Divider()

            HStack(spacing: 12) {
                Picker("Density", selection: $printDensity) {
                    ForEach(Self.densityOptions, id: \.dpi) { option in
                        Text(option.label).tag(option.dpi)
                    }
                }
                .fixedSize()

                HStack(spacing: 4) {
                    Text("Size:")
                    TextField("W", value: $labelWidth, format: .number)
                        .frame(width: 40)
                    Text("\u{00d7}")
                    TextField("H", value: $labelHeight, format: .number)
                        .frame(width: 40)
                    Text("in")
                }

                Spacer()

                HStack(spacing: 4) {
                    Menu {
                        ForEach(Self.scalePresets, id: \.self) { pct in
                            Button("\(pct)%") {
                                fitToViewport = false
                                previewScale = Double(pct)
                            }
                        }
                    } label: {
                        TextField("Scale", value: Binding(
                            get: { previewScale },
                            set: { fitToViewport = false; previewScale = $0 }
                        ), format: .number)
                            .frame(width: 36)
                            .multilineTextAlignment(.trailing)
                        Text("%")
                    }

                    Toggle(isOn: $fitToViewport) {
                        Text("Fit")
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        if let image = renderedImage {
            let effectiveScale = fitToViewport ? fitScale(for: image) : previewScale / 100.0
            let displayW = image.size.width * effectiveScale
            let displayH = image.size.height * effectiveScale
            ZStack(alignment: .bottom) {
                GeometryReader { geo in
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(effectiveScale >= 1.0 ? .none : .high)
                            .frame(width: displayW, height: displayH)
                            .overlay {
                                coordinateTracker(for: image)
                            }
                            .frame(
                                minWidth: geo.size.width,
                                minHeight: geo.size.height
                            )
                    }
                    .onChange(of: geo.size, initial: true) {
                        previewViewportSize = geo.size
                        if fitToViewport {
                            previewScale = (fitScale(for: image) * 1000).rounded() / 10
                        }
                    }
                }

                if let dot = hoverDot {
                    coordinateLabel(x: Int(dot.x), y: Int(dot.y))
                }
            }
        } else if let error = renderError {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 36))
                    .foregroundStyle(.orange)
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack {
                Spacer()
                Image(systemName: "photo")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                Text("Enter ZPL to preview")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var renderer: ZPLRenderer {
        let fontMapPath = try? fontStore.writeFontMapFile()?.path
        return ZPLRenderer(
            widthInches: Float(labelWidth),
            heightInches: Float(labelHeight),
            dpi: printDensity,
            fontMapPath: fontMapPath
        )
    }

    private func scheduleRender() {
        renderTask?.cancel()
        renderTask = Task {
            try? await Task.sleep(for: debounceInterval)
            guard !Task.isCancelled else { return }

            let source = document.text
            guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                renderedImage = nil
                renderError = nil
                return
            }

            isRendering = true
            do {
                let image = try await renderer.render(zpl: source)
                guard !Task.isCancelled else { return }
                renderedImage = image
                renderError = nil
            } catch {
                guard !Task.isCancelled else { return }
                renderedImage = nil
                renderError = error.localizedDescription
            }
            isRendering = false
        }
    }

    private func fitScale(for image: NSImage) -> Double {
        guard previewViewportSize.width > 0, previewViewportSize.height > 0 else { return 1.0 }
        let scaleX = previewViewportSize.width / image.size.width
        let scaleY = previewViewportSize.height / image.size.height
        return min(scaleX, scaleY, 1.0)
    }

    private func coordinateTracker(for image: NSImage) -> some View {
        GeometryReader { geo in
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            guard let rep = image.representations.first else { return }
                            let pixelW = CGFloat(rep.pixelsWide)
                            let pixelH = CGFloat(rep.pixelsHigh)
                            let dotX = location.x / geo.size.width * pixelW
                            let dotY = location.y / geo.size.height * pixelH
                            let clampedX = max(0, min(pixelW - 1, dotX))
                            let clampedY = max(0, min(pixelH - 1, dotY))
                            hoverDot = CGPoint(x: clampedX.rounded(), y: clampedY.rounded())
                            hoverViewPoint = location
                        case .ended:
                            hoverDot = nil
                            hoverViewPoint = nil
                        }
                    }

                if showCrosshairs, let pt = hoverViewPoint {
                    Path { path in
                        path.move(to: CGPoint(x: pt.x, y: 0))
                        path.addLine(to: CGPoint(x: pt.x, y: geo.size.height))
                    }
                    .stroke(.red.opacity(0.6), lineWidth: 0.5)
                    .allowsHitTesting(false)

                    Path { path in
                        path.move(to: CGPoint(x: 0, y: pt.y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: pt.y))
                    }
                    .stroke(.red.opacity(0.6), lineWidth: 0.5)
                    .allowsHitTesting(false)
                }
            }
            .allowsHitTesting(true)
        }
    }

    private func coordinateLabel(x: Int, y: Int) -> some View {
        HStack(spacing: 12) {
            Text("X: \(x)")
            Text("Y: \(y)")
        }
        .font(.system(.caption, design: .monospaced))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.black.opacity(0.7))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .padding(.bottom, 8)
    }

    private func startFileWatcher() {
        guard let url = fileURL else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: .write,
            queue: .main
        )
        source.setEventHandler { [weak document] in
            guard let document else { return }
            guard let data = try? Data(contentsOf: url),
                  let newText = String(data: data, encoding: .utf8),
                  newText != document.text else { return }
            document.text = newText
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        fileWatcher = source
    }

    private func savePNG() {
        guard let image = renderedImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let pngData = bitmap.representation(using: .png, properties: [:]) else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "label.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        try? pngData.write(to: url)
    }
}

#Preview {
    ContentView(document: ZPLDocument(), fileURL: nil)
}
