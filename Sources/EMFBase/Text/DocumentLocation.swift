//
// DocumentLocation.swift
// EMFBase
//
// Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation

/// Decides whether a location names a document of the local file system.
///
/// Every reader of the toolkit that must not reach the network asks the same question:
/// whether a reference or a URL names a file, or a document elsewhere. A location names a
/// file if it has no scheme, such as `models/base.ecore` or `/models/base.ecore`, if its
/// scheme is `file`, or if it starts with the letter of a drive followed by a colon, such as
/// `C:/models/base.ecore`, which is a path rather than a URI. A location of any other scheme,
/// such as `http:`, `https:` or `urn:`, names a remote document.
public enum DocumentLocation {
    /// The scheme of file URIs.
    ///
    /// A location with this scheme, in any case, names a document of the local file system.
    public static let fileScheme = "file"

    /// The text that follows the scheme of a URI with an authority, such as `http://`.
    ///
    /// A scheme followed by it forms a URI that names the scheme alone.
    package static let authoritySeparator = "://"

    /// The character that ends the scheme of a URI.
    static let schemeTerminator: Character = ":"

    /// The characters besides letters and digits that a scheme may contain after its first letter.
    static let schemePunctuation: Set<Character> = ["+", "-", "."]

    /// The scheme of a reference, in lowercase.
    ///
    /// The scheme is the text before the first colon when that text is a scheme as RFC 3986
    /// defines it: a letter followed by letters, digits, `+`, `-` or `.`. A single letter
    /// before the colon is the letter of a drive, so a path such as `C:/models/base.ecore`
    /// has no scheme.
    ///
    /// - Parameter reference: A URI or a path.
    /// - Returns: The scheme in lowercase, or `nil` if the reference has none.
    public static func scheme(of reference: String) -> String? {
        guard let terminator = reference.firstIndex(of: schemeTerminator) else { return nil }
        let candidate = reference[..<terminator]
        guard candidate.count > 1, let first = candidate.first, first.isASCII, first.isLetter,
            candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || schemePunctuation.contains($0)) })
        else { return nil }
        return candidate.lowercased()
    }

    /// The character that separates the user information of a URI from its host.
    static let userInformationTerminator: Character = "@"

    /// The characters that end the authority of a URI.
    static let authorityTerminators: Set<Character> = ["/", "?", "#"]

    /// A text in which no URI carries user information, such as a name and a password.
    ///
    /// Every URI in the text whose scheme is followed by an authority, such as
    /// `https://user:secret@example.org/base.ecore`, loses the user information of its
    /// authority and the `@` that ends it, so that the text names `https://example.org/base.ecore`
    /// instead. The rest of the text, including a URI without an authority, such as
    /// `mailto:someone@example.org`, and an `@` in a path, is kept. Every error, warning and
    /// diagnostic that names a document passes its text through this function, so that
    /// credentials in a URI are never echoed.
    ///
    /// - Parameter text: A URI, or a text that contains URIs.
    /// - Returns: The text without the user information of its URIs.
    public static func redactingUserInformation(in text: String) -> String {
        guard text.contains(userInformationTerminator) else { return text }
        var result = ""
        var remainder = text[...]
        while let separator = remainder.range(of: authoritySeparator) {
            let schemeStart = remainder[..<separator.lowerBound].lastIndex { !isSchemeCharacter($0) }
                .map(remainder.index(after:)) ?? remainder.startIndex
            let isURI = schemeStart < separator.lowerBound && remainder[schemeStart].isLetter
            result += remainder[..<separator.upperBound]
            remainder = remainder[separator.upperBound...]
            guard isURI else { continue }
            let authorityEnd = remainder.firstIndex { authorityTerminators.contains($0) || $0.isWhitespace }
                ?? remainder.endIndex
            if let at = remainder[..<authorityEnd].lastIndex(of: userInformationTerminator) {
                remainder = remainder[remainder.index(after: at)...]
            }
        }
        return result + remainder
    }

    /// Whether a character may occur in the scheme of a URI.
    ///
    /// - Parameter character: The character.
    /// - Returns: `true` for ASCII letters and digits and for `+`, `-` and `.`.
    private static func isSchemeCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || schemePunctuation.contains(character))
    }
}
