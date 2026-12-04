//
// RemoteOriginTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Documents served from memory, with a record of every URI that was read.
///
/// The tests of remote origin read every document, local, remote or on another host, through
/// stores, so that they never touch the file system or the network and can tell which
/// documents a resource set has read.
private actor DocumentStore {
    /// The text of each document, by URI.
    private let documents: [String: String]

    /// The URIs that were read, in order, including those of documents that do not exist.
    private(set) var reads: [String] = []

    /// Creates a store.
    ///
    /// - Parameter documents: The text of each document, by URI.
    init(_ documents: [String: String]) {
        self.documents = documents
    }

    /// Reads a document and records that it was read.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: The bytes of the document.
    /// - Throws: ``URIHandlerError/notFound(_:)`` if the store holds no document with the URI.
    func read(_ uri: String) throws -> Data {
        reads.append(uri)
        guard let text = documents[uri] else { throw URIHandlerError.notFound(uri) }
        return Data(text.utf8)
    }

    /// A handler that reads the URIs it serves from this store.
    ///
    /// - Parameter serves: Whether the handler serves a URI.
    /// - Returns: The handler.
    nonisolated func handler(serving serves: @escaping @Sendable (String) -> Bool) -> ClosureURIHandler {
        ClosureURIHandler(canHandle: serves, read: { try await self.read($0) })
    }

    /// A remote handler whose transport reads from this store.
    ///
    /// - Returns: A handler of the default remote schemes.
    nonisolated func remoteHandler() -> RemoteURIHandler {
        RemoteURIHandler(transport: { request in
            guard let data = try? await self.read(request.url.absoluteString) else { return .init(statusCode: 404) }
            return .init(statusCode: 200, data: data)
        })
    }
}

/// How the tests of remote origin read remote documents.
enum RemoteReader: String, CaseIterable, CustomTestStringConvertible {
    /// A ``RemoteURIHandler`` with a transport that serves from memory.
    case remoteHandler

    /// A handler of the host that serves `https:` URIs, which is not a ``RemoteURIHandler``.
    case customHandler

    var testDescription: String { rawValue }
}

/// The documents of the tests of remote origin.
private enum OriginFixtures {
    /// A host name that cannot exist, so that no test could reach it even by mistake.
    static let host = "models.invalid"

    /// The remote directory of the documents.
    static let remoteBase = "https://\(host)/origin/"

    /// The local directory of the documents, which the stores stand for.
    static let localBase = "file:///origin/"

    /// The directory of the documents on a share of another host, which the stores stand for.
    static let shareBase = "file://\(host)/share/"

    /// The XML declaration and the namespaces with which every Ecore document starts.
    static let ecoreHeader = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
        """

    /// The `base` metamodel, which declares `Named`.
    static let base = ecoreHeader + """
         name="base" nsURI="http://example.org/origin/base" nsPrefix="base">
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true"/>
        </ecore:EPackage>
        """

    /// A `shapes` metamodel whose class extends `Named` of the document at a location.
    ///
    /// - Parameter target: The location of the document of `base`, as the reference writes it.
    /// - Returns: The document.
    static func shapes(extending target: String) -> String {
        ecoreHeader + """
             name="shapes" nsURI="http://example.org/origin/shapes" nsPrefix="shapes">
              <eClassifiers xsi:type="ecore:EClass" name="Shape" eSuperTypes="\(target)#//Named"/>
            </ecore:EPackage>
            """
    }

    /// The `people` metamodel, whose people refer to friends.
    static let people = ecoreHeader + """
         name="people" nsURI="http://example.org/origin/people" nsPrefix="people">
          <eClassifiers xsi:type="ecore:EClass" name="Person">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="name"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="friend" eType="#//Person"/>
          </eClassifiers>
        </ecore:EPackage>
        """

    /// A model of one person, who may have a friend in another document.
    ///
    /// - Parameters:
    ///   - name: The name of the person.
    ///   - friend: The URI of the document of the friend, or `nil` for none.
    /// - Returns: The document.
    static func person(_ name: String, friend: String? = nil) -> String {
        let reference = friend.map { "\n  <friend href=\"\($0)#/\"/>\n" } ?? ""
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <people:Person xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
                xmlns:people="http://example.org/origin/people" name="\(name)">\(reference)</people:Person>
            """
    }

    /// A resource set that reads local documents from one store and remote documents from another.
    ///
    /// - Parameters:
    ///   - local: The store of the local documents.
    ///   - remote: The store of the remote documents.
    ///   - reader: How the remote documents are read.
    /// - Returns: The resource set.
    static func resourceSet(local: DocumentStore, remote: DocumentStore, reader: RemoteReader) async -> ResourceSet {
        let resourceSet = ResourceSet()
        let remoteHandler: any URIHandler = switch reader {
        case .remoteHandler: remote.remoteHandler()
        case .customHandler: remote.handler(serving: { DocumentLocation.scheme(of: $0) == "https" })
        }
        await resourceSet.setURIHandlers([local.handler(serving: { DocumentLocation.isLocal($0) }), remoteHandler])
        return resourceSet
    }

    /// The warnings of the load diagnostics of a resource.
    ///
    /// - Parameter resource: The resource.
    /// - Returns: The messages of the diagnostics of severity warning, in order.
    static func warnings(of resource: Resource) async -> [String] {
        await resource.loadDiagnostics.filter { $0.severity == .warning }.map(\.message)
    }
}

/// Tests that a document that was read remotely never makes a resource set read a local
/// document, whichever way the document was read.
@Suite("Remote origin")
struct RemoteOriginTests {
    /// The end of the warning about a reference from a remote document to a local one.
    static let refusalSuffix = ": " + EcoreLoadDiagnostic.Reason.localDocumentFromRemote

    /// The end of the warning about a reference from a remote document to a file on another host.
    static let networkRefusalSuffix = ": " + EcoreLoadDiagnostic.Reason.networkFileFromRemote

    @Test("a model loaded from a remote location does not resolve a reference to a local document",
        arguments: RemoteReader.allCases)
    func remoteModelKeepsLocalReferenceUnresolved(reader: RemoteReader) async throws {
        let localModel = OriginFixtures.localBase + "local.xmi"
        let remoteModel = OriginFixtures.remoteBase + "remote.xmi"
        let local = DocumentStore([localModel: OriginFixtures.person("local")])
        let remote = DocumentStore([remoteModel: OriginFixtures.person("remote", friend: localModel)])
        let resourceSet = await OriginFixtures.resourceSet(local: local, remote: remote, reader: reader)
        _ = try await resourceSet.loadEcoreResource(text: OriginFixtures.people, uri: OriginFixtures.localBase + "people.ecore")

        let loaded = try await ModelIO.load(url: try #require(URL(string: remoteModel)), resourceSet: resourceSet)
        let report = await loaded.resource.resolveProxies()

        #expect(report.resolved == 0)
        #expect(report.unresolved.map(\.uri) == [localModel])
        let localReads = await local.reads
        #expect(localReads.isEmpty, "\(localReads)")
        let reason = await resourceSet.unresolvedReason(for: localModel, referencedFrom: loaded.resource.uri)
        #expect(reason.reason == EcoreLoadDiagnostic.Reason.localDocumentFromRemote)
        #expect(await remote.reads == [remoteModel])
    }

    @Test("a model loaded from a local location resolves a reference to a local document")
    func localModelResolvesLocalReference() async throws {
        let localModel = OriginFixtures.localBase + "local.xmi"
        let referring = OriginFixtures.localBase + "referring.xmi"
        let local = DocumentStore([
            localModel: OriginFixtures.person("local"), referring: OriginFixtures.person("referring", friend: localModel),
        ])
        let resourceSet = await OriginFixtures.resourceSet(local: local, remote: DocumentStore([:]), reader: .remoteHandler)
        _ = try await resourceSet.loadEcoreResource(text: OriginFixtures.people, uri: OriginFixtures.localBase + "people.ecore")

        let loaded = try await ModelIO.load(url: try #require(URL(string: referring)), resourceSet: resourceSet)
        let report = await loaded.resource.resolveProxies()

        #expect(report.resolved == 1)
        #expect(report.unresolved.isEmpty)
        #expect(await local.reads == [referring, localModel])
    }

    @Test("a metamodel registered from a remote location does not load a local document it refers to",
        arguments: RemoteReader.allCases)
    func remoteMetamodelKeepsLocalReferenceUnresolved(reader: RemoteReader) async throws {
        let localBase = OriginFixtures.localBase + "base.ecore"
        let remoteShapes = OriginFixtures.remoteBase + "shapes.ecore"
        let local = DocumentStore([localBase: OriginFixtures.base])
        let remote = DocumentStore([remoteShapes: OriginFixtures.shapes(extending: localBase)])
        let resourceSet = await OriginFixtures.resourceSet(local: local, remote: remote, reader: reader)

        let packages = try await ModelIO.registerMetamodels(
            at: [try #require(URL(string: remoteShapes))], in: resourceSet)

        let shapes = try #require(packages.first)
        #expect(shapes.getEClass("Shape")?.eSuperTypes.isEmpty == true)
        let localReads = await local.reads
        #expect(localReads.isEmpty, "\(localReads)")
        let resource = try #require(await resourceSet.loadedResource(at: remoteShapes))
        let warnings = await OriginFixtures.warnings(of: resource)
        #expect(warnings.count == 1)
        #expect(warnings.first?.hasSuffix(Self.refusalSuffix) == true, "\(warnings)")
        #expect(await resourceSet.getMetamodel(uri: "http://example.org/origin/base") == nil)
    }

    @Test("a UML model read from a remote location does not convert the local documents it refers to")
    func remoteUMLModelKeepsLocalReferencesUnresolved() async throws {
        let directory = OMGXMIDialectTests.directory
        let localClasses = OriginFixtures.localBase + "library-classes.uml"
        let remoteExtension = OriginFixtures.remoteBase + "library-extension.uml"
        let extensionText = try String(
            contentsOf: directory.appendingPathComponent("library-extension.uml"), encoding: .utf8
        ).replacingOccurrences(of: "href=\"library-classes.uml#", with: "href=\"\(localClasses)#")
        let local = DocumentStore([
            localClasses: try String(contentsOf: directory.appendingPathComponent("library-classes.uml"), encoding: .utf8)
        ])
        let remote = DocumentStore([remoteExtension: extensionText])
        let resourceSet = await OriginFixtures.resourceSet(local: local, remote: remote, reader: .remoteHandler)
        await UMLToEcore.registerEcoreProfile(in: resourceSet)

        let read = try await UMLFormat.read(url: try #require(URL(string: remoteExtension)), resourceSet: resourceSet)
        let result = try await UMLToEcore.convert(read.resource)

        let archive = try #require(result.packages.first { $0.name == "archive" }?.getEClass("Archive"))
        #expect(archive.eSuperTypes.isEmpty)
        #expect(!result.packages.contains { $0.name == "library" })
        let localReads = await local.reads
        #expect(localReads.isEmpty, "\(localReads)")
    }

    // MARK: - Files on other hosts

    @Test("a remote document does not make a resource set read a file on another host", arguments: [
        "file://\(OriginFixtures.host)/share/base.ecore", "file://other.invalid/share/base.ecore",
    ])
    func remoteDocumentCannotReadNetworkFiles(target: String) async throws {
        let remoteShapes = OriginFixtures.remoteBase + "shapes.ecore"
        let share = DocumentStore([target: OriginFixtures.base])
        let remote = DocumentStore([remoteShapes: OriginFixtures.shapes(extending: target)])
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            share.handler(serving: { DocumentLocation.isNetworkLocation($0) }), remote.remoteHandler(),
        ])

        let resource = try await resourceSet.loadEcoreResource(uri: remoteShapes)

        let shapes = try #require(await resource.getRootObjects().first as? EPackage)
        #expect(shapes.getEClass("Shape")?.eSuperTypes.isEmpty == true)
        let shareReads = await share.reads
        #expect(shareReads.isEmpty, "\(shareReads)")
        let warnings = await OriginFixtures.warnings(of: resource)
        #expect(warnings.count == 1)
        #expect(warnings.first?.hasSuffix(Self.networkRefusalSuffix) == true, "\(warnings)")
    }

    @Test("a document on a share reads the documents it refers to on the same share only", arguments: [
        ("base.ecore", true), ("file://\(OriginFixtures.host)/share/base.ecore", true),
        ("file://MODELS.invalid/share/base.ecore", true), ("file://other.invalid/share/base.ecore", false),
        ("file:///share/base.ecore", false),
    ])
    func shareDocumentReadsItsOwnShare(target: String, followed: Bool) async throws {
        let shapesURI = OriginFixtures.shareBase + "shapes.ecore"
        let documents = [
            shapesURI: OriginFixtures.shapes(extending: target),
            OriginFixtures.shareBase + "base.ecore": OriginFixtures.base,
            "file://MODELS.invalid/share/base.ecore": OriginFixtures.base,
            "file://other.invalid/share/base.ecore": OriginFixtures.base,
        ]
        let share = DocumentStore(documents)
        let local = DocumentStore(["file:///share/base.ecore": OriginFixtures.base])
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            share.handler(serving: { DocumentLocation.isNetworkLocation($0) }),
            local.handler(serving: { DocumentLocation.isLocal($0) }),
        ])

        let resource = try await resourceSet.loadEcoreResource(uri: shapesURI)

        let shapes = try #require(await resource.getRootObjects().first as? EPackage)
        #expect(shapes.getEClass("Shape")?.eSuperTypes.map(\.name) == (followed ? ["Named"] : []))
        let shareReads = await share.reads
        #expect(shareReads.count == (followed ? 2 : 1), "\(shareReads)")
        let localReads = await local.reads
        #expect(localReads.isEmpty, "\(localReads)")
        let warnings = await OriginFixtures.warnings(of: resource)
        #expect(warnings.count == (followed ? 0 : 1), "\(warnings)")
        let suffix = DocumentLocation.isLocal(target) ? Self.refusalSuffix : Self.networkRefusalSuffix
        if !followed { #expect(warnings.first?.hasSuffix(suffix) == true, "\(warnings)") }
    }
}
