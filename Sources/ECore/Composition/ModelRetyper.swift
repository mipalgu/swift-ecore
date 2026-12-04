//
// ModelRetyper.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
internal import EMFBase
import Foundation

// MARK: - Direction

/// The direction in which a model is converted between the forms of a metamodel family.
///
/// The direction decides whether ``ModelRetyper`` looks up the composed or the source
/// classifier of each class in the ``CompositionTrace``.
public enum RetypingDirection: String, Sendable, CaseIterable, Codable {
    /// From the packages that were composed to the composed metamodel.
    ///
    /// Each object takes the composed class that the trace gives for its class.
    case toComposed = "to-composed"

    /// From the composed metamodel back to the packages that were composed.
    ///
    /// Each object takes the source class that the trace gives for its class.
    case toModular = "to-modular"
}

// MARK: - Errors

/// Errors raised while a model is retyped by ``ModelRetyper``.
///
/// Every error names the object concerned by the fragment that locates it in its resource, so
/// that the model or the metamodels can be corrected; nothing is retyped when one is raised.
public enum ModelRetypingError: Error, Sendable, Equatable {
    /// An object is of a class that the trace does not cover.
    ///
    /// The class is not among the source metamodels, or the trace has no entry for it in
    /// the direction of the retyping.
    ///
    /// - Parameters:
    ///   - object: The fragment that locates the object in its resource.
    ///   - className: The name of the class of the object.
    ///   - packageURI: The namespace URI of the package of the class, which is empty if no
    ///     source metamodel defines the class.
    case uncoveredClass(object: String, className: String, packageURI: String)

    /// The trace names a class that the target metamodels do not define.
    ///
    /// The target metamodels are not those of the other side of the composition, or lack
    /// the class.
    ///
    /// - Parameters:
    ///   - object: The fragment that locates the object in its resource.
    ///   - className: The name of the class that the object would take.
    ///   - packageURI: The namespace URI of the package that would define the class.
    case missingTargetClass(object: String, className: String, packageURI: String)

    /// An object has a value for a feature that its target class does not have.
    ///
    /// Features are matched by name, so the target class has no feature of the name of one
    /// that the source class defines.
    ///
    /// - Parameters:
    ///   - object: The fragment that locates the object in its resource.
    ///   - className: The name of the target class.
    ///   - feature: The name of the feature.
    case missingTargetFeature(object: String, className: String, feature: String)

    /// An object holds an enumeration literal that the enumeration of the target feature lacks.
    ///
    /// Literals are matched by name, so the target enumeration has no literal of the name
    /// that the object holds.
    ///
    /// - Parameters:
    ///   - object: The fragment that locates the object in its resource.
    ///   - feature: The name of the feature.
    ///   - literal: The name of the literal.
    case missingTargetLiteral(object: String, feature: String, literal: String)

    /// The resource holds an object that is not a model object, such as a package.
    ///
    /// The associated value is the fragment that locates the object in its resource.
    case unsupportedObject(String)

    /// The target resource set is the resource set of the model.
    ///
    /// The associated value is the URI of the model.
    case sameResourceSet(String)

    /// The target resource set already holds a resource with the URI of the retyped model.
    ///
    /// The associated value is the URI.
    case resourceExists(String)
}

extension ModelRetypingError: CustomStringConvertible, LocalizedError {
    /// A sentence that describes the error and names the object and class involved.
    ///
    /// Every sentence starts by saying which object cannot be retyped.
    public var description: String {
        switch self {
        case .uncoveredClass(let object, let className, let packageURI):
            let package = packageURI.isEmpty ? "which no source metamodel defines" : "of \(packageURI)"
            return "Cannot retype object \(object): the trace does not cover its class \(className), \(package)"
        case .missingTargetClass(let object, let className, let packageURI):
            return "Cannot retype object \(object): no target metamodel defines the class \(className) of \(packageURI)"
        case .missingTargetFeature(let object, let className, let feature):
            return "Cannot retype object \(object): the target class \(className) has no feature \(feature)"
        case .missingTargetLiteral(let object, let feature, let literal):
            return "Cannot retype object \(object): the enumeration of the target feature \(feature) "
                + "has no literal \(literal)"
        case .unsupportedObject(let object):
            return "Cannot retype object \(object): it is not a model object"
        case .sameResourceSet(let uri):
            return "Cannot retype \(uri) into its own resource set: give a resource set of the target metamodels"
        case .resourceExists(let uri):
            return "Cannot retype a model as \(uri): the target resource set already holds that resource"
        }
    }

    /// The ``description`` of the error.
    ///
    /// Tools that print the localised description of an error print the sentence of
    /// ``description``.
    public var errorDescription: String? { description }
}

// MARK: - Retyper

/// Converts models between the modular and the composed form of a metamodel family.
///
/// A model whose objects conform to the packages of a family is not a model of the metamodel
/// that ``MetamodelComposer`` composes from them, and the other way round: the classes are
/// copies with other identities, and possibly other names and namespaces. The retyper
/// produces an equivalent model of the other form. It follows the ``CompositionTrace`` to
/// find the class of each object and matches structural features by name.
///
/// ```swift
/// let composition = try MetamodelComposer.compose(packages, options: options)
/// let composed = try await ModelRetyper.retype(
///     model, using: composition.trace, direction: .toComposed,
///     from: packages, to: composition.packages, in: ResourceSet())
/// ```
///
/// Containment, cross-references, the order of objects and values, attribute values and
/// identifiers are kept. Retyping a model to the composed form and back gives a model that
/// is equal to the original.
public enum ModelRetyper {
    /// Produces an equivalent model whose objects conform to the other form of the metamodel.
    ///
    /// Each object becomes an object of the class that the trace names for its class, with
    /// the same identifier, so that references between the objects, and explicit XML
    /// identifiers, carry over unchanged. Every value is carried over to the feature of the
    /// same name, except the value of a reference to the container of the object, which
    /// follows from the containment that the retyped model keeps. The name of an enumeration
    /// literal is checked against the enumeration of the target feature, and a literal object
    /// is replaced by the literal of the same name. References to objects of other resources
    /// are carried over as they are, so they keep their targets.
    ///
    /// The retyped model is placed in a new resource of `resourceSet`, and the target
    /// metamodels are registered with that set, replacing packages registered earlier under
    /// the same namespace URIs, so that the model can be saved from there. Unless a URI is
    /// given, the resource has a URI that names no file, so that saving it never overwrites
    /// the model by accident. That URI follows from the model and the direction alone: it is
    /// ``defaultURIScheme`` followed by `://`, the raw value of the direction, `/` and the
    /// last path segment of the URI of the model, such as `resource://to-composed/sketch.xmi`
    /// for a model at `file:///models/sketch.xmi`. Retyping the same model in the same
    /// direction therefore always gives the same URI.
    ///
    /// - Parameters:
    ///   - resource: The model to retype.
    ///   - trace: The trace of the composition that relates the two forms.
    ///   - direction: Whether the model is converted to the composed or to the modular form.
    ///   - sourceMetamodels: The root packages that the objects of the model conform to.
    ///   - targetMetamodels: The root packages that the objects of the result conform to.
    ///   - resourceSet: The resource set that receives the retyped model. It must not be
    ///     the resource set of the model.
    ///   - uri: The URI of the new resource, or `nil` (the default) for a URI that names no
    ///     file and follows from the model and the direction.
    /// - Returns: The resource of the retyped model.
    /// - Throws: ``ModelRetypingError`` if an object is of a class that the trace does not
    ///   cover, the target metamodels lack a class, feature or literal that the model needs,
    ///   the resource holds an object that is not a model object, or the target resource set
    ///   is that of the model or already holds a resource with the URI.
    public static func retype(
        _ resource: Resource, using trace: CompositionTrace, direction: RetypingDirection,
        from sourceMetamodels: [EPackage], to targetMetamodels: [EPackage], in resourceSet: ResourceSet,
        uri: String? = nil
    ) async throws -> Resource {
        let targetURI = URIReference.canonicalise(uri ?? defaultURI(for: resource.uri, direction: direction))
        if await resource.resourceSet === resourceSet { throw ModelRetypingError.sameResourceSet(resource.uri) }
        if await resourceSet.getResources().contains(where: { $0.uri == targetURI }) {
            throw ModelRetypingError.resourceExists(targetURI)
        }
        var retyping = Retyping(
            trace: trace, direction: direction, sourceMetamodels: sourceMetamodels,
            targetMetamodels: targetMetamodels, fragments: await PositionalFragments.index(of: resource))
        var retyped: [any EObject] = []
        for object in await resource.getAllObjects() {
            retyped.append(try retyping.retyped(object))
        }
        for package in targetMetamodels where !package.nsURI.isEmpty {
            await resourceSet.registerMetamodel(package)
        }
        let target = await resourceSet.createResource(uri: targetURI)
        await target.adopt(retyped, roots: await resource.getRootObjects().map { $0.id }, from: resource)
        return target
    }

    /// The scheme of the URIs that retyped resources receive unless they are given one.
    ///
    /// It is the scheme of the URIs of resources that are created without one (see
    /// ``Resource/init(uri:enableDebugging:)``), which name no file. The direction of the
    /// retyping follows it as the authority of the URI (see
    /// ``retype(_:using:direction:from:to:in:uri:)``).
    public static let defaultURIScheme = "resource"

    /// The URI of a retyped resource that is given none.
    ///
    /// - Parameters:
    ///   - modelURI: The URI of the model that is retyped.
    ///   - direction: The direction of the retyping.
    /// - Returns: The URI of ``defaultURIScheme`` whose authority is the raw value of the
    ///   direction and whose path is the last path segment of the URI of the model.
    static func defaultURI(for modelURI: String, direction: RetypingDirection) -> String {
        let separator = String(CrossReferenceSyntax.segmentSeparator)
        let name = modelURI.split(separator: CrossReferenceSyntax.segmentSeparator).last.map(String.init) ?? ""
        return defaultURIScheme + DocumentLocation.authoritySeparator + direction.rawValue + separator + name
    }
}

extension Resource {
    /// Takes over retyped objects with the roots and the document metadata of their model.
    ///
    /// - Parameters:
    ///   - newObjects: The retyped objects, in the order of the objects of the model.
    ///   - roots: The identifiers of the root objects of the model, in order.
    ///   - model: The resource of the model that was retyped.
    fileprivate func adopt(_ newObjects: [any EObject], roots: [EUUID], from model: Resource) async {
        var byIdentifier: [EUUID: any EObject] = [:]
        for object in newObjects {
            register(object)
            byIdentifier[object.id] = object
        }
        for root in roots {
            if let object = byIdentifier[root] { add(object) }
        }
        setEcoreDocumentMetadata(await model.ecoreDocumentMetadata)
    }
}

// MARK: - Retyping

/// The state of retyping one model: the classes of both forms and the features matched so far.
private struct Retyping {
    /// The target class and features that correspond to a source class.
    struct ClassMapping {
        /// The class of the retyped objects.
        let target: EClass

        /// The names of the features that the source class defines.
        let sourceFeatures: Set<String>
    }

    /// The trace of the composition.
    private let trace: CompositionTrace

    /// The direction of the conversion.
    private let direction: RetypingDirection

    /// The key of each class of the source metamodels, by class identifier.
    private var sourceKeys: [EUUID: MetamodelElementKey] = [:]

    /// The classes of the target metamodels, by key.
    private var targetClasses: [MetamodelElementKey: EClass] = [:]

    /// The fragment of each object of the model, by object identifier.
    private let fragments: [EUUID: String]

    /// The mappings found so far, by the identifier of the source class.
    private var mappings: [EUUID: ClassMapping] = [:]

    /// Indexes the classes of both forms.
    ///
    /// - Parameters:
    ///   - trace: The trace of the composition.
    ///   - direction: The direction of the conversion.
    ///   - sourceMetamodels: The root packages that the objects of the model conform to.
    ///   - targetMetamodels: The root packages that the retyped objects conform to.
    ///   - fragments: The fragment of each object of the model, by object identifier.
    init(
        trace: CompositionTrace, direction: RetypingDirection, sourceMetamodels: [EPackage],
        targetMetamodels: [EPackage], fragments: [EUUID: String]
    ) {
        self.trace = trace
        self.direction = direction
        self.fragments = fragments
        for package in sourceMetamodels {
            Self.visitClasses(of: package, inherited: "") { key, eClass in
                if sourceKeys[eClass.id] == nil { sourceKeys[eClass.id] = key }
            }
        }
        for package in targetMetamodels {
            Self.visitClasses(of: package, inherited: "") { key, eClass in
                if targetClasses[key] == nil { targetClasses[key] = eClass }
            }
        }
    }

    /// Visits the classes of a package and of its nested packages with their keys.
    ///
    /// - Parameters:
    ///   - package: The package.
    ///   - inherited: The namespace URI that the package lends its classes if it has none.
    ///   - body: Receives the key and the class.
    private static func visitClasses(
        of package: EPackage, inherited: String, _ body: (MetamodelElementKey, EClass) -> Void
    ) {
        let uri = package.nsURI.isEmpty ? inherited : package.nsURI
        for case let eClass as EClass in package.eClassifiers {
            body(MetamodelElementKey(packageURI: uri, name: eClass.name), eClass)
        }
        for subpackage in package.eSubpackages { visitClasses(of: subpackage, inherited: uri, body) }
    }

    /// The text that locates an object in the model.
    ///
    /// - Parameter object: An object of the model.
    /// - Returns: The fragment of the object, or its identifier if nothing contains it.
    private func location(of object: any EObject) -> String {
        fragments[object.id] ?? object.id.uuidString
    }

    /// The mapping of the class of an object.
    ///
    /// - Parameter object: An object of the model.
    /// - Returns: The target class and the names of the features of the source class.
    /// - Throws: ``ModelRetypingError`` if the trace does not cover the class or the target
    ///   metamodels do not define the class that the trace names.
    private mutating func mapping(for object: DynamicEObject) throws -> ClassMapping {
        let source = object.eClass
        if let known = mappings[source.id] { return known }
        guard let key = sourceKeys[source.id] else {
            throw ModelRetypingError.uncoveredClass(object: location(of: object), className: source.name, packageURI: "")
        }
        let traced = direction == .toComposed ? trace.composed(for: key) : trace.source(for: key)
        guard let targetKey = traced else {
            throw ModelRetypingError.uncoveredClass(
                object: location(of: object), className: key.name, packageURI: key.packageURI)
        }
        guard let target = targetClasses[targetKey] else {
            throw ModelRetypingError.missingTargetClass(
                object: location(of: object), className: targetKey.name, packageURI: targetKey.packageURI)
        }
        let mapping = ClassMapping(target: target, sourceFeatures: Set(source.allStructuralFeatures.map { $0.name }))
        mappings[source.id] = mapping
        return mapping
    }

    /// Retypes one object.
    ///
    /// - Parameter object: An object of the model.
    /// - Returns: The object of the target class with the same identifier and values.
    /// - Throws: ``ModelRetypingError`` if the object cannot be retyped.
    mutating func retyped(_ object: any EObject) throws -> DynamicEObject {
        guard let source = object as? DynamicEObject else {
            throw ModelRetypingError.unsupportedObject(location(of: object))
        }
        let mapping = try mapping(for: source)
        var result = DynamicEObject(id: source.id, eClass: mapping.target)
        for name in source.getFeatureNames() {
            guard let value = source.eGet(name), !Self.isContainerReference(name, of: source.eClass, mapping.target)
            else { continue }
            guard let feature = mapping.target.getStructuralFeature(name: name) else {
                guard !mapping.sourceFeatures.contains(name) else {
                    throw ModelRetypingError.missingTargetFeature(
                        object: location(of: object), className: mapping.target.name, feature: name)
                }
                result.eSet(name, value: try retyped(value, of: name, enumerations: nil, in: object))
                continue
            }
            var enumerations: Enumerations?
            if let target = Self.enumeration(of: feature) {
                enumerations = Enumerations(
                    source: Self.enumeration(of: source.eClass.getStructuralFeature(name: name)), target: target)
            }
            result.eSet(feature, try retyped(value, of: name, enumerations: enumerations, in: object))
        }
        return result
    }

    /// Whether a feature refers to the container of an object in either form of the metamodel.
    ///
    /// The value of such a reference follows from the containment that the retyped model
    /// keeps, so it is not carried over as a value of its own.
    ///
    /// - Parameters:
    ///   - name: The name of the feature.
    ///   - classes: The class of the object in each form of the metamodel.
    /// - Returns: `true` if the feature of that name is the opposite of a containment in
    ///   either class.
    private static func isContainerReference(_ name: String, of classes: EClass...) -> Bool {
        classes.contains { ($0.getStructuralFeature(name: name) as? EReference)?.container == true }
    }

    /// The enumerations of a feature in both forms of the metamodel.
    private struct Enumerations {
        /// The enumeration of the feature of the source class, if its type is one.
        let source: EEnum?

        /// The enumeration of the feature of the target class.
        let target: EEnum
    }

    /// The enumeration that is the type of a feature.
    ///
    /// - Parameter feature: A structural feature, if there is one.
    /// - Returns: The type of the feature if it is an attribute of an enumeration, else `nil`.
    private static func enumeration(of feature: (any EStructuralFeature)?) -> EEnum? {
        (feature as? EAttribute)?.eType as? EEnum
    }

    /// Retypes a value of a feature.
    ///
    /// The name of a literal of the source enumeration must name a literal of the target
    /// enumeration; text that the source enumeration does not know is carried over as it is.
    ///
    /// - Parameters:
    ///   - value: The value that the object holds.
    ///   - feature: The name of the feature.
    ///   - enumerations: The enumerations of the feature, if the type of the target feature
    ///     is an enumeration.
    ///   - object: The object that holds the value.
    /// - Returns: The value for the retyped object.
    /// - Throws: ``ModelRetypingError`` if the value is a literal that the target
    ///   enumeration lacks, or holds an object that cannot be retyped.
    private mutating func retyped(
        _ value: any EcoreValue, of feature: String, enumerations: Enumerations?, in object: any EObject
    ) throws -> any EcoreValue {
        switch value {
        case let literal as EEnumLiteral:
            guard let enumerations else { return literal }
            return try self.literal(literal.name, of: feature, in: enumerations.target, object: object)
        case let name as String:
            guard let enumerations, let literal = enumerations.source?.getLiteral(name: name) else { return name }
            return try self.literal(literal.name, of: feature, in: enumerations.target, object: object).name
        case let names as [String]:
            return try names.map { name -> String in
                guard let enumerations, let literal = enumerations.source?.getLiteral(name: name) else { return name }
                return try self.literal(literal.name, of: feature, in: enumerations.target, object: object).name
            }
        case let contained as DynamicEObject:
            return try retyped(contained)
        case let contained as [DynamicEObject]:
            return try contained.map { try retyped($0) }
        case let array as EcoreValueArray:
            return EcoreValueArray(
                try array.values.map { try retyped($0, of: feature, enumerations: enumerations, in: object) },
                kind: array.kind)
        default:
            return value
        }
    }

    /// The literal of a name in the enumeration of a target feature.
    ///
    /// - Parameters:
    ///   - name: The name of the literal.
    ///   - feature: The name of the feature.
    ///   - enumeration: The enumeration of the target feature.
    ///   - object: The object that holds the literal.
    /// - Returns: The literal of that name.
    /// - Throws: ``ModelRetypingError/missingTargetLiteral(object:feature:literal:)`` if the
    ///   enumeration has no literal of that name.
    private func literal(
        _ name: String, of feature: String, in enumeration: EEnum, object: any EObject
    ) throws -> EEnumLiteral {
        guard let literal = enumeration.getLiteral(name: name) else {
            throw ModelRetypingError.missingTargetLiteral(object: location(of: object), feature: feature, literal: name)
        }
        return literal
    }
}
