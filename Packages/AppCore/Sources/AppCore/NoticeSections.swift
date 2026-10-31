import Foundation

/// Splits a long license text into sections, each starting at a line with the "--- " prefix.
/// Joining the result with "" gives back exactly the input (byte for byte).
public func splitNoticeSections(_ text: String) -> [String] {
    var sections: [String] = []
    var current = ""
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    for (index, line) in lines.enumerated() {
        if line.hasPrefix("--- "), !current.isEmpty {
            sections.append(current)
            current = ""
        }
        current += line
        if index < lines.count - 1 { current += "\n" }
    }
    if !current.isEmpty { sections.append(current) }
    return sections
}
