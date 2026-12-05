//
// CompositionTrace.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
public import Foundation

/// The classifier of a composed metamodel for each classifier of the packages it was composed from.
///
/// The trace is what remains of a composition once the packages have been written: it says
/// which classifier of the modular packages became which classifier of the composed
/// metamodel, in both directions. ``ModelRetyper`` uses it to convert models between the two
/// forms.
///
/// A trace need not come from a composition: one that maps the classifiers of one namespace
/// to those of another (see ``init(mappingNamespace:to:in:)``) lets ``ModelRetyper`` move a
/// model between two versions of a metamodel whose namespace URI differs.
///
/// The trace is `Codable`. ``encoded()`` writes it as JSON with sorted keys and entries, so
/// that the same composition always produces the same bytes. The document records the
/// version of its form (see ``formatVersion``):
///
/// ```json
/// {
///   "entries" : [
///     {
///       "composed" : { "name" : "Shape", "packageURI" : "http://example.org/picture" },
///       "source" : { "name" : "Shape", "packageURI" : "http://example.org/shapes" }
///     }
///   ],
///   "mode" : "flatten",
///   "version" : 1
/// }
/// ```
public struct CompositionTrace: Sendable, Equatable, Codable {
    /// One classifier of the inputs and the classifier that it became.
    ///
    /// Entries are ordered by their source and then by their composed classifier, which is
    /// the order in which a trace keeps and writes them.
    public struct Entry: Sendable, Hashable, Codable, Comparable {
        /// The key of the classifier in the packages that were composed.
        ///
        /// It names the classifier by the namespace URI of its input package and by the
        /// name that it has there, before any rename.
        public var source: MetamodelElementKey

        /// The key of the classifier in the composed metamodel.
        ///
        /// It names the classifier by the namespace URI of the composed package that holds
        /// it and by its composed name, after any rename.
        public var composed: MetamodelElementKey

        /// Creates an entry.
        ///
        /// A trace keeps its entries in sorted order, whatever order they are created in.
        ///
        /// - Parameters:
        ///   - source: The key of the classifier in the packages that were composed.
        ///   - composed: The key of the classifier in the composed metamodel.
        public init(source: MetamodelElementKey, composed: MetamodelElementKey) {
            self.source = source
            self.composed = composed
        }

        /// Orders entries by their source and then by their composed classifier.
        ///
        /// The keys are compared as ``MetamodelElementKey`` orders them, so that the order
        /// of a trace does not depend on the order of its entries.
        ///
        /// - Parameters:
        ///   - lhs: The first entry.
        ///   - rhs: The second entry.
        /// - Returns: `true` if the first entry sorts before the second.
        public static func < (lhs: Entry, rhs: Entry) -> Bool {
            (lhs.source, lhs.composed) < (rhs.source, rhs.composed)
        }
    }

    /// The names of the members of the JSON form.
    private enum CodingKeys: String, CodingKey {
        case mode
        case entries
        case version
    }

    /// The version of the JSON form that this library writes and the newest that it reads.
    ///
    /// ``encode(to:)`` always writes it as the member `version`. A document without the
    /// member is read as version 1, and a document of any version other than 1 up to this one
    /// is rejected with ``CompositionTraceError/unsupportedVersion(_:)``.
    public static let formatVersion = 1

    /// The version of a JSON form that does not record its version.
    static let unrecordedVersion = 1

    /// The mode of the composition that the trace describes, if it describes one.
    ///
    /// A trace that ``MetamodelComposer`` produces records the mode of its composition. A
    /// trace built otherwise, such as one that maps one namespace to another, has none, and
    /// its JSON form leaves the mode out.
    public let mode: MetamodelCompositionMode?

    /// The classifiers of the inputs with the classifiers that they became, in sorted order.
    ///
    /// The order does not depend on the order in which the entries were given, so that equal
    /// traces are written as equal bytes.
    public let entries: [Entry]

    /// The composed classifier for each source classifier.
    private let composedBySource: [MetamodelElementKey: MetamodelElementKey]

    /// The source classifier for each composed classifier.
    private let sourceByComposed: [MetamodelElementKey: MetamodelElementKey]

    /// Creates a trace.
    ///
    /// The entries are kept in sorted order, whatever order they are given in. If several
    /// entries name the same source or the same composed classifier, lookups use the first
    /// of them in sorted order; ``MetamodelComposer`` never produces such a trace.
    ///
    /// - Parameters:
    ///   - mode: The mode of the composition that the trace describes, or `nil` (the default)
    ///     for a trace that describes no composition.
    ///   - entries: The classifiers of the inputs with the classifiers that they became.
    public init(mode: MetamodelCompositionMode? = nil, entries: [Entry]) {
        let sorted = entries.sorted()
        self.mode = mode
        self.entries = sorted
        composedBySource = Dictionary(sorted.map { ($0.source, $0.composed) }, uniquingKeysWith: { first, _ in first })
        sourceByComposed = Dictionary(sorted.map { ($0.composed, $0.source) }, uniquingKeysWith: { first, _ in first })
    }

    /// Creates a trace that maps the classifiers of one namespace to those of another.
    ///
    /// Each classifier of the packages whose namespace URI is `source`, including the
    /// classifiers of their nested packages that have no namespace URI of their own, maps to
    /// the classifier of the same name in the namespace `target`. ``ModelRetyper`` then moves
    /// a model from a metamodel to a copy of it under another namespace URI, or back.
    ///
    /// - Parameters:
    ///   - source: The namespace URI of the classifiers in the model that is retyped.
    ///   - target: The namespace URI of the classifiers in the retyped model.
    ///   - packages: The packages, among them and their nested packages, that hold the
    ///     classifiers of `source`.
    public init(mappingNamespace source: String, to target: String, in packages: [EPackage]) {
        var entries: [Entry] = []
        func visit(_ package: EPackage, inherited: String) {
            let uri = package.nsURI.isEmpty ? inherited : package.nsURI
            if uri == source {
                for classifier in package.eClassifiers {
                    entries.append(
                        Entry(
                            source: MetamodelElementKey(packageURI: source, name: classifier.name),
                            composed: MetamodelElementKey(packageURI: target, name: classifier.name)))
                }
            }
            for subpackage in package.eSubpackages { visit(subpackage, inherited: uri) }
        }
        for package in packages { visit(package, inherited: "") }
        self.init(entries: entries)
    }

    /// Reads a trace.
    ///
    /// The version of the form is read first: a document without a version is read as
    /// version 1, and one whose version this library does not know is rejected before the
    /// rest of it is read.
    ///
    /// - Parameter decoder: The decoder to read from.
    /// - Throws: ``CompositionTraceError/unsupportedVersion(_:)`` if the document records a
    ///   version other than 1 up to ``formatVersion``; `DecodingError` if the entries are
    ///   missing, or the version, the mode or the entries are not well formed.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.unrecordedVersion
        guard (Self.unrecordedVersion...Self.formatVersion).contains(version) else {
            throw CompositionTraceError.unsupportedVersion(version)
        }
        self.init(
            mode: try container.decodeIfPresent(MetamodelCompositionMode.self, forKey: .mode),
            entries: try container.decode([Entry].self, forKey: .entries))
    }

    /// Reads a trace from the JSON form that ``encoded()`` writes.
    ///
    /// A document without the member is read as version 1 (see ``formatVersion``).
    ///
    /// - Parameter jsonData: The bytes of the JSON document.
    /// - Throws: ``CompositionTraceError/unsupportedVersion(_:)`` if the document records a
    ///   version that this library does not read; `DecodingError` if the document is not a
    ///   well-formed trace.
    public init(jsonData: Data) throws {
        self = try JSONDecoder().decode(CompositionTrace.self, from: jsonData)
    }

    /// Writes the version of the form, the mode, if the trace has one, and the entries.
    ///
    /// The version is always ``formatVersion``, whatever version the trace was read from.
    ///
    /// - Parameter encoder: The encoder to write to.
    /// - Throws: The error of the encoder.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.formatVersion, forKey: .version)
        try container.encodeIfPresent(mode, forKey: .mode)
        try container.encode(entries, forKey: .entries)
    }

    /// Compares two traces by their mode and entries.
    ///
    /// The version of the form that a trace was read from does not take part, so a trace
    /// read from an older document equals the trace that it describes.
    ///
    /// - Parameters:
    ///   - lhs: The first trace.
    ///   - rhs: The second trace.
    /// - Returns: `true` if both traces describe the same composition.
    public static func == (lhs: CompositionTrace, rhs: CompositionTrace) -> Bool {
        lhs.mode == rhs.mode && lhs.entries == rhs.entries
    }

    /// Finds the composed classifier that a source classifier became.
    ///
    /// ``ModelRetyper`` looks up the class of each object in this way when it retypes a
    /// model ``RetypingDirection/toComposed``.
    ///
    /// - Parameter source: The key of a classifier of the packages that were composed.
    /// - Returns: The key of the classifier in the composed metamodel, or `nil` if the trace
    ///   does not cover the source classifier.
    public func composed(for source: MetamodelElementKey) -> MetamodelElementKey? {
        composedBySource[source]
    }

    /// Finds the source classifier that a composed classifier came from.
    ///
    /// ``ModelRetyper`` looks up the class of each object in this way when it retypes a
    /// model ``RetypingDirection/toModular``.
    ///
    /// - Parameter composed: The key of a classifier of the composed metamodel.
    /// - Returns: The key of the classifier in the packages that were composed, or `nil` if
    ///   the trace does not cover the composed classifier.
    public func source(for composed: MetamodelElementKey) -> MetamodelElementKey? {
        sourceByComposed[composed]
    }

    /// Writes the trace as a JSON document in a stable form.
    ///
    /// The document is indented, its keys are sorted, its entries are in sorted order and
    /// it ends in a newline, so that equal traces are written as equal bytes.
    ///
    /// - Returns: The bytes of the JSON document, in UTF-8.
    /// - Throws: `EncodingError` if the trace cannot be encoded.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(contentsOf: Self.lineEnd.utf8)
        return data
    }

    /// The end of the last line of the JSON document.
    private static let lineEnd = "\n"
}

/// Errors raised while a trace is read from its JSON form.
///
/// A trace written by a newer version of this library may use a form that this version
/// cannot read; rather than read it wrongly, the reader rejects it with an error that names
/// both versions.
public enum CompositionTraceError: Error, Sendable, Equatable {
    /// The document records a version of the form that this library does not read.
    ///
    /// The associated value is the version that the document records. This library reads
    /// versions 1 up to ``CompositionTrace/formatVersion``.
    case unsupportedVersion(Int)
}

extension CompositionTraceError: CustomStringConvertible, LocalizedError {
    /// A sentence that names the version of the document and the versions that can be read.
    ///
    /// Tools that cannot read a trace print it, such as
    /// `Cannot read a composition trace of version 2: only versions 1 to 1 can be read`.
    public var description: String {
        switch self {
        case .unsupportedVersion(let version):
            return "Cannot read a composition trace of version \(version): only versions "
                + "\(CompositionTrace.unrecordedVersion) to \(CompositionTrace.formatVersion) can be read"
        }
    }

    /// The ``description`` of the error.
    ///
    /// Tools that print the localised description of an error print the sentence of
    /// ``description``.
    public var errorDescription: String? { description }
}
