import Foundation

/// What a bundle's default pipeline gives for a text.
struct TextErrors: Decodable, Sendable {
    let errors: [TextError]
}

struct TextError: Decodable, Sendable {
    let id: String
    /// In UTF-16 code units, as the service asks for.
    var range: NSRange
    let title: String?
    let description: String?
    let suggestions: [String]

    private enum CodingKeys: String, CodingKey {
        case id = "error_id"
        case start, end, title, description, suggestions
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        let start = try values.decode(Int.self, forKey: .start)
        range = NSRange(location: start, length: max(0, try values.decode(Int.self, forKey: .end) - start))
        title = try values.decodeIfPresent(String.self, forKey: .title)
        description = try values.decodeIfPresent(String.self, forKey: .description)
        suggestions = try values.decodeIfPresent([String].self, forKey: .suggestions) ?? []
    }

    /// A word that is not in the lexicon.
    static let unknownWord = "typo"

    /// Whether the error is about how a word is spelled, rather than about
    /// grammar. Follows divvunspell-libreoffice's `native/ErrorClass.hxx`.
    var isAboutSpelling: Bool {
        id == Self.unknownWord || id == "spelling-error" || id.hasPrefix("real-") || id.hasPrefix("orth-")
    }
}
