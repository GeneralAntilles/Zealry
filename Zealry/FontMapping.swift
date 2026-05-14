import Combine
import Foundation

/// A single font mapping: ZPL font identifier → system font file path
struct FontMapping: Identifiable, Codable, Equatable {
    var id: String { identifier }
    /// ZPL font identifier (single character: A-Z, 0-9)
    var identifier: String
    /// Display name of the font (e.g., "Helvetica Bold")
    var fontName: String
    /// Absolute path to the TTF/OTF file on disk
    var fontPath: String
}

/// A printer profile with optional font overrides
struct PrinterProfile: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    /// Font mappings specific to this printer (override globals)
    var fontMappings: [FontMapping]

    init(name: String, fontMappings: [FontMapping] = []) {
        self.id = UUID()
        self.name = name
        self.fontMappings = fontMappings
    }
}

/// Manages global font mappings and printer profiles, persisted to disk
final class FontMappingStore: ObservableObject {
    @Published var globalMappings: [FontMapping] = []
    @Published var printerProfiles: [PrinterProfile] = []
    @Published var selectedProfileID: UUID?

    private static let globalMappingsKey = "globalFontMappings"
    private static let printerProfilesKey = "printerProfiles"
    private static let selectedProfileKey = "selectedPrinterProfile"

    init() {
        load()
    }

    /// The effective font mappings: printer overrides merged onto globals
    var effectiveMappings: [FontMapping] {
        var result = globalMappings
        if let profileID = selectedProfileID,
           let profile = printerProfiles.first(where: { $0.id == profileID }) {
            for mapping in profile.fontMappings {
                if let idx = result.firstIndex(where: { $0.identifier == mapping.identifier }) {
                    result[idx] = mapping
                } else {
                    result.append(mapping)
                }
            }
        }
        return result
    }

    /// Writes the effective mappings as a JSON font map file for zpl-render
    func writeFontMapFile() throws -> URL? {
        let mappings = effectiveMappings
        guard !mappings.isEmpty else { return nil }

        let dict = Dictionary(uniqueKeysWithValues: mappings.map { ($0.identifier, $0.fontPath) })
        let data = try JSONEncoder().encode(dict)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("zealry-fontmap.json")
        try data.write(to: tempURL)
        return tempURL
    }

    func addGlobalMapping(_ mapping: FontMapping) {
        if let idx = globalMappings.firstIndex(where: { $0.identifier == mapping.identifier }) {
            globalMappings[idx] = mapping
        } else {
            globalMappings.append(mapping)
        }
        save()
    }

    func removeGlobalMapping(identifier: String) {
        globalMappings.removeAll { $0.identifier == identifier }
        save()
    }

    // MARK: - Persistence

    private func save() {
        if let data = try? JSONEncoder().encode(globalMappings) {
            UserDefaults.standard.set(data, forKey: Self.globalMappingsKey)
        }
        if let data = try? JSONEncoder().encode(printerProfiles) {
            UserDefaults.standard.set(data, forKey: Self.printerProfilesKey)
        }
        if let id = selectedProfileID {
            UserDefaults.standard.set(id.uuidString, forKey: Self.selectedProfileKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.selectedProfileKey)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: Self.globalMappingsKey),
           let mappings = try? JSONDecoder().decode([FontMapping].self, from: data) {
            globalMappings = mappings
        }
        if let data = UserDefaults.standard.data(forKey: Self.printerProfilesKey),
           let profiles = try? JSONDecoder().decode([PrinterProfile].self, from: data) {
            printerProfiles = profiles
        }
        if let idString = UserDefaults.standard.string(forKey: Self.selectedProfileKey) {
            selectedProfileID = UUID(uuidString: idString)
        }
    }
}
