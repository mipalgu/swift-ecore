//
// ResourceProxy.swift
// ECore
//
//  Created by Rene Hexel on 3/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//
public import EMFBase
import Foundation

/// A proxy representing an unresolved cross-resource reference
///
/// ResourceProxy stores information about a reference to an object in another resource
/// that hasn't been loaded yet. When the target resource is loaded, the proxy can be
/// resolved to the actual object.
///
/// ## Usage Example
///
/// ```swift
/// // Create a proxy for a cross-resource reference
/// let proxy = ResourceProxy(uri: "department-b.xmi", fragment: "/")
///
/// // Later, resolve the proxy when the resource is loaded
/// if let object = await proxy.resolve(in: resourceSet) {
///     // Use the resolved object
/// }
/// ```
public struct ResourceProxy: EcoreValue, Sendable, Equatable, Hashable {
    /// The URI of the external resource (relative or absolute)
    public let uri: String

    /// The fragment identifier within the external resource (e.g., "/" or "//@members.0")
    public let fragment: String

    /// The type qualifier that accompanied the reference in the document (for example `ecore:EAttribute`).
    ///
    /// The qualifier names the class of the referenced object. It does not take part in
    /// equality and is written back by the serialiser so that unresolved references
    /// survive a round trip unchanged.
    public let qualifier: String?

    /// The URI of the document that holds the reference, if it is known.
    ///
    /// The readers of the library record the document that a proxy was read from. A proxy
    /// of a document that was read from a remote location does not resolve to a local
    /// document or a file on another host, so that a remote document can never make a
    /// resource set read local files. Like the qualifier, the referring document does not
    /// take part in equality.
    public let referringDocument: String?

    /// Creates a new resource proxy
    ///
    /// - Parameters:
    ///   - uri: The URI of the external resource
    ///   - fragment: The fragment identifier within the resource
    ///   - qualifier: The optional type qualifier of the reference
    public init(uri: String, fragment: String, qualifier: String? = nil) {
        self.init(uri: uri, fragment: fragment, qualifier: qualifier, referringDocument: nil)
    }

    /// Creates a new resource proxy for a reference that a document holds.
    ///
    /// - Parameters:
    ///   - uri: The URI of the external resource.
    ///   - fragment: The fragment identifier within the resource.
    ///   - qualifier: The optional type qualifier of the reference.
    ///   - referringDocument: The URI of the document that holds the reference, or `nil`
    ///     if it is not known.
    public init(uri: String, fragment: String, qualifier: String?, referringDocument: String?) {
        self.uri = uri
        self.fragment = fragment
        self.qualifier = qualifier
        self.referringDocument = referringDocument
    }

    /// Resolve the proxy to an actual object
    ///
    /// This method attempts to load the target resource and resolve the fragment
    /// to an actual object ID. If the resource is not loaded, it will attempt to
    /// load it using ``ResourceSet/loadReferencedResource(uri:)``. Fragments may be
    /// name based (`//Book/title`) or positional (`//@features.0`). A proxy whose
    /// ``referringDocument`` was read from a remote location does not resolve to a
    /// local document (see ``targetResource(in:)``).
    ///
    /// - Parameter resourceSet: The ResourceSet to use for resolution
    /// - Returns: The resolved object ID, or nil if resolution fails
    public func resolve(in resourceSet: ResourceSet) async -> EUUID? {
        guard let resource = await targetResource(in: resourceSet) else {
            return nil
        }

        // If fragment is empty or just "/", return root object
        if fragment.isEmpty || fragment == "/" {
            let roots = await resource.getRootObjects()
            return roots.first?.id
        }

        // Use XPath resolver to find the object
        let xpath = fragment.hasPrefix("#") ? fragment : "#\(fragment)"
        let resolver = XPathResolver(resource: resource)
        return await resolver.resolve(xpath)
    }

    /// Finds the resource that the proxy refers to, loading it on demand.
    ///
    /// The resource is taken from the resource set if it is already loaded; otherwise it
    /// is loaded through ``ResourceSet/loadReferencedResource(uri:)``. A proxy of a document
    /// that was read from a remote location has no target resource that is a local document
    /// or a file on another host, whether or not that document is loaded.
    ///
    /// - Parameter resourceSet: The resource set that owns or loads the target resource.
    /// - Returns: The target resource, or `nil` if it cannot be loaded or the reference is
    ///   not followed.
    public func targetResource(in resourceSet: ResourceSet) async -> Resource? {
        if let referringDocument, await resourceSet.refusesLocalDocument(uri, referencedFrom: referringDocument) {
            return nil
        }
        if let loaded = await resourceSet.getResource(uri: uri) {
            return loaded
        }
        return try? await resourceSet.loadReferencedResource(uri: uri)
    }

    /// Resolve the proxy to an actual object (convenience method)
    ///
    /// - Parameter resourceSet: The ResourceSet to use for resolution
    /// - Returns: The resolved object, or nil if resolution fails
    public func resolveObject(in resourceSet: ResourceSet) async -> (any EObject)? {
        guard let resource = await targetResource(in: resourceSet) else { return nil }
        guard let id = await resolve(in: resourceSet) else { return nil }
        return await resource.resolve(id)
    }

    // MARK: - Equatable

    public static func == (lhs: ResourceProxy, rhs: ResourceProxy) -> Bool {
        return lhs.uri == rhs.uri && lhs.fragment == rhs.fragment
    }

    // MARK: - Hashable

    public func hash(into hasher: inout Hasher) {
        hasher.combine(uri)
        hasher.combine(fragment)
    }
}

extension ResourceProxy: CustomReflectable {
    /// The mirror of the proxy, which shows the reference it stands for.
    ///
    /// The mirror shows the URI, the fragment and the qualifier, so that a proxy reads the
    /// same wherever it was read from.
    public var customMirror: Mirror {
        Mirror(self, children: ["uri": uri, "fragment": fragment, "qualifier": qualifier as Any], displayStyle: .struct)
    }
}
