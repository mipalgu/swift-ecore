//
// URIMap.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import OrderedCollections

/// The logical URIs that a resource set reads from other, physical URIs.
///
/// Each entry maps a logical URI to a physical one. A logical URI that ends with `/` maps every
/// URI that starts with it, replacing that prefix by the physical URI; any other logical URI
/// maps only itself. Logical URIs, and the URIs that are looked up, are compared in the form
/// that ``URIReference/canonicalise(_:)`` gives them: a `file:` URI with an absolute path
/// loses empty, `.` and `..` segments and has its drive letter in upper case, and every other
/// URI, including a relative one such as `base.ecore`, is compared as it is written. A relative
/// logical URI therefore maps exactly the same relative text, which a resource set looks up
/// only where it is given one; the references of documents are made absolute before they are
/// looked up.
struct URIMap: Sendable, Hashable {
    /// The text with which a logical URI ends when it maps a prefix.
    static let prefixTerminator = "/"

    /// The largest number of URIs in the chain of conversions of one URI, including the URI itself.
    ///
    /// An entry whose physical URI starts with its own logical URI, such as
    /// `http://example.org/` mapped to `http://example.org/mirror/`, applies to its own result
    /// again and again, giving a longer URI each time; the chain ends with
    /// ``URIMapError/unbounded(uri:logicalURI:physicalURI:)`` once it reaches this length.
    static let maximumChainLength = 100

    /// The physical URI of each logical URI, in the order in which they were mapped.
    private(set) var entries: OrderedDictionary<String, String> = [:]

    /// The logical URIs that map prefixes, longest first.
    private var prefixes: [String] = []

    /// Whether the map has no entry.
    var isEmpty: Bool { entries.isEmpty }

    /// Maps a logical URI to a physical URI.
    ///
    /// A later mapping of the same logical URI, in canonical form, replaces an earlier one.
    ///
    /// - Parameters:
    ///   - logicalURI: The logical URI, or a prefix that ends with `/`.
    ///   - physicalURI: The URI that is read in its place.
    mutating func map(_ logicalURI: String, to physicalURI: String) {
        let key = URIReference.canonicalise(logicalURI)
        let isNew = entries.updateValue(physicalURI, forKey: key) == nil
        if isNew, key.hasSuffix(Self.prefixTerminator) {
            prefixes.append(key)
            prefixes.sort { $0.count > $1.count }
        }
    }

    /// The URI that one entry gives for a URI.
    ///
    /// - Parameter uri: The URI, in canonical form.
    /// - Returns: The physical URI of the entry for the URI itself, else that of the longest
    ///   prefix that the URI starts with, else `nil`.
    func convertedOnce(_ uri: String) -> String? {
        entry(for: uri).map { $0.physical + uri.dropFirst($0.logical.count) }
    }

    /// The entry that applies to a URI.
    ///
    /// - Parameter uri: The URI, in canonical form.
    /// - Returns: The entry for the URI itself, else that of the longest prefix that the URI
    ///   starts with, else `nil`.
    private func entry(for uri: String) -> (logical: String, physical: String)? {
        if let exact = entries[uri] { return (uri, exact) }
        guard let prefix = prefixes.first(where: { uri.hasPrefix($0) }), let replacement = entries[prefix] else {
            return nil
        }
        return (prefix, replacement)
    }

    /// The physical URI that the entries give for a URI, following chains of entries.
    ///
    /// An entry may map a URI to a URI that another entry maps in turn; the result is the URI
    /// that no entry maps any further.
    ///
    /// - Parameter uri: The URI to convert.
    /// - Returns: The physical URI, which is the URI itself in canonical form if no entry maps it.
    /// - Throws: ``URIMapError/loop(_:)`` if the entries map the URI in a loop, or
    ///   ``URIMapError/unbounded(uri:logicalURI:physicalURI:)`` if the chain grows beyond
    ///   ``maximumChainLength`` entries without a URI that repeats.
    func converted(_ uri: String) throws(URIMapError) -> String {
        var current = URIReference.canonicalise(uri)
        guard !entries.isEmpty else { return current }
        var chain: OrderedSet<String> = [current]
        while let (logical, physical) = entry(for: current) {
            let next = URIReference.canonicalise(physical + current.dropFirst(logical.count))
            guard next != current else { break }
            guard chain.append(next).inserted else {
                throw URIMapError.loop(Array(chain) + [next])
            }
            guard chain.count <= Self.maximumChainLength else {
                throw URIMapError.unbounded(uri: URIReference.canonicalise(uri), logicalURI: logical, physicalURI: physical)
            }
            current = next
        }
        return current
    }
}

/// The error of a URI map that cannot give the physical URI of a document.
///
/// A resource set reads a document from the physical URI that its URI map gives for the URI of
/// the document (see ``ResourceSet/mapURI(from:to:)``). Reading fails with this error where the
/// entries of the map give no such URI.
public enum URIMapError: Error, Sendable, Hashable, LocalizedError {
    /// The entries of the URI map map a URI in a loop.
    ///
    /// Following the entries from the URI leads back to a URI of the chain, so no entry gives
    /// a URI that can be read. The associated value is the chain, from the URI that was looked
    /// up to the first URI that repeats.
    case loop([String])

    /// The entries of the URI map map a URI through a chain that never ends.
    ///
    /// An entry whose physical URI starts with its logical URI applies again to every URI
    /// that it gives, so the chain grows without a URI that repeats; it is followed only up to
    /// a fixed length. The associated values are the URI that was looked up and the logical and
    /// physical URIs of the entry that applied last.
    case unbounded(uri: String, logicalURI: String, physicalURI: String)

    /// The separator between the URIs of a chain in messages.
    static let chainSeparator = " -> "

    /// A sentence that names the chain of the loop.
    ///
    /// The URIs are shown without their user information (see
    /// `DocumentLocation.redactingUserInformation(in:)`).
    public var errorDescription: String? {
        switch self {
        case .loop(let chain):
            return "The URI map maps \(Self.redacted(chain.first ?? "")) in a loop: \(Self.redacted(chain))"
        case .unbounded(let uri, let logicalURI, let physicalURI):
            return "The URI map maps \(Self.redacted(uri)) without end: the entry "
                + "\(Self.redacted([logicalURI, physicalURI])) applies again to every URI that it gives"
        }
    }

    /// A short phrase that says why the document is not read.
    ///
    /// A warning that a reference to the document cannot be resolved gives it as the reason.
    public var failureReason: String? {
        switch self {
        case .loop(let chain):
            return "the URI map maps it in a loop (\(Self.redacted(chain)))"
        case .unbounded(_, let logicalURI, let physicalURI):
            return "the URI map maps it without end (\(Self.redacted([logicalURI, physicalURI])))"
        }
    }

    /// The URIs of a chain, joined for a message, without their user information.
    ///
    /// - Parameter chain: The URIs of the chain.
    /// - Returns: The URIs, separated by arrows.
    private static func redacted(_ chain: [String]) -> String {
        redacted(chain.joined(separator: chainSeparator))
    }

    /// A text without the user information of its URIs.
    ///
    /// - Parameter text: The text.
    /// - Returns: The text as `DocumentLocation.redactingUserInformation(in:)` gives it.
    private static func redacted(_ text: String) -> String {
        DocumentLocation.redactingUserInformation(in: text)
    }
}
