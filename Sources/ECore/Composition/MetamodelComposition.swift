//
// MetamodelComposition.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation

// MARK: - Mode

/// How several packages are composed into one metamodel.
///
/// A metamodel family is often kept as small packages in separate documents, whereas many
/// tools expect a single package or a single document. The mode chooses the shape of the
/// composed metamodel that ``MetamodelComposer`` builds from the packages of the family.
public enum MetamodelCompositionMode: String, Sendable, CaseIterable, Codable {
    /// One new root package that contains the classifiers of every input package.
    ///
    /// The classifiers of the nested packages of an input are included. The classifiers
    /// appear in input order, and within an input in their original order.
    case flatten

    /// One new root package that contains a copy of each input package as a subpackage.
    ///
    /// The subpackages keep their names, namespace URIs and prefixes unless they are renamed.
    case nest

    /// Copies of the input packages as separate roots of one document.
    ///
    /// The packages keep their names, namespace URIs and prefixes unless they are renamed.
    case multiRoot = "multi-root"
}

// MARK: - Keys

/// Identifies a classifier or a package by a namespace URI and a name.
///
/// A classifier is identified by the namespace URI of the package that holds it and by its
/// own name. A package without a namespace URI of its own lends its classifiers the
/// namespace URI of the nearest enclosing package that has one, as documents do when they
/// name the classes of such a package. A package is identified by its own namespace URI and
/// its name.
public struct MetamodelElementKey: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// The namespace URI of the package that holds the classifier, or of the package itself.
    ///
    /// For a classifier of a package without a namespace URI of its own, it is the namespace
    /// URI of the nearest enclosing package that has one, so that the key names the
    /// classifier as documents name it.
    public var packageURI: String

    /// The name of the classifier or of the package.
    ///
    /// It is the name as the inputs or the composed metamodel write it, so that a key of a
    /// renamed classifier differs between the two.
    public var name: String

    /// Creates a key.
    ///
    /// The key names the element as the inputs or the composed metamodel write it; nothing
    /// checks that such an element exists.
    ///
    /// - Parameters:
    ///   - packageURI: The namespace URI of the package that holds the classifier, or of the
    ///     package itself.
    ///   - name: The name of the classifier or of the package.
    public init(packageURI: String, name: String) {
        self.packageURI = packageURI
        self.name = name
    }

    /// Orders keys by namespace URI and then by name.
    ///
    /// Both parts are compared as strings, so that the order does not depend on the order
    /// in which the keys were found. A trace keeps its entries in this order.
    ///
    /// - Parameters:
    ///   - lhs: The first key.
    ///   - rhs: The second key.
    /// - Returns: `true` if the first key sorts before the second.
    public static func < (lhs: MetamodelElementKey, rhs: MetamodelElementKey) -> Bool {
        (lhs.packageURI, lhs.name) < (rhs.packageURI, rhs.name)
    }

    /// The name followed by the namespace URI in parentheses.
    ///
    /// Error messages name classifiers and packages in this form, such as
    /// `Shape (http://example.org/shapes)`.
    public var description: String { "\(name) (\(packageURI))" }
}

// MARK: - Renames

/// The names that a composition gives to classifiers and packages instead of their own.
///
/// Composing packages can bring together two classifiers of one name, or two packages of
/// one name. The rename map resolves such clashes explicitly: nothing is renamed that the
/// map does not name. The map is `Codable`, so that it can be kept in a JSON document:
///
/// ```json
/// {
///   "classifiers": [
///     { "package": "http://example.org/shapes", "name": "Item", "newName": "ShapeItem" }
///   ],
///   "packages": [
///     { "package": "http://example.org/shapes", "name": "geometry" }
///   ]
/// }
/// ```
public struct CompositionRenames: Sendable, Equatable, Codable {
    /// A new name for a classifier.
    ///
    /// The classifier is identified as a ``MetamodelElementKey`` identifies it: by the
    /// namespace URI of the package that holds it and by its name.
    public struct Classifier: Sendable, Equatable, Codable {
        /// The namespace URI of the package that holds the classifier.
        ///
        /// For a classifier of a nested package without a namespace URI of its own, it is the
        /// namespace URI of the nearest enclosing package that has one.
        public var package: String

        /// The name of the classifier in that package.
        ///
        /// It is the name as the input writes it, before any rename.
        public var name: String

        /// The name of the classifier in the composed metamodel.
        ///
        /// The composed classifier, every reference to it and the trace carry this name.
        public var newName: String

        /// Creates a new name for a classifier.
        ///
        /// The composition checks the rename: a rename of a classifier that no input
        /// defines, or a second rename of the same classifier, is an error.
        ///
        /// - Parameters:
        ///   - package: The namespace URI of the package that holds the classifier.
        ///   - name: The name of the classifier in that package.
        ///   - newName: The name of the classifier in the composed metamodel.
        public init(package: String, name: String, newName: String) {
            self.package = package
            self.name = name
            self.newName = newName
        }

        /// The key of the classifier that is renamed.
        ///
        /// It names the classifier as the trace names it among the inputs, by ``package`` and
        /// ``name``.
        public var key: MetamodelElementKey { MetamodelElementKey(packageURI: package, name: name) }
    }

    /// A new name, namespace URI or prefix for a package.
    ///
    /// Packages are renamed in the ``MetamodelCompositionMode/nest`` and
    /// ``MetamodelCompositionMode/multiRoot`` modes only; a flattened composition has no
    /// copies of the input packages. A property that is `nil` keeps its value.
    public struct Package: Sendable, Equatable, Codable {
        /// The namespace URI of the package, which identifies it among the inputs.
        ///
        /// It is the namespace URI of an input package or of one of their nested packages, as
        /// the inputs write it.
        public var package: String

        /// The name of the copy of the package, or `nil` to keep the name.
        ///
        /// A new name resolves a clash between subpackages of one name.
        public var name: String?

        /// The namespace URI of the copy of the package, or `nil` to keep the namespace URI.
        ///
        /// The classifiers of the copy, and the composed keys of the trace, take this
        /// namespace URI.
        public var nsURI: String?

        /// The namespace prefix of the copy of the package, or `nil` to keep the prefix.
        ///
        /// Documents written with the composed metamodel qualify the classes of the copy with
        /// this prefix.
        public var nsPrefix: String?

        /// Creates new properties for a package.
        ///
        /// The composition checks the rename: a rename of a package that is not among the
        /// inputs, a second rename of the same package, or a package rename in a flattened
        /// composition is an error, as is a name or namespace URI that clashes.
        ///
        /// - Parameters:
        ///   - package: The namespace URI of the package, which identifies it among the inputs.
        ///   - name: The name of the copy, or `nil` (the default) to keep the name.
        ///   - nsURI: The namespace URI of the copy, or `nil` (the default) to keep it.
        ///   - nsPrefix: The namespace prefix of the copy, or `nil` (the default) to keep it.
        public init(package: String, name: String? = nil, nsURI: String? = nil, nsPrefix: String? = nil) {
            self.package = package
            self.name = name
            self.nsURI = nsURI
            self.nsPrefix = nsPrefix
        }
    }

    /// The names of the members of the JSON form.
    private enum CodingKeys: String, CodingKey {
        case classifiers
        case packages
    }

    /// The classifiers that are renamed.
    ///
    /// Each classifier may be named once; a rename of a classifier that no input defines is
    /// an error of the composition.
    public var classifiers: [Classifier]

    /// The packages that are renamed.
    ///
    /// Each package may be named once, and only the ``MetamodelCompositionMode/nest`` and
    /// ``MetamodelCompositionMode/multiRoot`` modes accept package renames.
    public var packages: [Package]

    /// Creates a rename map.
    ///
    /// The map with no renames, the default, keeps every name of the inputs.
    ///
    /// - Parameters:
    ///   - classifiers: The classifiers that are renamed (default: none).
    ///   - packages: The packages that are renamed (default: none).
    public init(classifiers: [Classifier] = [], packages: [Package] = []) {
        self.classifiers = classifiers
        self.packages = packages
    }

    /// Reads a rename map, in which either list may be absent.
    ///
    /// An absent list stands for no renames, so that a map that renames only classifiers
    /// need not mention packages, and the other way round.
    ///
    /// - Parameter decoder: The decoder to read from.
    /// - Throws: `DecodingError` if a list is present and is not well formed.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        classifiers = try container.decodeIfPresent([Classifier].self, forKey: .classifiers) ?? []
        packages = try container.decodeIfPresent([Package].self, forKey: .packages) ?? []
    }

    /// Whether the map renames nothing.
    ///
    /// A composition with an empty map keeps every name of the inputs.
    public var isEmpty: Bool { classifiers.isEmpty && packages.isEmpty }
}

// MARK: - Package annotations

/// What a flattened composition does with the annotations of the input packages.
///
/// A flattened composition has no copies of the input packages, so their annotations, such
/// as their documentation, become annotations of the composed package. Annotations of one
/// source are merged into one annotation, in input order. Two input packages that give the
/// same detail of the same source different values clash; the policy decides whether that
/// is an error. The ``MetamodelCompositionMode/nest`` and
/// ``MetamodelCompositionMode/multiRoot`` modes keep the annotations on the copied packages
/// and ignore the policy.
public enum PackageAnnotationPolicy: Sendable, Hashable {
    /// Merges the annotations of all input packages; a clash is an error.
    ///
    /// Details that agree are kept once; a detail to which two inputs give different values
    /// stops the composition with ``MetamodelCompositionError/packageAnnotationClashes(_:)``.
    case merge

    /// Merges the annotations of all input packages; the package of a namespace URI wins.
    ///
    /// In a clash in which the package takes part, its value is kept. A clash among other
    /// packages remains an error. The associated value is the namespace URI of an input
    /// package or of one of their nested packages.
    case prefer(String)

    /// Leaves the annotations of the input packages out of the composed package.
    ///
    /// The annotations of the classifiers and of their contents are kept; only those of the
    /// input packages themselves are dropped.
    case drop
}

// MARK: - Options

/// The options of a composition.
///
/// The options choose the shape of the composed metamodel, name the package that the
/// ``MetamodelCompositionMode/flatten`` and ``MetamodelCompositionMode/nest`` modes create,
/// resolve name clashes through a rename map, and decide the order of the classifiers and
/// the annotations of a flattened package.
public struct MetamodelCompositionOptions: Sendable, Equatable {
    /// The shape of the composed metamodel.
    ///
    /// It decides whether the inputs are flattened into one package, nested in one package or
    /// kept as several roots (see ``MetamodelCompositionMode``).
    public var mode: MetamodelCompositionMode

    /// The name of the new root package.
    ///
    /// The ``MetamodelCompositionMode/multiRoot`` mode creates no package and ignores the name.
    public var name: String

    /// The namespace URI of the new root package.
    ///
    /// The ``MetamodelCompositionMode/multiRoot`` mode creates no package and ignores the
    /// namespace URI.
    public var nsURI: String

    /// The namespace prefix of the new root package.
    ///
    /// Unless the options are created with a prefix of their own, it is the ``name`` of the
    /// package, as `swift-ecore compose` gives it. The
    /// ``MetamodelCompositionMode/multiRoot`` mode creates no package and ignores the prefix.
    public var nsPrefix: String

    /// The names that classifiers and packages take instead of their own.
    ///
    /// Nothing is renamed that the map does not name, so the map resolves name clashes
    /// explicitly.
    public var renames: CompositionRenames

    /// Whether each composed classifier records where it came from in an annotation.
    ///
    /// The annotation has the source ``CompositionOriginAnnotation/source`` and names the
    /// namespace URI of the package of origin and the original name of the classifier.
    public var addsOriginAnnotations: Bool

    /// The names of the classifiers that come first in a flattened package, in order.
    ///
    /// The names are those of the composed classifiers, after the rename map has been
    /// applied. The classifiers that the list does not name follow in their default order:
    /// in input order, and within an input in their original order. An empty list (the
    /// default) keeps the default order. Only the ``MetamodelCompositionMode/flatten`` mode
    /// accepts an order.
    public var classifierOrder: [String]

    /// What a flattened composition does with the annotations of the input packages.
    ///
    /// The ``MetamodelCompositionMode/nest`` and ``MetamodelCompositionMode/multiRoot``
    /// modes keep the annotations on the copied packages and ignore the policy.
    public var packageAnnotations: PackageAnnotationPolicy

    /// Creates options.
    ///
    /// Only the mode is required. The ``MetamodelCompositionMode/flatten`` mode needs a name
    /// and a namespace URI as well, and the ``MetamodelCompositionMode/nest`` mode a name;
    /// the composer checks them (see ``MetamodelCompositionError``).
    ///
    /// - Parameters:
    ///   - mode: The shape of the composed metamodel.
    ///   - name: The name of the new root package (default: empty).
    ///   - nsURI: The namespace URI of the new root package (default: empty).
    ///   - nsPrefix: The namespace prefix of the new root package, or `nil` (the default) for
    ///     its name.
    ///   - renames: The names that classifiers and packages take instead of their own
    ///     (default: none).
    ///   - addsOriginAnnotations: Whether each composed classifier records where it came
    ///     from in an annotation (default: `false`).
    ///   - classifierOrder: The names of the classifiers that come first in a flattened
    ///     package, in order (default: none, which keeps the default order).
    ///   - packageAnnotations: What a flattened composition does with the annotations of the
    ///     input packages (default: ``PackageAnnotationPolicy/merge``).
    public init(
        mode: MetamodelCompositionMode, name: String = "", nsURI: String = "", nsPrefix: String? = nil,
        renames: CompositionRenames = CompositionRenames(), addsOriginAnnotations: Bool = false,
        classifierOrder: [String] = [], packageAnnotations: PackageAnnotationPolicy = .merge
    ) {
        self.mode = mode
        self.name = name
        self.nsURI = nsURI
        self.nsPrefix = nsPrefix ?? name
        self.renames = renames
        self.addsOriginAnnotations = addsOriginAnnotations
        self.classifierOrder = classifierOrder
        self.packageAnnotations = packageAnnotations
    }
}

// MARK: - Result

/// A composed metamodel with the trace that leads to it.
///
/// The packages are new: no element of an input package is shared with them, so the inputs
/// remain usable as they were.
public struct MetamodelComposition: Sendable {
    /// The root packages of the composed metamodel.
    ///
    /// There is one package in the ``MetamodelCompositionMode/flatten`` and
    /// ``MetamodelCompositionMode/nest`` modes, and one package for each input in the
    /// ``MetamodelCompositionMode/multiRoot`` mode. Several packages are the roots of one
    /// document: serialise them together, for example with
    /// ``XMISerializer/serialize(_:relativeTo:)-([EPackage],_)``.
    public let packages: [EPackage]

    /// The classifier of the composed metamodel for each classifier of the inputs.
    ///
    /// ``ModelRetyper`` follows it to convert models between the inputs and the composed
    /// metamodel, and ``CompositionTrace/encoded()`` writes it for later use.
    public let trace: CompositionTrace

    /// The root package of the composed metamodel if there is only one.
    ///
    /// The ``MetamodelCompositionMode/flatten`` and ``MetamodelCompositionMode/nest`` modes
    /// always compose one package, which this gives directly. In the
    /// ``MetamodelCompositionMode/multiRoot`` mode it is `nil` unless a single package was
    /// composed.
    public var package: EPackage? {
        packages.count == 1 ? packages.first : nil
    }

    /// Creates a composition.
    ///
    /// ``MetamodelComposer`` creates the compositions that it returns; a composition is
    /// created directly mostly to pair packages with a trace that was read from a file.
    ///
    /// - Parameters:
    ///   - packages: The root packages of the composed metamodel.
    ///   - trace: The classifier of the composed metamodel for each classifier of the inputs.
    public init(packages: [EPackage], trace: CompositionTrace) {
        self.packages = packages
        self.trace = trace
    }
}

// MARK: - Origin annotations

/// The annotation that records where a composed classifier came from.
///
/// ``MetamodelComposer`` attaches the annotation to every composed classifier when
/// ``MetamodelCompositionOptions/addsOriginAnnotations`` is set. Its details name the
/// classifier of origin as a ``MetamodelElementKey`` does.
public enum CompositionOriginAnnotation {
    /// The source of the annotation.
    ///
    /// It names no document; it only tells the annotation apart from the annotations that
    /// the inputs carry.
    public static let source = "urn:swift-ecore:composition:origin"

    /// The detail keys of the annotation.
    ///
    /// The details are written in the order ``packageURI``, ``name``.
    public enum Key {
        /// The namespace URI of the package that the classifier came from.
        ///
        /// It is the ``MetamodelElementKey/packageURI`` of the classifier of origin.
        public static let packageURI = "nsURI"

        /// The name that the classifier had in that package.
        ///
        /// It is the ``MetamodelElementKey/name`` of the classifier of origin, before any
        /// rename.
        public static let name = "name"
    }

    /// Creates the annotation for a classifier of origin.
    ///
    /// ``MetamodelComposer`` attaches it to a composed classifier after the annotations that
    /// the classifier already carries.
    ///
    /// - Parameter origin: The key of the classifier of origin.
    /// - Returns: The annotation, with the details in the order namespace URI, name.
    public static func annotation(for origin: MetamodelElementKey) -> EAnnotation {
        EAnnotation(source: source, orderedDetails: [Key.packageURI: origin.packageURI, Key.name: origin.name])
    }

    /// Reads the origin that an element records.
    ///
    /// The element records an origin if it carries an annotation of ``source`` with both
    /// detail keys, as ``annotation(for:)`` creates it.
    ///
    /// - Parameter element: A classifier of a composed metamodel.
    /// - Returns: The key of the classifier of origin, or `nil` if the element carries no
    ///   complete origin annotation.
    public static func origin(of element: any EModelElement) -> MetamodelElementKey? {
        guard let packageURI = element.getEAnnotationDetail(source: source, key: Key.packageURI),
            let name = element.getEAnnotationDetail(source: source, key: Key.name)
        else { return nil }
        return MetamodelElementKey(packageURI: packageURI, name: name)
    }
}
