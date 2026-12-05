//
// RemoteTransportTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

#if !os(WASI)
import Synchronization
#endif

@testable import ECore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A transport that answers each location with a scripted response and records the requests.
///
/// It stands for the network in the tests of redirects, limits and failures, which therefore
/// never connect to any host.
private actor ScriptedTransport {
    /// The response for each location, by absolute URL.
    private let responses: [String: RemoteURIHandler.Response]

    /// The requests that the transport received, in order.
    private(set) var requests: [RemoteURIHandler.Request] = []

    /// Creates a transport.
    ///
    /// - Parameter responses: The response for each location; any other location is
    ///   answered with status 404.
    init(_ responses: [String: RemoteURIHandler.Response]) {
        self.responses = responses
    }

    /// The URLs that the transport was asked for, in order.
    var requested: [String] { requests.map(\.url.absoluteString) }

    /// Serves a request.
    ///
    /// - Parameter request: The request.
    /// - Returns: The scripted response for the location of the request.
    func serve(_ request: RemoteURIHandler.Request) -> RemoteURIHandler.Response {
        requests.append(request)
        return responses[request.url.absoluteString] ?? RemoteURIHandler.Response(statusCode: 404)
    }

    /// The transport as a remote handler takes it.
    nonisolated var transport: RemoteURIHandler.Transport {
        { request in await self.serve(request) }
    }
}

/// The locations and responses of the transport tests.
private enum TransportFixtures {
    /// A host name that cannot exist.
    static let host = "models.invalid"

    /// The location that the tests read.
    static let start = "https://\(host)/start.ecore"

    /// The location of the document that redirects lead to.
    static let target = "https://\(host)/models/target.ecore"

    /// The document that the target serves.
    static let document = Data("<document/>".utf8)

    /// A location whose user information must never be echoed.
    static let withCredentials = "https://user:secret@\(host)/start.ecore"

    /// The text of the credentials in ``withCredentials``.
    static let secret = "secret"

    /// A successful response that carries the document.
    static let success = RemoteURIHandler.Response(statusCode: 200, data: document)

    /// A redirect to a location.
    ///
    /// - Parameters:
    ///   - location: The `Location` of the redirect.
    ///   - status: The status of the redirect (default 302).
    /// - Returns: The response.
    static func redirect(to location: String?, status: Int = 302) -> RemoteURIHandler.Response {
        RemoteURIHandler.Response(statusCode: status, location: location)
    }
}

/// Tests the policies with which a remote handler follows redirects and limits responses.
@Suite("Remote transport")
struct RemoteTransportTests {
    // MARK: - Redirects

    @Test("a redirect is followed through the transport", arguments: [301, 302, 303, 307, 308])
    func redirectIsFollowed(status: Int) async throws {
        let stub = ScriptedTransport([
            TransportFixtures.start: TransportFixtures.redirect(to: TransportFixtures.target, status: status),
            TransportFixtures.target: TransportFixtures.success,
        ])
        let handler = RemoteURIHandler(timeout: 5, transport: stub.transport)

        #expect(try await handler.read(TransportFixtures.start) == TransportFixtures.document)
        #expect(await stub.requested == [TransportFixtures.start, TransportFixtures.target])
        #expect(await stub.requests.allSatisfy { $0.method == .get && $0.timeout == 5 })
    }

    @Test("a relative location is resolved against the location that redirected", arguments: [
        ("/models/target.ecore", "https://models.invalid/models/target.ecore"),
        ("models/target.ecore", "https://models.invalid/models/target.ecore"),
        ("https://other.invalid/target.ecore", "https://other.invalid/target.ecore"),
    ])
    func relativeLocationIsResolved(location: String, expected: String) async throws {
        let stub = ScriptedTransport([
            TransportFixtures.start: TransportFixtures.redirect(to: location),
            expected: TransportFixtures.success,
        ])
        let handler = RemoteURIHandler(transport: stub.transport)
        #expect(try await handler.read(TransportFixtures.start) == TransportFixtures.document)
        #expect(await stub.requested == [TransportFixtures.start, expected])
    }

    @Test("a redirect from http to https is followed")
    func upgradeIsFollowed() async throws {
        let start = "http://\(TransportFixtures.host)/start.ecore"
        let stub = ScriptedTransport([
            start: TransportFixtures.redirect(to: TransportFixtures.target),
            TransportFixtures.target: TransportFixtures.success,
        ])
        #expect(try await RemoteURIHandler(transport: stub.transport).read(start) == TransportFixtures.document)
    }

    @Test("whether a document exists follows redirects with HEAD requests")
    func existsFollowsRedirects() async {
        let stub = ScriptedTransport([
            TransportFixtures.start: TransportFixtures.redirect(to: TransportFixtures.target, status: 303),
            TransportFixtures.target: RemoteURIHandler.Response(statusCode: 200),
        ])
        #expect(await RemoteURIHandler(transport: stub.transport).exists(TransportFixtures.start))
        #expect(await stub.requests.map(\.method) == [.head, .head])
    }

    @Test("a redirect from https to http is refused without following it")
    func downgradeIsRefused() async {
        let downgrade = "http://\(TransportFixtures.host)/models/target.ecore"
        let stub = ScriptedTransport([
            TransportFixtures.start: TransportFixtures.redirect(to: downgrade),
            downgrade: TransportFixtures.success,
        ])
        let handler = RemoteURIHandler(transport: stub.transport)
        let expected = URIHandlerError.redirectRefused(TransportFixtures.start, downgrade)
        await #expect(throws: expected) { try await handler.read(TransportFixtures.start) }
        #expect(await !handler.exists(TransportFixtures.start))
        #expect(await stub.requested == [TransportFixtures.start, TransportFixtures.start])
        #expect(expected.failureReason == "a redirect to http is not allowed")
    }

    @Test("a redirect to a scheme that the handler does not serve is refused", arguments: [
        "file:///etc/hosts", "ftp://models.invalid/target.ecore", "remote-test://models.invalid/target.ecore",
        "file://models.invalid/share/target.ecore",
    ])
    func unsupportedSchemeIsRefused(location: String) async {
        let stub = ScriptedTransport([TransportFixtures.start: TransportFixtures.redirect(to: location)])
        let handler = RemoteURIHandler(transport: stub.transport)
        await #expect(throws: URIHandlerError.redirectRefused(TransportFixtures.start, location)) {
            try await handler.read(TransportFixtures.start)
        }
        #expect(await stub.requested == [TransportFixtures.start])
        let scheme = DocumentLocation.scheme(of: location) ?? ""
        #expect(URIHandlerError.redirectRefused(TransportFixtures.start, location).failureReason
            == "a redirect to \(scheme) is not allowed")
    }

    @Test("a redirect to the file scheme is refused even by a handler that serves it")
    func fileRedirectIsAlwaysRefused() async {
        let location = "file:///etc/hosts"
        let stub = ScriptedTransport([TransportFixtures.start: TransportFixtures.redirect(to: location)])
        let handler = RemoteURIHandler(schemes: ["https", "file"], transport: stub.transport)
        await #expect(throws: URIHandlerError.redirectRefused(TransportFixtures.start, location)) {
            try await handler.read(TransportFixtures.start)
        }
    }

    @Test("redirects beyond the limit of the handler are refused", arguments: [0, 1, 3])
    func redirectLimit(limit: Int) async {
        let loop = "https://\(TransportFixtures.host)/loop.ecore"
        let stub = ScriptedTransport([
            TransportFixtures.start: TransportFixtures.redirect(to: loop),
            loop: TransportFixtures.redirect(to: loop),
        ])
        let handler = RemoteURIHandler(maximumRedirects: limit, transport: stub.transport)
        #expect(handler.maximumRedirects == limit)
        let expected = URIHandlerError.tooManyRedirects(TransportFixtures.start, limit)
        await #expect(throws: expected) { try await handler.read(TransportFixtures.start) }
        #expect(await stub.requests.count == limit + 1)
        #expect(expected.failureReason == "too many redirects")
    }

    @Test("the default redirect limit ends a redirect loop")
    func defaultRedirectLimit() async {
        let stub = ScriptedTransport([TransportFixtures.start: TransportFixtures.redirect(to: TransportFixtures.start)])
        let handler = RemoteURIHandler(transport: stub.transport)
        #expect(handler.maximumRedirects == RemoteURIHandler.defaultMaximumRedirects)
        #expect(RemoteURIHandler.defaultMaximumRedirects > 0)
        await #expect(throws: URIHandlerError.tooManyRedirects(TransportFixtures.start, RemoteURIHandler.defaultMaximumRedirects)) {
            try await handler.read(TransportFixtures.start)
        }
        #expect(await stub.requests.count == RemoteURIHandler.defaultMaximumRedirects + 1)
    }

    @Test("a redirect without a location, or one that is not followed, is an unsuccessful status", arguments: [
        (302, nil as String?), (300, TransportFixtures.target), (304, TransportFixtures.target),
    ])
    func unfollowedRedirectIsUnsuccessful(status: Int, location: String?) async {
        let stub = ScriptedTransport([TransportFixtures.start: TransportFixtures.redirect(to: location, status: status)])
        await #expect(throws: URIHandlerError.unsuccessfulStatus(TransportFixtures.start, status)) {
            try await RemoteURIHandler(transport: stub.transport).read(TransportFixtures.start)
        }
        #expect(await stub.requested == [TransportFixtures.start])
    }

    // MARK: - Response size

    @Test("a response larger than the limit of the handler is refused")
    func responseSizeLimit() async throws {
        let stub = ScriptedTransport([TransportFixtures.start: TransportFixtures.success])
        let size = TransportFixtures.document.count
        let exact = RemoteURIHandler(maximumResponseSize: size, transport: stub.transport)
        #expect(exact.maximumResponseSize == size)
        #expect(try await exact.read(TransportFixtures.start) == TransportFixtures.document)

        let smaller = RemoteURIHandler(maximumResponseSize: size - 1, transport: stub.transport)
        let expected = URIHandlerError.responseTooLarge(TransportFixtures.start, size - 1)
        await #expect(throws: expected) { try await smaller.read(TransportFixtures.start) }
        #expect(expected.failureReason == "the response exceeds \(size - 1) bytes")
        #expect(await stub.requests.map(\.maximumResponseSize) == [size, size - 1])
    }

    @Test("the response size limit has a default that every request carries")
    func defaultResponseSizeLimit() async throws {
        let stub = ScriptedTransport([TransportFixtures.start: TransportFixtures.success])
        let handler = RemoteURIHandler(transport: stub.transport)
        #expect(handler.maximumResponseSize == RemoteURIHandler.defaultMaximumResponseSize)
        #expect(RemoteURIHandler.defaultMaximumResponseSize >= 1_048_576)
        _ = try await handler.read(TransportFixtures.start)
        #expect(await stub.requests.first?.maximumResponseSize == RemoteURIHandler.defaultMaximumResponseSize)
        let request = RemoteURIHandler.Request(url: URL(fileURLWithPath: "/"), method: .get, timeout: 1)
        #expect(request.maximumResponseSize == RemoteURIHandler.defaultMaximumResponseSize)
    }

    @Test("the body of a redirect counts against the size limit")
    func redirectBodyIsLimited() async {
        let large = RemoteURIHandler.Response(statusCode: 302, data: Data(count: 16), location: TransportFixtures.target)
        let stub = ScriptedTransport([TransportFixtures.start: large, TransportFixtures.target: TransportFixtures.success])
        let handler = RemoteURIHandler(maximumResponseSize: 8, transport: stub.transport)
        await #expect(throws: URIHandlerError.responseTooLarge(TransportFixtures.start, 8)) {
            try await handler.read(TransportFixtures.start)
        }
    }

    // MARK: - Failures

    @Test("a transport that times out is reported as a timeout")
    func timeoutIsDistinguished() async {
        let handler = RemoteURIHandler(transport: { _ in throw URLError(.timedOut) })
        let expected = URIHandlerError.timedOut(TransportFixtures.start)
        await #expect(throws: expected) { try await handler.read(TransportFixtures.start) }
        #expect(expected.failureReason == "timed out")
        #expect(await !handler.exists(TransportFixtures.start))
    }

    @Test("another failure of the transport is reported as a read failure")
    func otherFailureIsReadFailure() async {
        let handler = RemoteURIHandler(transport: { _ in throw URLError(.cannotFindHost) })
        await #expect {
            try await handler.read(TransportFixtures.start)
        } throws: { error in
            guard case URIHandlerError.readFailed(let uri, _) = error else { return false }
            return uri == TransportFixtures.start
        }
    }

    // MARK: - Descriptions

    @Test("every failure has a short reason")
    func failureReasons() {
        let uri = TransportFixtures.start
        let reasons: [(URIHandlerError, String)] = [
            (.remoteLoadingDisabled(uri), "remote loading is not allowed"),
            (.unsuccessfulStatus(uri, 404), "HTTP status 404"),
            (.timedOut(uri), "timed out"),
            (.responseTooLarge(uri, 1024), "the response exceeds 1024 bytes"),
            (.redirectRefused(uri, "http://\(TransportFixtures.host)/x"), "a redirect to http is not allowed"),
            (.tooManyRedirects(uri, 10), "too many redirects"),
            (.notFound(uri), "the document does not exist"),
            (.readFailed(uri, "broken"), "the document cannot be read"),
            (.writeFailed(uri, "broken"), "the document cannot be written"),
            (.invalidURI(uri), "the URI is not valid"),
            (.unsupportedScheme("urn:example:base"), "no handler reads urn: URIs"),
        ]
        for (error, reason) in reasons {
            #expect(error.failureReason == reason, "\(error)")
            #expect(error.localizedDescription.isEmpty == false)
        }
    }

    @Test("every description is a sentence that names the URI without its credentials")
    func descriptionsAreRedacted() {
        let uri = TransportFixtures.withCredentials
        let redacted = DocumentLocation.redactingUserInformation(in: uri)
        let errors: [URIHandlerError] = [
            .remoteLoadingDisabled(uri), .unsuccessfulStatus(uri, 404), .timedOut(uri), .responseTooLarge(uri, 1024),
            .redirectRefused(uri, "http://other:\(TransportFixtures.secret)@\(TransportFixtures.host)/x"),
            .tooManyRedirects(uri, 10), .notFound(uri), .readFailed(uri, "failed for \(uri)"),
            .writeFailed(uri, "failed for \(uri)"), .invalidURI(uri), .unsupportedScheme(uri),
        ]
        for error in errors {
            let description = error.errorDescription ?? ""
            #expect(description.contains(redacted), "\(description)")
            #expect(description.first?.isUppercase == true, "\(description)")
            for text in [description, error.failureReason ?? "", String(describing: error), error.localizedDescription] {
                #expect(!text.contains(TransportFixtures.secret), "\(text)")
            }
        }
    }

    @Test("the failures of a handler never carry credentials")
    func handlerFailuresAreRedacted() async {
        let uri = TransportFixtures.withCredentials
        let redacted = DocumentLocation.redactingUserInformation(in: uri)
        let handlers: [RemoteURIHandler] = [
            RemoteURIHandler(transport: { _ in RemoteURIHandler.Response(statusCode: 500) }),
            RemoteURIHandler(transport: { _ in throw URLError(.timedOut) }),
            RemoteURIHandler(transport: { request in throw URLError(.cannotFindHost, userInfo: [NSURLErrorKey: request.url]) }),
            RemoteURIHandler(maximumResponseSize: 1, transport: { _ in TransportFixtures.success }),
            RemoteURIHandler(maximumRedirects: 0, transport: { _ in TransportFixtures.redirect(to: TransportFixtures.target) }),
            RemoteURIHandler(transport: { _ in TransportFixtures.redirect(to: "http://\(TransportFixtures.host)/x") }),
            RemoteURIHandler(transport: { _ in throw URIHandlerError.notFound(uri) }),
        ]
        for handler in handlers {
            do {
                _ = try await handler.read(uri)
                Issue.record("expected a failure")
            } catch {
                #expect(!String(describing: error).contains(TransportFixtures.secret), "\(error)")
                #expect(String(describing: error).contains(redacted), "\(error)")
            }
        }
        do {
            try await handlers[0].write(Data(), to: uri)
            Issue.record("expected a failure")
        } catch {
            #expect(error as? URIHandlerError == .writeFailed(redacted, RemoteURIHandler.writingUnsupported))
        }
    }

    // MARK: - Network transport

    #if !os(WASI)
    /// A session and a task that is never resumed, so that the delegate is driven without a
    /// connection.
    ///
    /// - Returns: The session, which the caller invalidates, and the task.
    private func idleTask() throws -> (URLSession, URLSessionDataTask) {
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: try #require(URL(string: TransportFixtures.start)))
        return (session, task)
    }

    /// An HTTP response for the delegate tests.
    ///
    /// - Parameters:
    ///   - status: The status.
    ///   - headers: The header fields.
    /// - Returns: The response.
    private func httpResponse(_ status: Int, headers: [String: String] = [:]) throws -> HTTPURLResponse {
        let url = try #require(URL(string: TransportFixtures.start))
        return try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
    }

    @Test("the network transport leaves redirects to the handler and reports their location")
    func networkDelegateReportsRedirects() async throws {
        let (session, task) = try idleTask()
        defer { session.invalidateAndCancel() }
        let request = RemoteURIHandler.Request(url: try #require(URL(string: TransportFixtures.start)), method: .get, timeout: 1)
        let delegate = RemoteURIHandler.NetworkDelegate(request: request)
        let redirect = try httpResponse(301, headers: [RemoteURIHandler.locationHeader: TransportFixtures.target])
        let followed = Mutex<URLRequest??>(nil)
        delegate.urlSession(
            session, task: task, willPerformHTTPRedirection: redirect,
            newRequest: URLRequest(url: try #require(URL(string: TransportFixtures.target)))
        ) { next in followed.withLock { $0 = .some(next) } }
        #expect(followed.withLock { $0 } == .some(nil))

        let disposition = Mutex<URLSession.ResponseDisposition?>(nil)
        delegate.urlSession(session, dataTask: task, didReceive: redirect) { value in disposition.withLock { $0 = value } }
        #expect(disposition.withLock { $0 } == .allow)
        delegate.urlSession(session, dataTask: task, didReceive: Data("moved".utf8))
        delegate.urlSession(session, task: task, didCompleteWithError: nil)
        let response = try await delegate.response()
        #expect(response == RemoteURIHandler.Response(statusCode: 301, data: Data("moved".utf8), location: TransportFixtures.target))
    }

    @Test("the network transport refuses a response whose declared length exceeds the limit")
    func networkDelegateChecksContentLength() async throws {
        let (session, task) = try idleTask()
        defer { session.invalidateAndCancel() }
        let request = RemoteURIHandler.Request(
            url: try #require(URL(string: TransportFixtures.start)), method: .get, timeout: 1, maximumResponseSize: 10)
        let delegate = RemoteURIHandler.NetworkDelegate(request: request)
        let disposition = Mutex<URLSession.ResponseDisposition?>(nil)
        delegate.urlSession(session, dataTask: task, didReceive: try httpResponse(200, headers: ["Content-Length": "11"])) { value in
            disposition.withLock { $0 = value }
        }
        #expect(disposition.withLock { $0 } == .cancel)
        delegate.urlSession(session, task: task, didCompleteWithError: URLError(.cancelled))
        await #expect(throws: URIHandlerError.responseTooLarge(TransportFixtures.start, 10)) { try await delegate.response() }
    }

    @Test("the network transport stops a response that grows beyond the limit")
    func networkDelegateCountsBytes() async throws {
        let (session, task) = try idleTask()
        defer { session.invalidateAndCancel() }
        let request = RemoteURIHandler.Request(
            url: try #require(URL(string: TransportFixtures.start)), method: .get, timeout: 1, maximumResponseSize: 10)
        let stopped = Mutex<[ObjectIdentifier]>([])
        let delegate = RemoteURIHandler.NetworkDelegate(request: request) { stoppedTask in
            stopped.withLock { $0.append(ObjectIdentifier(stoppedTask)) }
            RemoteURIHandler.NetworkDelegate.cancelling(stoppedTask)
        }
        let disposition = Mutex<URLSession.ResponseDisposition?>(nil)
        delegate.urlSession(session, dataTask: task, didReceive: try httpResponse(200)) { value in disposition.withLock { $0 = value } }
        #expect(disposition.withLock { $0 } == .allow)
        delegate.urlSession(session, dataTask: task, didReceive: Data(count: 6))
        #expect(stopped.withLock { $0 }.isEmpty)
        delegate.urlSession(session, dataTask: task, didReceive: Data(count: 6))
        #expect(stopped.withLock { $0 } == [ObjectIdentifier(task)])
        delegate.urlSession(session, dataTask: task, didReceive: Data(count: 6))
        #expect(stopped.withLock { $0 } == [ObjectIdentifier(task)])
        delegate.urlSession(session, task: task, didCompleteWithError: URLError(.cancelled))
        await #expect(throws: URIHandlerError.responseTooLarge(TransportFixtures.start, 10)) { try await delegate.response() }
    }

    @Test("the network transport does not limit the declared length of a HEAD response")
    func networkDelegateIgnoresLengthOfHead() async throws {
        let (session, task) = try idleTask()
        defer { session.invalidateAndCancel() }
        let request = RemoteURIHandler.Request(
            url: try #require(URL(string: TransportFixtures.start)), method: .head, timeout: 1, maximumResponseSize: 10)
        let delegate = RemoteURIHandler.NetworkDelegate(request: request)
        let disposition = Mutex<URLSession.ResponseDisposition?>(nil)
        delegate.urlSession(session, dataTask: task, didReceive: try httpResponse(200, headers: ["Content-Length": "99"])) { value in
            disposition.withLock { $0 = value }
        }
        #expect(disposition.withLock { $0 } == .allow)
        delegate.urlSession(session, task: task, didCompleteWithError: nil)
        #expect(try await delegate.response().statusCode == 200)
    }

    @Test("the network transport passes on the error of a failed request")
    func networkDelegatePassesOnErrors() async throws {
        let (session, task) = try idleTask()
        defer { session.invalidateAndCancel() }
        let request = RemoteURIHandler.Request(url: try #require(URL(string: TransportFixtures.start)), method: .get, timeout: 1)
        let delegate = RemoteURIHandler.NetworkDelegate(request: request)
        delegate.urlSession(session, task: task, didCompleteWithError: URLError(.timedOut))
        await #expect(throws: URLError(.timedOut)) { try await delegate.response() }
    }
    #endif
}
