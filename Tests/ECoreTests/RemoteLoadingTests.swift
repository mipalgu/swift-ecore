//
// RemoteLoadingTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// A transport that serves documents from memory and records what it was asked for.
///
/// It stands for the network in the tests of remote loading, which therefore never connect
/// to any host.
private actor StubTransport {
    /// The documents that the transport serves, by URL.
    private let documents: [String: String]

    /// The status that the transport reports for each method, if it is not the default.
    private let statuses: [RemoteURIHandler.Method: Int]

    /// The requests that the transport received, in order.
    private(set) var requests: [RemoteURIHandler.Request] = []

    /// Creates a transport.
    ///
    /// - Parameters:
    ///   - documents: The text of each document, by URL.
    ///   - statuses: The status to report for each method instead of 200 for a document it
    ///     serves and 404 for any other (default: none).
    init(documents: [String: String] = [:], statuses: [RemoteURIHandler.Method: Int] = [:]) {
        self.documents = documents
        self.statuses = statuses
    }

    /// The URLs that the transport was asked for, in order.
    var requested: [String] { requests.map(\.url.absoluteString) }

    /// Serves a request.
    ///
    /// - Parameter request: The request.
    /// - Returns: The response, with the document for a `GET` request.
    func serve(_ request: RemoteURIHandler.Request) -> RemoteURIHandler.Response {
        requests.append(request)
        let text = documents[request.url.absoluteString]
        let status = statuses[request.method] ?? (text == nil ? 404 : 200)
        let body = request.method == .get ? Data((text ?? "").utf8) : Data()
        return RemoteURIHandler.Response(statusCode: status, data: body)
    }

    /// The transport as a remote handler takes it.
    nonisolated var transport: RemoteURIHandler.Transport {
        { request in await self.serve(request) }
    }
}

/// The documents of the remote loading tests.
private enum RemoteFixtures {
    /// A host name that cannot exist, so that no test could reach it even by mistake.
    static let host = "models.invalid"

    /// The remote location of the `base` metamodel.
    static let baseURI = "https://\(host)/base.ecore"

    /// The namespace URI of the `base` metamodel.
    static let baseNamespace = "http://example.org/remote/base"

    /// A scheme that only the tests use.
    static let testScheme = "remote-test"

    /// The `base` metamodel, which declares `Named`.
    static let base = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="base"
            nsURI="http://example.org/remote/base" nsPrefix="base">
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true"/>
        </ecore:EPackage>
        """

    /// A `shapes` metamodel whose class extends `Named` of a document at a location.
    ///
    /// - Parameter target: The location of the document of `base`.
    /// - Returns: The document.
    static func shapes(extending target: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="shapes"
            nsURI="http://example.org/remote/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape" eSuperTypes="\(target)#//Named"/>
        </ecore:EPackage>
        """
    }

    /// The location from which the `shapes` documents of the tests are loaded.
    static let shapesURI = "file:///shapes/shapes.ecore"

    /// Locations of files on another host, which the tests never read.
    static let networkLocations = [
        "file://\(host)/share/base.ecore", "file:////\(host)/share/base.ecore", "//\(host)/share/base.ecore",
        "\\\\\(host)\\share\\base.ecore",
    ]

    /// The locations of files on another host that a resource set keeps as they are.
    ///
    /// A resource set loads a document under the canonical form of its URI, which names a
    /// `file:` URI with an empty authority and a path of two slashes as a local path.
    static let loadableNetworkLocations = networkLocations.filter { URIReference.canonicalise($0) == $0 }

    /// Whether the paths of the platform start with the letter of a drive.
    static var pathsHaveDriveLetters: Bool {
        #if os(Windows)
        true
        #else
        false
        #endif
    }

    /// A handler that serves only the test scheme through a transport.
    ///
    /// - Parameter stub: The transport.
    /// - Returns: The handler.
    static func testHandler(_ stub: StubTransport) -> RemoteURIHandler {
        RemoteURIHandler(schemes: [testScheme], transport: stub.transport)
    }
}

/// Tests that remote documents are read only where remote loading is allowed.
@Suite("Remote loading")
struct RemoteLoadingTests {
    // MARK: - Refused by default

    @Test("the file handler refuses a URI that remote loading would read and names it", arguments: [
        "http://models.invalid/base.ecore", "https://models.invalid/base.ecore", "HTTPS://models.invalid/base.ecore",
        "file://models.invalid/share/base.ecore", "//models.invalid/share/base.ecore",
    ])
    func fileHandlerRefusesRemoteURIs(uri: String) async {
        await #expect(throws: URIHandlerError.remoteLoadingDisabled(uri)) {
            try await FileURIHandler().read(uri)
        }
        #expect(!FileURIHandler().canHandle(uri))
    }

    @Test("the file handler refuses a URI of a scheme that no handler reads and names the scheme", arguments: [
        ("remote-test://models.invalid/base.ecore", "remote-test"), ("urn:example:base", "urn"),
        ("platform:/resource/project/base.ecore", "platform"), ("Platform:/plugin/base.ecore", "platform"),
    ])
    func fileHandlerRefusesUnsupportedSchemes(uri: String, scheme: String) async {
        let expected = URIHandlerError.unsupportedScheme(uri)
        await #expect(throws: expected) { try await FileURIHandler().read(uri) }
        await #expect(throws: expected) { try await FileURIHandler(allowsNetworkLocations: true).read(uri) }
        #expect(!FileURIHandler().canHandle(uri))
        #expect(expected.failureReason == "no handler reads \(scheme): URIs")
        #expect(expected.errorDescription?.contains(uri) == true)
    }

    @Test("a resource set tells a scheme that no handler reads from a refused remote document")
    func resourceSetRefusesUnsupportedScheme() async {
        let uri = "urn:example:base"
        await #expect(throws: URIHandlerError.unsupportedScheme(uri)) {
            try await ResourceSet().loadEcoreResource(uri: uri)
        }
        let allowing = ResourceSet()
        await allowing.allowRemoteLoading(through: RemoteURIHandler(transport: StubTransport().transport))
        await #expect(throws: URIHandlerError.unsupportedScheme(uri)) {
            try await allowing.loadEcoreResource(uri: uri)
        }
    }

    @Test("the file handler serves and reads exactly the locations that the shared definition calls local", arguments: [
        ("base.ecore", true), ("file:///models/base.ecore", true), ("file://localhost/models/base.ecore", true),
        ("file:/models/base.ecore", true), ("C:/models/base.ecore", true), ("c:\\models\\base.ecore", true),
        ("https://models.invalid/base.ecore", false), ("urn:example:base", false),
        ("file://models.invalid/share/base.ecore", false), ("file:////models.invalid/share/base.ecore", false),
        ("\\\\models.invalid\\share\\base.ecore", false), ("//models.invalid/share/base.ecore", false),
        ("\\\\?\\UNC\\models.invalid\\share\\base.ecore", false),
    ])
    func fileHandlerAgreesWithTheDefinitionOfLocal(uri: String, local: Bool) async {
        let handler = FileURIHandler()
        #expect(DocumentLocation.isLocal(uri) == local)
        #expect(handler.canHandle(uri) == local)
        #expect(await !handler.exists(uri))
        do {
            _ = try await handler.read(uri)
            Issue.record("a document that does not exist was read from \(uri)")
        } catch let error as URIHandlerError where error == .remoteLoadingDisabled(uri) || error == .unsupportedScheme(uri) {
            #expect(!local, "a local location was refused: \(uri)")
        } catch {
            #expect(local, "a location that is not local was not refused: \(uri), \(error)")
        }
    }

    @Test("a refused read names the location without its credentials", arguments: [
        "https://user:secret@models.invalid/base.ecore", "file://user:secret@models.invalid/share/base.ecore",
    ])
    func refusedReadIsRedacted(uri: String) async {
        let redacted = DocumentLocation.redactingUserInformation(in: uri)
        await #expect(throws: URIHandlerError.remoteLoadingDisabled(redacted)) {
            try await FileURIHandler().read(uri)
        }
        let error = URIHandlerError.remoteLoadingDisabled(uri)
        for text in [error.errorDescription, error.failureReason, String(describing: error)] {
            #expect(text?.contains("secret") == false, "\(text ?? "")")
        }
        #expect(error.errorDescription?.contains(redacted) == true)
    }

    @Test(
        "the file handler reads a file through a path that starts with the letter of a drive",
        .enabled(if: RemoteFixtures.pathsHaveDriveLetters, "only Windows paths start with the letter of a drive")
    )
    func fileHandlerReadsDriveLetterPaths() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("base.ecore")
        try RemoteFixtures.base.write(to: url, atomically: testWritesAtomically, encoding: .utf8)
        let path = url.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } } ?? url.path
        let handler = FileURIHandler()

        for reference in [path, path.replacingOccurrences(of: "\\", with: "/")] {
            #expect(DocumentLocation.scheme(of: reference) == nil, "\(reference)")
            #expect(handler.canHandle(reference), "\(reference)")
            #expect(try await handler.read(reference) == Data(RemoteFixtures.base.utf8), "\(reference)")
            #expect(await handler.exists(reference), "\(reference)")
        }
    }

    @Test("a file handler that allows network locations serves them as well as local files")
    func fileHandlerAllowingNetworkLocations() {
        let handler = FileURIHandler(allowsNetworkLocations: true)
        #expect(handler.allowsNetworkLocations)
        #expect(!FileURIHandler().allowsNetworkLocations)
        for uri in RemoteFixtures.networkLocations { #expect(handler.canHandle(uri), "\(uri)") }
        #expect(handler.canHandle("file:///models/base.ecore"))
        #expect(handler.canHandle("base.ecore"))
        #expect(!handler.canHandle(RemoteFixtures.baseURI))
    }

    @Test("a resource set reads a network location only where remote loading is allowed")
    func networkLocationsNeedRemoteLoading() async throws {
        for uri in RemoteFixtures.loadableNetworkLocations {
            let refusing = ResourceSet()
            await #expect(throws: URIHandlerError.remoteLoadingDisabled(uri)) {
                try await refusing.loadEcoreResource(uri: uri)
            }
            #expect(await !refusing.documentExists(uri: uri))
        }
        #expect(RemoteFixtures.loadableNetworkLocations.count == 3)
        for uri in RemoteFixtures.networkLocations {
            let refusing = ResourceSet()
            #expect((await refusing.uriHandler(for: uri) as? FileURIHandler)?.allowsNetworkLocations == false)

            let allowing = ResourceSet()
            await allowing.allowRemoteLoading(through: RemoteURIHandler(transport: StubTransport().transport))
            let handler = try #require(await allowing.uriHandler(for: uri) as? FileURIHandler, "\(uri)")
            #expect(handler.allowsNetworkLocations, "\(uri)")

            let withoutSchemes = ResourceSet()
            await withoutSchemes.allowRemoteLoading(through: RemoteURIHandler(schemes: [], transport: StubTransport().transport))
            #expect((await withoutSchemes.uriHandler(for: uri) as? FileURIHandler)?.allowsNetworkLocations == false)

            let inTask = await RemoteLoading.withHandler(RemoteURIHandler(transport: StubTransport().transport)) {
                await ResourceSet().uriHandler(for: uri) as? FileURIHandler
            }
            #expect(inTask?.allowsNetworkLocations == true, "\(uri)")
            #expect((await ResourceSet().uriHandler(for: "file:///models/base.ecore") as? FileURIHandler)?
                .allowsNetworkLocations == false)
        }
    }

    @Test("the file handler reads local files")
    func fileHandlerReadsFiles() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("base.ecore")
        try RemoteFixtures.base.write(to: url, atomically: testWritesAtomically, encoding: .utf8)

        #expect(try await FileURIHandler().read(url.absoluteString) == Data(RemoteFixtures.base.utf8))
    }

    @Test("the error says that remote loading is disabled, names the URI and no tool")
    func errorNamesURI() {
        let error = URIHandlerError.remoteLoadingDisabled(RemoteFixtures.baseURI)
        let description = error.errorDescription ?? ""
        #expect(description.contains(RemoteFixtures.baseURI), "\(description)")
        #expect(description.contains("Remote loading is disabled"), "\(description)")
        #expect(!description.contains("--"), "\(description)")
    }

    @Test("a resource set without a remote handler refuses a remote document")
    func resourceSetRefusesRemoteDocument() async {
        let resourceSet = ResourceSet()
        await #expect(throws: URIHandlerError.remoteLoadingDisabled(RemoteFixtures.baseURI)) {
            try await resourceSet.loadEcoreResource(uri: RemoteFixtures.baseURI)
        }
        #expect(await resourceSet.allowsRemoteLoading == false)
    }

    @Test("a reference to a remote document is reported as unresolved by default")
    func remoteReferenceIsUnresolved() async throws {
        let resourceSet = ResourceSet()
        let resource = try await resourceSet.loadEcoreResource(
            text: RemoteFixtures.shapes(extending: RemoteFixtures.baseURI), uri: RemoteFixtures.shapesURI)
        let shapes = try #require(await resource.getRootObjects().first as? EPackage)
        let warnings = await resource.loadDiagnostics.filter { $0.severity == .warning }

        #expect(shapes.getEClass("Shape")?.eSuperTypes.isEmpty == true)
        #expect(warnings.count == 1)
        #expect(warnings.first?.code == EcoreLoadDiagnostic.remoteDocumentNotRead)
        #expect(warnings.first?.message.contains("'\(RemoteFixtures.baseURI)'") == true)
        #expect(warnings.first?.message.hasSuffix(": remote loading is not allowed") == true)
        #expect(warnings.first?.related.map(\.message).contains { $0.contains(RemoteFixtures.baseURI + "#//Named") } == true)
        #expect(await resourceSet.count() == 1)
    }

    // MARK: - Requests and responses

    @Test("a document is read with a GET request that carries the timeout of the handler")
    func readSendsGetWithTimeout() async throws {
        let stub = StubTransport(documents: [RemoteFixtures.baseURI: RemoteFixtures.base])
        let handler = RemoteURIHandler(timeout: 7, transport: stub.transport)
        let data = try await handler.read(RemoteFixtures.baseURI)

        #expect(data == Data(RemoteFixtures.base.utf8))
        let request = try #require(await stub.requests.first)
        #expect(request.method == .get)
        #expect(request.url.absoluteString == RemoteFixtures.baseURI)
        #expect(request.timeout == 7)
        #expect(RemoteURIHandler(transport: stub.transport).timeout == RemoteURIHandler.defaultTimeout)
    }

    @Test("a status other than success is an error that names the URI and the status", arguments: [404, 500, 301])
    func unsuccessfulStatusIsAnError(status: Int) async {
        let stub = StubTransport(documents: [RemoteFixtures.baseURI: RemoteFixtures.base], statuses: [.get: status])
        let handler = RemoteURIHandler(transport: stub.transport)
        let expected = URIHandlerError.unsuccessfulStatus(RemoteFixtures.baseURI, status)
        await #expect(throws: expected) { try await handler.read(RemoteFixtures.baseURI) }
        let description = expected.errorDescription ?? ""
        #expect(description.contains(RemoteFixtures.baseURI), "\(description)")
        #expect(description.contains(String(status)), "\(description)")
    }

    @Test("a response without a status, as for a scheme other than HTTP, is read as it is")
    func responseWithoutStatusIsRead() async throws {
        let handler = RemoteURIHandler(schemes: [RemoteFixtures.testScheme]) { _ in
            RemoteURIHandler.Response(statusCode: nil, data: Data(RemoteFixtures.base.utf8))
        }
        #expect(try await handler.read("\(RemoteFixtures.testScheme)://\(RemoteFixtures.host)/base.ecore").count > 0)
    }

    @Test("whether a document exists is asked with a HEAD request that downloads nothing")
    func existsSendsHead() async {
        let stub = StubTransport(documents: [RemoteFixtures.baseURI: RemoteFixtures.base])
        let handler = RemoteURIHandler(transport: stub.transport)
        #expect(await handler.exists(RemoteFixtures.baseURI))
        #expect(await !handler.exists("https://\(RemoteFixtures.host)/missing.ecore"))
        #expect(await stub.requests.map(\.method) == [.head, .head])
    }

    @Test("a server that does not answer HEAD requests is asked with GET instead", arguments: [405, 501])
    func existsFallsBackToGet(status: Int) async {
        let stub = StubTransport(documents: [RemoteFixtures.baseURI: RemoteFixtures.base], statuses: [.head: status])
        let handler = RemoteURIHandler(transport: stub.transport)
        #expect(await handler.exists(RemoteFixtures.baseURI))
        #expect(await stub.requests.map(\.method) == [.head, .get])
    }

    #if !os(WASI)
    @Test("the network request has the method, location and timeout of the request")
    func networkRequestConstruction() throws {
        let url = try #require(URL(string: RemoteFixtures.baseURI))
        for method in RemoteURIHandler.Method.allCases {
            let request = RemoteURIHandler.urlRequest(for: RemoteURIHandler.Request(url: url, method: method, timeout: 3))
            #expect(request.url == url)
            #expect(request.httpMethod == method.rawValue)
            #expect(request.timeoutInterval == 3)
        }
    }
    #endif

    // MARK: - Allowed for one resource set

    @Test("a remote handler reads through its transport")
    func remoteHandlerReadsThroughTransport() async throws {
        let stub = StubTransport(documents: [RemoteFixtures.baseURI: RemoteFixtures.base])
        let resourceSet = ResourceSet()
        await resourceSet.allowRemoteLoading(through: RemoteURIHandler(transport: stub.transport))
        let resource = try await resourceSet.loadEcoreResource(
            text: RemoteFixtures.shapes(extending: RemoteFixtures.baseURI), uri: RemoteFixtures.shapesURI)
        let shapes = try #require(await resource.getRootObjects().first as? EPackage)
        let base = try #require(await resourceSet.getMetamodel(uri: RemoteFixtures.baseNamespace))

        #expect(shapes.getEClass("Shape")?.eSuperTypes.map(\.id) == [try #require(base.getEClass("Named")).id])
        #expect(await stub.requested == [RemoteFixtures.baseURI])
        #expect(await resource.loadDiagnostics.isEmpty)
        #expect(await resourceSet.allowsRemoteLoading)
    }

    @Test("a remote handler serves only its schemes")
    func remoteHandlerSchemes() {
        let handler = RemoteURIHandler(transport: StubTransport().transport)
        #expect(handler.schemes == RemoteURIHandler.defaultSchemes)
        #expect(handler.canHandle("http://\(RemoteFixtures.host)/a.ecore"))
        #expect(handler.canHandle("HTTPS://\(RemoteFixtures.host)/a.ecore"))
        #expect(!handler.canHandle("file:///a.ecore"))
        #expect(!handler.canHandle("a.ecore"))
        #expect(!handler.canHandle("remote-test://\(RemoteFixtures.host)/a.ecore"))
        let custom = RemoteFixtures.testHandler(StubTransport())
        #expect(custom.canHandle("remote-test://\(RemoteFixtures.host)/a.ecore"))
        #expect(!custom.canHandle("https://\(RemoteFixtures.host)/a.ecore"))
    }

    @Test("a failure of the transport is reported with the URI")
    func transportFailureNamesURI() async {
        let handler = RemoteURIHandler(transport: { _ in throw CocoaError(.fileReadUnknown) })
        await #expect {
            try await handler.read(RemoteFixtures.baseURI)
        } throws: { error in
            guard case URIHandlerError.readFailed(let uri, _) = error else { return false }
            return uri == RemoteFixtures.baseURI
        }
        await #expect(throws: URIHandlerError.writeFailed(RemoteFixtures.baseURI, RemoteURIHandler.writingUnsupported)) {
            try await handler.write(Data(), to: RemoteFixtures.baseURI)
        }
    }

    @Test("allowing remote loading twice installs one handler, the one given last")
    func allowingIsIdempotent() async throws {
        let first = StubTransport()
        let second = StubTransport(documents: [RemoteFixtures.baseURI: RemoteFixtures.base])
        let resourceSet = ResourceSet()
        await resourceSet.allowRemoteLoading(through: RemoteURIHandler(transport: first.transport))
        await resourceSet.allowRemoteLoading(through: RemoteURIHandler(transport: second.transport))
        await resourceSet.allowRemoteLoading(through: RemoteURIHandler(transport: second.transport))

        #expect(await resourceSet.uriHandlers.count == 1)
        _ = try await resourceSet.loadEcoreResource(uri: RemoteFixtures.baseURI)
        #expect(await first.requested.isEmpty)
        #expect(await second.requested == [RemoteFixtures.baseURI])
    }

    @Test("a set allows remote loading only if a remote handler serves a remote scheme for it")
    func allowsRemoteLoadingIsAccurate() async {
        let withoutSchemes = ResourceSet()
        await withoutSchemes.allowRemoteLoading(through: RemoteURIHandler(schemes: [], transport: StubTransport().transport))
        #expect(await !withoutSchemes.allowsRemoteLoading)

        let fileOnly = ResourceSet()
        await fileOnly.allowRemoteLoading(
            through: RemoteURIHandler(schemes: [FileURIHandler.scheme], transport: StubTransport().transport))
        #expect(await !fileOnly.allowsRemoteLoading)

        let shadowed = ResourceSet()
        await shadowed.setURIHandlers([
            ClosureURIHandler(canHandle: { !DocumentLocation.isLocal($0) }, read: { throw URIHandlerError.notFound($0) })
        ])
        await shadowed.allowRemoteLoading(through: RemoteURIHandler(transport: StubTransport().transport))
        #expect(await !shadowed.allowsRemoteLoading)

        let custom = ResourceSet()
        await custom.allowRemoteLoading(through: RemoteFixtures.testHandler(StubTransport()))
        #expect(await custom.allowsRemoteLoading)
    }

    // MARK: - Allowed for a task

    @Test("remote loading allowed for a task serves every resource set within it and none outside it")
    func taskScopedOptIn() async throws {
        let uri = "\(RemoteFixtures.testScheme)://\(RemoteFixtures.host)/base.ecore"
        let stub = StubTransport(documents: [uri: RemoteFixtures.base])
        let loaded = try await RemoteLoading.withHandler(RemoteFixtures.testHandler(stub)) {
            let resourceSet = ResourceSet()
            #expect(await resourceSet.allowsRemoteLoading)
            return try await resourceSet.loadEcoreResource(uri: uri).getRootObjects().first is EPackage
        }
        #expect(loaded)
        #expect(RemoteLoading.handler == nil)
        let outside = ResourceSet()
        #expect(await !outside.allowsRemoteLoading)
        await #expect(throws: URIHandlerError.unsupportedScheme(uri)) {
            try await outside.loadEcoreResource(uri: uri)
        }
        #expect(await stub.requested == [uri])
    }

    @Test("tasks that run at the same time see only their own permission")
    func concurrentTasksAreIsolated() async throws {
        let uri = "\(RemoteFixtures.testScheme)://\(RemoteFixtures.host)/base.ecore"
        let stub = StubTransport(documents: [uri: RemoteFixtures.base])
        let results = await withTaskGroup(of: (Bool, Bool).self) { group in
            for index in 0..<8 {
                let allowed = index.isMultiple(of: 2)
                group.addTask {
                    let read: @Sendable () async -> Bool = {
                        (try? await ResourceSet().loadEcoreResource(uri: uri)) != nil
                    }
                    let succeeded = allowed
                        ? await RemoteLoading.withHandler(RemoteFixtures.testHandler(stub)) { await read() }
                        : await RemoteLoading.withHandler(nil) { await read() }
                    return (allowed, succeeded)
                }
            }
            var collected: [(Bool, Bool)] = []
            for await result in group { collected.append(result) }
            return collected
        }
        #expect(results.count == 8)
        #expect(results.allSatisfy { $0.0 == $0.1 })
        #expect(await stub.requested.count == 4)
    }

    @Test("a task-scoped handler without remote schemes does not allow remote loading")
    func taskScopedHandlerWithoutSchemes() async {
        let allowed = await RemoteLoading.withHandler(RemoteURIHandler(schemes: [], transport: StubTransport().transport)) {
            await ResourceSet().allowsRemoteLoading
        }
        #expect(!allowed)
    }
}
