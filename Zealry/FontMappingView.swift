import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct FontMappingView: View {
    @ObservedObject var store: FontMappingStore
    let detectedFonts: Set<String>

    @State private var newIdentifier = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Font Mappings")
                .font(.headline)
                .padding(.bottom, 8)

            if !detectedFonts.isEmpty {
                detectedSection
                Divider().padding(.vertical, 8)
            }

            mappingsList

            Divider().padding(.vertical, 8)
            addMappingRow
        }
        .padding(12)
        .frame(minWidth: 320)
    }

    private static let builtinFonts: [String: String] = [
        "0": "Font 0 (Default, proportional)",
        "A": "Font A (9\u{00d7}5, fixed)",
        "B": "Font B (11\u{00d7}7, fixed)",
        "C": "Font C (18\u{00d7}10, fixed)",
        "D": "Font D (28\u{00d7}24, proportional)",
        "E": "Font E (35\u{00d7}31, proportional)",
        "F": "Font F (40\u{00d7}35, proportional)",
        "G": "Font G (48\u{00d7}42, proportional)",
        "H": "Font H (OCR-B)",
    ]

    private var unmappedCustom: [String] {
        detectedFonts
            .filter { id in
                Self.builtinFonts[id] == nil
                    && !store.globalMappings.contains(where: { $0.identifier == id })
            }
            .sorted()
    }

    private var detectedBuiltin: [String] {
        detectedFonts
            .filter { Self.builtinFonts[$0] != nil }
            .sorted()
    }

    private var detectedSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Detected in ZPL")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ForEach(detectedBuiltin, id: \.self) { identifier in
                HStack {
                    Label(Self.builtinFonts[identifier] ?? "Font \(identifier)", systemImage: "textformat")
                    Spacer()
                    Text("Built-in")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            ForEach(unmappedCustom, id: \.self) { identifier in
                HStack {
                    Label("Font \(identifier)", systemImage: "textformat")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Assign...") {
                        pickFont(for: identifier)
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var mappingsList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Global Mappings")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if store.globalMappings.isEmpty {
                Text("No font mappings configured")
                    .foregroundStyle(.tertiary)
                    .font(.caption)
                    .padding(.vertical, 4)
            } else {
                ForEach(store.globalMappings) { mapping in
                    HStack {
                        Text(mapping.identifier)
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 24)
                        Text(mapping.fontName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Change...") {
                            pickFont(for: mapping.identifier)
                        }
                        .controlSize(.small)
                        Button(role: .destructive) {
                            store.removeGlobalMapping(identifier: mapping.identifier)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var addMappingRow: some View {
        HStack {
            TextField("ID", text: $newIdentifier)
                .frame(width: 32)
                .font(.system(.body, design: .monospaced))
            Button("Add Font Mapping...") {
                let id = newIdentifier.uppercased()
                guard id.count == 1, id.range(of: #"^[A-Z0-9]$"#, options: .regularExpression) != nil else {
                    return
                }
                pickFont(for: id)
                newIdentifier = ""
            }
            .disabled(newIdentifier.isEmpty)
            Spacer()
        }
    }

    private func pickFont(for identifier: String) {
        let fontPanel = NSFontPanel.shared
        let fontManager = NSFontManager.shared

        // Use a delegate to capture the font selection
        let delegate = FontPanelDelegate(identifier: identifier, store: store) {
            fontPanel.orderOut(nil)
        }
        // Keep delegate alive by storing it
        Self._fontDelegate = delegate
        fontManager.target = delegate
        fontManager.action = #selector(FontPanelDelegate.changeFont(_:))

        fontPanel.setPanelFont(NSFont.systemFont(ofSize: 12), isMultiple: false)
        fontPanel.orderFront(nil)
    }

    // Static storage to keep the delegate alive while the font panel is open
    @MainActor private static var _fontDelegate: FontPanelDelegate?
}

/// Bridges NSFontPanel selection back to FontMappingStore
@MainActor
final class FontPanelDelegate: NSObject {
    let identifier: String
    let store: FontMappingStore
    let onComplete: () -> Void

    init(identifier: String, store: FontMappingStore, onComplete: @escaping () -> Void) {
        self.identifier = identifier
        self.store = store
        self.onComplete = onComplete
    }

    @objc func changeFont(_ sender: Any?) {
        guard let fontManager = sender as? NSFontManager else { return }
        let font = fontManager.convert(NSFont.systemFont(ofSize: 12))

        // Resolve the font file path via CoreText
        let ctFont = CTFontCreateWithName(font.fontName as CFString, font.pointSize, nil)
        guard let url = CTFontCopyAttribute(ctFont, kCTFontURLAttribute) as? URL else { return }

        let displayName = font.displayName ?? font.fontName
        let mapping = FontMapping(
            identifier: identifier,
            fontName: displayName,
            fontPath: url.path
        )
        store.addGlobalMapping(mapping)
        onComplete()
    }
}
