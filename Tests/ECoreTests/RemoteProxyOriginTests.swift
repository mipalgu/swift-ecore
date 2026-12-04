//
// RemoteProxyOriginTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Documents served from memory, with a record of every URI that was read.
private actor ProxyDocumentStore {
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
}

/// Verifies that a proxy read from a remote document never makes a resource set read a local one.
@Suite("Remote origin of proxies")
struct RemoteProxyOriginTests {
    /// The remote directory of the documents, on a host that cannot exist.
    static let remoteBase = "https://models.invalid/proxies/"

    /// The local directory of the documents, which a store stands for.
    static let localBase = "file:///proxies/"

    /// The `people` metamodel, whose people refer to friends.
    static let people = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
            name="people" nsURI="http://example.org/proxies/people" nsPrefix="people">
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
                xmlns:people="http://example.org/proxies/people" name="\(name)">\(reference)</people:Person>
            """
    }

    /// A resource set that reads local documents from one store and remote documents from another.
    fileprivate static func resourceSet(local: ProxyDocumentStore, remote: ProxyDocumentStore) async throws -> ResourceSet {
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            local.handler(serving: { DocumentLocation.isLocal($0) }),
            remote.handler(serving: { DocumentLocation.scheme(of: $0) == "https" }),
        ])
        _ = try await resourceSet.loadEcoreResource(text: people, uri: localBase + "people.ecore")
        return resourceSet
    }

    /// The proxy of the friend of the person that a document holds.
    ///
    /// - Parameters:
    ///   - uri: The URI of the document.
    ///   - resourceSet: The resource set that loads it.
    /// - Returns: The proxy.
    static func friendProxy(of uri: String, in resourceSet: ResourceSet) async throws -> ResourceProxy {
        let loaded = try await ModelIO.load(url: try #require(URL(string: uri)), resourceSet: resourceSet)
        let person = try #require(await loaded.resource.getRootObjects().first as? DynamicEObject)
        return try #require(person.eGet("friend") as? ResourceProxy)
    }

    @Test("A proxy of a remote document does not read the local document that it names")
    func remoteProxyDoesNotReadLocalDocument() async throws {
        let localModel = Self.localBase + "local.xmi"
        let remoteModel = Self.remoteBase + "remote.xmi"
        let local = ProxyDocumentStore([localModel: Self.person("local")])
        let remote = ProxyDocumentStore([remoteModel: Self.person("remote", friend: localModel)])
        let resourceSet = try await Self.resourceSet(local: local, remote: remote)
        let proxy = try await Self.friendProxy(of: remoteModel, in: resourceSet)

        #expect(proxy.referringDocument == remoteModel)
        #expect(await proxy.resolve(in: resourceSet) == nil)
        #expect(await proxy.targetResource(in: resourceSet) == nil)
        #expect(await proxy.resolveObject(in: resourceSet) == nil)
        #expect(await local.reads.isEmpty)
    }

    @Test("A proxy of a remote document does not resolve to a local document that is loaded already")
    func remoteProxyDoesNotResolveLoadedLocalDocument() async throws {
        let localModel = Self.localBase + "local.xmi"
        let remoteModel = Self.remoteBase + "remote.xmi"
        let local = ProxyDocumentStore([localModel: Self.person("local")])
        let remote = ProxyDocumentStore([remoteModel: Self.person("remote", friend: localModel)])
        let resourceSet = try await Self.resourceSet(local: local, remote: remote)
        _ = try await ModelIO.load(url: try #require(URL(string: localModel)), resourceSet: resourceSet)
        let proxy = try await Self.friendProxy(of: remoteModel, in: resourceSet)

        #expect(await proxy.resolve(in: resourceSet) == nil)
        #expect(await local.reads == [localModel])
    }

    @Test("A proxy of a remote document resolves a remote document")
    func remoteProxyResolvesRemoteDocument() async throws {
        let friendModel = Self.remoteBase + "friend.xmi"
        let remoteModel = Self.remoteBase + "remote.xmi"
        let local = ProxyDocumentStore([:])
        let remote = ProxyDocumentStore([
            remoteModel: Self.person("remote", friend: friendModel), friendModel: Self.person("friend"),
        ])
        let resourceSet = try await Self.resourceSet(local: local, remote: remote)
        let proxy = try await Self.friendProxy(of: remoteModel, in: resourceSet)

        let friend = try #require(await proxy.resolveObject(in: resourceSet) as? DynamicEObject)
        #expect(friend.eGet("name") as? String == "friend")
        #expect(await local.reads.isEmpty)
    }

    @Test("A proxy of a local document resolves a local document")
    func localProxyResolvesLocalDocument() async throws {
        let localModel = Self.localBase + "local.xmi"
        let referring = Self.localBase + "referring.xmi"
        let local = ProxyDocumentStore([
            localModel: Self.person("local"), referring: Self.person("referring", friend: localModel),
        ])
        let resourceSet = try await Self.resourceSet(local: local, remote: ProxyDocumentStore([:]))
        let proxy = try await Self.friendProxy(of: referring, in: resourceSet)

        #expect(proxy.referringDocument == referring)
        #expect(await proxy.resolve(in: resourceSet) != nil)
        #expect(await local.reads == [referring, localModel])
    }

    @Test("The document that holds a proxy does not change its identity or its description")
    func referringDocumentIsNotIdentity() {
        let plain = ResourceProxy(uri: Self.localBase + "local.xmi", fragment: "/")
        let held = ResourceProxy(
            uri: Self.localBase + "local.xmi", fragment: "/", qualifier: nil, referringDocument: Self.remoteBase + "a.xmi")
        #expect(plain == held)
        #expect(plain.hashValue == held.hashValue)
        #expect(plain.referringDocument == nil)
        #expect(String(describing: plain) == String(describing: held))
        #expect(String(describing: plain).contains("fragment"))
    }
}
