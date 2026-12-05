//
// MetamodelCompositionError.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation

/// Two or more elements that a composition would give the same name or namespace URI.
///
/// A clash is never resolved silently: the composition fails and reports every clash, so
/// that a rename map can resolve them (see ``CompositionRenames``).
public struct CompositionClash: Sendable, Equatable, CustomStringConvertible {
    /// The kind of element that clashes.
    ///
    /// Classifiers clash in a flattened package or in one composed package; packages clash
    /// as siblings in a nested composition or as roots of a multi-root composition, and by
    /// their namespace URIs anywhere in a nested or multi-root composition.
    public enum Kind: String, Sendable, Equatable {
        /// Classifiers that would share a name in one composed package.
        ///
        /// A classifier rename resolves the clash.
        case classifier

        /// Packages that would share a name in one enclosing package, or as roots of one
        /// document.
        ///
        /// A package rename that gives one of them another name resolves the clash.
        case package

        /// Packages of the composed metamodel that would share a namespace URI.
        ///
        /// A namespace URI names one package of a metamodel, whatever the nesting, so the
        /// clash concerns the whole composed metamodel. The package that the
        /// ``MetamodelCompositionMode/nest`` mode creates takes part as well. A package
        /// rename that gives one of the input packages another namespace URI resolves the
        /// clash.
        case namespaceURI

        /// The word that names the kind in the description of a clash.
        ///
        /// Error messages start each clash with it, such as `namespace URI`.
        var noun: String {
            switch self {
            case .classifier: return "classifier"
            case .package: return "package"
            case .namespaceURI: return "namespace URI"
            }
        }
    }

    /// The ``container`` of a clash that concerns the whole composed metamodel.
    ///
    /// Clashes of namespace URIs and clashes among the root packages of a
    /// ``MetamodelCompositionMode/multiRoot`` composition have no enclosing package, so their
    /// container is empty.
    public static let wholeMetamodel = ""

    /// The phrase by which the description of a clash names the whole composed metamodel.
    private static let wholeMetamodelPhrase = "the composed metamodel"

    /// The kind of the clashing elements.
    ///
    /// It decides whether a classifier or a package rename resolves the clash, and whether
    /// the rename gives a new name or a new namespace URI.
    public let kind: Kind

    /// The name or namespace URI that the elements would share.
    ///
    /// It is the name, or for a ``Kind/namespaceURI`` clash the namespace URI, after the
    /// renames that the rename map already gives.
    public let name: String

    /// The namespace URI of the composed package that would hold the elements, or its name
    /// if it has no namespace URI.
    ///
    /// It locates the clash in the composed metamodel. It is ``wholeMetamodel`` for a clash
    /// of namespace URIs and for a clash among the roots of a multi-root composition.
    public let container: String

    /// The elements of the inputs that clash, in the order of the composed metamodel.
    ///
    /// A classifier is named by the namespace URI of its package and its original name, and
    /// a package by its own namespace URI and its original name. The package that the
    /// ``MetamodelCompositionMode/nest`` mode creates is named by the namespace URI and the
    /// name that the options give it, and comes first.
    public let origins: [MetamodelElementKey]

    /// Creates a clash.
    ///
    /// ``MetamodelComposer`` creates the clashes that it reports; a clash is created
    /// directly mostly to compare it with a reported one.
    ///
    /// - Parameters:
    ///   - kind: The kind of the clashing elements.
    ///   - name: The name or namespace URI that the elements would share.
    ///   - container: The namespace URI of the composed package that would hold the
    ///     elements, its name if it has no namespace URI, or ``wholeMetamodel``.
    ///   - origins: The elements of the inputs that clash, in the order of the composed
    ///     metamodel.
    public init(kind: Kind, name: String, container: String, origins: [MetamodelElementKey]) {
        self.kind = kind
        self.name = name
        self.container = container
        self.origins = origins
    }

    /// A phrase that names the shared name, the place and every origin of the clash.
    ///
    /// Error messages list clashes in this form, such as
    /// `classifier Item in http://example.org/merged: Item (http://example.org/left), ...`
    /// or `namespace URI http://example.org/shared in the composed metamodel: ...`.
    public var description: String {
        let place = container == Self.wholeMetamodel ? Self.wholeMetamodelPhrase : container
        return "\(kind.noun) \(name) in \(place): " + origins.map(\.description).joined(separator: ", ")
    }
}

/// A detail of a package annotation to which input packages give different values.
///
/// A flattened composition merges the annotations of the input packages into the composed
/// package (see ``PackageAnnotationPolicy``). When two packages give the same detail of the
/// same source different values, the composition fails and reports every such clash.
public struct PackageAnnotationClash: Sendable, Equatable, CustomStringConvertible {
    /// The value that one input package gives the detail.
    ///
    /// A clash lists one value for each input package that gives the detail, in input order.
    public struct Value: Sendable, Equatable, CustomStringConvertible {
        /// The namespace URI of the package, or its name if it has no namespace URI.
        ///
        /// It is the label by which ``PackageAnnotationPolicy/prefer(_:)`` names a package.
        public let packageURI: String

        /// The value of the detail in that package.
        ///
        /// It is the text of the detail as the package writes it.
        public let value: String

        /// Creates the value of a package.
        ///
        /// The composition creates the values of the clashes that it reports; a value is
        /// created directly mostly to compare it with a reported one.
        ///
        /// - Parameters:
        ///   - packageURI: The namespace URI of the package, or its name if it has no
        ///     namespace URI.
        ///   - value: The value of the detail in that package.
        public init(packageURI: String, value: String) {
            self.packageURI = packageURI
            self.value = value
        }

        /// The quoted value followed by the package in parentheses.
        ///
        /// Error messages list values in this form, such as `"Shapes." (http://example.org/shapes)`.
        public var description: String { "\"\(value)\" (\(packageURI))" }
    }

    /// The source of the annotation.
    ///
    /// Annotations of one source are merged into one annotation of the composed package.
    public let source: String

    /// The key of the detail.
    ///
    /// It is the key that the input packages give different values.
    public let key: String

    /// The values of every input package that gives the detail, in input order.
    ///
    /// Values that agree are listed as well, so that the message shows every package involved.
    public let values: [Value]

    /// Creates a clash.
    ///
    /// The composition creates the clashes that it reports; a clash is created directly
    /// mostly to compare it with a reported one.
    ///
    /// - Parameters:
    ///   - source: The source of the annotation.
    ///   - key: The key of the detail.
    ///   - values: The values of every input package that gives the detail, in input order.
    public init(source: String, key: String, values: [Value]) {
        self.source = source
        self.key = key
        self.values = values
    }

    /// A phrase that names the source, the key and the value of every package.
    ///
    /// Error messages list annotation clashes in this form.
    public var description: String {
        "\(key) of \(source): " + values.map(\.description).joined(separator: ", ")
    }
}

/// Errors raised while packages are composed by ``MetamodelComposer``.
///
/// The description of every error names the elements involved, so that the options or the
/// rename map can be corrected. A composition that fails returns nothing, and its inputs
/// stay as they were.
///
/// The composer checks the request in two stages and throws the first error that it finds.
/// Before anything is copied, it checks, in this order, that packages are given
/// (``noPackages``), that the options are complete (``missingPackageName(_:)``,
/// ``missingNamespaceURI(_:)``, ``classifierOrderWithoutFlattening(_:)``), that the rename
/// map names nothing twice and renames no package of a flattened composition
/// (``duplicateRenames(_:)``, ``packageRenamesWhenFlattening(_:)``), that the classifiers of
/// the inputs can be told apart (``ambiguousSources(_:)``), that the rename map names only
/// classifiers and packages of the inputs (``unknownRenameSources(_:)``,
/// ``unknownPackageRenames(_:)``), that no names or namespace URIs clash
/// (``nameClashes(_:)``), and, for a flattened composition, that the classifier order and
/// the package annotation policy can be applied (``duplicateClassifierOrderNames(_:)``,
/// ``unknownClassifierOrderNames(_:)``, ``unknownAnnotationPackage(_:)``). While the
/// flattened package is built from the copies, it merges the annotations of the input
/// packages and reports ``packageAnnotationClashes(_:)``.
///
/// An error that lists elements lists all of them: ``nameClashes(_:)`` reports every clash
/// of classifier names, package names and namespace URIs together, and
/// ``packageAnnotationClashes(_:)`` every clash of annotation details.
public enum MetamodelCompositionError: Error, Sendable, Equatable {
    /// No package was given.
    ///
    /// A composition needs at least one input package.
    case noPackages

    /// The mode creates a root package, and the options give it no name.
    ///
    /// The associated value is the mode.
    case missingPackageName(MetamodelCompositionMode)

    /// The mode creates a root package that holds classifiers, and the options give it no
    /// namespace URI.
    ///
    /// The associated value is the mode.
    case missingNamespaceURI(MetamodelCompositionMode)

    /// Several classifiers of the inputs have the same namespace URI and name, so that a
    /// trace could not tell them apart.
    ///
    /// The associated value lists the keys that more than one classifier has, in input order.
    case ambiguousSources([MetamodelElementKey])

    /// The composition would give several elements the same name in the same place, or
    /// several packages the same namespace URI.
    ///
    /// The associated value lists every clash, each with all of its origins: first the
    /// clashes of classifiers, then those of package names, then those of namespace URIs.
    case nameClashes([CompositionClash])

    /// The rename map names classifiers that no input package defines.
    ///
    /// The associated value lists the keys of those classifiers, in the order of the map.
    case unknownRenameSources([MetamodelElementKey])

    /// The rename map names the same classifier or package more than once.
    ///
    /// The associated value lists the keys that are named more than once, in the order of
    /// the map; a package is listed with its namespace URI and an empty name.
    case duplicateRenames([MetamodelElementKey])

    /// The rename map names packages that are not among the inputs or their nested packages.
    ///
    /// The associated value lists the namespace URIs of those packages, in the order of the map.
    case unknownPackageRenames([String])

    /// The rename map renames packages, and the composition is flattened.
    ///
    /// The associated value lists the namespace URIs of the packages, in the order of the map.
    case packageRenamesWhenFlattening([String])

    /// The classifier order names classifiers that the composed package does not hold.
    ///
    /// The associated value lists those names, in the order of the classifier order.
    case unknownClassifierOrderNames([String])

    /// The classifier order names the same classifier more than once.
    ///
    /// The associated value lists the names that appear more than once, in the order of the
    /// classifier order.
    case duplicateClassifierOrderNames([String])

    /// The options give a classifier order, and the composition is not flattened.
    ///
    /// The associated value is the mode.
    case classifierOrderWithoutFlattening(MetamodelCompositionMode)

    /// Input packages give the same details of their annotations different values.
    ///
    /// The associated value lists every clash, each with the value of every package.
    case packageAnnotationClashes([PackageAnnotationClash])

    /// The package annotation policy prefers a package that is not among the inputs or their
    /// nested packages.
    ///
    /// The associated value is the namespace URI of the preferred package.
    case unknownAnnotationPackage(String)
}

extension MetamodelCompositionError: CustomStringConvertible, LocalizedError {
    /// A sentence that describes the error and names the elements involved.
    ///
    /// Every sentence starts by saying that a metamodel cannot be composed.
    public var description: String {
        switch self {
        case .noPackages:
            return "Cannot compose a metamodel: no packages were given"
        case .missingPackageName(let mode):
            return "Cannot compose a metamodel in \(mode.rawValue) mode: the composed package needs a name"
        case .missingNamespaceURI(let mode):
            return "Cannot compose a metamodel in \(mode.rawValue) mode: the composed package needs a namespace URI"
        case .ambiguousSources(let keys):
            return "Cannot compose a metamodel: more than one input classifier is named "
                + keys.map(\.description).joined(separator: ", ")
        case .nameClashes(let clashes):
            return "Cannot compose a metamodel: \(clashes.count) name clash(es): "
                + clashes.map(\.description).joined(separator: "; ")
        case .unknownRenameSources(let keys):
            return "Cannot compose a metamodel: the rename map names classifiers that no input defines: "
                + keys.map(\.description).joined(separator: ", ")
        case .duplicateRenames(let keys):
            return "Cannot compose a metamodel: the rename map names more than once: "
                + keys.map { $0.name.isEmpty ? $0.packageURI : $0.description }.joined(separator: ", ")
        case .unknownPackageRenames(let uris):
            return "Cannot compose a metamodel: the rename map names packages that are not among the inputs: "
                + uris.joined(separator: ", ")
        case .packageRenamesWhenFlattening(let uris):
            return "Cannot compose a metamodel in \(MetamodelCompositionMode.flatten.rawValue) mode: "
                + "packages are not copied, so they cannot be renamed: " + uris.joined(separator: ", ")
        case .unknownClassifierOrderNames(let names):
            return "Cannot compose a metamodel: the classifier order names classifiers that the composed "
                + "package does not hold: " + names.joined(separator: ", ")
        case .duplicateClassifierOrderNames(let names):
            return "Cannot compose a metamodel: the classifier order names more than once: "
                + names.joined(separator: ", ")
        case .classifierOrderWithoutFlattening(let mode):
            return "Cannot compose a metamodel in \(mode.rawValue) mode: only the "
                + "\(MetamodelCompositionMode.flatten.rawValue) mode accepts a classifier order"
        case .packageAnnotationClashes(let clashes):
            return "Cannot compose a metamodel: \(clashes.count) package annotation clash(es): "
                + clashes.map(\.description).joined(separator: "; ")
        case .unknownAnnotationPackage(let uri):
            return "Cannot compose a metamodel: the package annotation policy prefers \(uri), "
                + "which is not among the input packages"
        }
    }

    /// The ``description`` of the error.
    ///
    /// Tools that print the localised description of an error print the sentence of
    /// ``description``.
    public var errorDescription: String? { description }
}
