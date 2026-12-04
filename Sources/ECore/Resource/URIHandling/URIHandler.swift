//
// URIHandler.swift
// ECore
//
//  Created by Rene Hexel on 5/10/2026.
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation

/// Reads and writes the documents that URIs name.
///
/// A resource set asks its handlers, in order, for the first one that can handle a URI and
/// uses it to read documents (for loading, including documents that other documents refer
/// to) and to write them (for saving). Hosts without a file system, such as sandboxed
/// applications and browsers, install handlers that serve documents from memory or from
/// their own storage.
///
/// Handlers receive the physical URI: the URI after the mappings of the resource set have
/// been applied.
public protocol URIHandler: Sendable {
    /// Whether this handler serves the URI.
    ///
    /// - Parameter uri: The physical URI of a document.
    /// - Returns: `true` if this handler reads and writes the document.
    func canHandle(_ uri: String) -> Bool

    /// Reads the document that a URI names.
    ///
    /// - Parameter uri: The physical URI of the document.
    /// - Returns: The bytes of the document.
    /// - Throws: An error if the document cannot be read.
    func read(_ uri: String) async throws -> Data

    /// Writes the document that a URI names.
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The physical URI of the document.
    /// - Throws: An error if the document cannot be written.
    func write(_ data: Data, to uri: String) async throws

    /// Whether the document that a URI names exists.
    ///
    /// - Parameter uri: The physical URI of the document.
    /// - Returns: `true` if the document can be read.
    func exists(_ uri: String) async -> Bool
}

/// The ways in which reading and writing through URI handlers fails.
public enum URIHandlerError: Error, Sendable, Equatable {
    /// The URI is not a valid location for the handler.
    case invalidURI(String)

    /// No document exists at the URI.
    case notFound(String)

    /// The handler failed to read the document at the URI.
    ///
    /// The associated values are the URI and a description of the underlying failure.
    case readFailed(String, String)

    /// The handler failed to write the document at the URI.
    ///
    /// The associated values are the URI and a description of the underlying failure.
    case writeFailed(String, String)

    /// The URI names a remote document, and remote loading is disabled.
    ///
    /// The file handler that a resource set falls back to reads only files. A document of
    /// another scheme, such as `http:` or `https:`, is read only through a handler that allows
    /// it, such as ``RemoteURIHandler`` (see ``ResourceSet/allowRemoteLoading(through:)`` and
    /// ``RemoteLoading``). The associated value is the URI.
    case remoteLoadingDisabled(String)

    /// The server answered the request for a document with a status other than success.
    ///
    /// A remote handler reads a document only if the server reports success, a status from
    /// 200 to 299; a redirect that the handler does not follow, a missing document or a
    /// failure of the server is reported with its status instead of being read as the
    /// document. The associated values are the URI and the status.
    case unsuccessfulStatus(String, Int)

    /// The request for a document took longer than the timeout of the handler.
    ///
    /// A remote handler gives up on a server that does not answer within its
    /// ``RemoteURIHandler/timeout``, so that a load never waits indefinitely. The associated
    /// value is the URI.
    case timedOut(String)

    /// The response for a document carries more bytes than the handler accepts.
    ///
    /// A remote handler refuses a response larger than its
    /// ``RemoteURIHandler/maximumResponseSize``, and its network transport stops such a
    /// response as soon as it learns its size. The associated values are the URI and the
    /// limit in bytes.
    case responseTooLarge(String, Int)

    /// The server redirected the request for a document to a location that the handler does
    /// not follow.
    ///
    /// A remote handler follows no redirect from `https:` to another scheme, to a scheme that
    /// it does not serve, or to a file. The associated values are the URI and the location to
    /// which the server redirected it.
    case redirectRefused(String, String)

    /// The server redirected the request for a document more often than the handler allows.
    ///
    /// A remote handler follows at most ``RemoteURIHandler/maximumRedirects`` redirects for a
    /// document, so that a redirect loop ends. The associated values are the URI and the limit.
    case tooManyRedirects(String, Int)

    /// The URI has a scheme that no handler of the resource set reads.
    ///
    /// The file handler that a resource set falls back to reports a URI whose scheme neither
    /// it nor remote loading reads, such as `urn:` or `platform:`, with this error rather than
    /// with ``remoteLoadingDisabled(_:)``, since allowing remote loading would not read it
    /// either; a handler that serves the scheme must be installed instead (see
    /// ``ResourceSet/setURIHandlers(_:)``). The associated value is the URI.
    case unsupportedScheme(String)

    /// The error with the user information of every URI that it names removed.
    ///
    /// Every URI and description in the associated values passes through
    /// ``DocumentLocation/redactingUserInformation(in:)``.
    var redactingUserInformation: URIHandlerError {
        let redact = DocumentLocation.redactingUserInformation(in:)
        switch self {
        case .invalidURI(let uri): return .invalidURI(redact(uri))
        case .notFound(let uri): return .notFound(redact(uri))
        case .readFailed(let uri, let reason): return .readFailed(redact(uri), redact(reason))
        case .writeFailed(let uri, let reason): return .writeFailed(redact(uri), redact(reason))
        case .remoteLoadingDisabled(let uri): return .remoteLoadingDisabled(redact(uri))
        case .unsuccessfulStatus(let uri, let status): return .unsuccessfulStatus(redact(uri), status)
        case .timedOut(let uri): return .timedOut(redact(uri))
        case .responseTooLarge(let uri, let limit): return .responseTooLarge(redact(uri), limit)
        case .redirectRefused(let uri, let target): return .redirectRefused(redact(uri), redact(target))
        case .tooManyRedirects(let uri, let limit): return .tooManyRedirects(redact(uri), limit)
        case .unsupportedScheme(let uri): return .unsupportedScheme(redact(uri))
        }
    }
}

extension URIHandlerError: CustomStringConvertible {
    /// A sentence that names the URI and explains the failure.
    ///
    /// The sentence names every URI without its user information (see
    /// ``DocumentLocation/redactingUserInformation(in:)``), so that credentials in a URI are
    /// never echoed, even if the error carries them.
    public var description: String {
        let sentence: String
        switch self {
        case .invalidURI(let uri): sentence = "The URI \(uri) is not valid"
        case .notFound(let uri): sentence = "No document exists at \(uri)"
        case .readFailed(let uri, let reason): sentence = "The document at \(uri) cannot be read: \(reason)"
        case .writeFailed(let uri, let reason): sentence = "The document at \(uri) cannot be written: \(reason)"
        case .remoteLoadingDisabled(let uri): sentence = "Remote loading is disabled: \(uri) is not read"
        case .unsuccessfulStatus(let uri, let status): sentence = "The request for \(uri) failed with status \(status)"
        case .timedOut(let uri): sentence = "The request for \(uri) timed out"
        case .responseTooLarge(let uri, let limit): sentence = "The response for \(uri) exceeds \(limit) bytes"
        case .redirectRefused(let uri, let target):
            sentence = "The request for \(uri) was redirected to \(target), which is not allowed"
        case .tooManyRedirects(let uri, let limit):
            sentence = "The request for \(uri) was redirected more than \(limit) times"
        case .unsupportedScheme(let uri):
            sentence = "No handler reads \(Self.schemeName(of: uri)): URIs such as \(uri)"
        }
        return DocumentLocation.redactingUserInformation(in: sentence)
    }
}

extension URIHandlerError: LocalizedError {
    /// A sentence that names the URI and explains the failure.
    ///
    /// It is the ``description`` of the error, which names no user information of a URI.
    public var errorDescription: String? { description }

    /// A short phrase in lowercase that says why the document was not read or written.
    ///
    /// The phrase names no URI, so that a message about a document can name the document
    /// itself and add the phrase, such as `remote loading is not allowed` or `HTTP status 404`.
    public var failureReason: String? {
        switch self {
        case .invalidURI: return "the URI is not valid"
        case .notFound: return "the document does not exist"
        case .readFailed: return "the document cannot be read"
        case .writeFailed: return "the document cannot be written"
        case .remoteLoadingDisabled: return "remote loading is not allowed"
        case .unsuccessfulStatus(_, let status): return "HTTP status \(status)"
        case .timedOut: return "timed out"
        case .responseTooLarge(_, let limit): return "the response exceeds \(limit) bytes"
        case .redirectRefused(_, let target):
            let scheme = DocumentLocation.scheme(of: target) ?? Self.invalidLocation
            return "a redirect to \(scheme) is not allowed"
        case .tooManyRedirects: return "too many redirects"
        case .unsupportedScheme(let uri): return "no handler reads \(Self.schemeName(of: uri)): URIs"
        }
    }

    /// The name that ``failureReason`` gives the target of a redirect that has no scheme.
    static let invalidLocation = "an invalid location"

    /// The scheme of a URI as a message names it.
    ///
    /// - Parameter uri: The URI.
    /// - Returns: The scheme in lowercase, or the URI itself if it has no scheme.
    static func schemeName(of uri: String) -> String {
        DocumentLocation.scheme(of: uri) ?? uri
    }
}

// MARK: - File handler

/// Reads and writes documents in the file system.
///
/// This is the handler that a resource set falls back to when no installed handler serves a
/// URI. It handles URIs without a scheme, paths that start with the letter of a drive and
/// `file:` URIs that name local files (see ``DocumentLocation/isLocal(_:)-(String)``). It never
/// reads a document of another scheme, such as `http:` or `https:`, and fails with
/// ``URIHandlerError/remoteLoadingDisabled(_:)`` instead, so that loading makes no network
/// connection unless remote loading is allowed (see ``RemoteURIHandler``). A file on another
/// host, such as `file://server/share/base.ecore` or `\\server\share\base.ecore`, is read
/// only by a handler that allows network locations (see ``allowsNetworkLocations``), which a
/// resource set uses where remote loading is allowed.
public struct FileURIHandler: URIHandler {
    /// The scheme of file URIs.
    ///
    /// It is ``DocumentLocation/fileScheme``, so that the handler and every other reader agree
    /// on which locations are files.
    public static let scheme = DocumentLocation.fileScheme

    /// Whether the handler reads files on other hosts.
    ///
    /// Reading a file on another host, such as `file://server/share/base.ecore` or a UNC path
    /// (see ``DocumentLocation/isNetworkLocation(_:)``), opens a network connection, so a
    /// handler reads such a file only if it allows network locations. A resource set uses
    /// such a handler where remote loading is allowed (see
    /// ``ResourceSet/allowsRemoteLoading``); otherwise reading such a file fails with
    /// ``URIHandlerError/remoteLoadingDisabled(_:)``.
    public let allowsNetworkLocations: Bool

    /// Creates a file handler that reads only local files.
    ///
    /// The handler refuses files on other hosts (see ``allowsNetworkLocations``).
    public init() {
        self.init(allowsNetworkLocations: false)
    }

    /// Creates a file handler that may read files on other hosts.
    ///
    /// Only a host that allows remote loading should create a handler that allows network
    /// locations, since reading such a file opens a network connection.
    ///
    /// - Parameter allowsNetworkLocations: Whether the handler reads files on other hosts,
    ///   such as `file://server/share/base.ecore`, as well as local files.
    public init(allowsNetworkLocations: Bool) {
        self.allowsNetworkLocations = allowsNetworkLocations
    }

    /// Whether the handler serves the URI.
    ///
    /// The handler serves every URI that ``DocumentLocation/isLocal(_:)-(String)`` calls
    /// local, so that a path that starts with the letter of a drive is a file as well, and, if
    /// it allows network locations, every URI that ``DocumentLocation/isNetworkLocation(_:)``
    /// calls a file on another host.
    ///
    /// - Parameter uri: The URI to test.
    /// - Returns: `true` for `file:` URIs of local files, URIs without a scheme and paths
    ///   that start with the letter of a drive, and, if ``allowsNetworkLocations`` is `true`,
    ///   for files on other hosts; `false` for every other URI.
    public func canHandle(_ uri: String) -> Bool {
        DocumentLocation.isLocal(uri) || (allowsNetworkLocations && DocumentLocation.isNetworkLocation(uri))
    }

    /// Reads a file.
    ///
    /// A URI that the handler does not serve (see ``canHandle(_:)``) is refused before
    /// anything is read, so that reading it makes no network connection. A path that starts
    /// with the letter of a drive or is a UNC path is read as a path of the platform.
    ///
    /// - Parameter uri: The URI of the file.
    /// - Returns: The contents of the file.
    /// - Throws: ``URIHandlerError/remoteLoadingDisabled(_:)`` if the handler does not serve
    ///   the URI and remote loading would read it, as for a URI of one of the
    ///   ``RemoteURIHandler/defaultSchemes`` or a file on another host that the handler does
    ///   not allow, ``URIHandlerError/unsupportedScheme(_:)`` for a URI of any other scheme,
    ///   both with the URI without its user information, ``URIHandlerError/invalidURI(_:)`` if
    ///   the URI is malformed, or the error that reading the file raises.
    public func read(_ uri: String) async throws -> Data {
        guard canHandle(uri) else {
            let redacted = DocumentLocation.redactingUserInformation(in: uri)
            guard Self.remoteLoadingReads(uri) else { throw URIHandlerError.unsupportedScheme(redacted) }
            throw URIHandlerError.remoteLoadingDisabled(redacted)
        }
        return try Data(contentsOf: try location(of: uri))
    }

    /// Whether allowing remote loading would read a URI.
    ///
    /// - Parameter uri: A URI that names no local file.
    /// - Returns: `true` for a file on another host and for a URI of one of the
    ///   ``RemoteURIHandler/defaultSchemes``.
    static func remoteLoadingReads(_ uri: String) -> Bool {
        if DocumentLocation.isNetworkLocation(uri) { return true }
        return DocumentLocation.scheme(of: uri).map(RemoteURIHandler.defaultSchemes.contains) ?? false
    }

    /// Writes a file, using atomic replacement where the runtime supports it.
    ///
    /// The file is written wherever the URI names it, including on another host, since the
    /// caller chooses where a document is saved.
    ///
    /// - Parameters:
    ///   - data: The contents of the file.
    ///   - uri: The URI of the file.
    /// - Throws: ``URIHandlerError/invalidURI(_:)`` if the URI is malformed, or the error
    ///   that writing the file raises.
    public func write(_ data: Data, to uri: String) async throws {
        try data.write(to: try location(of: uri), options: Self.writingOptions)
    }

    /// The file-writing mode supported by the runtime.
    ///
    /// Native runtimes replace files atomically. WASI writes directly to its available
    /// file system without requiring a temporary directory.
    public static var writesAtomically: Bool {
        #if os(WASI)
        false
        #else
        true
        #endif
    }

    /// Data write options for this runtime.
    static var writingOptions: Data.WritingOptions {
        #if os(WASI)
        []
        #else
        .atomic
        #endif
    }

    /// Whether a file exists.
    ///
    /// A URI that the handler does not serve (see ``canHandle(_:)``) names no file that the
    /// handler can read, so nothing is looked up for it.
    ///
    /// - Parameter uri: The URI of the file.
    /// - Returns: `true` if the handler serves the URI and a file exists at it.
    public func exists(_ uri: String) async -> Bool {
        guard canHandle(uri), let url = try? location(of: uri), url.isFileURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// The location that a URI names.
    ///
    /// A path that starts with the letter of a drive, such as `C:\models\base.ecore`, or that
    /// is a UNC path is a path of the platform rather than a URI, so it names the file at that
    /// path; any other URI is parsed as a URL.
    ///
    /// - Parameter uri: The URI or path.
    /// - Returns: The location.
    /// - Throws: ``URIHandlerError/invalidURI(_:)`` if the URI is malformed.
    private func location(of uri: String) throws -> URL {
        if DocumentLocation.scheme(of: uri) == nil, Self.isPlatformPath(uri) {
            return URL(fileURLWithPath: uri)
        }
        guard let url = URL(string: uri) else {
            throw URIHandlerError.invalidURI(DocumentLocation.redactingUserInformation(in: uri))
        }
        return url
    }

    /// The character that follows the letter of a drive.
    static let driveTerminator: Character = ":"

    /// Whether a reference without a scheme is a path of the platform rather than a URI.
    ///
    /// - Parameter reference: A reference without a scheme.
    /// - Returns: `true` for a path that starts with the letter of a drive followed by a
    ///   colon, and for a UNC path.
    static func isPlatformPath(_ reference: String) -> Bool {
        var characters = reference.makeIterator()
        if let letter = characters.next(), letter.isASCII, letter.isLetter, characters.next() == driveTerminator {
            return true
        }
        return DocumentLocation.isNetworkLocation(reference)
    }
}

// MARK: - In-memory handler

/// Serves documents from a dictionary held in memory.
///
/// Tests, browsers, and sandboxed applications seed the handler with the text of their
/// documents and load models from them without touching the file system. Writing a
/// document stores it in the dictionary.
public actor InMemoryURIHandler: URIHandler {
    /// The scheme that this handler is restricted to, or `nil` if it serves every URI.
    public nonisolated let scheme: String?

    /// The documents, by URI.
    private var documents: [String: Data]

    /// Creates a handler.
    ///
    /// - Parameters:
    ///   - documents: The initial documents, by URI.
    ///   - scheme: The scheme of the URIs that the handler serves (for example `memory`),
    ///     or `nil` (the default) to serve every URI. A handler that serves every URI
    ///     reports a missing document as ``URIHandlerError/notFound(_:)`` instead of
    ///     leaving it to the next handler.
    public init(documents: [String: Data] = [:], scheme: String? = nil) {
        self.documents = documents
        self.scheme = scheme
    }

    /// Creates a handler from the text of its documents.
    ///
    /// - Parameters:
    ///   - texts: The initial documents as UTF-8 text, by URI.
    ///   - scheme: The scheme of the URIs that the handler serves, or `nil` for all.
    public init(texts: [String: String], scheme: String? = nil) {
        self.init(documents: texts.mapValues { Data($0.utf8) }, scheme: scheme)
    }

    /// Whether the handler serves the URI.
    ///
    /// - Parameter uri: The URI to test.
    /// - Returns: `true` if the handler has no scheme restriction or the URI has its scheme.
    public nonisolated func canHandle(_ uri: String) -> Bool {
        guard let scheme else { return true }
        return URL(string: uri)?.scheme?.lowercased() == scheme.lowercased()
    }

    /// Reads a document.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The bytes of the document.
    /// - Throws: ``URIHandlerError/notFound(_:)`` if there is no such document.
    public func read(_ uri: String) async throws -> Data {
        guard let data = documents[uri] else { throw URIHandlerError.notFound(uri) }
        return data
    }

    /// Stores a document, replacing any document at the URI.
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The URI of the document.
    public func write(_ data: Data, to uri: String) async {
        documents[uri] = data
    }

    /// Whether a document exists.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: `true` if the handler holds a document at the URI.
    public func exists(_ uri: String) async -> Bool {
        documents[uri] != nil
    }

    /// The URIs of the documents held, in ascending order.
    public var uris: [String] {
        documents.keys.sorted()
    }

    /// Stores a document from text.
    ///
    /// - Parameters:
    ///   - text: The UTF-8 text of the document.
    ///   - uri: The URI of the document.
    public func set(_ text: String, for uri: String) {
        documents[uri] = Data(text.utf8)
    }

    /// The text of a document.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The document decoded as UTF-8, or `nil` if there is no such document or it
    ///   is not valid UTF-8.
    public func text(for uri: String) -> String? {
        documents[uri].flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Removes a document.
    ///
    /// - Parameter uri: The URI of the document.
    public func remove(_ uri: String) {
        documents.removeValue(forKey: uri)
    }
}

// MARK: - Closure handler

/// Delegates reading, writing, and existence checks to closures that a host supplies.
///
/// A host that stores documents somewhere else (a database, a document picker, the network
/// of a browser) supplies closures instead of implementing the protocol.
public struct ClosureURIHandler: URIHandler {
    /// The closure that tells whether the handler serves a URI.
    private let handles: @Sendable (String) -> Bool

    /// The closure that reads a document.
    private let reader: @Sendable (String) async throws -> Data

    /// The closure that writes a document.
    private let writer: @Sendable (Data, String) async throws -> Void

    /// The closure that tells whether a document exists.
    private let existence: @Sendable (String) async -> Bool

    /// Creates a handler from closures.
    ///
    /// - Parameters:
    ///   - canHandle: Whether the handler serves a URI (default: every URI).
    ///   - read: Reads a document.
    ///   - write: Writes a document (default: fails with ``URIHandlerError/writeFailed(_:_:)``).
    ///   - exists: Whether a document exists (default: tries to read it).
    public init(
        canHandle: @escaping @Sendable (String) -> Bool = { _ in true },
        read: @escaping @Sendable (String) async throws -> Data,
        write: (@Sendable (Data, String) async throws -> Void)? = nil,
        exists: (@Sendable (String) async -> Bool)? = nil
    ) {
        handles = canHandle
        reader = read
        writer =
            write ?? { _, uri in throw URIHandlerError.writeFailed(uri, "Writing is not supported") }
        existence = exists ?? { uri in (try? await read(uri)) != nil }
    }

    /// Whether the handler serves the URI.
    ///
    /// - Parameter uri: The URI to test.
    /// - Returns: The answer of the supplied closure.
    public func canHandle(_ uri: String) -> Bool { handles(uri) }

    /// Reads a document with the supplied closure.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The bytes of the document.
    /// - Throws: The error that the closure throws.
    public func read(_ uri: String) async throws -> Data { try await reader(uri) }

    /// Writes a document with the supplied closure.
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The URI of the document.
    /// - Throws: The error that the closure throws.
    public func write(_ data: Data, to uri: String) async throws { try await writer(data, uri) }

    /// Whether a document exists, according to the supplied closure.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The answer of the closure.
    public func exists(_ uri: String) async -> Bool { await existence(uri) }
}
