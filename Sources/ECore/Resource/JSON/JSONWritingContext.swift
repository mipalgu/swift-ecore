//
// JSONWritingContext.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation

/// The state that the JSON serialiser needs to turn the objects of a resource into JSON values.
struct JSONWritingContext {
    private let resource: Resource

    /// The URI against which the URIs of other documents are made relative.
    private let documentURI: String
    private let fragments: [EUUID: String]
    private let packages: [EPackage]
    private var classNames: [EUUID: String] = [:]
    private var remoteFragments: [String: [EUUID: String]] = [:]

    /// The identifiers of the root objects of the resource.
    private let roots: Set<EUUID>

    /// The warnings recorded while objects were written.
    private(set) var diagnostics = ConversionDiagnostics()

    /// Prepares to write the objects of a resource.
    ///
    /// The classes are qualified by the metamodels of the resource's set. If the set has been
    /// released, the metamodels that it held remain available through the resource.
    ///
    /// - Parameters:
    ///   - resource: The resource to write.
    ///   - documentURI: The canonical URI of the location that the document is written to,
    ///     against which the URIs of other documents are made relative, or `nil` (the
    ///     default) for the URI of the resource.
    init(resource: Resource, documentURI: String? = nil) async {
        self.resource = resource
        self.documentURI = documentURI ?? resource.uri
        fragments = await JSONFragments.index(of: resource)
        roots = Set(await resource.getRootObjects().map(\.id))
        var registered: [EPackage] = []
        if let resourceSet = await resource.resourceSet {
            for uri in await resourceSet.getMetamodelURIs().sorted() {
                if let package = await resourceSet.getMetamodel(uri: uri) { registered.append(package) }
            }
        } else if let snapshot = await resource.metamodelSnapshot {
            registered = snapshot.all
        }
        packages = registered
    }

    /// The JSON dictionary of an object and everything it contains.
    ///
    /// The container side of a containment reference is left out of nested objects: it is
    /// implied by the nesting of the dictionaries. A root keeps it, since its container lies
    /// in another document.
    ///
    /// - Parameter object: The object to write.
    /// - Returns: The dictionary, with the `eClass` key, the set attributes, and the set references.
    /// - Throws: ``JSONError`` if a reference cannot be written, or if a value is neither a
    ///   primitive value, a list of them, a reference, nor an object.
    mutating func dictionary(for object: DynamicEObject) async throws -> [String: Any] {
        let current = await resource.resolve(object.id) as? DynamicEObject ?? object
        var result: [String: Any] = [JSONSyntax.eClassKey: className(of: current.eClass)]
        for attribute in current.eClass.allAttributes {
            guard current.eIsSet(attribute), let value = current.eGet(attribute) else { continue }
            if EMFDocumentWriter.holdsReferences(value) {
                result[attribute.name] = try await identifierJSON(value, feature: attribute.name, many: attribute.isMany, of: current)
            } else {
                result[attribute.name] = try Self.json(for: value, feature: attribute.name, of: current)
            }
        }
        let isRoot = roots.contains(current.id)
        for reference in current.eClass.allReferences where isRoot || !reference.isContainerSide {
            guard current.eIsSet(reference), let value = current.eGet(reference) else { continue }
            if let written = try await referenceJSON(value, for: reference, of: current) {
                result[reference.name] = written
            }
        }
        let defined = Set(current.eClass.allStructuralFeatures.map(\.name))
        for name in current.getFeatureNames() where !defined.contains(name) {
            if let value = current.eGet(name) { result[name] = try await dynamicJSON(value, feature: name, of: current) }
        }
        return result
    }

    // MARK: - Classes

    /// The `eClass` value of a class.
    ///
    /// A class of no registered package is written by its name alone and recorded as a
    /// ``ConversionWarning/Kind/untypedClass(name:)`` warning.
    ///
    /// - Parameter eClass: The class.
    /// - Returns: `"<nsURI>#//<Name>"`, or the bare name.
    private mutating func className(of eClass: EClass) -> String {
        if let known = classNames[eClass.id] { return known }
        var name = eClass.name
        var qualified = false
        for package in packages {
            if let found = Self.qualifiedName(of: eClass, in: package) {
                name = found
                qualified = true
                break
            }
        }
        if !qualified { diagnostics.record(.untypedClass(name: eClass.name)) }
        classNames[eClass.id] = name
        return name
    }

    private static func qualifiedName(of eClass: EClass, in package: EPackage) -> String? {
        if !package.nsURI.isEmpty, package.eClassifiers.contains(where: { $0.id == eClass.id }) {
            return package.nsURI + JSONSyntax.classFragmentPrefix + eClass.name
        }
        for sub in package.eSubpackages {
            if let found = qualifiedName(of: eClass, in: sub) { return found }
        }
        return nil
    }

    // MARK: - Values

    /// The JSON value of an attribute value.
    ///
    /// Texts, integers, Boolean values and floating-point numbers become the JSON values of
    /// their kind, dates their textual form, and lists arrays. Arbitrary precision integers
    /// and decimal numbers become JSON numbers with all their digits. Any other value with a
    /// textual form (see ``PrimitiveValues/isPrimitive(_:)``) is written as its text.
    ///
    /// - Parameters:
    ///   - value: The stored value.
    ///   - feature: The name of the feature that holds the value.
    ///   - owner: The object that holds the value.
    /// - Returns: The JSON value.
    /// - Throws: ``JSONError/parseError(_:)`` naming the feature for a value, or an element
    ///   of a list, that has no textual form.
    private static func json(for value: any EcoreValue, feature: String, of owner: DynamicEObject) throws -> Any {
        switch value {
        case let string as String: return string
        case let int as Int: return int
        case let bool as Bool: return bool
        case let double as Double: return double
        case let float as Float: return Double(String(float)) ?? Double(float)
        case let integer as EBigInteger: return integer
        case let decimal as EBigDecimal where decimal.isFinite: return decimal
        case let date as Date: return EcoreDateCoding.fractionalString(from: date)
        case let array as EcoreValueArray: return try array.values.map { try json(for: $0, feature: feature, of: owner) }
        case let array as [any EcoreValue]: return try array.map { try json(for: $0, feature: feature, of: owner) }
        case let value where PrimitiveValues.isPrimitive(value): return String(describing: value)
        default: throw JSONError.unwritableValue(value, feature: feature, className: owner.eClass.name)
        }
    }

    /// The JSON value of a feature that the class does not define.
    ///
    /// Object identifiers are written as they are and recorded as
    /// ``ConversionWarning/Kind/referenceWithoutFragment(feature:className:)`` warnings.
    ///
    /// - Parameters:
    ///   - value: The stored value.
    ///   - feature: The name of the feature.
    ///   - owner: The object that holds the value.
    /// - Returns: The JSON value.
    /// - Throws: ``JSONError`` if a reference cannot be written, or if the value is neither a
    ///   primitive value, a list of them, a reference, nor an object.
    private mutating func dynamicJSON(_ value: any EcoreValue, feature: String, of owner: DynamicEObject) async throws
        -> Any
    {
        switch value {
        case let object as DynamicEObject: return try await dictionary(for: object)
        case let objects as [DynamicEObject]:
            var result: [[String: Any]] = []
            for object in objects { result.append(try await dictionary(for: object)) }
            return result
        case let value where EMFDocumentWriter.holdsReferences(value):
            return try await identifierJSON(value, feature: feature, many: ValueList.isList(value), of: owner)
        default: return try Self.json(for: value, feature: feature, of: owner)
        }
    }

    /// The JSON value of a feature that holds identifiers without being declared as a reference.
    ///
    /// Untyped documents hold their references this way. Each identifier of an object with a
    /// fragment is written as a `$ref` object; any other identifier is written as it is and
    /// recorded as a ``ConversionWarning/Kind/referenceWithoutFragment(feature:className:)`` warning.
    ///
    /// - Parameters:
    ///   - value: The stored identifier, proxy, or list of either.
    ///   - feature: The name of the feature.
    ///   - many: Whether the feature is written as an array.
    ///   - owner: The object that holds the value.
    /// - Returns: The JSON value.
    private mutating func identifierJSON(
        _ value: any EcoreValue, feature: String, many: Bool, of owner: DynamicEObject
    ) async throws -> Any {
        let reference = EReference(name: feature, eType: EClass(name: SynthesisedClasses.defaultClassName))
        var entries: [Any] = []
        for target in Self.targets(of: value) {
            entries.append(try await entry(for: target, reference: reference, of: owner))
        }
        return many || entries.count != 1 ? entries : entries[0]
    }

    /// The JSON value of a reference.
    ///
    /// - Parameters:
    ///   - value: The stored value.
    ///   - reference: The declared reference.
    ///   - owner: The object that holds the reference.
    /// - Returns: The nested dictionaries of contained objects and `$ref` objects of referenced
    ///   ones, as an array for a many-valued reference, or `nil` if there is nothing to write.
    private mutating func referenceJSON(_ value: any EcoreValue, for reference: EReference, of owner: DynamicEObject)
        async throws -> Any?
    {
        var entries: [Any] = []
        switch value {
        case let object as DynamicEObject: entries = [try await dictionary(for: object)]
        case let objects as [DynamicEObject]:
            for object in objects { entries.append(try await dictionary(for: object)) }
        default:
            for target in Self.targets(of: value) {
                entries.append(try await entry(for: target, reference: reference, of: owner))
            }
        }
        if entries.isEmpty { return nil }
        return reference.isMany || entries.count > 1 ? entries : entries[0]
    }

    /// The JSON value of one target of a reference.
    ///
    /// A proxy into the written resource is written as a fragment alone, and a proxy into
    /// another document and an object of another resource with the URI of that document,
    /// relative to the location that is written where possible. A contained object that the
    /// resource does not hold, a reference to a proxy into the written document that names
    /// no object, and a reference that has to be written as an object identifier are
    /// recorded as warnings. An object held by the value itself is written as a nested
    /// dictionary, as a list of objects is.
    ///
    /// - Parameters:
    ///   - target: The identifier, proxy, or object.
    ///   - reference: The declared reference.
    ///   - owner: The object that holds the reference.
    /// - Returns: A nested dictionary, a `$ref` object, or the identifier text.
    /// - Throws: ``JSONError/parseError(_:)`` naming the reference for a target that is
    ///   neither an identifier, a proxy, nor an object, or another ``JSONError`` if a nested
    ///   object cannot be written.
    private mutating func entry(for target: any EcoreValue, reference: EReference, of owner: DynamicEObject)
        async throws -> Any
    {
        if let proxy = target as? ResourceProxy {
            if await EMFDocumentWriter.isDangling(proxy, in: resource) {
                diagnostics.record(.unresolvedProxy(uri: proxy.uri, fragment: proxy.fragment))
            }
            if EMFDocumentWriter.refersToOwnDocument(proxy, of: resource) {
                return [JSONSyntax.referenceKey: JSONFragments.reference(toFragment: proxy.fragment)]
            }
            return [JSONSyntax.referenceKey: JSONFragments.reference(
                uri: proxy.uri, fragment: proxy.fragment, from: documentURI)]
        }
        if let object = target as? DynamicEObject { return try await dictionary(for: object) }
        guard let identifier = target as? EUUID else {
            throw JSONError.unwritableValue(target, feature: reference.name, className: owner.eClass.name)
        }
        if reference.containment, let child = await resource.resolve(identifier) as? DynamicEObject {
            return try await dictionary(for: child)
        }
        if let text = await referenceText(to: identifier) { return [JSONSyntax.referenceKey: text] }
        if reference.containment, await resource.resolve(identifier) == nil {
            diagnostics.record(.unregisteredContainedObject(className: reference.eType.name))
        } else {
            diagnostics.record(.referenceWithoutFragment(feature: reference.name, className: owner.eClass.name))
        }
        return identifier.uuidString
    }

    /// The reference text of an object that is not held by a value.
    ///
    /// - Parameter identifier: The identifier of the object.
    /// - Returns: The fragment of an object of the resource, the URI of another resource of
    ///   the set, relative to the location that is written, with the fragment of an object of
    ///   that resource, or `nil` if the object cannot be located.
    private mutating func referenceText(to identifier: EUUID) async -> String? {
        if let local = fragments[identifier] { return local }
        guard let resourceSet = await resource.resourceSet,
            let located = await resourceSet.resolve(identifier), located.resource !== resource
        else { return nil }
        let uri = located.resource.uri
        if remoteFragments[uri] == nil { remoteFragments[uri] = await JSONFragments.index(of: located.resource) }
        guard let fragment = remoteFragments[uri]?[identifier] else { return nil }
        return JSONFragments.reference(uri: uri, fragment: fragment, from: documentURI)
    }

    private static func targets(of value: any EcoreValue) -> [any EcoreValue] {
        switch value {
        case let identifier as EUUID: return [identifier]
        case let proxy as ResourceProxy: return [proxy]
        case let identifiers as [EUUID]: return identifiers
        case let proxies as [ResourceProxy]: return proxies
        case let array as EcoreValueArray: return array.values
        default: return []
        }
    }
}
