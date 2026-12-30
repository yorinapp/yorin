import Foundation

public extension URL {
    /// The address a source's script asks for, as a browser reads it: characters a URL may not hold (`"`, spaces) are
    /// percent-encoded and the escapes already there stay. `URL(string:)` alone encodes `%26` again (`%2526`) as soon
    /// as
    /// the text has one such character.
    static func fromSource(_ text: String) -> URL? {
        if let url = URL(string: text, encodingInvalidCharacters: false) {
            return url
        }
        guard text.contains("%") else { return URL(string: text) }
        var allowed = CharacterSet(charactersIn: "-._~:/?#[]@!$&'()*+,;=%")
        allowed.formUnion(CharacterSet(charactersIn: "A" ... "Z"))
        allowed.formUnion(CharacterSet(charactersIn: "a" ... "z"))
        allowed.formUnion(CharacterSet(charactersIn: "0" ... "9"))
        return text.addingPercentEncoding(withAllowedCharacters: allowed).flatMap { URL(string: $0) }
    }
}
