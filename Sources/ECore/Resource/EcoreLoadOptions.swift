//
// EcoreLoadOptions.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
public import EMFBase
import Foundation

/// Options that govern how an Ecore document is loaded as a native metamodel.
///
/// The default options load as ``ResourceSet/loadEcoreResource(uri:)`` always has: a type
/// that cannot be found is replaced by a default type, and a document without a name is
/// rejected. As in EMF, a root package without a namespace URI or prefix loads in either
/// mode; the omission is reported in ``Resource/loadDiagnostics``.
///
/// ```swift
/// let options = EcoreLoadOptions(unresolvedReferences: .keepAsProxies, tolerant: true)
/// let resource = try await resourceSet.loadEcoreResource(uri: uri, options: options)
/// ```
public struct EcoreLoadOptions: Sendable, Hashable {
    /// How a reference to a classifier that cannot be found is loaded.
    public enum UnresolvedReferences: Sendable, Hashable {
        /// The element receives a default type: `EString` for an attribute and `EObject` for a
        /// reference. The original reference is still written back unchanged.
        case useDefaults

        /// The element receives a placeholder classifier named after the target of the reference.
        ///
        /// The reference is written back exactly as it was read, and the constraint
        /// `EveryProxyResolves` of the validator reports it.
        case keepAsProxies
    }

    /// How a reference to a classifier that cannot be found is loaded.
    public var unresolvedReferences: UnresolvedReferences

    /// Whether a document that lacks a name is loaded nonetheless.
    ///
    /// A missing package name is then reported in ``Resource/loadDiagnostics`` instead of
    /// aborting the load, and an element without a name is loaded with an empty name. In
    /// tolerant mode, a missing namespace URI or prefix of a root package is reported as an
    /// error; otherwise it is reported as a warning.
    public var tolerant: Bool

    /// How a metamodel in KM3 is read.
    ///
    /// ``ModelIO`` reads KM3 documents, including the metamodels it registers, with these
    /// options. By default, the primitive types of KM3 stand for the built-in Ecore data
    /// types; ``KM3ReadOptions/declaredDataTypes`` keeps every declared data type instead.
    public var km3Options: KM3ReadOptions

    /// How a metamodel is imported from an ASDL description.
    ///
    /// ``ModelIO`` reads ASDL documents with these options, which supply the package name,
    /// namespace URI and prefix where a description has none, and the mapping of ASDL types.
    public var asdlOptions: ASDLImportOptions

    /// How a metamodel is inferred from a Langium grammar.
    ///
    /// ``ModelIO`` reads Langium grammars with these options, which supply the package name,
    /// namespace URI and prefix where a grammar has none.
    public var langiumOptions: LangiumImportOptions

    /// How the generated packages of an Xtext grammar are imported.
    ///
    /// ``ModelIO`` reads Xtext grammars with these options, which can override the name,
    /// namespace URI and prefix of the generated package.
    public var xtextOptions: XtextImportOptions

    /// How a metamodel is imported from an SDF3 syntax definition or a Stratego signature.
    ///
    /// ``ModelIO`` reads SDF3 documents with these options, which supply the package name,
    /// namespace URI and prefix where a module has none.
    public var sdf3Options: SDF3ImportOptions

    /// The encoding in which documents in text formats are read, or `nil` to detect it.
    ///
    /// It applies to the metamodels that ``ModelIO`` registers and to every document whose
    /// ``ModelIO/LoadOptions`` name no encoding of their own (see
    /// ``ModelFormatReadRequest/encoding``). Without an encoding, a text document is read as
    /// UTF-8 and, if it is not valid UTF-8, as ISO-8859-1 with a warning (see `DecodedText`);
    /// with one, it is read in that encoding alone, and bytes that are not valid in it are
    /// an error. XMI, Ecore, EMOF, UML and JSON documents are decoded as their own rules
    /// prescribe and ignore it.
    public var textEncoding: TextEncoding?

    /// The documents that stand for URIs which do not name them, such as namespace URIs.
    ///
    /// Each entry maps a logical URI to the physical URI of the document that is read in its
    /// place, such as the namespace URI `http://example.org/base` to the `file:` URI of
    /// `base.ecore`, so that a reference to `http://example.org/base#//Named` resolves in that
    /// document. A logical URI that ends with `/` maps every URI that starts with it. Before a
    /// metamodel is loaded with these options, the entries are added to the URI map of the
    /// resource set (see ``ResourceSet/mapURI(from:to:)``), where they replace earlier entries
    /// for the same logical URIs.
    public var uriMap: [String: String]

    /// Creates load options.
    ///
    /// - Parameters:
    ///   - unresolvedReferences: How unresolved classifier references load (default: ``UnresolvedReferences/useDefaults``).
    ///   - tolerant: Whether missing names are reported instead of aborting the load (default: `false`).
    ///   - km3Options: How a metamodel in KM3 is read (default: ``KM3ReadOptions/standard``).
    ///   - asdlOptions: How a metamodel is imported from ASDL (default options).
    ///   - langiumOptions: How a metamodel is inferred from a Langium grammar (default options).
    ///   - xtextOptions: How the packages of an Xtext grammar are imported (default options).
    ///   - sdf3Options: How a metamodel is imported from SDF3 (default options).
    ///   - textEncoding: The encoding of documents in text formats, or `nil` (the default) to
    ///     detect it.
    ///   - uriMap: The physical URI of the document that stands for each logical URI (default:
    ///     none).
    public init(
        unresolvedReferences: UnresolvedReferences = .useDefaults, tolerant: Bool = false,
        km3Options: KM3ReadOptions = .standard, asdlOptions: ASDLImportOptions = ASDLImportOptions(),
        langiumOptions: LangiumImportOptions = LangiumImportOptions(),
        xtextOptions: XtextImportOptions = XtextImportOptions(), sdf3Options: SDF3ImportOptions = SDF3ImportOptions(),
        textEncoding: TextEncoding? = nil, uriMap: [String: String] = [:]
    ) {
        self.unresolvedReferences = unresolvedReferences
        self.tolerant = tolerant
        self.km3Options = km3Options
        self.asdlOptions = asdlOptions
        self.langiumOptions = langiumOptions
        self.xtextOptions = xtextOptions
        self.sdf3Options = sdf3Options
        self.textEncoding = textEncoding
        self.uriMap = uriMap
    }

    /// The namespace from which the identifiers of placeholder classifiers derive.
    static let placeholderNamespace = EUUID(uuidString: "5C0E0D2A-6A1F-4B7E-9C57-0F3E1B2A4D68") ?? EUUID()
}

/// The diagnostic codes that loading an Ecore document can report.
public enum EcoreLoadDiagnostic {
    /// A package has no name.
    public static let missingPackageName = "ecore.load.missingPackageName"
    /// A package has no namespace URI.
    public static let missingNamespaceURI = "ecore.load.missingNamespaceURI"
    /// A package has no namespace prefix.
    public static let missingNamespacePrefix = "ecore.load.missingNamespacePrefix"
    /// A named element has no name.
    public static let missingElementName = "ecore.load.missingElementName"
    /// A package without a namespace URI is registered under its name.
    public static let registeredUnderName = "ecore.load.registeredUnderName"
    /// References to elements of another document cannot be resolved.
    ///
    /// One warning in the ``Resource/loadDiagnostics`` of a document reports all the
    /// references of the document to one other document that cannot be resolved: it names the
    /// other document, the number of references, the first element that holds one, and why
    /// they stay unresolved. The warning lists every reference as a ``SourceDiagnostic/related``
    /// diagnostic of severity ``DiagnosticSeverity/information``, which names the element and
    /// the feature that hold it and its target, for reports that show details.
    public static let unresolvedReference = "ecore.load.unresolvedReference"

    /// References to elements of a remote document cannot be resolved because remote
    /// loading is not allowed.
    ///
    /// The warning has the form of a warning with the code ``unresolvedReference``, and is
    /// distinguished so that a tool can advise how to allow remote loading.
    public static let remoteDocumentNotRead = "ecore.load.remoteDocumentNotRead"

    /// Two metamodel documents of a load have root packages with the same namespace URI.
    ///
    /// The warning appears in the ``Resource/loadDiagnostics`` of the later document and
    /// names both documents; the package of the first is the one that the namespace URI
    /// stands for (see ``ResourceSet/mapNamespaceURIs(ofMetamodelsAt:)``).
    public static let duplicateNamespace = "ecore.load.duplicateNamespace"

    /// A document that refers to documents that refer back to it could not be converted again.
    ///
    /// The document keeps the packages of its first conversion, whose references to the
    /// documents that were still being loaded stay unresolved.
    public static let reconversionFailed = "ecore.load.reconversionFailed"

    /// The short phrases that say why references to a document stay unresolved.
    enum Reason {
        /// The reason for a reference from a remote document to a local one.
        static let localDocumentFromRemote = "a remote document may not refer to a local document"

        /// The reason for a reference from a remote document to a file on another host.
        static let networkFileFromRemote = "a remote document may not refer to a file on another host"

        /// The reason for a reference to an element that its document does not hold.
        static let noSuchElement = "the document holds no element that the reference names"

        /// The reason for a reference to a document that is not a metamodel.
        static let notAMetamodel = "the document is not a metamodel"

        /// The reason for a reference to a document that could not be read for no known reason.
        static let unreadable = "the document cannot be read"

        /// The reason for a reference to a document that could be read but not loaded.
        static let unloadable = "the document cannot be loaded as a metamodel"

        /// The reason for a reference to a document that does not exist.
        static let missing = "the document does not exist"

        /// The phrase that says why a document failed to load.
        ///
        /// - Parameter error: The error of the load.
        /// - Returns: The failure reason of a ``URIHandlerError`` or ``URIMapError``, such as
        ///   `HTTP status 404`, without the user information of any URI; for an error of the
        ///   file system, whether the document does not exist or cannot be read; and for any
        ///   other error, which the reader of the document raises, that the document cannot be
        ///   loaded as a metamodel.
        static func phrase(for error: any Error) -> String {
            if let reason = (error as? any LocalizedError)?.failureReason, error is URIHandlerError || error is URIMapError {
                return DocumentLocation.redactingUserInformation(in: reason)
            }
            let cocoa = error as NSError
            guard cocoa.domain == NSCocoaErrorDomain || cocoa.domain == NSPOSIXErrorDomain else { return unloadable }
            if [CocoaError.fileReadNoSuchFile.rawValue, CocoaError.fileNoSuchFile.rawValue].contains(cocoa.code)
                || (cocoa.domain == NSPOSIXErrorDomain && cocoa.code == Int(ENOENT))
            {
                return missing
            }
            return unreadable
        }
    }

    /// The separator between the names of an element and of the elements that contain it.
    static let qualifiedNameSeparator = "::"

    /// The warning that a root package has no namespace URI or prefix.
    ///
    /// As in EMF, such a package loads with an empty value and is not registered under a
    /// namespace; the constraint `WellFormedNsURI` of the validator reports a missing URI.
    ///
    /// - Parameters:
    ///   - feature: ``EcoreFeatureName/nsURI`` or ``EcoreFeatureName/nsPrefix``.
    ///   - package: The name of the package.
    ///   - document: The URI of the document.
    /// - Returns: A warning with ``missingNamespaceURI`` or ``missingNamespacePrefix`` as its code.
    static func missingNamespace(_ feature: EcoreFeatureName, package: String, document: String) -> SourceDiagnostic {
        SourceDiagnostic(
            severity: .warning, code: feature == .nsURI ? missingNamespaceURI : missingNamespacePrefix,
            message: "The package '\(package)' has no '\(feature.rawValue)' and is not registered under a namespace",
            document: document)
    }

    /// The warning that a root package without a namespace URI is registered under its name.
    ///
    /// As the ATL tool chain does, ``ModelIO`` registers a root package of a text metamodel,
    /// such as KM3, that has no namespace URI under its name with the resource set, so that
    /// documents of the same load can refer to it. The package itself keeps its empty URI,
    /// which the constraint `WellFormedNsURI` of the validator reports as in EMF, and the
    /// warning says so.
    ///
    /// - Parameters:
    ///   - package: The name of the package.
    ///   - document: The URI of the document.
    /// - Returns: A warning with ``registeredUnderName`` as its code.
    static func registeredUnderNameWarning(package: String, document: String) -> SourceDiagnostic {
        SourceDiagnostic(
            severity: .warning, code: registeredUnderName,
            message: "The package '\(package)' has no '\(EcoreFeatureName.nsURI.rawValue)' "
                + "and is registered under its name in this resource set only; its '\(EcoreFeatureName.nsURI.rawValue)' "
                + "stays empty, which validation reports as an error",
            document: document)
    }

    /// The detail that one reference to an element of another document cannot be resolved.
    ///
    /// The document of the target cannot be read, is not a metamodel, or holds no element
    /// that the fragment of the reference identifies. The element is loaded without the
    /// target: a type is replaced as ``EcoreLoadOptions/unresolvedReferences`` says, and a
    /// supertype or exception is left out.
    ///
    /// - Parameters:
    ///   - element: The qualified name of the element that holds the reference, such as
    ///     `shapes::Shape::tags`.
    ///   - feature: The name of the feature that holds the reference, such as `eSuperTypes`.
    ///   - target: The URI of the target, with its fragment.
    ///   - document: The URI of the document that holds the element.
    /// - Returns: Information with ``unresolvedReference`` as its code, whose target is shown
    ///   without user information.
    static func unresolvedReferenceDetail(
        element: String, feature: String, target: String, document: String
    ) -> SourceDiagnostic {
        SourceDiagnostic(
            severity: .information, code: unresolvedReference,
            message: "The reference in '\(feature)' of '\(element)' to "
                + "'\(DocumentLocation.redactingUserInformation(in: target))' cannot be resolved",
            document: document)
    }

    /// The warning that the references of a document to another document cannot be resolved.
    ///
    /// - Parameters:
    ///   - target: The URI of the other document.
    ///   - details: The detail of each reference, in document order, as
    ///     ``unresolvedReferenceDetail(element:feature:target:document:)`` gives it.
    ///   - first: The feature and the qualified name of the element that holds the first
    ///     reference.
    ///   - reason: Why the references stay unresolved, such as `HTTP status 404`.
    ///   - remoteLoadingRefused: Whether the document was not read because remote loading is
    ///     not allowed.
    ///   - document: The URI of the document that holds the references.
    /// - Returns: A warning with ``remoteDocumentNotRead`` as its code if remote loading was
    ///   refused, else with ``unresolvedReference``, which lists the details as related
    ///   diagnostics.
    static func unresolvedDocumentWarning(
        target: String, details: [SourceDiagnostic], first: (feature: String, element: String), reason: String,
        remoteLoadingRefused: Bool, document: String
    ) -> SourceDiagnostic {
        let count = details.count == 1 ? "1 reference" : "\(details.count) references"
        return SourceDiagnostic(
            severity: .warning, code: remoteLoadingRefused ? remoteDocumentNotRead : unresolvedReference,
            message: "\(count) to '\(DocumentLocation.redactingUserInformation(in: target))' cannot be resolved, "
                + "the first in '\(first.feature)' of '\(first.element)': \(reason)",
            document: document, related: details)
    }

    /// The warning that a document has a root package of a namespace URI that an earlier
    /// document has already.
    ///
    /// - Parameters:
    ///   - namespace: The namespace URI.
    ///   - document: The URI of the later document.
    ///   - firstDocument: The URI of the earlier document, whose package the namespace URI
    ///     stands for.
    /// - Returns: A warning with ``duplicateNamespace`` as its code.
    static func duplicateNamespaceWarning(_ namespace: String, document: String, firstDocument: String) -> SourceDiagnostic {
        SourceDiagnostic(
            severity: .warning, code: duplicateNamespace,
            message: "The namespace URI '\(namespace)' of a package of '\(displayName(of: document))' is also that of "
                + "a package of '\(displayName(of: firstDocument))', which is used for it",
            document: document)
    }

    /// The warning that a document could not be converted again once the documents that it
    /// refers to were available.
    ///
    /// - Parameters:
    ///   - document: The URI of the document.
    ///   - error: The error of the conversion.
    /// - Returns: A warning with ``reconversionFailed`` as its code.
    static func reconversionFailedWarning(document: String, error: any Error) -> SourceDiagnostic {
        SourceDiagnostic(
            severity: .warning, code: reconversionFailed,
            message: "The references of '\(displayName(of: document))' to documents that refer back to it stay "
                + "unresolved: \(DocumentLocation.redactingUserInformation(in: String(describing: error)))",
            document: document)
    }

    /// The name under which a document is shown in a message.
    ///
    /// - Parameter document: The URI of the document.
    /// - Returns: The path of a file URI, or the URI without user information.
    static func displayName(of document: String) -> String {
        if let url = URL(string: document), url.isFileURL { return url.path }
        return DocumentLocation.redactingUserInformation(in: document)
    }
}
