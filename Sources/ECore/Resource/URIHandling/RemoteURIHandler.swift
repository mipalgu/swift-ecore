//
// RemoteURIHandler.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

#if !os(WASI)
import Synchronization
#endif

/// Reads remote documents, such as those that `http:` and `https:` URIs name.
///
/// Resource sets read no remote document unless remote loading is allowed: the file handler
/// that they fall back to refuses every URI that does not name a local file (see
/// ``URIHandlerError/remoteLoadingDisabled(_:)``). A remote handler allows it, either for one
/// resource set, which installs it with ``ResourceSet/allowRemoteLoading(through:)`` or
/// ``ResourceSet/setURIHandlers(_:)``, or for every resource set that a task uses while an
/// operation runs (see ``RemoteLoading``). Where remote loading is allowed, a resource set also
/// reads files on other hosts, such as `file://server/share/base.ecore` (see
/// ``FileURIHandler/allowsNetworkLocations``).
///
/// The handler reads a document through its transport, which by default sends a request
/// over the network that gives up after the timeout of the handler. The handler follows
/// redirects itself: it resolves the location that a redirect names against the location
/// that was requested and sends a new request, but refuses a redirect from `https:` to any
/// other scheme, a redirect to a scheme that it does not serve, and a redirect to a file, and
/// gives up after ``maximumRedirects`` redirects. It refuses a response larger than
/// ``maximumResponseSize`` bytes. A response with a status other than success is reported as
/// ``URIHandlerError/unsuccessfulStatus(_:_:)`` and a request that times out as
/// ``URIHandlerError/timedOut(_:)``. No error of the handler names the user information of a
/// URI, such as a password. Whether a document exists is asked without downloading it where
/// the server allows. Another transport, such as one that serves documents from memory in
/// tests or that uses a session of the host application, can take the place of the network.
/// On a platform without networking the default transport refuses every request. The handler
/// does not write documents.
///
/// ```swift
/// let resourceSet = ResourceSet()
/// await resourceSet.allowRemoteLoading(through: RemoteURIHandler())
/// let resource = try await resourceSet.loadEcoreResource(uri: "https://example.org/base.ecore")
/// ```
public struct RemoteURIHandler: URIHandler {
    /// The kind of request that a handler sends.
    ///
    /// A handler reads a document with ``get`` and asks whether a document exists with
    /// ``head``, which transfers no document where the server supports it.
    public enum Method: String, Sendable, Hashable, CaseIterable {
        /// Requests the document.
        ///
        /// The response carries the bytes of the document.
        case get = "GET"

        /// Requests only the status and headers of the document.
        ///
        /// The response carries no document, so that asking whether a document exists costs
        /// no download.
        case head = "HEAD"
    }

    /// A request that a handler sends through its transport.
    ///
    /// The request names the document, the kind of request, how long the transport may take
    /// before it gives up and how many bytes the response may carry. A transport may serve it
    /// from anywhere, such as the network or memory. A transport does not follow redirects:
    /// it answers a redirect with its status and ``Response/location``, and the handler
    /// decides whether to follow it.
    public struct Request: Sendable, Hashable {
        /// The location of the document.
        ///
        /// It is the URI that the handler was asked for, after the resource set has applied
        /// its URI map, or the location that a redirect named.
        public var url: URL

        /// The kind of request.
        ///
        /// ``Method/get`` reads the document and ``Method/head`` asks whether it exists.
        public var method: Method

        /// The number of seconds after which the transport gives up.
        ///
        /// It is the ``RemoteURIHandler/timeout`` of the handler that sends the request.
        public var timeout: TimeInterval

        /// The largest number of bytes that the response may carry.
        ///
        /// It is the ``RemoteURIHandler/maximumResponseSize`` of the handler that sends the
        /// request. The handler refuses a larger response in any case; a transport can stop a
        /// larger response as soon as it learns its size, instead of receiving all of it.
        public var maximumResponseSize: Int

        /// Creates a request.
        ///
        /// The request asks for the document at a location with a method, and carries the
        /// limits within which the transport is to answer it.
        ///
        /// - Parameters:
        ///   - url: The location of the document.
        ///   - method: The kind of request.
        ///   - timeout: The number of seconds after which the transport gives up.
        ///   - maximumResponseSize: The largest number of bytes that the response may carry
        ///     (default ``RemoteURIHandler/defaultMaximumResponseSize``).
        public init(
            url: URL, method: Method, timeout: TimeInterval,
            maximumResponseSize: Int = RemoteURIHandler.defaultMaximumResponseSize
        ) {
            self.url = url
            self.method = method
            self.timeout = timeout
            self.maximumResponseSize = maximumResponseSize
        }
    }

    /// The answer of a transport to a request.
    ///
    /// The status tells the handler whether the request succeeded; the data are the bytes of
    /// the document for a successful ``Method/get`` request, and the location is the target of
    /// a redirect.
    public struct Response: Sendable, Hashable {
        /// The status of the response, or `nil` for a scheme that has no status.
        ///
        /// For HTTP, a status from 200 to 299 is success. A response without a status, as a
        /// transport for a scheme other than HTTP may give, counts as success.
        public var statusCode: Int?

        /// The bytes that the response carries.
        ///
        /// They are the document for a successful ``Method/get`` request, and are ignored for
        /// a ``Method/head`` request or a status other than success. They count against the
        /// ``RemoteURIHandler/maximumResponseSize`` of the handler in every response.
        public var data: Data

        /// The location to which a redirect leads, as the `Location` header names it.
        ///
        /// The handler follows a redirect (a status of 301, 302, 303, 307 or 308) only if the
        /// response names its location; the location may be relative to the location that was
        /// requested. It is `nil` for a response that is not a redirect.
        public var location: String?

        /// Creates a response.
        ///
        /// A transport creates a response for each request that it answers, with the status,
        /// the bytes and, for a redirect, the location of the target.
        ///
        /// - Parameters:
        ///   - statusCode: The status of the response, or `nil` for a scheme that has none.
        ///   - data: The bytes that the response carries (default: none).
        ///   - location: The location to which a redirect leads (default: none).
        public init(statusCode: Int?, data: Data = Data(), location: String? = nil) {
            self.statusCode = statusCode
            self.data = data
            self.location = location
        }
    }

    /// Sends a request and returns the response.
    ///
    /// The closure receives each request of the handler and returns the response, or throws
    /// an error that explains why the request failed. It does not follow redirects, and it
    /// throws `URLError(.timedOut)` or ``URIHandlerError/timedOut(_:)`` if the request takes
    /// longer than its timeout.
    public typealias Transport = @Sendable (Request) async throws -> Response

    /// The scheme of HTTP URIs.
    ///
    /// A handler follows a redirect to this scheme only from a location of the same scheme,
    /// never from ``httpsScheme``.
    public static let httpScheme = "http"

    /// The scheme of HTTP URIs whose connections are encrypted.
    ///
    /// A handler never follows a redirect from this scheme to another.
    public static let httpsScheme = "https"

    /// The schemes that a handler serves unless it is given others: `http` and `https`.
    ///
    /// URIs of any other scheme are left to the other handlers of a resource set.
    public static let defaultSchemes: Set<String> = [httpScheme, httpsScheme]

    /// The number of seconds after which a handler gives up unless it is given another timeout.
    ///
    /// A request that receives no answer within this time fails, so that a load never waits
    /// for an unresponsive server indefinitely.
    public static let defaultTimeout: TimeInterval = 30

    /// The number of redirects that a handler follows for one document unless it is given
    /// another limit: 10.
    ///
    /// A redirect beyond the limit fails with ``URIHandlerError/tooManyRedirects(_:_:)``, so
    /// that a redirect loop ends.
    public static let defaultMaximumRedirects = 10

    /// The number of bytes that a response may carry unless a handler is given another limit:
    /// 64 MiB.
    ///
    /// The limit is far beyond the size of a metamodel, so that it refuses only a response
    /// that is not a model or metamodel document, and a load never fills the memory of the
    /// host.
    public static let defaultMaximumResponseSize = 64 * 1_048_576

    /// The description of the failure to write a document through a remote handler.
    ///
    /// ``write(_:to:)`` reports it in ``URIHandlerError/writeFailed(_:_:)``.
    public static let writingUnsupported = "Writing remote documents is not supported"

    /// The statuses of a response that count as success.
    static let successfulStatuses = 200..<300

    /// The statuses of a redirect that the handler follows.
    static let redirectStatuses: Set<Int> = [301, 302, 303, 307, 308]

    /// The statuses with which a server says that it does not answer a ``Method/head`` request.
    static let headUnsupportedStatuses: Set<Int> = [405, 501]

    /// The header that names the target of a redirect.
    static let locationHeader = "Location"

    /// The transport that sends requests over the network.
    ///
    /// Each request uses a session of its own that keeps no cookies, credentials or cached
    /// responses, that gives up after the timeout of the request and that follows no redirect,
    /// so that the handler applies its policy to each of them. A ``Method/get`` request is
    /// stopped as soon as the declared length or the bytes received exceed
    /// ``Request/maximumResponseSize``. On a platform without networking, the transport throws
    /// ``URIHandlerError/remoteLoadingDisabled(_:)`` for every request.
    public static let networkTransport: Transport = { request in
        #if os(WASI)
        throw URIHandlerError.remoteLoadingDisabled(DocumentLocation.redactingUserInformation(in: request.url.absoluteString))
        #else
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = request.timeout
        configuration.timeoutIntervalForResource = request.timeout
        let delegate = NetworkDelegate(request: request)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: urlRequest(for: request))
        return try await withTaskCancellationHandler {
            task.resume()
            return try await delegate.response()
        } onCancel: {
            task.cancel()
        }
        #endif
    }

    /// The schemes of the URIs that the handler serves, in lowercase.
    ///
    /// A URI whose scheme is not among them is left to the other handlers of a resource set,
    /// and a redirect to a location whose scheme is not among them is refused.
    public let schemes: Set<String>

    /// The number of seconds after which a request of the handler gives up.
    ///
    /// Every request that the handler sends carries this timeout (see ``Request/timeout``).
    public let timeout: TimeInterval

    /// The number of redirects that the handler follows for one document.
    ///
    /// A redirect beyond this number fails with ``URIHandlerError/tooManyRedirects(_:_:)``;
    /// with a limit of zero the handler follows no redirect.
    public let maximumRedirects: Int

    /// The largest number of bytes that a response to the handler may carry.
    ///
    /// A larger response fails with ``URIHandlerError/responseTooLarge(_:_:)``. Every request
    /// that the handler sends carries this limit (see ``Request/maximumResponseSize``).
    public let maximumResponseSize: Int

    /// The transport through which requests are sent.
    private let transport: Transport

    /// Creates a remote handler.
    ///
    /// The handler serves the URIs of its schemes through the transport, within the timeout
    /// and limits that it is given; a negative limit counts as zero.
    ///
    /// - Parameters:
    ///   - schemes: The schemes of the URIs that the handler serves, in any case (default
    ///     ``defaultSchemes``).
    ///   - timeout: The number of seconds after which a request gives up (default
    ///     ``defaultTimeout``).
    ///   - maximumRedirects: The number of redirects that the handler follows for one
    ///     document (default ``defaultMaximumRedirects``).
    ///   - maximumResponseSize: The largest number of bytes that a response may carry (default
    ///     ``defaultMaximumResponseSize``).
    ///   - transport: The transport through which requests are sent (default
    ///     ``networkTransport``).
    public init(
        schemes: Set<String> = defaultSchemes, timeout: TimeInterval = defaultTimeout,
        maximumRedirects: Int = defaultMaximumRedirects, maximumResponseSize: Int = defaultMaximumResponseSize,
        transport: @escaping Transport = networkTransport
    ) {
        self.schemes = Set(schemes.map { $0.lowercased() })
        self.timeout = timeout
        self.maximumRedirects = max(0, maximumRedirects)
        self.maximumResponseSize = max(0, maximumResponseSize)
        self.transport = transport
    }

    /// Whether the URI has one of the schemes of the handler.
    ///
    /// The scheme is compared in lowercase, so that `HTTPS://example.org/base.ecore` has the
    /// scheme `https`. A URI without a scheme, such as a path, is never served.
    ///
    /// - Parameter uri: The URI to test.
    /// - Returns: `true` if the scheme of the URI is one of ``schemes``, ignoring case.
    public func canHandle(_ uri: String) -> Bool {
        guard let scheme = DocumentLocation.scheme(of: uri) else { return false }
        return schemes.contains(scheme)
    }

    /// Reads a document through the transport.
    ///
    /// The handler sends a ``Method/get`` request with its ``timeout`` and
    /// ``maximumResponseSize``, follows the redirects that its policy allows, and returns the
    /// bytes of a successful response.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The bytes of the document.
    /// - Throws: ``URIHandlerError/invalidURI(_:)`` if the URI is malformed,
    ///   ``URIHandlerError/unsuccessfulStatus(_:_:)`` with the URI and the status of a response
    ///   other than success, ``URIHandlerError/redirectRefused(_:_:)``,
    ///   ``URIHandlerError/tooManyRedirects(_:_:)``, ``URIHandlerError/responseTooLarge(_:_:)``
    ///   or ``URIHandlerError/timedOut(_:)`` if the policy of the handler ends the request,
    ///   the ``URIHandlerError`` that the transport throws, or
    ///   ``URIHandlerError/readFailed(_:_:)`` with the URI and a description of any other
    ///   failure of the transport. No error names the user information of the URI.
    public func read(_ uri: String) async throws -> Data {
        let response = try await send(.get, for: uri)
        guard Self.isSuccessful(response) else {
            throw URIHandlerError.unsuccessfulStatus(DocumentLocation.redactingUserInformation(in: uri), response.statusCode ?? 0)
        }
        return response.data
    }

    /// Refuses to write a document.
    ///
    /// A remote handler only reads documents; saving a resource to a remote URI fails
    /// without sending anything.
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The URI of the document.
    /// - Throws: ``URIHandlerError/writeFailed(_:_:)`` with the URI, without its user
    ///   information, and ``writingUnsupported``.
    public func write(_ data: Data, to uri: String) async throws {
        throw URIHandlerError.writeFailed(DocumentLocation.redactingUserInformation(in: uri), Self.writingUnsupported)
    }

    /// Whether the document can be read through the transport.
    ///
    /// The handler sends a ``Method/head`` request, which downloads no document, and follows
    /// the redirects that its policy allows. Only if the server answers that it does not
    /// support such requests does the handler send a ``Method/get`` request instead.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: `true` if the server reports success for the document; `false` if it reports
    ///   another status or the request fails.
    public func exists(_ uri: String) async -> Bool {
        guard let response = try? await send(.head, for: uri) else { return false }
        if let status = response.statusCode, Self.headUnsupportedStatuses.contains(status) {
            guard let fallback = try? await send(.get, for: uri) else { return false }
            return Self.isSuccessful(fallback)
        }
        return Self.isSuccessful(response)
    }

    /// Sends a request for a document through the transport and follows its redirects.
    ///
    /// - Parameters:
    ///   - method: The kind of request.
    ///   - uri: The URI of the document.
    /// - Returns: The response of the transport that is not a redirect to follow.
    /// - Throws: ``URIHandlerError/invalidURI(_:)`` if the URI is malformed,
    ///   ``URIHandlerError/redirectRefused(_:_:)``, ``URIHandlerError/tooManyRedirects(_:_:)``,
    ///   ``URIHandlerError/responseTooLarge(_:_:)`` or ``URIHandlerError/timedOut(_:)`` if the
    ///   policy of the handler ends the request, the ``URIHandlerError`` that the transport
    ///   throws, or ``URIHandlerError/readFailed(_:_:)`` with the URI and a description of any
    ///   other failure of the transport, all without user information.
    private func send(_ method: Method, for uri: String) async throws -> Response {
        let redacted = DocumentLocation.redactingUserInformation(in: uri)
        guard var url = URL(string: uri) else { throw URIHandlerError.invalidURI(redacted) }
        var redirects = 0
        while true {
            let request = Request(url: url, method: method, timeout: timeout, maximumResponseSize: maximumResponseSize)
            let response = try await transmit(request, naming: redacted)
            guard response.data.count <= maximumResponseSize else {
                throw URIHandlerError.responseTooLarge(redacted, maximumResponseSize)
            }
            guard let status = response.statusCode, Self.redirectStatuses.contains(status),
                let location = response.location
            else { return response }
            guard redirects < maximumRedirects else {
                throw URIHandlerError.tooManyRedirects(redacted, maximumRedirects)
            }
            url = try redirectTarget(of: location, from: url, naming: redacted)
            redirects += 1
        }
    }

    /// Sends one request through the transport.
    ///
    /// - Parameters:
    ///   - request: The request.
    ///   - redacted: The URI that the handler was asked for, without its user information.
    /// - Returns: The response of the transport.
    /// - Throws: ``URIHandlerError/timedOut(_:)`` if the transport times out, the
    ///   ``URIHandlerError`` that the transport throws, without user information, or
    ///   ``URIHandlerError/readFailed(_:_:)`` for any other failure.
    private func transmit(_ request: Request, naming redacted: String) async throws -> Response {
        do {
            return try await transport(request)
        } catch let error as URIHandlerError {
            throw error.redactingUserInformation
        } catch {
            if Self.isTimeout(error) { throw URIHandlerError.timedOut(redacted) }
            throw URIHandlerError.readFailed(
                redacted, DocumentLocation.redactingUserInformation(in: String(describing: error)))
        }
    }

    /// The location to which a redirect leads, if the policy of the handler allows it.
    ///
    /// - Parameters:
    ///   - location: The location that the redirect names, possibly relative.
    ///   - current: The location that was redirected.
    ///   - redacted: The URI that the handler was asked for, without its user information.
    /// - Returns: The absolute location of the target.
    /// - Throws: ``URIHandlerError/redirectRefused(_:_:)`` if the location is malformed, has a
    ///   scheme that the handler does not serve or the `file` scheme, or leaves `https`.
    private func redirectTarget(of location: String, from current: URL, naming redacted: String) throws -> URL {
        guard let target = URL(string: location, relativeTo: current)?.absoluteURL,
            let scheme = target.scheme?.lowercased()
        else {
            throw URIHandlerError.redirectRefused(redacted, DocumentLocation.redactingUserInformation(in: location))
        }
        let leavesEncryption = current.scheme?.lowercased() == Self.httpsScheme && scheme != Self.httpsScheme
        guard schemes.contains(scheme), scheme != DocumentLocation.fileScheme, !leavesEncryption else {
            throw URIHandlerError.redirectRefused(
                redacted, DocumentLocation.redactingUserInformation(in: target.absoluteString))
        }
        return target
    }

    /// Whether an error of a transport says that the request timed out.
    ///
    /// - Parameter error: The error.
    /// - Returns: `true` for `URLError(.timedOut)`.
    private static func isTimeout(_ error: any Error) -> Bool {
        (error as? URLError)?.code == .timedOut
    }

    /// Whether a response reports success.
    ///
    /// - Parameter response: The response of the transport.
    /// - Returns: `true` if the response has no status or a status from 200 to 299.
    private static func isSuccessful(_ response: Response) -> Bool {
        response.statusCode.map(successfulStatuses.contains) ?? true
    }

    #if !os(WASI)
    /// The network request that the network transport sends for a request of a handler.
    ///
    /// - Parameter request: The request of the handler.
    /// - Returns: A request with the location, method and timeout of `request`, which ignores
    ///   cached responses.
    static func urlRequest(for request: Request) -> URLRequest {
        var result = URLRequest(
            url: request.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: request.timeout)
        result.httpMethod = request.method.rawValue
        return result
    }

    /// Receives the response to one request of the network transport.
    ///
    /// The delegate follows no redirect, stops a ``Method/get`` response whose declared length
    /// or received bytes exceed the limit of the request, and hands the outcome to the task
    /// that awaits ``response()``.
    final class NetworkDelegate: NSObject, URLSessionDataDelegate {
        /// What the delegate has received so far, and the task that awaits the outcome.
        struct State {
            /// The bytes received.
            var data = Data()

            /// The response received, if any.
            var response: URLResponse?

            /// Whether the response exceeded the limit.
            var exceeded = false

            /// The outcome, once the request has completed.
            var outcome: Result<Response, any Error>?

            /// The task that awaits the outcome, if it awaits it already.
            var waiter: CheckedContinuation<Response, any Error>?
        }

        /// The location that was requested, without its user information.
        let location: String

        /// The largest number of bytes that the response may carry, or `nil` for no limit.
        let limit: Int?

        /// The limit that errors report.
        let reportedLimit: Int

        /// What the delegate has received so far.
        let state = Mutex(State())

        /// Stops a task whose response has grown beyond the limit.
        let stop: @Sendable (URLSessionTask) -> Void

        /// Stops a task by cancelling it.
        static let cancelling: @Sendable (URLSessionTask) -> Void = { $0.cancel() }

        /// Creates a delegate for a request.
        ///
        /// - Parameters:
        ///   - request: The request; only a ``Method/get`` request is limited in size.
        ///   - stop: Stops a task whose response has grown beyond the limit (default: cancels
        ///     the task).
        init(request: Request, stop: @escaping @Sendable (URLSessionTask) -> Void = NetworkDelegate.cancelling) {
            location = DocumentLocation.redactingUserInformation(in: request.url.absoluteString)
            limit = request.method == .get ? request.maximumResponseSize : nil
            reportedLimit = request.maximumResponseSize
            self.stop = stop
        }

        /// The response to the request, once the request has completed.
        ///
        /// - Returns: The response, with its status, bytes and redirect location.
        /// - Throws: ``URIHandlerError/responseTooLarge(_:_:)`` if the response exceeded the
        ///   limit, or the error with which the request failed.
        func response() async throws -> Response {
            try await withCheckedThrowingContinuation { continuation in
                let outcome = state.withLock { state in
                    if state.outcome == nil { state.waiter = continuation }
                    return state.outcome
                }
                if let outcome { continuation.resume(with: outcome) }
            }
        }

        /// Refuses to follow a redirect, so that the handler receives it.
        ///
        /// - Parameters:
        ///   - session: The session of the task.
        ///   - task: The task.
        ///   - response: The redirect.
        ///   - request: The request that following the redirect would send.
        ///   - completionHandler: Receives `nil`, so that the redirect completes the task.
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }

        /// Accepts a response unless its declared length exceeds the limit.
        ///
        /// - Parameters:
        ///   - session: The session of the task.
        ///   - dataTask: The task.
        ///   - response: The response.
        ///   - completionHandler: Receives `.allow`, or `.cancel` for a response that is too
        ///     large.
        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            let exceeded = limit.map { response.expectedContentLength > Int64($0) } ?? false
            state.withLock { state in
                state.response = response
                state.exceeded = state.exceeded || exceeded
            }
            completionHandler(exceeded ? .cancel : .allow)
        }

        /// Collects bytes of the response and stops the task once they exceed the limit.
        ///
        /// The task is stopped once, through the `stop` function that the delegate was created
        /// with; the outcome of the request is then the size limit error.
        ///
        /// - Parameters:
        ///   - session: The session of the task.
        ///   - dataTask: The task.
        ///   - data: The bytes received.
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let exceeded = state.withLock { state in
                guard !state.exceeded else { return false }
                state.data.append(data)
                guard let limit, state.data.count > limit else { return false }
                state.exceeded = true
                state.data = Data()
                return true
            }
            if exceeded { stop(dataTask) }
        }

        /// Hands the outcome of the request to the task that awaits it.
        ///
        /// - Parameters:
        ///   - session: The session of the task.
        ///   - task: The task.
        ///   - error: The error with which the request failed, or `nil` if it succeeded.
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            let (waiter, outcome) = state.withLock { state in
                let outcome: Result<Response, any Error>
                if state.exceeded {
                    outcome = .failure(URIHandlerError.responseTooLarge(location, reportedLimit))
                } else if let error {
                    outcome = .failure(error)
                } else {
                    let http = state.response as? HTTPURLResponse
                    outcome = .success(Response(
                        statusCode: http?.statusCode, data: state.data,
                        location: http?.value(forHTTPHeaderField: RemoteURIHandler.locationHeader)))
                }
                state.outcome = outcome
                defer { state.waiter = nil }
                return (state.waiter, outcome)
            }
            waiter?.resume(with: outcome)
        }
    }
    #endif
}

/// Whether the resource sets that a task uses read remote documents.
///
/// By default no resource set reads a remote document. An operation that should read them in
/// every resource set it uses, such as a command line tool given an option that allows it,
/// runs with a handler (see ``withHandler(_:isolation:operation:)``). Within the operation,
/// and in the tasks created within it that inherit its task-local values, a resource set
/// reads a URI that none of its own handlers serves through that handler, if the handler
/// serves it, and through its file handler otherwise, which then also reads files on other
/// hosts (see ``FileURIHandler/allowsNetworkLocations``). Those tasks are its child tasks
/// and the unstructured tasks (`Task { }`) that it creates, even those that outlive it, but
/// not detached tasks. Outside the operation, and in other tasks, nothing changes. A library should allow remote loading for its own resource sets instead
/// (see ``ResourceSet/allowRemoteLoading(through:)``).
///
/// ```swift
/// try await RemoteLoading.withHandler(RemoteURIHandler()) {
///     try await ModelIO.registerMetamodels(at: urls, in: ResourceSet())
/// }
/// ```
public enum RemoteLoading {
    /// The handler through which the resource sets of the current task read remote documents.
    ///
    /// It is `nil` unless the current task runs within
    /// ``withHandler(_:isolation:operation:)`` with a handler.
    @TaskLocal public static var handler: RemoteURIHandler?

    /// Runs an operation in which every resource set reads remote documents through a handler.
    ///
    /// The handler is a task-local value: it is in effect for the operation, for the child
    /// tasks that it creates and for the unstructured tasks (`Task { }`) that it creates, even
    /// those that outlive it, but not for detached tasks, nor for any other task. When the
    /// operation returns, the handler that was in effect before is in effect again. Passing `nil` runs the operation with remote loading disabled.
    ///
    /// - Parameters:
    ///   - handler: The handler that reads remote documents, or `nil` to disallow remote
    ///     loading within the operation.
    ///   - isolation: The actor on which the operation runs (default: that of the caller).
    ///   - operation: The operation.
    /// - Returns: The result of the operation.
    /// - Throws: The error that the operation throws.
    public static func withHandler<Result>(
        _ handler: RemoteURIHandler?, isolation: isolated (any Actor)? = #isolation,
        operation: () async throws -> Result
    ) async rethrows -> Result {
        #if compiler(>=6.2)
        try await $handler.withValue(handler) { try await operation() }
        #else
        try await $handler.withValue(handler, operation: operation, isolation: isolation)
        #endif
    }
}
