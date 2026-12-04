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

    /// Whether a reference names a document of the local file system.
    ///
    /// A reference is local if it has no scheme, a drive letter in its place, or the scheme
    /// `file`, unless it names a file on another host (see ``isNetworkLocation(_:)``): a
    /// `file:` URI whose authority is neither empty nor `localhost`, such as
    /// `file://server/share/base.ecore`, or a UNC path, such as `\\server\share\base.ecore`
    /// or `//server/share/base.ecore`. Reading such a file opens a network connection, so it
    /// is not local. `file:///models/base.ecore`, `file:/models/base.ecore`,
    /// `file://localhost/models/base.ecore`, `C:/models/base.ecore` and relative and absolute
    /// paths are local.
    ///
    /// - Parameter reference: A URI or a path, possibly with a fragment.
    /// - Returns: `true` if the reference names a file of the local file system; `false` for a
    ///   network location and for any scheme other than `file`.
    public static func isLocal(_ reference: String) -> Bool {
        switch scheme(of: reference) {
        case nil, fileScheme?: return !isNetworkLocation(reference)
        default: return false
        }
    }

    /// Whether a reference names a file on another host.
    ///
    /// Such a file is reached through the network, for instance as a share of a Windows
    /// server, although its reference has no scheme or the scheme `file`. It is named by a
    /// `file:` URI whose authority is neither empty nor `localhost` (in any case), such as
    /// `file://server/share/base.ecore`, or by a UNC path, with either kind of slash, such as
    /// `\\server\share\base.ecore`, `//server/share/base.ecore`,
    /// `\\?\UNC\server\share\base.ecore` or `file:////server/share/base.ecore`. A device path
    /// of a drive, such as `\\?\C:\models\base.ecore`, is local. A reference of another
    /// scheme, such as `https:`, is remote, but not a network file location.
    ///
    /// - Parameter reference: A URI or a path, possibly with a fragment.
    /// - Returns: `true` if the reference names a file on another host; `false` otherwise.
    public static func isNetworkLocation(_ reference: String) -> Bool {
        networkHost(of: reference) != nil
    }

    /// The host of a file on another host.
    ///
    /// Two network file locations with the same host name the same server, whichever way
    /// they are written, so that `file://server/share/a.ecore` and `\\server\share\b.ecore`
    /// have the host `server`. The user information of the authority of a `file:` URI is not
    /// part of the host.
    ///
    /// - Parameter reference: A URI or a path, possibly with a fragment.
    /// - Returns: The host in lowercase if ``isNetworkLocation(_:)`` calls the reference a file
    ///   on another host, otherwise `nil`.
    package static func networkHost(of reference: String) -> String? {
        let host: Substring?
        switch scheme(of: reference) {
        case nil: host = networkPathHost(reference[...])
        case fileScheme?: host = networkFileURIHost(reference)
        default: host = nil
        }
        return host.map { $0.lowercased() }
    }

    /// The host name that names the local host in the authority of a `file:` URI.
    static let localHost = "localhost"

    /// The characters that separate the components of a path.
    static let pathSeparators: Set<Character> = ["/", "\\"]

    /// The characters that end the path of a URI.
    static let pathTerminators: Set<Character> = ["?", "#"]

    /// The characters that mark a device path, such as `\\?\` or `\\.\`.
    static let deviceMarkers: Set<Character> = ["?", "."]

    /// The component of a device path that leads to a UNC path, such as `\\?\UNC\server`.
    static let uncDeviceComponent = "unc"

    /// The host of a `file:` URI that names a file on another host.
    ///
    /// - Parameter reference: A URI with the scheme `file`.
    /// - Returns: The host of the authority of the URI, without user information, if the
    ///   authority is neither empty nor `localhost`, or else the host of its path, once
    ///   decoded, if that is a UNC path, with or without the slash that precedes the path of a
    ///   file URI, as in `file://///server/share`; otherwise `nil`.
    private static func networkFileURIHost(_ reference: String) -> Substring? {
        guard let terminator = reference.firstIndex(of: schemeTerminator) else { return nil }
        var rest = reference[reference.index(after: terminator)...]
        if let end = rest.firstIndex(where: pathTerminators.contains) { rest = rest[..<end] }
        let separator = authoritySeparator.dropFirst()
        if rest.hasPrefix(separator) {
            rest = rest.dropFirst(separator.count)
            let authorityEnd = rest.firstIndex(where: pathSeparators.contains) ?? rest.endIndex
            let authority = rest[..<authorityEnd]
            guard authority.isEmpty || authority.lowercased() == localHost else {
                return authority.lastIndex(of: userInformationTerminator).map { authority[authority.index(after: $0)...] }
                    ?? authority
            }
            rest = rest[authorityEnd...]
        }
        let path = rest.removingPercentEncoding.map { $0[...] } ?? rest
        if let host = networkPathHost(path) { return host }
        guard path.first.map(pathSeparators.contains) == true else { return nil }
        return networkPathHost(path.dropFirst())
    }

    /// The host of a UNC path, which names a file on another host.
    ///
    /// - Parameter path: A path without a scheme.
    /// - Returns: The host that follows two separators at the start of the path, or the device
    ///   prefix and `UNC`; `nil` for a device path of a drive and for any other path.
    private static func networkPathHost(_ path: Substring) -> Substring? {
        var characters = path.makeIterator()
        guard let first = characters.next(), pathSeparators.contains(first),
            let second = characters.next(), pathSeparators.contains(second),
            let host = characters.next(), !pathSeparators.contains(host)
        else { return nil }
        let afterHost = path.dropFirst(3)
        guard deviceMarkers.contains(host), let separator = afterHost.first, pathSeparators.contains(separator) else {
            return component(startingAt: path.dropFirst(2))
        }
        let device = afterHost.dropFirst()
        let deviceComponent = component(startingAt: device)
        guard deviceComponent.lowercased() == uncDeviceComponent else { return nil }
        return component(startingAt: device.dropFirst(deviceComponent.count).dropFirst())
    }

    /// The component of a path that starts at the start of a text.
    ///
    /// - Parameter text: The rest of a path.
    /// - Returns: The text up to the first separator, or all of it.
    private static func component(startingAt text: Substring) -> Substring {
        text.prefix { !pathSeparators.contains($0) }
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

    /// Whether a URL names a document of the local file system.
    ///
    /// The absolute string of the URL is judged as ``isLocal(_:)-(String)`` judges a
    /// reference, so that a URL whose scheme is the letter of a drive, such as the URL of
    /// `C:/models/base.ecore`, names a file, while a URL of a file on another host, such as
    /// `file://server/share/base.ecore`, and a URL of any scheme other than `file` do not.
    ///
    /// - Parameter url: The location.
    /// - Returns: `true` if the URL names a file of the local file system; `false` for a
    ///   network location and for any scheme other than `file`.
    public static func isLocal(_ url: URL) -> Bool {
        isLocal(url.absoluteString)
    }
}
