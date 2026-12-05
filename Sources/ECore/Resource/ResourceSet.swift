//
// ResourceSet.swift
// ECore
//
//  Created by Rene Hexel on 4/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//
public import EMFBase
import Foundation
import OrderedCollections

/// A resource set manages multiple resources and enables cross-resource reference resolution.
///
/// ResourceSets provide a container for multiple resources, enabling complex models that
/// span multiple files or logical units. They maintain a registry of metamodels by
/// namespace URI and provide cross-resource reference resolution capabilities.
///
/// ## Thread Safety
///
/// ResourceSets are thread-safe actors that coordinate access to multiple resources
/// and provide atomic cross-resource operations.
///
/// ## Example
///
/// ```swift
/// let resourceSet = ResourceSet()
///
/// // Register a metamodel
/// resourceSet.registerMetamodel(companyPackage, uri: "http://company/1.0")
///
/// // Create resources
/// let modelResource = resourceSet.createResource(uri: "models/company.xmi")
/// let instanceResource = resourceSet.createResource(uri: "instances/acme.xmi")
///
/// // Cross-resource references are automatically resolved
/// ```
@globalActor
public actor ResourceSet {
    /// Global resource set actor for thread-safe operations.
    public static let shared = ResourceSet()

    /// Resources managed by this resource set, indexed by URI.
    ///
    /// Each resource in the set has a unique URI that serves as its identifier
    /// within the resource set.
    var resources: OrderedDictionary<String, Resource> {
        didSet { locationIndex = nil }
    }

    /// Metamodel registry mapping namespace URIs to their root packages.
    ///
    /// This registry provides namespace-based metamodel resolution without
    /// relying on global variables, as requested.
    private var metamodelRegistry: OrderedDictionary<String, EPackage>

    /// The nested packages of the registered metamodels, indexed by their namespace URIs.
    private var nestedPackages: OrderedDictionary<String, EPackage> = [:]

    /// The registered metamodels, shared with the resources of the set so that they remain
    /// available to the resources after the set has been released.
    nonisolated let metamodelSnapshot = MetamodelSnapshot()

    /// URI converter for transforming logical URIs to physical URIs.
    ///
    /// Maps logical model URIs to their actual storage locations (see ``mapURI(from:to:)``).
    private var uriMap = URIMap()

    /// The document that holds the root package of each namespace URI that a scan has mapped.
    ///
    /// The entries are exact: a namespace URI that ends with `/` maps only itself. They are kept
    /// apart from the URI map, whose entries take precedence (see
    /// ``mapNamespaceURIs(ofMetamodelsAt:)``).
    private var namespaceDocuments: [String: String] = [:] {
        didSet {
            locationIndex = nil
            locationCache.removeAll()
        }
    }

    /// Factory registry for creating resources based on file extensions or URI patterns.
    ///
    /// Different resource types (XMI, JSON, etc.) can register factories
    /// to handle their specific serialisation formats.
    private var resourceFactories: OrderedDictionary<String, ResourceFactory>

    /// The URIs of the Ecore documents that are currently being loaded natively.
    private var ecoreLoadsInProgress: Set<String> = []

    /// The URIs of the Ecore documents loaded natively since the outermost load began, in order.
    private var ecoreLoadSession: [String] = []

    /// The documents of the current load that refer to documents that were still being loaded,
    /// by URI, in the order in which they were loaded.
    private var deferredEcoreConversions: OrderedDictionary<String, DeferredEcoreConversion> = [:]

    /// Whether the references of the documents of a load are being resolved again.
    private var isCompletingEcoreLoadSession = false

    /// The canonical URIs of the documents whose root namespace URIs have been mapped already.
    private var namespaceScannedDocuments: Set<String> = []

    /// The handlers that read and write documents (see ``setURIHandlers(_:)``).
    var installedURIHandlers: [any URIHandler] = []

    /// Fragment segment naming rules, keyed by metaclass name (see ``FragmentSegmentRule``).
    var fragmentSegmentRules: [String: FragmentSegmentRule] = [:]

    /// Derived feature rules, keyed by class and feature name (see ``DerivedFeatureRule``).
    var derivedFeatureRules: [DerivedFeatureKey: DerivedFeatureRule] = [:]

    /// The default container lookup scope of the set, shared with its resources.
    nonisolated let containerLookupDefault: ContainerLookupDefault

    /// Initialises a new resource set with empty registries.
    ///
    /// The set configures no container lookup scope, so its resources use
    /// ``ContainerLookupScope/builtInDefault`` unless they configure their own.
    public init() {
        self.init(defaultContainerLookupScope: nil)
    }

    /// Initialises a new resource set with empty registries and a default container lookup
    /// scope.
    ///
    /// - Parameter defaultContainerLookupScope: The scope that the resources of the set use
    ///   unless they configure their own, or `nil` for
    ///   ``ContainerLookupScope/builtInDefault``.
    public init(defaultContainerLookupScope: ContainerLookupScope?) {
        self.resources = [:]
        self.metamodelRegistry = [:]
        self.resourceFactories = [:]
        containerLookupDefault = ContainerLookupDefault(defaultContainerLookupScope)
        // registerDefaultFactories() - will be called later when needed
    }

    // MARK: - Container Lookup Scope

    /// The container lookup scope that the resources of this set inherit, if one is
    /// configured.
    ///
    /// Each resource of the set uses this scope for ``Resource/eContainer(of:scope:)`` and
    /// ``Resource/eContainingFeature(of:scope:)`` without a scope, unless the resource
    /// configures its own with ``Resource/setContainerLookupScope(_:)``. When it is `nil`,
    /// the resources use ``ContainerLookupScope/builtInDefault``.
    public var defaultContainerLookupScope: ContainerLookupScope? {
        containerLookupDefault.scope
    }

    /// Configures the container lookup scope that the resources of this set inherit.
    ///
    /// The change applies at once to every resource of the set, including resources added
    /// earlier, except those that configure their own scope.
    ///
    /// - Parameter scope: The scope to use, or `nil` for
    ///   ``ContainerLookupScope/builtInDefault``.
    public func setDefaultContainerLookupScope(_ scope: ContainerLookupScope?) {
        containerLookupDefault.scope = scope
    }

    // MARK: - Resource Management

    /// Creates a new resource with the specified URI.
    ///
    /// If a resource with the same URI already exists, returns the existing resource.
    /// The new resource is automatically added to this resource set.
    ///
    /// - Parameter uri: The URI for the new resource.
    /// - Returns: The created or existing resource.
    @discardableResult
    public func createResource(uri logicalURI: String) async -> Resource {
        let uri = URIReference.canonicalise(logicalURI)
        if let existing = resources[uri] {
            return existing
        }

        let resource = Resource(uri: uri)
        await resource.setResourceSet(self)
        resources[uri] = resource
        return resource
    }

    /// Gets a resource by its URI, loading it if necessary.
    ///
    /// If the resource doesn't exist in the set, attempts to load it
    /// using registered resource factories. If no factory can handle
    /// the URI, returns `nil`.
    ///
    /// - Parameter uri: The URI of the resource to retrieve.
    /// - Returns: The resource, or `nil` if it cannot be found or loaded.
    public func getResource(uri logicalURI: String) -> Resource? {
        let uri = URIReference.canonicalise(logicalURI)
        // Return existing resource if already loaded
        if let existing = resources[uri] {
            return existing
        }

        // Attempt to load the resource using factories
        return loadResource(uri: uri)
    }

    /// Load an XMI resource from a file URL
    ///
    /// This method is a convenience for loading XMI files without requiring
    /// resource factories to be set up. It creates an XMIParser and loads
    /// the resource directly.
    ///
    /// This method is automatically called when resolving `ResourceProxy` objects that
    /// reference external resources. For example, when a reference like
    /// `href="department-b.xmi#/"` is resolved, this method loads the target resource.
    ///
    /// - Parameters:
    ///   - uri: The URI of the XMI file to load
    ///   - referenceParsing: How reference attributes of registered metamodels are read
    ///     (default ``XMIReferenceParsing/interpreted``)
    /// - Returns: The loaded Resource, either newly loaded or cached from previous load
    /// - Throws: XMIError if parsing fails
    public func loadXMIResource(
        uri documentURI: String, referenceParsing: XMIReferenceParsing = .interpreted
    ) async throws -> Resource {
        let uri = URIReference.canonicalise(documentURI)
        // Check if already loaded
        if let existing = resources[uri] {
            return existing
        }

        // Parse with XMIParser
        let parser = XMIParser(resourceSet: self, referenceParsing: referenceParsing)
        let data: Data
        do {
            data = try await readDocument(uri: uri)
        } catch URIHandlerError.invalidURI {
            throw XMIError.invalidXML("Invalid URI: \(DocumentLocation.redactingUserInformation(in: uri))")
        }
        let resource = try await parser.parse(data, uri: uri)

        // Register in the resource set
        resources[uri] = resource

        return resource
    }

    /// Load a JSON resource from a file URL
    ///
    /// This method is a convenience for loading JSON files without requiring
    /// resource factories to be set up. It creates a JSONParser and loads
    /// the resource directly.
    ///
    /// This method is automatically called when resolving cross-resource references
    /// to JSON files.
    ///
    /// - Parameter uri: The URI of the JSON file to load
    /// - Returns: The loaded Resource, either newly loaded or cached from previous load
    /// - Throws: JSONError if parsing fails
    public func loadJSONResource(uri documentURI: String) async throws -> Resource {
        let uri = URIReference.canonicalise(documentURI)
        // Check if already loaded
        if let existing = resources[uri] {
            return existing
        }

        // Parse with JSONParser
        let parser = JSONParser(resourceSet: self)
        let data: Data
        do {
            data = try await readDocument(uri: uri)
        } catch URIHandlerError.invalidURI {
            throw JSONError.invalidFormat("Invalid URI: \(DocumentLocation.redactingUserInformation(in: uri))")
        }
        let resource = try await parser.parse(data, uri: uri)

        // Register in the resource set
        resources[uri] = resource

        return resource
    }

    /// Removes a resource from this resource set.
    ///
    /// - Parameter resource: The resource to remove.
    /// - Returns: `true` if the resource was removed, `false` if it wasn't found.
    @discardableResult
    public func removeResource(_ resource: Resource) -> Bool {
        guard resources.removeValue(forKey: resource.uri) != nil else { return false }
        // Note: ResourceSet reference cleared
        return true
    }

    /// Removes a resource by its URI from this resource set.
    ///
    /// - Parameter uri: The URI of the resource to remove.
    /// - Returns: `true` if the resource was removed, `false` if it wasn't found.
    @discardableResult
    public func removeResource(uri: String) -> Bool {
        guard resources.removeValue(forKey: uri) != nil else { return false }
        // Note: ResourceSet reference cleared
        return true
    }

    /// Gets all resources in this resource set.
    ///
    /// - Returns: An array of all resources managed by this resource set.
    public func getResources() -> [Resource] {
        return Array(resources.values)
    }

    /// Gets the number of resources in this resource set.
    ///
    /// - Returns: The count of resources managed by this resource set.
    public func count() -> Int {
        return resources.count
    }

    // MARK: - Metamodel Registry

    /// Registers a metamodel package with its namespace URI.
    ///
    /// This enables namespace-based metamodel resolution without global variables.
    /// The package becomes available for model instantiation and reference resolution.
    ///
    /// Every package nested in the registered package that has a namespace URI of its own
    /// becomes available under that URI as well, so that documents whose objects are
    /// qualified by the namespace of a subpackage find its classes. A package registered
    /// explicitly under a URI takes precedence over a nested package with the same URI, and
    /// of several nested packages with the same URI the one registered first is used.
    /// Nested packages are found by ``getMetamodel(uri:)`` and listed by
    /// ``getMetamodelURIs(includingSubpackages:)``, but not by ``getMetamodelURIs()``.
    ///
    /// - Parameters:
    ///   - package: The root package of the metamodel to register.
    ///   - uri: The namespace URI identifying this metamodel.
    public func registerMetamodel(_ package: EPackage, uri: String) {
        metamodelRegistry[uri] = package
        nestedPackages = NestedPackageIndex.build(from: metamodelRegistry)
        metamodelSnapshot.register(package, uri: uri)
    }

    /// Registers a metamodel package under its own namespace URI.
    ///
    /// This is ``registerMetamodel(_:uri:)`` with the ``EPackage/nsURI`` of the package,
    /// including the registration of its nested packages.
    ///
    /// - Parameter package: The root package of the metamodel to register.
    public func registerMetamodel(_ package: EPackage) {
        registerMetamodel(package, uri: package.nsURI)
    }

    /// Unregisters a metamodel by its namespace URI.
    ///
    /// The nested packages of the metamodel are no longer found by their namespace URIs,
    /// unless another registered metamodel also contains a package with that URI.
    ///
    /// - Parameter uri: The namespace URI of the metamodel to unregister.
    /// - Returns: The unregistered package, or `nil` if not found.
    @discardableResult
    public func unregisterMetamodel(uri: String) -> EPackage? {
        metamodelSnapshot.unregister(uri: uri)
        let removed = metamodelRegistry.removeValue(forKey: uri)
        nestedPackages = NestedPackageIndex.build(from: metamodelRegistry)
        return removed
    }

    /// Gets a metamodel package by its namespace URI.
    ///
    /// The reflective Ecore package is built in: looking up its namespace URI
    /// (``EcorePackage/nsURI``) finds ``EcorePackage/instance`` unless a different
    /// package has been registered under that URI. The built-in package is not listed
    /// by ``getMetamodelURIs()``, which reports explicit registrations only.
    ///
    /// A URI under which no package is registered explicitly finds the package nested in a
    /// registered metamodel that has this namespace URI (see ``registerMetamodel(_:uri:)``).
    ///
    /// - Parameter uri: The namespace URI of the metamodel to retrieve.
    /// - Returns: The metamodel package, or `nil` if not registered.
    public func getMetamodel(uri: String) -> EPackage? {
        if let registered = metamodelRegistry[uri] { return registered }
        if uri == EcorePackage.nsURI { return EcorePackage.instance }
        return nestedPackages[uri]
    }

    /// The reflective Ecore package that every resource set provides.
    ///
    /// Returns the package registered under the Ecore namespace URI if there is one,
    /// otherwise ``EcorePackage/instance``.
    public var ecorePackage: EPackage {
        return metamodelRegistry[EcorePackage.nsURI] ?? EcorePackage.instance
    }

    /// Gets all registered metamodel URIs.
    ///
    /// - Returns: An array of namespace URIs for all registered metamodels.
    public func getMetamodelURIs() -> [String] {
        return Array(metamodelRegistry.keys)
    }

    /// Gets the URIs of all registered metamodels, optionally with those of their nested packages.
    ///
    /// The explicitly registered URIs come first, in registration order, followed by the
    /// namespace URIs of the nested packages that ``getMetamodel(uri:)`` finds, in the order
    /// in which their metamodels were registered and, within a metamodel, depth first.
    ///
    /// - Parameter includingSubpackages: Whether the URIs of nested packages are included.
    /// - Returns: The namespace URIs.
    public func getMetamodelURIs(includingSubpackages: Bool) -> [String] {
        guard includingSubpackages else { return getMetamodelURIs() }
        return Array(metamodelRegistry.keys) + Array(nestedPackages.keys)
    }

    // MARK: - URI Management

    /// Maps a logical URI to a physical URI.
    ///
    /// This enables URI redirection for resource loading, allowing logical
    /// model references to be resolved to actual file system locations.
    ///
    /// A logical URI that ends with `/` maps every URI that starts with it, replacing that
    /// prefix by the physical URI, as the URI map of EMF does; any other logical URI maps only
    /// itself. Logical URIs, and the URIs that ``convertURI(_:)`` looks up, are compared in the
    /// form that ``URIReference/canonicalise(_:)`` gives them, so that `file:///models/./a.ecore`
    /// and `file:///models/a.ecore` are the same key; any other URI, including a relative one
    /// such as `base.ecore`, is compared as it is written. A later mapping of the same logical
    /// URI replaces an earlier one.
    ///
    /// - Parameters:
    ///   - logicalURI: The logical URI to map, or a prefix that ends with `/`.
    ///   - physicalURI: The physical URI it should resolve to.
    public func mapURI(from logicalURI: String, to physicalURI: String) {
        uriMap.map(logicalURI, to: physicalURI)
        locationIndex = nil
        locationCache.removeAll()
    }

    /// Converts a logical URI to its physical equivalent.
    ///
    /// An entry whose logical URI equals the URI applies first. Otherwise the entry whose
    /// logical URI is the longest prefix of the URI that ends with `/` applies, so that the
    /// result does not depend on the order in which the entries were added; an entry whose
    /// logical URI does not end with `/` never applies as a prefix, so that a mapping of
    /// `http://example.org/base` leaves `http://example.org/baseline` alone. The result is
    /// converted again until no entry applies, so that mappings can be chained. A namespace
    /// URI that ``mapNamespaceURIs(ofMetamodelsAt:)`` has mapped to a document converts to
    /// that document, unless an entry maps it.
    ///
    /// Entries that map a URI in a loop give no physical URI: the URI is returned unchanged,
    /// and reading the document fails with ``URIMapError/loop(_:)``. The same holds for an entry
    /// whose physical URI starts with its own logical URI, such as `http://example.org/` mapped
    /// to `http://example.org/mirror/`, which applies again to every URI that it gives: reading
    /// fails with ``URIMapError/unbounded(uri:logicalURI:physicalURI:)``.
    ///
    /// - Parameter logicalURI: The logical URI to convert.
    /// - Returns: The physical URI, or the original URI if no mapping applies.
    public func convertURI(_ logicalURI: String) -> String {
        (try? physicalURI(forReading: logicalURI)) ?? logicalURI
    }

    /// The physical URI from which the document with a URI is read.
    ///
    /// The URI map applies as ``convertURI(_:)`` describes.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The URI that the URI map gives for it, or the URI itself if no mapping applies.
    /// - Throws: ``URIMapError/loop(_:)`` if the entries of the URI map map it in a loop, or
    ///   ``URIMapError/unbounded(uri:logicalURI:physicalURI:)`` if they map it without end.
    func physicalURI(forReading uri: String) throws -> String {
        guard !uriMap.isEmpty || !namespaceDocuments.isEmpty else { return uri }
        let canonical = URIReference.canonicalise(uri)
        let mapped = try uriMap.converted(canonical)
        if let document = namespaceDocuments[mapped] { return document }
        return mapped == canonical ? uri : mapped
    }

    /// Normalises a URI by applying registered conversions and cleanup.
    ///
    /// - Parameter uri: The URI to normalise.
    /// - Returns: The normalised URI.
    public func normaliseURI(_ uri: String) -> String {
        let converted = convertURI(uri)

        // Check if URI is invalid or whitespace-only (handle gracefully)
        let trimmed = converted.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return converted  // Return whitespace/empty URIs as-is
        }

        if converted == "://" || converted.hasPrefix("://") || converted == "http://"
            || converted == "https://" || converted == "test:////"
        {
            return converted  // Return invalid URIs as-is
        }

        // If URI contains .. or . or //, use manual normalization
        if converted.contains("..") || converted.contains("/.") || converted.contains("//") {
            // Handle protocol prefixes manually
            if let protocolRange = converted.range(of: "://") {
                let protocolPart = String(converted[..<protocolRange.upperBound])
                let pathPart = String(converted[protocolRange.upperBound...])

                // Check if there's a leading slash after protocol (e.g., file:///)
                let hasLeadingSlash = pathPart.hasPrefix("/")
                let cleanPath = hasLeadingSlash ? String(pathPart.dropFirst()) : pathPart

                // Handle empty path (e.g., "test://")
                if cleanPath.isEmpty {
                    return converted
                }

                // Collapse multiple slashes and split into components
                // Replace "//" with "/" before splitting
                let collapsedPath = cleanPath.replacingOccurrences(of: "//", with: "/")
                let components = collapsedPath.split(separator: "/")
                var normalised: [String] = []

                for component in components {
                    if component == ".." {
                        // Pop previous component if it exists and isn't ".."
                        if !normalised.isEmpty && normalised.last != ".." {
                            normalised.removeLast()
                        }
                        // If stack is empty or last is "..", we're trying to go above root
                        // In EMF/URI semantics, extra ".." are simply ignored (stay at root)
                    } else if component != "." && !component.isEmpty {
                        normalised.append(String(component))
                    }
                }

                let normalisedPath = normalised.joined(separator: "/")
                return protocolPart + (hasLeadingSlash ? "/" : "") + normalisedPath
            } else {
                // Basic URI cleanup - remove redundant path elements
                let components = converted.split(separator: "/")
                var normalised: [String] = []

                for component in components {
                    if component == ".." {
                        if !normalised.isEmpty && normalised.last != ".." {
                            normalised.removeLast()
                        }
                    } else if component != "." && !component.isEmpty {
                        normalised.append(String(component))
                    }
                }

                return normalised.joined(separator: "/")
            }
        }

        // For URIs without special characters, use Foundation URL for normalization
        if let url = URL(string: converted) {
            let standardized = url.standardized

            // For file:/// URLs, preserve the triple slash
            if converted.hasPrefix("file:///") && !standardized.absoluteString.hasPrefix("file:///")
            {
                // Reconstruct with triple slash
                if let path = standardized.path.isEmpty ? nil : standardized.path {
                    return "file:///" + path.dropFirst()
                }
            }

            return standardized.absoluteString
        }

        // Final fallback: return as-is
        return converted
    }

    // MARK: - Loading Referenced Resources

    /// Loads a resource that another resource refers to.
    ///
    /// The resource is returned from the set if it is already loaded. Otherwise it is
    /// loaded by file type: `.json` files with the JSON parser, everything else
    /// (including `.ecore`, `.xmi`, and `.genmodel`) with the XMI parser. Ecore
    /// documents are loaded as the object graph the XMI parser builds; use
    /// ``loadEcoreResource(uri:)`` to load them as native metamodel objects.
    ///
    /// - Parameter uri: The absolute URI of the resource to load.
    /// - Returns: The loaded resource.
    /// - Throws: A parsing error if the resource cannot be read or parsed.
    public func loadReferencedResource(uri documentURI: String) async throws -> Resource {
        let uri = URIReference.canonicalise(documentURI)
        if let existing = resources[uri] {
            return existing
        }
        let lowercased = uri.lowercased()
        if lowercased.hasSuffix(".json") {
            return try await loadJSONResource(uri: uri)
        }
        return try await loadXMIResource(uri: uri)
    }

    /// Loads an Ecore document as native metamodel objects.
    ///
    /// The document is parsed and converted into an ``EPackage`` with its native
    /// classifiers, features, operations, and parameters. The package and every element it
    /// contains are registered in the new resource, so name-based fragments such as
    /// `#//Book/title` and `#//Book/borrow/days` resolve to the native objects. The package
    /// is also registered as a metamodel under its namespace URI unless one is already
    /// registered.
    ///
    /// Types that refer to other documents (for example `other.ecore#//Name`) are resolved
    /// by loading those documents as native metamodels into this set, relative to the
    /// document that refers to them. A reference by namespace URI (for example
    /// `http://example.org/base#//Name`) resolves in the package registered under that URI,
    /// or else in the document that the URI map gives for it (see ``mapURI(from:to:)``).
    /// Documents that refer to each other in a cycle are loaded once each, and once all of
    /// them are available, the references that close the cycle resolve to the real
    /// classifiers, in the order in which the documents write them. A type, supertype or
    /// exception that cannot be resolved is reported with a warning in
    /// ``Resource/loadDiagnostics``.
    ///
    /// A document that starts like JSON (with `{` or `[`) is read as a metamodel in the JSON
    /// format that ``JSONSerializer/serialize(_:relativeTo:)-([EPackage],_)`` writes, both
    /// here and where another document refers to it.
    ///
    /// - Parameter uri: The absolute URI of the `.ecore` or JSON document.
    /// - Returns: The resource holding the native package as its root object.
    /// - Throws: ``XMIError`` if the document cannot be read or has no root package, or
    ///   ``JSONError`` if a JSON document is not a well-formed metamodel.
    public func loadEcoreResource(uri: String) async throws -> Resource {
        try await loadEcoreResource(uri: uri, options: EcoreLoadOptions())
    }

    /// Loads a native Ecore document with explicit reference and diagnostic policies.
    ///
    /// Previously loaded documents are returned unchanged. All root packages are retained
    /// in declaration order, including references between the roots.
    ///
    /// - Parameters:
    ///   - uri: The absolute URI of the document.
    ///   - options: The policies for unresolved references and incomplete elements.
    /// - Returns: The resource containing the native packages and load diagnostics.
    /// - Throws: An I/O error or ``XMIError`` if the document cannot be loaded.
    public func loadEcoreResource(uri: String, options: EcoreLoadOptions) async throws -> Resource {
        try await loadEcoreResource(uri: uri, enableDebugging: false, options: options)
    }

    /// Loads an Ecore document as native metamodel objects, optionally tracing the parse.
    ///
    /// - Parameters:
    ///   - uri: The absolute URI of the `.ecore` document.
    ///   - enableDebugging: Whether the parser prints a trace.
    ///   - options: The policies for unresolved references and incomplete elements.
    /// - Returns: The resource holding the native package as its root object.
    /// - Throws: ``XMIError`` if the document cannot be read or has no root package, or the
    ///   error of reading the document, such as ``URIMapError`` or ``URIHandlerError``.
    func loadEcoreResource(uri documentURI: String, enableDebugging: Bool, options: EcoreLoadOptions = EcoreLoadOptions()) async throws -> Resource {
        let uri = URIReference.canonicalise(documentURI)
        applyURIMap(of: options)
        if let existing = loadedResource(at: uri) {
            return existing
        }
        return try await withEcoreLoadSession {
            try await self.readAndLoadEcoreDocument(uri: uri, enableDebugging: enableDebugging, options: options)
        }
    }

    /// Reads and loads an Ecore document within the load session of the current task, unless
    /// it has been loaded meanwhile.
    ///
    /// - Parameters:
    ///   - uri: The canonical URI of the document.
    ///   - enableDebugging: Whether the parser prints a trace.
    ///   - options: The policies for unresolved references and incomplete elements.
    /// - Returns: The resource holding the native packages as its root objects.
    /// - Throws: The error of reading or loading the document.
    private func readAndLoadEcoreDocument(
        uri: String, enableDebugging: Bool, options: EcoreLoadOptions
    ) async throws -> Resource {
        if let existing = loadedResource(at: uri) { return existing }
        let data: Data
        do {
            data = try await readDocument(uri: uri)
        } catch URIHandlerError.invalidURI {
            throw XMIError.invalidXML("Invalid URI: \(DocumentLocation.redactingUserInformation(in: uri))")
        }
        return try await loadEcoreDocument(data: data, uri: uri, enableDebugging: enableDebugging, options: options)
    }

    /// Loads an Ecore document that has been read already as native metamodel objects.
    ///
    /// A document that starts like JSON is read as a JSON metamodel; any other document as
    /// an `.ecore` XMI document.
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The canonical URI of the document.
    ///   - enableDebugging: Whether the parser prints a trace.
    ///   - options: The policies for unresolved references and incomplete elements.
    /// - Returns: The resource holding the native package as its root object.
    /// - Throws: ``XMIError`` if the document cannot be parsed or has no root package, or
    ///   ``JSONError`` if a JSON document is not a well-formed metamodel.
    func loadEcoreResource(data: Data, uri: String, enableDebugging: Bool, options: EcoreLoadOptions = EcoreLoadOptions()) async throws -> Resource {
        applyURIMap(of: options)
        if let existing = loadedResource(at: uri) {
            return existing
        }
        return try await withEcoreLoadSession {
            if let existing = await self.loadedResource(at: uri) { return existing }
            return try await self.loadEcoreDocument(
                data: data, uri: uri, enableDebugging: enableDebugging, options: options)
        }
    }

    /// Loads an Ecore document within the load session of the current task.
    ///
    /// Once the outermost load of the session has finished, the documents that waited for
    /// documents still being loaded are completed (see ``completeEcoreLoadSession()``),
    /// whether the load succeeded or not.
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The canonical URI of the document.
    ///   - enableDebugging: Whether the parser prints a trace.
    ///   - options: The policies for unresolved references and incomplete elements.
    /// - Returns: The resource holding the native packages as its root objects.
    /// - Throws: The error of ``convertEcoreDocument(data:uri:enableDebugging:options:)``.
    private func loadEcoreDocument(
        data: Data, uri: String, enableDebugging: Bool, options: EcoreLoadOptions
    ) async throws -> Resource {
        ecoreLoadsInProgress.insert(uri)
        let resource: Resource
        do {
            resource = try await convertEcoreDocument(
                data: data, uri: uri, enableDebugging: enableDebugging, options: options)
        } catch {
            ecoreLoadsInProgress.remove(uri)
            await completeEcoreLoadSession()
            throw error
        }
        ecoreLoadsInProgress.remove(uri)
        await completeEcoreLoadSession()
        return resource
    }

    // MARK: - Load sessions

    /// The resource sets whose Ecore load session the current task holds.
    ///
    /// A load that starts while its task holds the session of the resource set, such as the
    /// load of a document that another document of the session refers to, joins the session
    /// instead of waiting for it.
    @TaskLocal private static var heldEcoreLoadSessions: Set<ObjectIdentifier> = []

    /// Whether a task holds the Ecore load session of this set.
    private var isEcoreLoadSessionHeld = false

    /// A task that waits for the Ecore load session of this set.
    private struct EcoreLoadSessionWaiter {
        /// The number that identifies the wait.
        let ticket: UInt64

        /// The continuation that resumes the task once it holds the session, or with an
        /// error if the task was cancelled.
        let continuation: CheckedContinuation<Void, any Error>
    }

    /// The tasks that wait for the Ecore load session of this set, in the order in which they
    /// asked for it.
    private var ecoreLoadSessionWaiters: [EcoreLoadSessionWaiter] = []

    /// The ticket of the most recent wait for the Ecore load session of this set.
    private var lastEcoreLoadSessionTicket: UInt64 = 0

    /// The number of tasks that wait for the Ecore load session of this set.
    var ecoreLoadSessionWaiterCount: Int { ecoreLoadSessionWaiters.count }

    /// Runs a load of Ecore documents within the load session of this set.
    ///
    /// Documents that refer to each other are completed together once the outermost load of
    /// a session has finished, so two outermost loads must not interleave: a load in a task
    /// that does not hold the session waits until the running session has ended, and then
    /// holds it for its own operation. A load in the task that holds the session runs at once,
    /// and so does a load in a task created within the operation that inherits its task-local
    /// values: a child task or an unstructured task (`Task { }`), even one that outlives the
    /// operation. A load in a detached task waits as a load in any other task does.
    ///
    /// A task that is cancelled while it waits for the session stops waiting at once and
    /// throws `CancellationError`, without running the load; the tasks that wait behind it
    /// keep their turn.
    ///
    /// - Parameter operation: The load.
    /// - Returns: The result of the load.
    /// - Throws: `CancellationError` if the task is cancelled while it waits for the
    ///   session, otherwise the error of the load.
    private func withEcoreLoadSession(
        _ operation: @Sendable () async throws -> Resource
    ) async throws -> Resource {
        let key = ObjectIdentifier(self)
        var held = Self.heldEcoreLoadSessions
        guard held.insert(key).inserted else { return try await operation() }
        try await acquireEcoreLoadSession()
        defer { releaseEcoreLoadSession() }
        return try await Self.$heldEcoreLoadSessions.withValue(held) { try await operation() }
    }

    /// Waits until no other task holds the Ecore load session of this set, and holds it.
    ///
    /// - Throws: `CancellationError` if the task is cancelled before it holds the session;
    ///   the task then does not hold it.
    private func acquireEcoreLoadSession() async throws {
        guard isEcoreLoadSessionHeld else {
            isEcoreLoadSessionHeld = true
            return
        }
        lastEcoreLoadSessionTicket &+= 1
        try await Self.waitForEcoreLoadSession(of: self, ticket: lastEcoreLoadSessionTicket)
    }

    /// Waits for the turn of the current task to hold the Ecore load session of a set, and
    /// ends the wait if the task is cancelled.
    ///
    /// The wait and its cancellation reach the set only through its actor, so that neither
    /// shares state of the set with the cancellation handler.
    ///
    /// - Parameters:
    ///   - resourceSet: The resource set.
    ///   - ticket: The number that identifies the wait.
    /// - Throws: `CancellationError` if the task is cancelled before its turn.
    private nonisolated static func waitForEcoreLoadSession(of resourceSet: ResourceSet, ticket: UInt64) async throws {
        try await withTaskCancellationHandler {
            try await resourceSet.waitForEcoreLoadSession(ticket)
        } onCancel: {
            Task { await resourceSet.cancelEcoreLoadSessionWait(ticket) }
        }
    }

    /// Queues the current task for the Ecore load session of this set and waits for its turn.
    ///
    /// - Parameter ticket: The number that identifies the wait.
    /// - Throws: `CancellationError` if the task is cancelled before its turn.
    private func waitForEcoreLoadSession(_ ticket: UInt64) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            guard !Task.isCancelled else {
                continuation.resume(throwing: CancellationError())
                return
            }
            ecoreLoadSessionWaiters.append(EcoreLoadSessionWaiter(ticket: ticket, continuation: continuation))
        }
    }

    /// Ends the wait of a cancelled task for the Ecore load session of this set.
    ///
    /// Nothing happens if the task does not wait, because it holds the session or has
    /// stopped waiting already.
    ///
    /// - Parameter ticket: The number that identifies the wait.
    private func cancelEcoreLoadSessionWait(_ ticket: UInt64) {
        guard let index = ecoreLoadSessionWaiters.firstIndex(where: { $0.ticket == ticket }) else { return }
        ecoreLoadSessionWaiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    /// Passes the Ecore load session of this set to the task that has waited longest for it,
    /// or ends it if no task waits.
    private func releaseEcoreLoadSession() {
        guard !ecoreLoadSessionWaiters.isEmpty else {
            isEcoreLoadSessionHeld = false
            return
        }
        ecoreLoadSessionWaiters.removeFirst().continuation.resume()
    }

    /// Converts an Ecore document into native metamodel objects in a new resource of this set.
    ///
    /// A document that refers to a document that is still being loaded, because the two
    /// refer to each other, is converted again once every document of the load is available
    /// (see ``completeEcoreLoadSession()``). References of a document to itself never wait.
    ///
    /// Each root package is registered under its namespace URI, unless a package is
    /// registered under that URI already or the namespace URI belongs to another document
    /// (see ``mapNamespaceURIs(ofMetamodelsAt:)``).
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The canonical URI of the document.
    ///   - enableDebugging: Whether the parser prints a trace.
    ///   - options: The policies for unresolved references and incomplete elements.
    /// - Returns: The resource holding the native packages as its root objects.
    /// - Throws: ``XMIError`` if the document cannot be parsed or has no root package, or
    ///   ``JSONError`` if a JSON document is not a well-formed metamodel.
    private func convertEcoreDocument(
        data: Data, uri: String, enableDebugging: Bool, options: EcoreLoadOptions
    ) async throws -> Resource {
        let parsed: Resource
        if ModelFormat.detect(data: data) == .json {
            var reader = JSONMetamodelReader(uri: uri, options: options)
            parsed = try await reader.read(data)
        } else {
            let parser = XMIParser(enableDebugging: enableDebugging, ecoreLoadOptions: options)
            parsed = try await parser.parse(data, uri: uri)
        }
        await parsed.enableDebugging(enableDebugging)
        await parsed.setResourceSet(self)
        let roots = await parsed.getRootObjects()
        guard !roots.isEmpty else { throw XMIError.noRootObject }
        let packages = try await parsed.createEPackages(from: roots, options: options)
        ecoreLoadStatistics.conversions += 1
        let resource = await createResource(uri: uri)
        for package in packages {
            await resource.registerNativePackage(package)
            if !package.nsURI.isEmpty && metamodelRegistry[package.nsURI] == nil
                && ownsNamespace(package.nsURI, document: uri)
            {
                registerMetamodel(package, uri: package.nsURI)
            }
        }
        await parsed.setLoadDiagnostics(await parsed.loadDiagnostics + documentDiagnostics(of: uri))
        await resource.setLoadDiagnostics(parsed.loadDiagnostics)
        ecoreLoadSession.append(uri)
        if packages.contains(where: { refersToDocumentsInProgress($0, from: uri) }) {
            deferredEcoreConversions[uri] = DeferredEcoreConversion(parsed: parsed, options: options)
        }
        return resource
    }

    /// The parsed form of an Ecore document whose conversion waits for documents it refers to.
    struct DeferredEcoreConversion: Sendable {
        /// The resource that the parser built from the document.
        let parsed: Resource

        /// The options with which the document was loaded.
        let options: EcoreLoadOptions
    }

    /// The work that the Ecore loads of a resource set have done, for tests of its cost.
    struct EcoreLoadStatistics: Sendable, Hashable {
        /// The number of documents converted into native packages.
        var conversions = 0

        /// The number of documents converted again because they waited for documents still
        /// being loaded.
        var reconversions = 0

        /// The number of documents whose packages were linked again with those of a cycle.
        var relinkedDocuments = 0
    }

    /// The work that the Ecore loads of this set have done so far.
    private(set) var ecoreLoadStatistics = EcoreLoadStatistics()

    /// Whether a converted package left a reference unresolved because its document was
    /// still being loaded.
    ///
    /// - Parameters:
    ///   - package: A package that has just been converted.
    ///   - document: The canonical URI of the document of the package, whose references to
    ///     itself never wait.
    /// - Returns: `true` if a type, supertype, exception or other reference of the package
    ///   names another document that is being loaded.
    private func refersToDocumentsInProgress(_ package: EPackage, from document: String) -> Bool {
        guard let origin = package.origin else { return false }
        let proxies = Array(origin.unresolvedTypes.values)
            + origin.unresolvedReferences.values.flatMap { $0.values.flatMap { $0 } }
        let own = location(of: document)
        return proxies.contains { isLoadingEcoreDocument(at: $0.uri) && location(of: $0.uri) != own }
    }

    /// Resolves the references of the documents of a load that waited for documents still
    /// being loaded.
    ///
    /// Nothing happens while a document is being loaded, or if no document of the load
    /// waited. Otherwise, once the outermost load has finished, every document that referred
    /// to a document that was still being loaded, because the two refer to each other, is
    /// converted again, once every document is available: its references resolve to the
    /// real classifiers, in the order in which the document writes them, and its load
    /// diagnostics report only what remains unresolved. Then the packages of these documents,
    /// and of the documents of the load that refer to them, are linked again together, so
    /// that the classes they hold of each other are complete, and they take the place of the
    /// earlier packages in their resources and in the registry of this set.
    private func completeEcoreLoadSession() async {
        guard ecoreLoadsInProgress.isEmpty, !isCompletingEcoreLoadSession else { return }
        guard !deferredEcoreConversions.isEmpty else {
            ecoreLoadSession.removeAll()
            return
        }
        isCompletingEcoreLoadSession = true
        while !deferredEcoreConversions.isEmpty {
            var converted: [String] = []
            while let (uri, deferred) = deferredEcoreConversions.first {
                deferredEcoreConversions.removeFirst()
                await convertAgain(uri, deferred)
                converted.append(uri)
            }
            await relinkDocuments(referringTo: converted)
        }
        ecoreLoadSession.removeAll()
        isCompletingEcoreLoadSession = false
    }

    /// Converts a document again whose references waited for documents still being loaded.
    ///
    /// If the conversion fails, the document keeps the packages of its first conversion, whose
    /// references to the documents that were still being loaded stay unresolved, and its load
    /// diagnostics report the failure (see ``EcoreLoadDiagnostic/reconversionFailed``).
    ///
    /// - Parameters:
    ///   - uri: The canonical URI of the document.
    ///   - deferred: The parsed document and its load options.
    func convertAgain(_ uri: String, _ deferred: DeferredEcoreConversion) async {
        guard let resource = resources[uri] else { return }
        let roots = await deferred.parsed.getRootObjects()
        ecoreLoadStatistics.reconversions += 1
        do {
            let packages = try await deferred.parsed.createEPackages(from: roots, options: deferred.options)
            await replacePackages(of: [(resource, packages)])
            await resource.setLoadDiagnostics(deferred.parsed.loadDiagnostics)
        } catch {
            let warning = EcoreLoadDiagnostic.reconversionFailedWarning(document: uri, error: error)
            await resource.setLoadDiagnostics(await resource.loadDiagnostics + [warning])
        }
    }

    /// Links the packages of documents of the current load again together.
    ///
    /// The documents are those given and every document of the load that refers to one of
    /// them, directly or through other documents of the load; documents of the load that refer
    /// to none of them keep their packages.
    ///
    /// - Parameter changed: The canonical URIs of the documents whose packages have changed.
    private func relinkDocuments(referringTo changed: [String]) async {
        var members = OrderedSet(changed.map { location(of: $0) })
        var session: [(uri: String, location: String, referenced: Set<String>, packages: [EPackage])] = []
        for uri in OrderedSet(ecoreLoadSession) {
            guard let resource = resources[uri] else { continue }
            let packages = await resource.getRootObjects().compactMap { $0 as? EPackage }
            let referenced = Set(packages.compactMap(\.origin).flatMap { $0.externalReferences.values.map { location(of: $0.uri) } })
            session.append((uri, location(of: uri), referenced, packages))
        }
        var added = true
        while added {
            added = false
            for document in session where !members.contains(document.location) && !document.referenced.isDisjoint(with: members) {
                members.append(document.location)
                added = true
            }
        }
        let linkedDocuments = session.filter { members.contains($0.location) }
        var linked = MetamodelLinker.relinked(linkedDocuments.flatMap(\.packages), externalClassifiers: [:])[...]
        var replacements: [(Resource, [EPackage])] = []
        for document in linkedDocuments {
            guard let resource = resources[document.uri] else { continue }
            replacements.append((resource, Array(linked.prefix(document.packages.count))))
            linked = linked.dropFirst(document.packages.count)
        }
        ecoreLoadStatistics.relinkedDocuments += replacements.count
        await replacePackages(of: replacements)
    }

    /// Replaces the root packages of native resources and their registrations.
    ///
    /// Every registration of a replaced package, under whatever URI, refers to the package
    /// of the same identifier that takes its place. The index of nested packages is rebuilt
    /// once for all of them.
    ///
    /// - Parameter replacements: Each resource whose root packages are replaced, with the
    ///   packages that take their place, in order.
    private func replacePackages(of replacements: [(resource: Resource, packages: [EPackage])]) async {
        var packagesByIdentifier: [EUUID: EPackage] = [:]
        for (resource, packages) in replacements {
            await resource.clear()
            for package in packages {
                await resource.registerNativePackage(package)
                packagesByIdentifier[package.id] = packagesByIdentifier[package.id] ?? package
            }
        }
        var replacedAny = false
        for (uri, registered) in metamodelRegistry {
            guard let replacement = packagesByIdentifier[registered.id] else { continue }
            metamodelRegistry[uri] = replacement
            metamodelSnapshot.register(replacement, uri: uri)
            replacedAny = true
        }
        if replacedAny { nestedPackages = NestedPackageIndex.build(from: metamodelRegistry) }
    }

    /// The resource of a document as native metamodel objects, if it can be provided.
    ///
    /// A resource that already holds the document (see ``loadedResource(at:)``) is returned
    /// only if its root object is a native package. Otherwise the document is loaded with
    /// ``loadEcoreResource(uri:)``, unless it is currently being loaded (a cyclic reference),
    /// in which case `nil` is returned. A URI that the URI map or the namespace URIs of
    /// documents map to a document, such as a namespace URI, loads the document under the
    /// URI of its location, so that its relative references resolve against that location;
    /// the document is still found under the URI that names it (see ``loadedResource(at:)``).
    /// The error of a load that fails is kept, so that a warning about the references to the
    /// document can say why it was not read.
    ///
    /// - Parameter uri: The absolute URI of the document.
    /// - Returns: The native resource, or `nil` if the document cannot be provided natively.
    func nativeResource(uri documentURI: String) async -> Resource? {
        let uri = URIReference.canonicalise(documentURI)
        if let existing = loadedResource(at: uri) {
            return await existing.getRootObjects().first is EPackage ? existing : nil
        }
        guard !isLoadingEcoreDocument(at: uri) else { return nil }
        do {
            return try await loadEcoreResource(uri: location(of: uri))
        } catch {
            documentFailures[location(of: uri)] = error
            return nil
        }
    }

    /// The errors with which documents that references named failed to load, by location.
    private var documentFailures: [String: any Error] = [:]

    /// The resource of this set that holds the document at a location.
    ///
    /// A resource holds the document if its URI is the URI of the location, or the URI that
    /// the location maps to, or a URI that maps to the same location (see
    /// ``mapURI(from:to:)`` and ``mapNamespaceURIs(ofMetamodelsAt:)``). A document that is
    /// named once by its namespace URI and once by its file is therefore found under either
    /// name once it has been loaded.
    ///
    /// - Parameter documentURI: The URI of the document.
    /// - Returns: The resource, or `nil` if the document has not been loaded into this set.
    func loadedResource(at documentURI: String) -> Resource? {
        let uri = URIReference.canonicalise(documentURI)
        if let existing = resources[uri] { return existing }
        guard hasURIMappings else { return nil }
        let location = location(of: uri)
        if let existing = resources[location] { return existing }
        return currentLocationIndex()[location].flatMap { resources[$0] }
    }

    /// Whether the Ecore document at a location is currently being loaded natively.
    ///
    /// - Parameter documentURI: The URI of the document.
    /// - Returns: `true` if a load of the document, under any URI that maps to its location,
    ///   has started and not yet finished.
    func isLoadingEcoreDocument(at documentURI: String) -> Bool {
        let uri = URIReference.canonicalise(documentURI)
        if ecoreLoadsInProgress.contains(uri) { return true }
        guard hasURIMappings, !ecoreLoadsInProgress.isEmpty else { return false }
        let location = location(of: uri)
        return ecoreLoadsInProgress.contains { self.location(of: $0) == location }
    }

    /// Whether the URI map or the namespace URIs of documents map any URI.
    private var hasURIMappings: Bool { !uriMap.isEmpty || !namespaceDocuments.isEmpty }

    /// The URI of the resource that holds each location, for the resources whose URIs map
    /// to another location.
    ///
    /// It is built when it is first needed and discarded whenever the resources or the
    /// mappings of this set change.
    private var locationIndex: [String: String]?

    /// The URI of the resource that holds each location, built if it is not current.
    ///
    /// - Returns: The URI of the first resource of each location, by location.
    private func currentLocationIndex() -> [String: String] {
        if let locationIndex { return locationIndex }
        var index: [String: String] = [:]
        for key in resources.keys {
            let location = location(of: key)
            if index[location] == nil { index[location] = key }
        }
        locationIndex = index
        return index
    }

    /// Maps the namespace URIs of the root packages of metamodel documents to the documents.
    ///
    /// A metamodel may refer to a classifier of another by the namespace URI of its package,
    /// such as `http://example.org/base#//Named`, rather than by the location of its document.
    /// Determining the namespace URIs of all the documents of a load before any of them is
    /// loaded lets such references resolve whatever the order in which the documents are
    /// loaded. The namespace URI of each root package of an Ecore document in XMI or of a
    /// metamodel in JSON is mapped to the document, exactly: a namespace URI that ends with
    /// `/` maps only itself. The mappings are kept apart from the URI map, whose entries take
    /// precedence, and a namespace URI under which a package is registered already, such as
    /// that of Ecore, is not mapped.
    ///
    /// Only the start of an XMI document is read where its root element is the package; a
    /// document whose root element holds several packages is scanned to the end, but not
    /// built. Metamodels in other formats, such as KM3, Emfatic, Xcore or OCLinEcore, or
    /// grammars, are passed over: a reference by namespace URI to one of them resolves only
    /// once it has been loaded, or through the URI map. A document that cannot be read is
    /// passed over as well; loading it reports what is wrong.
    ///
    /// Of several documents whose root packages have the same namespace URI, the first keeps
    /// it: references by the namespace URI resolve in it, its package is the one registered
    /// under the namespace URI, and the load diagnostics of each later document carry a
    /// warning that names both documents (see ``EcoreLoadDiagnostic/duplicateNamespace``). A
    /// document whose namespace URIs this set has mapped already is not read again.
    ///
    /// ``ModelIO/registerMetamodels(at:in:options:registry:)`` maps the documents that it is
    /// given in this way before it loads them.
    ///
    /// - Parameter urls: The locations of the metamodel documents, in order.
    public func mapNamespaceURIs(ofMetamodelsAt urls: [URL]) async {
        for url in urls {
            let uri = URIReference.canonicalise(url.absoluteString)
            guard namespaceScannedDocuments.insert(uri).inserted, let data = try? await readDocument(uri: uri)
            else { continue }
            for namespace in MetamodelNamespaceScan.rootNamespaceURIs(in: data) {
                guard uriMap.convertedOnce(URIReference.canonicalise(namespace)) == nil,
                    metamodelRegistry[namespace] == nil, namespace != EcorePackage.nsURI
                else { continue }
                guard let owner = namespaceDocuments[namespace] else {
                    namespaceDocuments[namespace] = uri
                    continue
                }
                guard owner != uri else { continue }
                pendingDocumentDiagnostics[uri, default: []].append(
                    EcoreLoadDiagnostic.duplicateNamespaceWarning(namespace, document: uri, firstDocument: owner))
            }
        }
    }

    /// The diagnostics that concern documents before they are loaded, by canonical URI.
    ///
    /// They become part of the load diagnostics of the document when it is loaded.
    private var pendingDocumentDiagnostics: [String: [SourceDiagnostic]] = [:]

    /// The diagnostics that concern a document before it is loaded, which are then discarded.
    ///
    /// - Parameter uri: The canonical URI of the document.
    /// - Returns: The diagnostics, in the order in which they arose.
    func documentDiagnostics(of uri: String) -> [SourceDiagnostic] {
        pendingDocumentDiagnostics.removeValue(forKey: uri) ?? []
    }

    /// Whether the package of a document may be registered under its namespace URI.
    ///
    /// A namespace URI that ``mapNamespaceURIs(ofMetamodelsAt:)`` has mapped belongs to the
    /// first document that has it, and only the package of that document is registered under
    /// it.
    ///
    /// - Parameters:
    ///   - namespace: The namespace URI of the package.
    ///   - document: The URI of the document of the package.
    /// - Returns: `true` unless the namespace URI belongs to another document.
    func ownsNamespace(_ namespace: String, document: String) -> Bool {
        guard let owner = namespaceDocuments[namespace] else { return true }
        return location(of: owner) == location(of: document)
    }

    /// Adds the URI map of load options to the URI map of this set.
    ///
    /// - Parameter options: The options whose ``EcoreLoadOptions/uriMap`` is added (see
    ///   ``mapURI(from:to:)``).
    func applyURIMap(of options: EcoreLoadOptions) {
        for (logicalURI, physicalURI) in options.uriMap where uriMap.entries[URIReference.canonicalise(logicalURI)] != physicalURI {
            mapURI(from: logicalURI, to: physicalURI)
        }
    }

    /// The canonical location from which the document with a URI is read.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The URI that the URI map gives for it (see ``convertURI(_:)``), in canonical form.
    private func location(of uri: String) -> String {
        guard hasURIMappings else { return URIReference.canonicalise(uri) }
        if let cached = locationCache[uri] { return cached }
        let location = URIReference.canonicalise(convertURI(uri))
        locationCache[uri] = location
        return location
    }

    /// The location of each URI that ``location(of:)`` has been asked for, while the mappings
    /// of this set stay the same.
    private var locationCache: [String: String] = [:]

    // MARK: - Remote documents

    /// The locations of the documents of this set that were read from locations that are not local.
    private var remoteDocuments: Set<String> = []

    /// Notes where a document that has just been read was read from.
    ///
    /// A document read from a location that `DocumentLocation.isLocal(_:)` does not call
    /// local, such as an `https:` URI or a file on another host, is remote, whichever handler
    /// read it.
    ///
    /// - Parameter physical: The physical URI from which the document was read.
    func noteRead(from physical: String) {
        guard !DocumentLocation.isLocal(physical) else { return }
        remoteDocuments.insert(URIReference.canonicalise(physical))
    }

    /// Whether a reference from a document to another is refused because it would make a
    /// remote document read a local one or a file on another host.
    ///
    /// A document that was read from a remote location may refer to other remote documents,
    /// and its relative references resolve against its remote location; but a reference to a
    /// `file:` URI or a local path is never followed, so that a remote document cannot make
    /// the program that loads it read local files (see ``refusal(of:referencedFrom:)``).
    ///
    /// - Parameters:
    ///   - target: The URI of the document that the reference names.
    ///   - referrer: The URI of the document that holds the reference.
    /// - Returns: `true` if the referrer was read remotely and the reference is refused.
    package func refusesLocalDocument(_ target: String, referencedFrom referrer: String) -> Bool {
        refusal(of: target, referencedFrom: referrer) != nil
    }

    /// Why a reference from a document that was read remotely is not followed, if it is not.
    ///
    /// A reference to a local document is refused. A reference to a file on another host,
    /// such as `file://server/share/base.ecore` or a UNC path, is refused as well, unless the
    /// referring document is itself a file on the same host, so that the documents of a
    /// metamodel split over the files of one share load together.
    ///
    /// - Parameters:
    ///   - target: The URI of the document that the reference names.
    ///   - referrer: The URI of the document that holds the reference.
    /// - Returns: A short phrase that says why the reference is refused, or `nil` if the
    ///   referrer was not read remotely or the reference may be followed.
    func refusal(of target: String, referencedFrom referrer: String) -> String? {
        guard !remoteDocuments.isEmpty else { return nil }
        let origin = location(of: referrer)
        guard remoteDocuments.contains(origin) else { return nil }
        let location = location(of: target)
        if DocumentLocation.isLocal(location) { return EcoreLoadDiagnostic.Reason.localDocumentFromRemote }
        guard let host = DocumentLocation.networkHost(of: location), host != DocumentLocation.networkHost(of: origin)
        else { return nil }
        return EcoreLoadDiagnostic.Reason.networkFileFromRemote
    }

    /// Why the references to a document that could not be resolved stay unresolved.
    ///
    /// - Parameters:
    ///   - target: The URI of the document that the references name.
    ///   - referrer: The URI of the document that holds the references.
    /// - Returns: A short phrase, such as `remote loading is not allowed`, and whether the
    ///   document was not read because remote loading is not allowed.
    func unresolvedReason(for target: String, referencedFrom referrer: String) async
        -> (reason: String, remoteLoadingRefused: Bool)
    {
        if let refusal = refusal(of: target, referencedFrom: referrer) { return (refusal, false) }
        let location = location(of: target)
        if let failure = documentFailures[location] {
            if case URIHandlerError.remoteLoadingDisabled = failure {
                return (EcoreLoadDiagnostic.Reason.phrase(for: failure), true)
            }
            return (EcoreLoadDiagnostic.Reason.phrase(for: failure), false)
        }
        if let resource = loadedResource(at: target) {
            let isMetamodel = await resource.getRootObjects().first is EPackage
            return (isMetamodel ? EcoreLoadDiagnostic.Reason.noSuchElement : EcoreLoadDiagnostic.Reason.notAMetamodel, false)
        }
        if getMetamodel(uri: target) != nil { return (EcoreLoadDiagnostic.Reason.noSuchElement, false) }
        return (EcoreLoadDiagnostic.Reason.unreadable, false)
    }

    /// The native metamodel element that a reference to another document names.
    ///
    /// The document of the reference is, in this order, a resource of this set that holds it
    /// (see ``loadedResource(at:)``), the package that is registered with this set under the
    /// URI of the reference as its namespace URI (see ``getMetamodel(uri:)``), or the document
    /// loaded on demand as ``nativeResource(uri:)`` loads it. The fragment of the reference is
    /// resolved in the document, a registered package being the root of its own document, so
    /// that `http://example.org/base#//Named` names the classifier `Named` of the package
    /// registered under `http://example.org/base`. A reference from a document that was read
    /// remotely to a local document is not followed (see
    /// ``refusesLocalDocument(_:referencedFrom:)``).
    ///
    /// - Parameters:
    ///   - proxy: The reference, with the absolute URI of its document.
    ///   - referrer: The URI of the document that holds the reference, or `nil` if it is not known.
    /// - Returns: The element, or `nil` if the document cannot be provided as native metamodel
    ///   objects or holds no element that the fragment identifies.
    package func nativeElement(for proxy: ResourceProxy, from referrer: String? = nil) async -> (any EObject)? {
        if let referrer, refusesLocalDocument(proxy.uri, referencedFrom: referrer) { return nil }
        let uri = URIReference.canonicalise(proxy.uri)
        let target: Resource?
        if let existing = loadedResource(at: uri) {
            target = await existing.getRootObjects().first is EPackage ? existing : nil
        } else if let package = getMetamodel(uri: proxy.uri) ?? getMetamodel(uri: uri) {
            return EcoreFragment.resolve(proxy.fragment, in: [package])?.object
        } else {
            target = await nativeResource(uri: uri)
        }
        guard let target else { return nil }
        return await FragmentNavigator(resource: target).resolve(proxy.fragment)
    }

    /// Resolves the cross-resource proxies of every resource in the set.
    ///
    /// Target resources are loaded on demand. See ``Resource/resolveProxies()`` for
    /// how individual values are replaced.
    ///
    /// - Returns: The combined report over all resources in the set.
    public func resolveAllProxies() async -> ProxyResolutionReport {
        var report = ProxyResolutionReport()
        for resource in Array(resources.values) {
            report.merge(await resource.resolveProxies())
        }
        return report
    }

    // MARK: - Cross-Resource Reference Resolution

    /// Resolves an object by its identifier across all resources in the set.
    ///
    /// - Parameter id: The unique identifier of the object to resolve.
    /// - Returns: The resolved object and its containing resource, or `nil` if not found.
    public func resolve(_ id: EUUID) async -> (object: any EObject, resource: Resource)? {
        for resource in resources.values {
            if let object = await resource.resolve(id) {
                return (object, resource)
            }
        }
        return nil
    }

    /// Retrieves the container of an object, and the feature that holds it, across all resources.
    ///
    /// The resources are asked in the order in which they were added to the set, using
    /// ``Resource/container(ofIdentifier:scope:)``, so the container may belong to a
    /// different resource from the contained object.
    ///
    /// - Parameters:
    ///   - id: The identifier of the contained object.
    ///   - scope: The contained objects that every resource answers for, or `nil` (the
    ///     default) for the scope configured for each resource or for this set, else
    ///     ``ContainerLookupScope/anyResource``.
    /// - Returns: The container, the containment feature, and the resource holding the
    ///   container, or `nil` if no resource contains the identifier.
    public func container(
        ofIdentifier id: EUUID, scope: ContainerLookupScope? = nil
    ) async -> (container: any EObject, feature: any EStructuralFeature, resource: Resource)? {
        for resource in resources.values {
            if let found = await resource.container(ofIdentifier: id, scope: scope) {
                return (found.container, found.feature, resource)
            }
        }
        return nil
    }

    /// Resolves the opposite reference for a bidirectional reference across all resources.
    ///
    /// - Parameter reference: The reference whose opposite should be resolved.
    /// - Returns: The opposite reference, or `nil` if not found in any resource.
    public func resolveOpposite(_ reference: EReference) async -> EReference? {
        guard let oppositeId = reference.opposite else { return nil }

        for resource in resources.values {
            for object in await resource.getAllObjects() {
                if let eClass = object.eClass as? EClass {
                    for feature in eClass.allReferences {
                        if feature.id == oppositeId {
                            return feature
                        }
                    }
                }
            }
        }

        return nil
    }

    /// Synchronous version for internal use within Resource
    public func resolveOppositeSync(_ reference: EReference) -> EReference? {
        guard reference.opposite != nil else { return nil }
        // Simplified synchronous resolution - would need proper implementation
        return nil
    }

    /// Resolves an object by its URI across all resources in the set.
    ///
    /// The URI has the form `resourceURI#fragment`, where the fragment identifies the object
    /// within the resource named by `resourceURI`. A URI without a fragment, or with an empty
    /// one, names the first root of the resource. The fragment may take any form that the
    /// XMI writer and reader of this package use (see ``XPathResolver`` and
    /// ``PositionalFragments``):
    ///
    /// - `/` is the first (or only) root, and `/n` is root `n` of a resource with several roots.
    /// - `//@feature.n` is element `n` of a many-valued containment feature of the first root,
    ///   and `//@feature` the value of a single-valued one; `/n/@feature.m` starts from root
    ///   `n`. Segments are separated by `/`, as in `//@feature.n/@other.m`.
    /// - `//Name` and `//Name/feature` name Ecore elements by their names (see
    ///   ``FragmentNavigator``).
    /// - Any fragment that does not start with `/` is an identifier: the `xmi:id` of an
    ///   object, the value of its ID attribute, or its unique identifier.
    ///
    /// The forms that ``Resource/resolveByPath(_:)`` accepts are understood as well.
    ///
    /// - Parameter uri: The complete URI to resolve.
    /// - Returns: The resolved object, or `nil` if the resource is not in the set or holds
    ///   no object that the fragment identifies.
    public func resolveByURI(_ uri: String) async -> (any EObject)? {
        let components = uri.split(separator: CrossReferenceSyntax.fragmentSeparator, maxSplits: 1)
        guard !components.isEmpty else { return nil }

        let resourceURI = String(components[0])
        let objectPath = components.count > 1 ? String(components[1]) : CrossReferenceSyntax.rootFragment

        guard let resource = getResource(uri: resourceURI) else { return nil }
        if let resolved = await XPathResolver(resource: resource).resolveObject(objectPath) {
            return resolved
        }
        return await resource.resolveByPath(objectPath)
    }

    /// Updates the opposite side of a bidirectional reference across resources.
    ///
    /// This method is used by Resource to coordinate opposite reference updates
    /// when the target object is in a different resource. The method automatically
    /// determines if the opposite reference is multi-valued by examining the
    /// target object's metamodel.
    ///
    /// - Parameters:
    ///   - targetId: The unique identifier of the target object to update.
    ///   - oppositeRefId: The unique identifier of the opposite reference feature.
    ///   - sourceId: The unique identifier of the source object establishing the relationship.
    ///   - add: Whether to add (`true`) or remove (`false`) the bidirectional relationship.
    public func updateOpposite(targetId: EUUID, oppositeRefId: EUUID, sourceId: EUUID, add: Bool)
        async
    {
        // Find the resource containing the target object
        for resource in resources.values {
            if await resource.contains(id: targetId) {
                // Find the target object and update its opposite reference
                guard var target = await resource.resolve(targetId) as? DynamicEObject else {
                    continue
                }
                let targetClass = target.eClass
                guard
                    let oppositeRef = targetClass.allReferences.first(where: {
                        $0.id == oppositeRefId
                    })
                else { continue }

                // Determine multiplicity from the opposite reference itself
                if oppositeRef.isMany {
                    // Multi-valued opposite
                    var oppositeArray = (target.eGet(oppositeRef) as? [EUUID]) ?? []
                    if add {
                        if !oppositeArray.contains(sourceId) {
                            oppositeArray.append(sourceId)
                        }
                    } else {
                        oppositeArray.removeAll { $0 == sourceId }
                    }
                    target.eSet(oppositeRef, oppositeArray)
                } else {
                    // Single-valued opposite
                    target.eSet(oppositeRef, add ? sourceId : nil)
                }

                // Update the object in its resource
                _ = await resource.add(target)
                return
            }
        }
    }

    // MARK: - Resource Factory Management

    /// Registers a resource factory for handling specific file extensions or URI patterns.
    ///
    /// - Parameters:
    ///   - factory: The factory to register.
    ///   - pattern: The file extension or URI pattern this factory handles.
    public func registerResourceFactory(_ factory: ResourceFactory, for pattern: String) {
        resourceFactories[pattern] = factory
    }

    /// Gets a resource factory for a given URI.
    ///
    /// - Parameter uri: The URI to find a factory for.
    /// - Returns: The matching factory, or `nil` if none found.
    public func getResourceFactory(for uri: String) -> ResourceFactory? {
        // Check for exact pattern matches first
        for (pattern, factory) in resourceFactories {
            if uri.hasSuffix(pattern) || uri.contains(pattern) {
                return factory
            }
        }

        return nil
    }

    // MARK: - Private Implementation

    /// Loads a resource using registered factories.
    ///
    /// Attempts to load a resource using registered resource factories.
    ///
    /// Converts the logical URI to a physical URI using the URI converter,
    /// then searches through registered factories to find one that can handle
    /// the resource format. If a suitable factory is found, it creates and
    /// loads the resource into this resource set.
    ///
    /// - Parameter uri: The logical URI of the resource to load.
    /// - Returns: The loaded resource, or `nil` if no factory can handle the URI format.
    private func loadResource(uri: String) -> Resource? {
        let physicalURI = convertURI(uri)

        guard let factory = getResourceFactory(for: physicalURI) else {
            return nil
        }

        do {
            let resource = try factory.createResource(uri: physicalURI, in: self)
            resources[uri] = resource
            // Note: ResourceSet reference set
            return resource
        } catch {
            // Loading failed - could log error here
            return nil
        }
    }

    /// Registers default resource factories for standard EMF serialisation formats.
    ///
    /// Sets up built-in factories for common resource types such as XMI and JSON.
    /// This method is called automatically when factories are first needed,
    /// providing sensible defaults without requiring explicit configuration.
    ///
    /// ## Registered Factories
    /// - XMI factory for `.xmi` and `.ecore` files
    /// - JSON factory for `.json` files
    /// - Generic factory for unknown formats (falls back to XMI)
    private func registerDefaultFactories() {
        // XMI factory would be registered here
        // JSON factory would be registered here
        // For now, we'll have placeholders
    }
}

// MARK: - Resource Factory Protocol

/// Protocol for factories that can create and load resources.
public protocol ResourceFactory: Sendable {
    /// Creates a resource from the specified URI.
    ///
    /// - Parameters:
    ///   - uri: The URI of the resource to create/load.
    ///   - resourceSet: The resource set that will own the resource.
    /// - Returns: The created resource.
    /// - Throws: An error if the resource cannot be created or loaded.
    func createResource(uri: String, in resourceSet: ResourceSet) throws -> Resource

    /// Checks if this factory can handle the specified URI.
    ///
    /// - Parameter uri: The URI to check.
    /// - Returns: `true` if this factory can handle the URI, `false` otherwise.
    func canHandle(uri: String) -> Bool
}

// MARK: - CustomStringConvertible

extension ResourceSet: CustomStringConvertible {
    /// A textual representation of this resource set.
    nonisolated public var description: String {
        return "ResourceSet"
    }
}
