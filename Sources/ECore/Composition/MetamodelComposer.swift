//
// MetamodelComposer.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
internal import EMFBase

/// Composes several packages into one metamodel.
///
/// A metamodel family is often kept as small packages in separate documents: a package of
/// abstract concepts, a vocabulary package whose classes extend them, and further packages
/// that refer to both. Tools that expect a single package or a single document are given a
/// composed metamodel instead, which the composer generates from the packages of the family.
///
/// The composed metamodel consists of copies, with identifiers of their own. Every reference
/// between the input packages (supertypes, the types of features, operations and parameters,
/// exceptions, opposites, keys, generic type arguments and bounds, and annotation references)
/// refers to the copies, including references that the inputs hold as references to each
/// other's documents. A reference to a package that is not among the inputs, such as a data
/// type of Ecore or a class of another metamodel, stays as it is. A classifier keeps its
/// features, operations, type parameters and annotations, in their order, and its name unless
/// the rename map gives another. The mode decides what happens to the packages around the
/// classifiers: flattening replaces the input packages, their names, namespace URIs, prefixes
/// and nesting, by the one package of the options; nesting and several roots keep them,
/// renamed only as the rename map says.
///
/// ```swift
/// let options = MetamodelCompositionOptions(mode: .flatten, name: "picture", nsURI: "http://example.org/picture")
/// let composition = try MetamodelComposer.compose([base, shapes, drawing], options: options)
/// let text = XMISerializer().serialize(composition.packages)
/// ```
///
/// Composing the same packages with the same options always produces a metamodel that
/// serialises to the same text, and the same trace.
public enum MetamodelComposer {
    /// Composes packages into one metamodel.
    ///
    /// The packages are root packages that were loaded into one resource set, or built in
    /// code, so that the references between them name each other's classifiers. Give every
    /// root package of a document that the others refer to by position.
    ///
    /// In the ``MetamodelCompositionMode/flatten`` mode, the annotations of the input
    /// packages and of their nested packages become annotations of the composed package, in
    /// input order, as ``MetamodelCompositionOptions/packageAnnotations`` decides, and the
    /// classifiers follow ``MetamodelCompositionOptions/classifierOrder``.
    ///
    /// - Parameters:
    ///   - packages: The root packages to compose, in the order in which their classifiers
    ///     or copies appear in the composed metamodel.
    ///   - options: The mode, the properties of the composed package, the rename map and
    ///     whether origin annotations are added.
    /// - Returns: The composed root packages and the trace from the classifiers of the
    ///   inputs to the composed classifiers.
    /// - Throws: ``MetamodelCompositionError`` if no package is given, the options are
    ///   incomplete, the rename map or the classifier order cannot be applied, classifiers of
    ///   the inputs cannot be told apart, names or namespace URIs clash in the composed
    ///   metamodel, or package annotations clash. Every error but the last is found before
    ///   anything is copied; all clashes of one error are reported together (see
    ///   ``MetamodelCompositionError``).
    public static func compose(
        _ packages: [EPackage], options: MetamodelCompositionOptions
    ) throws -> MetamodelComposition {
        guard !packages.isEmpty else { throw MetamodelCompositionError.noPackages }
        if options.mode != .multiRoot, options.name.isEmpty {
            throw MetamodelCompositionError.missingPackageName(options.mode)
        }
        if options.mode == .flatten, options.nsURI.isEmpty {
            throw MetamodelCompositionError.missingNamespaceURI(options.mode)
        }
        if options.mode != .flatten, !options.classifierOrder.isEmpty {
            throw MetamodelCompositionError.classifierOrderWithoutFlattening(options.mode)
        }
        let plan = try CompositionPlan(packages: packages, options: options)
        let copy = EcoreCopier.copy(packages.map { .package($0) })
        let copies = copy.elements.compactMap { element -> EPackage? in
            if case .package(let package) = element { return package }
            return nil
        }
        var resolver = RetainedReferenceResolver(sources: packages, copies: copies, identifiers: copy.identifiers)
        let resolved = resolver.resolve(sources: packages, copies: copies)
        let arrangement = CompositionArrangement(plan: plan, identifiers: copy.identifiers, options: options)
        var roots = MetamodelLinker.relinked(try arrangement.roots(from: resolved), externalClassifiers: [:])
        if let origin = resolver.origin {
            for index in roots.indices { roots[index].origin = origin }
        }
        return MetamodelComposition(packages: roots, trace: plan.trace)
    }
}

// MARK: - Plan

/// What a composition does with each classifier and package of the inputs.
private struct CompositionPlan {
    /// A classifier of the inputs with the key that it has and the key that it takes.
    struct Classifier {
        /// The identifier of the classifier in its input package.
        let id: EUUID

        /// The key of the classifier in the inputs.
        let source: MetamodelElementKey

        /// The key of the classifier in the composed metamodel.
        let composed: MetamodelElementKey
    }

    /// The classifiers of the inputs, in composition order.
    private(set) var classifiers: [Classifier] = []

    /// The rename of each renamed package of the inputs, by the identifier of the package.
    private(set) var packageRenames: [EUUID: CompositionRenames.Package] = [:]

    /// The name clashes among packages found so far.
    private var packageClashes: [CompositionClash] = []

    /// The namespace URI of every package of the composed metamodel that has one, with the
    /// package that it names, in the order of the composed packages.
    private var namespaces: [(uri: String, origin: MetamodelElementKey)] = []

    /// The new name of each renamed classifier, by its key in the inputs.
    private let classifierNames: [MetamodelElementKey: String]

    /// The rename of each renamed package, by its namespace URI in the inputs.
    private let renamesByURI: [String: CompositionRenames.Package]

    /// The keys of the classifier renames that named a classifier of the inputs.
    private var usedClassifierRenames: Set<MetamodelElementKey> = []

    /// The namespace URIs of the package renames that named a package of the inputs.
    private var usedPackageRenames: Set<String> = []

    /// The options of the composition.
    private let options: MetamodelCompositionOptions

    /// The trace from the classifiers of the inputs to the composed classifiers.
    var trace: CompositionTrace {
        CompositionTrace(
            mode: options.mode,
            entries: classifiers.map { CompositionTrace.Entry(source: $0.source, composed: $0.composed) })
    }

    /// Plans a composition and checks that it can be carried out.
    ///
    /// - Parameters:
    ///   - packages: The root packages to compose.
    ///   - options: The options of the composition.
    /// - Throws: ``MetamodelCompositionError`` if the rename map cannot be applied,
    ///   classifiers of the inputs cannot be told apart, or names clash.
    init(packages: [EPackage], options: MetamodelCompositionOptions) throws {
        self.options = options
        var duplicates: [MetamodelElementKey] = []
        var names: [MetamodelElementKey: String] = [:]
        for rename in options.renames.classifiers {
            if names[rename.key] == nil {
                names[rename.key] = rename.newName
            } else if !duplicates.contains(rename.key) {
                duplicates.append(rename.key)
            }
        }
        var renames: [String: CompositionRenames.Package] = [:]
        for rename in options.renames.packages {
            let key = MetamodelElementKey(packageURI: rename.package, name: "")
            if renames[rename.package] == nil {
                renames[rename.package] = rename
            } else if !duplicates.contains(key) {
                duplicates.append(key)
            }
        }
        classifierNames = names
        renamesByURI = renames
        guard duplicates.isEmpty else { throw MetamodelCompositionError.duplicateRenames(duplicates) }
        if options.mode == .flatten, !options.renames.packages.isEmpty {
            throw MetamodelCompositionError.packageRenamesWhenFlattening(options.renames.packages.map(\.package))
        }

        switch options.mode {
        case .nest:
            if !options.nsURI.isEmpty {
                namespaces.append((options.nsURI, MetamodelElementKey(packageURI: options.nsURI, name: options.name)))
            }
            noteClashes(among: packages, in: Self.label(uri: options.nsURI, name: options.name))
        case .multiRoot:
            noteClashes(among: packages, in: CompositionClash.wholeMetamodel)
        case .flatten:
            break
        }
        let inherited = options.mode == .multiRoot ? "" : options.nsURI
        for package in packages { visit(package, sourceURI: "", composedURI: inherited) }

        let ambiguous = Self.groups(of: classifiers, by: \.source).filter { $0.members.count > 1 }.map(\.key)
        guard ambiguous.isEmpty else { throw MetamodelCompositionError.ambiguousSources(ambiguous) }
        let unknown = options.renames.classifiers.map(\.key).filter { !usedClassifierRenames.contains($0) }
        guard unknown.isEmpty else { throw MetamodelCompositionError.unknownRenameSources(unknown) }
        let unknownPackages = options.renames.packages.map(\.package).filter { !usedPackageRenames.contains($0) }
        guard unknownPackages.isEmpty else { throw MetamodelCompositionError.unknownPackageRenames(unknownPackages) }
        let clashes = Self.groups(of: classifiers, by: \.composed).filter { $0.members.count > 1 }.map { group in
            CompositionClash(
                kind: .classifier, name: group.key.name, container: group.key.packageURI,
                origins: group.members.map(\.source))
        }
        let namespaceClashes = Self.groups(of: namespaces, by: \.uri).filter { $0.members.count > 1 }.map { group in
            CompositionClash(
                kind: .namespaceURI, name: group.key, container: CompositionClash.wholeMetamodel,
                origins: group.members.map(\.origin))
        }
        guard clashes.isEmpty, packageClashes.isEmpty, namespaceClashes.isEmpty else {
            throw MetamodelCompositionError.nameClashes(clashes + packageClashes + namespaceClashes)
        }
        if options.mode == .flatten {
            try Self.check(order: options.classifierOrder, against: Set(classifiers.map(\.composed.name)))
            if case .prefer(let preferred) = options.packageAnnotations,
                !packages.flatMap(\.allPackages).contains(where: { PackageAnnotationMerge.label(of: $0) == preferred })
            {
                throw MetamodelCompositionError.unknownAnnotationPackage(preferred)
            }
        }
    }

    /// Checks that a classifier order names each composed classifier at most once.
    ///
    /// - Parameters:
    ///   - order: The names of the classifiers that come first, in order.
    ///   - names: The names of the composed classifiers.
    /// - Throws: ``MetamodelCompositionError`` if the order names a classifier twice or names
    ///   one that the composed package does not hold.
    private static func check(order: [String], against names: Set<String>) throws {
        let duplicates = groups(of: order, by: { $0 }).filter { $0.members.count > 1 }.map(\.key)
        guard duplicates.isEmpty else { throw MetamodelCompositionError.duplicateClassifierOrderNames(duplicates) }
        let unknown = order.filter { !names.contains($0) }
        guard unknown.isEmpty else { throw MetamodelCompositionError.unknownClassifierOrderNames(unknown) }
    }

    /// Records the classifiers of a package and of its nested packages.
    ///
    /// - Parameters:
    ///   - package: A package of the inputs.
    ///   - inheritedSource: The namespace URI that the package lends its classifiers in the
    ///     inputs if it has none of its own.
    ///   - inheritedComposed: The namespace URI that the copy of the package lends its
    ///     classifiers if it has none of its own.
    private mutating func visit(_ package: EPackage, sourceURI inheritedSource: String, composedURI inheritedComposed: String) {
        let sourceURI = package.nsURI.isEmpty ? inheritedSource : package.nsURI
        var composedURI = inheritedComposed
        if options.mode != .flatten {
            let rename = package.nsURI.isEmpty ? nil : renamesByURI[package.nsURI]
            if let rename {
                usedPackageRenames.insert(package.nsURI)
                packageRenames[package.id] = rename
            }
            let own = rename?.nsURI ?? package.nsURI
            if !own.isEmpty {
                composedURI = own
                namespaces.append((own, MetamodelElementKey(packageURI: package.nsURI, name: package.name)))
            }
            noteClashes(among: package.eSubpackages, in: Self.label(uri: composedURI, name: rename?.name ?? package.name))
        }
        for classifier in package.eClassifiers {
            let source = MetamodelElementKey(packageURI: sourceURI, name: classifier.name)
            let newName = classifierNames[source]
            if newName != nil { usedClassifierRenames.insert(source) }
            classifiers.append(
                Classifier(
                    id: classifier.id, source: source,
                    composed: MetamodelElementKey(packageURI: composedURI, name: newName ?? classifier.name)))
        }
        for subpackage in package.eSubpackages {
            visit(subpackage, sourceURI: sourceURI, composedURI: composedURI)
        }
    }

    /// Records the packages that would share a name in one enclosing package.
    ///
    /// - Parameters:
    ///   - packages: The packages whose copies become siblings.
    ///   - container: The namespace URI or the name of the package that holds the copies.
    private mutating func noteClashes(among packages: [EPackage], in container: String) {
        func composedName(_ package: EPackage) -> String {
            (package.nsURI.isEmpty ? nil : renamesByURI[package.nsURI]?.name) ?? package.name
        }
        for group in Self.groups(of: packages, by: composedName) where group.members.count > 1 {
            packageClashes.append(
                CompositionClash(
                    kind: .package, name: group.key, container: container,
                    origins: group.members.map { MetamodelElementKey(packageURI: $0.nsURI, name: $0.name) }))
        }
    }

    /// Names a package by its namespace URI, or by its name if it has no namespace URI.
    ///
    /// - Parameters:
    ///   - uri: The namespace URI of the package.
    ///   - name: The name of the package.
    /// - Returns: The namespace URI if it is not empty, else the name.
    private static func label(uri: String, name: String) -> String {
        uri.isEmpty ? name : uri
    }

    /// Groups elements by a key, keeping the order in which the keys first appear.
    ///
    /// - Parameters:
    ///   - elements: The elements to group.
    ///   - key: Gives the key of an element.
    /// - Returns: The keys in order of first appearance, each with its elements in order.
    private static func groups<Element, Key: Hashable>(
        of elements: [Element], by key: (Element) -> Key
    ) -> [(key: Key, members: [Element])] {
        var positions: [Key: Int] = [:]
        var result: [(key: Key, members: [Element])] = []
        for element in elements {
            let elementKey = key(element)
            if let position = positions[elementKey] {
                result[position].members.append(element)
            } else {
                positions[elementKey] = result.count
                result.append((elementKey, [element]))
            }
        }
        return result
    }
}

// MARK: - Arrangement

/// Arranges the copies of the input packages as the composed metamodel.
private struct CompositionArrangement {
    /// The options of the composition.
    private let options: MetamodelCompositionOptions

    /// The name of each copied classifier in the composed metamodel, by its identifier.
    private var names: [EUUID: String] = [:]

    /// The key that each copied classifier had in the inputs, by its identifier.
    private var origins: [EUUID: MetamodelElementKey] = [:]

    /// The rename of each renamed package copy, by its identifier.
    private var packageRenames: [EUUID: CompositionRenames.Package] = [:]

    /// Creates an arrangement from a plan.
    ///
    /// - Parameters:
    ///   - plan: What the composition does with each classifier and package of the inputs.
    ///   - identifiers: The identifier of the copy of each element of the inputs.
    ///   - options: The options of the composition.
    init(plan: CompositionPlan, identifiers: [EUUID: EUUID], options: MetamodelCompositionOptions) {
        self.options = options
        for classifier in plan.classifiers {
            guard let identifier = identifiers[classifier.id] else { continue }
            names[identifier] = classifier.composed.name
            origins[identifier] = classifier.source
        }
        for (identifier, rename) in plan.packageRenames {
            if let copy = identifiers[identifier] { packageRenames[copy] = rename }
        }
    }

    /// Builds the root packages of the composed metamodel.
    ///
    /// - Parameter copies: The copies of the input packages, in input order.
    /// - Returns: The root packages in the shape that the mode asks for.
    /// - Throws: ``MetamodelCompositionError/packageAnnotationClashes(_:)`` if the
    ///   annotations of the packages of a flattened composition clash.
    func roots(from copies: [EPackage]) throws -> [EPackage] {
        switch options.mode {
        case .flatten:
            let packages = copies.flatMap(\.allPackages)
            return [
                EPackage(
                    name: options.name, nsURI: options.nsURI, nsPrefix: options.nsPrefix,
                    eClassifiers: ordered(packages.flatMap(\.eClassifiers).map(composed)),
                    eAnnotations: try PackageAnnotationMerge.merged(packages, policy: options.packageAnnotations))
            ]
        case .nest:
            return [
                EPackage(
                    name: options.name, nsURI: options.nsURI, nsPrefix: options.nsPrefix,
                    eSubpackages: copies.map(composed))
            ]
        case .multiRoot:
            return copies.map(composed)
        }
    }

    /// Puts the classifiers of a flattened package in the order that the options ask for.
    ///
    /// - Parameter classifiers: The composed classifiers in their default order, each with
    ///   a name of its own.
    /// - Returns: The classifiers that the classifier order names, in that order, followed
    ///   by the others in their default order.
    private func ordered(_ classifiers: [any EClassifier]) -> [any EClassifier] {
        guard !options.classifierOrder.isEmpty else { return classifiers }
        let listed = Set(options.classifierOrder)
        let byName = Dictionary(classifiers.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        return options.classifierOrder.compactMap { byName[$0] } + classifiers.filter { !listed.contains($0.name) }
    }

    /// Gives a package copy, its classifiers and its nested packages their composed properties.
    ///
    /// - Parameter package: A copy of an input package.
    /// - Returns: The package as it appears in the composed metamodel.
    private func composed(_ package: EPackage) -> EPackage {
        var result = package
        if let rename = packageRenames[package.id] {
            if let name = rename.name { result.name = name }
            if let nsURI = rename.nsURI { result.nsURI = nsURI }
            if let nsPrefix = rename.nsPrefix { result.nsPrefix = nsPrefix }
        }
        result.eClassifiers = package.eClassifiers.map(composed)
        result.eSubpackages = package.eSubpackages.map(composed)
        return result
    }

    /// Gives a classifier copy its composed name and, if asked for, its origin annotation.
    ///
    /// - Parameter classifier: A copy of a classifier of the inputs.
    /// - Returns: The classifier as it appears in the composed metamodel.
    private func composed(_ classifier: any EClassifier) -> any EClassifier {
        let name = names[classifier.id] ?? classifier.name
        let origin = options.addsOriginAnnotations
            ? origins[classifier.id].map { [CompositionOriginAnnotation.annotation(for: $0)] } ?? [] : []
        switch classifier {
        case var value as EClass:
            value.name = name
            value.eAnnotations += origin
            return value
        case var value as EEnum:
            value.name = name
            value.eAnnotations += origin
            return value
        case var value as EDataType:
            value.name = name
            value.eAnnotations += origin
            return value
        default:
            return classifier
        }
    }
}

// MARK: - Retained references

/// Rewrites the references that loaded packages hold as references to each other's documents.
///
/// A loaded package keeps a reference into another document as a proxy when the document was
/// still being loaded (documents that refer to each other in a cycle) and always for
/// opposites and keys (see ``EPackageOrigin``). Where such a proxy names an element of an
/// input package, the copy refers to the copy of that element instead. The proxies that name
/// nothing among the inputs are collected for the origin of the composed packages, keyed by
/// the copies that hold them, together with the classifiers of other documents that the
/// inputs refer to.
private struct RetainedReferenceResolver {
    /// The input root packages of each document, by the canonical URI of the document.
    private var documents: [String: [EPackage]] = [:]

    /// The elements of each document that carry an explicit XML identifier, by that identifier.
    private var xmlIdentifiers: [String: [String: EUUID]] = [:]

    /// The elements of the inputs.
    private let index: MetamodelIndex

    /// The identifier of the copy of each element of the inputs.
    private let identifiers: [EUUID: EUUID]

    /// The copied classifiers, by identifier.
    private var classifiers: [EUUID: any EClassifier] = [:]

    /// The origin of the input package whose copy is being rewritten.
    private var current: EPackageOrigin?

    /// The URI of the document that the first loaded input came from.
    private var documentURI: String?

    /// The classifiers of documents that are not among the inputs, by classifier identifier.
    private var externalReferences: [EUUID: ResourceProxy] = [:]

    /// The types that no input defines, by the identifier of the copy of the typed element.
    private var unresolvedTypes: [EUUID: ResourceProxy] = [:]

    /// The opposites that no input defines, by the identifier of the copy of the reference.
    private var externalOpposites: [EUUID: ResourceProxy] = [:]

    /// The other references that no input defines, by the identifier of the copy that holds them.
    private var unresolvedReferences: [EUUID: [EcoreFeatureName: [ResourceProxy]]] = [:]

    /// The written positions of the supertypes that no input defines, by the identifier of the
    /// copy of the class.
    private var unresolvedSuperTypePositions: [EUUID: [Int]] = [:]

    /// The origin of the composed packages, or `nil` if no input was loaded from a document.
    var origin: EPackageOrigin? {
        guard let documentURI else { return nil }
        if externalReferences.isEmpty && unresolvedTypes.isEmpty && externalOpposites.isEmpty
            && unresolvedReferences.isEmpty
        {
            return nil
        }
        var origin = EPackageOrigin(
            documentURI: documentURI, externalReferences: externalReferences, unresolvedTypes: unresolvedTypes,
            externalOpposites: externalOpposites, unresolvedReferences: unresolvedReferences)
        origin.unresolvedSuperTypePositions = unresolvedSuperTypePositions
        return origin
    }

    /// Creates a resolver for the copies of some input packages.
    ///
    /// - Parameters:
    ///   - sources: The input root packages.
    ///   - copies: The copies of the input packages, in the same order.
    ///   - identifiers: The identifier of the copy of each element of the inputs.
    init(sources: [EPackage], copies: [EPackage], identifiers: [EUUID: EUUID]) {
        self.identifiers = identifiers
        index = MetamodelIndex(roots: sources)
        for source in sources {
            guard let origin = source.origin else { continue }
            let uri = URIReference.canonicalise(origin.documentURI)
            if documentURI == nil { documentURI = origin.documentURI }
            if documents[uri] == nil {
                xmlIdentifiers[uri] = Dictionary(
                    origin.documentMetadata.xmlIdentifiers.map { ($0.value, $0.key) },
                    uniquingKeysWith: { first, _ in first })
            }
            documents[uri, default: []].append(source)
            for (identifier, proxy) in origin.externalReferences
            where identifiers[identifier] == nil && externalReferences[identifier] == nil {
                externalReferences[identifier] = proxy
            }
        }
        for source in sources where !source.nsURI.isEmpty {
            let namespace = URIReference.canonicalise(source.nsURI)
            if documents[namespace] == nil { namespaces[namespace] = source }
        }
        for package in copies.flatMap(\.allPackages) {
            for classifier in package.eClassifiers { classifiers[classifier.id] = classifier }
        }
    }

    /// The input root packages by namespace URI, for the URIs that name no input document.
    ///
    /// A reference by namespace URI, such as `http://example.org/base#//Named`, that the
    /// document of an input could not resolve when it was loaded names an element of the input
    /// package of that namespace URI.
    private var namespaces: [String: EPackage] = [:]

    /// Rewrites the retained references of the copies.
    ///
    /// - Parameters:
    ///   - sources: The input root packages.
    ///   - copies: The copies of the input packages, in the same order.
    /// - Returns: The copies, referring to each other wherever their sources do.
    mutating func resolve(sources: [EPackage], copies: [EPackage]) -> [EPackage] {
        var result: [EPackage] = []
        for (source, copy) in zip(sources, copies) {
            current = source.origin
            result.append(package(source, copy))
        }
        current = nil
        return result
    }

    // MARK: Targets

    /// The element of the inputs that a proxy names, if it names one.
    ///
    /// The proxy names the document of an input, or the namespace URI of an input package
    /// that is the URI of no input document.
    ///
    /// - Parameter proxy: A reference into a document.
    /// - Returns: The element, or `nil` if neither the document nor the namespace is among the
    ///   inputs or the fragment names none of their elements.
    private func target(of proxy: ResourceProxy) -> EcoreElement? {
        let uri = URIReference.canonicalise(proxy.uri)
        guard let roots = documents[uri] else {
            return namespaces[uri].flatMap { EcoreFragment.resolve(proxy.fragment, in: [$0]) }
        }
        if let element = EcoreFragment.resolve(proxy.fragment, in: roots) { return element }
        let separator = String(CrossReferenceSyntax.fragmentSeparator)
        let name = proxy.fragment.hasPrefix(separator) ? String(proxy.fragment.dropFirst()) : proxy.fragment
        return xmlIdentifiers[uri]?[name].flatMap { index.element($0) }
    }

    /// The copy of a classifier of the inputs.
    ///
    /// - Parameter element: An element of the inputs.
    /// - Returns: The copied classifier, or `nil` if the element is not a classifier.
    private func copiedClassifier(of element: EcoreElement) -> (any EClassifier)? {
        identifiers[element.id].flatMap { classifiers[$0] }
    }

    /// The copy of a classifier if it is a classifier of the inputs, else the classifier itself.
    ///
    /// - Parameter classifier: A classifier that a copy refers to.
    /// - Returns: The classifier that the copy refers to in the composed metamodel.
    private func remapped(_ classifier: any EClassifier) -> any EClassifier {
        identifiers[classifier.id].flatMap { classifiers[$0] } ?? classifier
    }

    /// The elements of the inputs that the retained proxies of a reference name.
    ///
    /// The proxies that name no element of the inputs are recorded for the copy.
    ///
    /// - Parameters:
    ///   - source: The identifier of the element of the inputs that holds the reference.
    ///   - feature: The reference.
    ///   - copy: The identifier of the copy of that element.
    /// - Returns: The named elements of the inputs, in the order of the proxies, each with the
    ///   position of its proxy among the proxies of the feature.
    private mutating func retainedTargets(
        of source: EUUID, _ feature: EcoreFeatureName, recordingUnder copy: EUUID
    ) -> [(position: Int, element: EcoreElement)] {
        guard let proxies = current?.unresolvedReferences[source]?[feature] else { return [] }
        var found: [(position: Int, element: EcoreElement)] = []
        var remaining: [ResourceProxy] = []
        for (position, proxy) in proxies.enumerated() {
            if let element = target(of: proxy), identifiers[element.id] != nil {
                found.append((position, element))
            } else {
                remaining.append(proxy)
            }
        }
        if !remaining.isEmpty { unresolvedReferences[copy, default: [:]][feature] = remaining }
        return found
    }

    /// The type of a copied typed element.
    ///
    /// - Parameters:
    ///   - source: The identifier of the typed element of the inputs.
    ///   - type: The type that the copy holds.
    ///   - copy: The identifier of the copy.
    /// - Returns: The copy of the classifier that a retained proxy of the element names, else
    ///   the type with a classifier of the inputs replaced by its copy.
    private mutating func composedType(
        of source: EUUID, _ type: (any EClassifier)?, recordingUnder copy: EUUID
    ) -> (any EClassifier)? {
        guard let proxy = current?.unresolvedTypes[source] else { return type.map(remapped) }
        if let element = target(of: proxy), let classifier = copiedClassifier(of: element) { return classifier }
        unresolvedTypes[copy] = proxy
        return type
    }

    // MARK: Elements

    /// Rewrites the retained references of a package copy and of its contents.
    ///
    /// - Parameters:
    ///   - source: The package of the inputs.
    ///   - copy: The copy of the package.
    /// - Returns: The copy, referring to the copies of the elements of the inputs.
    private mutating func package(_ source: EPackage, _ copy: EPackage) -> EPackage {
        var result = copy
        result.eAnnotations = annotations(source.eAnnotations, copy.eAnnotations)
        result.eClassifiers = zip(source.eClassifiers, copy.eClassifiers).map { classifier($0, $1) }
        result.eSubpackages = zip(source.eSubpackages, copy.eSubpackages).map { package($0, $1) }
        return result
    }

    /// Rewrites the retained references of a classifier copy and of its contents.
    ///
    /// - Parameters:
    ///   - source: The classifier of the inputs.
    ///   - copy: The copy of the classifier.
    /// - Returns: The copy, referring to the copies of the elements of the inputs.
    private mutating func classifier(_ source: any EClassifier, _ copy: any EClassifier) -> any EClassifier {
        switch (source, copy) {
        case (let source as EClass, var result as EClass):
            result.eAnnotations = annotations(source.eAnnotations, result.eAnnotations)
            let positions = current?.unresolvedSuperTypePositions[source.id] ?? []
            let retained = retainedTargets(of: source.id, .eSuperTypes, recordingUnder: result.id)
            let found = Set(retained.map(\.position))
            let remaining = positions.enumerated().filter { !found.contains($0.offset) }.map(\.element)
            if !remaining.isEmpty { unresolvedSuperTypePositions[result.id] = remaining }
            let superTypes = Self.merged(
                result.eSuperTypes.map { remapped($0) as? EClass ?? $0 },
                retained: retained.map { (index: $0.position, eClass: copiedClassifier(of: $0.element) as? EClass) },
                unresolvedPositions: positions)
            result.eTypeParameters = typeParameters(source.eTypeParameters, result.eTypeParameters)
            result.eGenericSuperTypes = zip(source.eGenericSuperTypes, result.eGenericSuperTypes).map { generic($0, $1) }
            result.eSuperTypes = Self.ordered(superTypes, following: result.eGenericSuperTypes)
            result.eStructuralFeatures = zip(source.eStructuralFeatures, result.eStructuralFeatures).map {
                feature($0, $1)
            }
            result.eOperations = zip(source.eOperations, result.eOperations).map { operation($0, $1) }
            return result
        case (let source as EEnum, var result as EEnum):
            result.eAnnotations = annotations(source.eAnnotations, result.eAnnotations)
            result.eTypeParameters = typeParameters(source.eTypeParameters, result.eTypeParameters)
            result.literals = zip(source.literals, result.literals).map { original, literal in
                var literal = literal
                literal.eAnnotations = annotations(original.eAnnotations, literal.eAnnotations)
                return literal
            }
            return result
        case (let source as EDataType, var result as EDataType):
            result.eAnnotations = annotations(source.eAnnotations, result.eAnnotations)
            result.eTypeParameters = typeParameters(source.eTypeParameters, result.eTypeParameters)
            return result
        default:
            return copy
        }
    }

    /// The supertypes of a class, with the retained ones at the positions at which they were written.
    ///
    /// The document of a class records the position of each supertype that it could not
    /// resolve (see ``EPackageOrigin/unresolvedSuperTypePositions``); the resolved supertypes
    /// fill the other positions in their order. A retained supertype whose position is not
    /// recorded follows the others.
    ///
    /// - Parameters:
    ///   - resolved: The supertypes that the class lists, in order.
    ///   - retained: The supertypes that its document could not resolve and that the composition
    ///     resolves, each with the index of its proxy among the unresolved supertypes.
    ///   - unresolvedPositions: The written position of each unresolved supertype, by the index
    ///     of its proxy.
    /// - Returns: The supertypes in the order in which the document wrote them.
    private static func merged(
        _ resolved: [EClass], retained: [(index: Int, eClass: EClass?)], unresolvedPositions: [Int]
    ) -> [EClass] {
        let taken = Set(unresolvedPositions)
        var placed: [(position: Int, eClass: EClass)] = []
        var position = 0
        for eClass in resolved {
            while taken.contains(position) { position += 1 }
            placed.append((position, eClass))
            position += 1
        }
        let end = max(position, (unresolvedPositions.max() ?? -1) + 1)
        for (offset, entry) in retained.enumerated() {
            guard let eClass = entry.eClass else { continue }
            let written = entry.index < unresolvedPositions.count ? unresolvedPositions[entry.index] : end + offset
            placed.append((written, eClass))
        }
        return placed.sorted { $0.position < $1.position }.map(\.eClass)
    }

    /// Puts the supertypes of a class in the order of its generic supertypes.
    ///
    /// A class with generic supertypes names every supertype in order there, including one
    /// that its document could not resolve when it was loaded, whereas the plain supertypes
    /// of a loaded class list such a supertype after the others. Each supertype takes the
    /// position of the first generic supertype of the same classifier; supertypes that no
    /// generic supertype names follow, in their order.
    ///
    /// - Parameters:
    ///   - superTypes: The supertypes of the copy, referring to the copies of the inputs.
    ///   - generics: The generic supertypes of the copy, in their order.
    /// - Returns: The supertypes in the order of the generic supertypes, or unchanged if the
    ///   class has none.
    private static func ordered(_ superTypes: [EClass], following generics: [EGenericType]) -> [EClass] {
        guard !generics.isEmpty else { return superTypes }
        var positions: [EUUID: Int] = [:]
        for (position, generic) in generics.enumerated() {
            if let identifier = generic.eClassifier?.id, positions[identifier] == nil { positions[identifier] = position }
        }
        func rank(_ entry: (offset: Int, element: EClass)) -> (Int, Int) {
            (positions[entry.element.id] ?? generics.count, entry.offset)
        }
        return superTypes.enumerated().sorted { rank($0) < rank($1) }.map(\.element)
    }

    /// Rewrites the retained references of a structural feature copy.
    ///
    /// - Parameters:
    ///   - source: The structural feature of the inputs.
    ///   - copy: The copy of the feature.
    /// - Returns: The copy, referring to the copies of the elements of the inputs.
    private mutating func feature(
        _ source: any EStructuralFeature, _ copy: any EStructuralFeature
    ) -> any EStructuralFeature {
        switch (source, copy) {
        case (let source as EAttribute, var result as EAttribute):
            result.eAnnotations = annotations(source.eAnnotations, result.eAnnotations)
            result.eType = composedType(of: source.id, result.eType, recordingUnder: result.id) ?? result.eType
            result.eGenericType = generic(source.eGenericType, result.eGenericType)
            return result
        case (let source as EReference, var result as EReference):
            result.eAnnotations = annotations(source.eAnnotations, result.eAnnotations)
            result.eType = composedType(of: source.id, result.eType, recordingUnder: result.id) ?? result.eType
            result.eGenericType = generic(source.eGenericType, result.eGenericType)
            if let proxy = current?.externalOpposites[source.id] {
                if case .reference(let opposite)? = target(of: proxy), let identifier = identifiers[opposite.id] {
                    result.opposite = identifier
                    result.container = opposite.containment
                } else {
                    externalOpposites[result.id] = proxy
                }
            }
            _ = retainedTargets(of: source.id, .eOpposite, recordingUnder: result.id)
            result.eKeys += retainedTargets(of: source.id, .eKeys, recordingUnder: result.id).map(\.element)
                .compactMap { identifiers[$0.id] }
            return result
        default:
            return copy
        }
    }

    /// Rewrites the retained references of an operation copy and of its parameters.
    ///
    /// - Parameters:
    ///   - source: The operation of the inputs.
    ///   - copy: The copy of the operation.
    /// - Returns: The copy, referring to the copies of the elements of the inputs.
    private mutating func operation(_ source: EOperation, _ copy: EOperation) -> EOperation {
        var result = copy
        result.eAnnotations = annotations(source.eAnnotations, copy.eAnnotations)
        result.eType = composedType(of: source.id, copy.eType, recordingUnder: copy.id)
        result.eGenericType = generic(source.eGenericType, copy.eGenericType)
        result.eTypeParameters = typeParameters(source.eTypeParameters, copy.eTypeParameters)
        result.eParameters = zip(source.eParameters, copy.eParameters).map { original, parameter in
            var parameter = parameter
            parameter.eAnnotations = annotations(original.eAnnotations, parameter.eAnnotations)
            parameter.eType = composedType(of: original.id, parameter.eType, recordingUnder: parameter.id)
            parameter.eGenericType = generic(original.eGenericType, parameter.eGenericType)
            return parameter
        }
        let retained = retainedTargets(of: source.id, .eExceptions, recordingUnder: copy.id).map(\.element)
        result.eExceptions = copy.eExceptions.map { remapped($0) } + retained.compactMap { copiedClassifier(of: $0) }
        result.eGenericExceptions = zip(source.eGenericExceptions, copy.eGenericExceptions).map { generic($0, $1) }
        return result
    }

    /// Rewrites the retained references of type parameter copies.
    ///
    /// - Parameters:
    ///   - sources: The type parameters of the inputs.
    ///   - copies: The copies of the type parameters, in the same order.
    /// - Returns: The copies, whose bounds refer to the copies of the elements of the inputs.
    private mutating func typeParameters(_ sources: [ETypeParameter], _ copies: [ETypeParameter]) -> [ETypeParameter] {
        zip(sources, copies).map { source, copy in
            var result = copy
            result.eAnnotations = annotations(source.eAnnotations, copy.eAnnotations)
            result.eBounds = zip(source.eBounds, copy.eBounds).map { generic($0, $1) }
            return result
        }
    }

    /// Rewrites the retained references of a generic type copy, if there is one.
    ///
    /// - Parameters:
    ///   - source: The generic type of the inputs, if any.
    ///   - copy: The copy of the generic type, if any.
    /// - Returns: The rewritten copy, or `copy` if either is `nil`.
    private mutating func generic(_ source: EGenericType?, _ copy: EGenericType?) -> EGenericType? {
        guard let source, let copy else { return copy }
        return generic(source, copy)
    }

    /// Rewrites the retained references of a generic type copy and of its arguments and bounds.
    ///
    /// - Parameters:
    ///   - source: The generic type of the inputs.
    ///   - copy: The copy of the generic type.
    /// - Returns: The copy, referring to the copies of the elements of the inputs.
    private mutating func generic(_ source: EGenericType, _ copy: EGenericType) -> EGenericType {
        var result = copy
        result.eClassifier = composedType(of: source.id, copy.eClassifier, recordingUnder: copy.id)
        if let parameter = retainedTargets(of: source.id, .eTypeParameter, recordingUnder: copy.id).first?.element,
            let identifier = identifiers[parameter.id]
        {
            result.eTypeParameter = identifier
        }
        result.eTypeArguments = zip(source.eTypeArguments, copy.eTypeArguments).map { generic($0, $1) }
        result.eUpperBound = generic(source.eUpperBound, copy.eUpperBound)
        result.eLowerBound = generic(source.eLowerBound, copy.eLowerBound)
        return result
    }

    /// Rewrites the references of annotation copies and of their nested annotations.
    ///
    /// - Parameters:
    ///   - sources: The annotations of the inputs.
    ///   - copies: The copies of the annotations, in the same order.
    /// - Returns: The copies, referring to the copies of the elements of the inputs.
    private mutating func annotations(_ sources: [EAnnotation], _ copies: [EAnnotation]) -> [EAnnotation] {
        zip(sources, copies).map { source, copy in
            var result = copy
            result.references = copy.references.map { reference in
                guard case .external(let proxy) = reference, let element = target(of: proxy),
                    let identifier = identifiers[element.id]
                else { return reference }
                return .local(identifier)
            }
            _ = retainedTargets(of: source.id, .references, recordingUnder: copy.id)
            result.eAnnotations = annotations(source.eAnnotations, copy.eAnnotations)
            return result
        }
    }
}
