import Foundation

/// Scans ZPL source text for font references
enum ZPLFontScanner {
    /// Returns the set of ZPL font identifiers (single characters) used in the source.
    /// Scans for ^A<font>, ^CF<font>, and ^CW<font> commands.
    static func fontIdentifiers(in zpl: String) -> Set<String> {
        var result = Set<String>()
        let pattern = #"\^(?:A([A-Z0-9])|CF([A-Z0-9])|CW([A-Z0-9]))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }

        let range = NSRange(zpl.startIndex..., in: zpl)
        let matches = regex.matches(in: zpl, range: range)
        for match in matches {
            // Check each capture group (1, 2, 3)
            for group in 1...3 {
                let groupRange = match.range(at: group)
                if groupRange.location != NSNotFound,
                   let swiftRange = Range(groupRange, in: zpl) {
                    result.insert(String(zpl[swiftRange]))
                }
            }
        }
        return result
    }
}
