//
// URIMapTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

@testable import ECore

/// Tests of which URIs an entry of the URI map of a resource set rewrites.
@Suite("URI map")
struct URIMapTests {
    @Test("a key without a trailing slash maps that URI only")
    func exactKeyMapsOnlyItself() async {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: "http://example.org/base", to: "file:///models/base.ecore")
        #expect(await resourceSet.convertURI("http://example.org/base") == "file:///models/base.ecore")
        #expect(await resourceSet.convertURI("http://example.org/baseline") == "http://example.org/baseline")
        #expect(await resourceSet.convertURI("http://example.org/base/more") == "http://example.org/base/more")
    }

    @Test("a key with a trailing slash maps every URI that starts with it")
    func prefixKeyMapsItsDescendants() async {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: "http://example.org/models/", to: "file:///repository/")
        #expect(await resourceSet.convertURI("http://example.org/models/base.ecore") == "file:///repository/base.ecore")
        #expect(await resourceSet.convertURI("http://example.org/models/sub/a.ecore") == "file:///repository/sub/a.ecore")
        #expect(await resourceSet.convertURI("http://example.org/modelsX/a.ecore") == "http://example.org/modelsX/a.ecore")
    }

    @Test("the longest matching prefix wins, whatever the order of the entries", arguments: [false, true])
    func longestPrefixWins(reversed: Bool) async {
        let resourceSet = ResourceSet()
        var entries = [
            ("http://example.org/", "file:///general/"), ("http://example.org/models/", "file:///specific/"),
        ]
        if reversed { entries.reverse() }
        for (key, value) in entries { await resourceSet.mapURI(from: key, to: value) }
        #expect(await resourceSet.convertURI("http://example.org/models/a.ecore") == "file:///specific/a.ecore")
        #expect(await resourceSet.convertURI("http://example.org/other/a.ecore") == "file:///general/other/a.ecore")
    }

    @Test("an exact entry wins over a prefix entry")
    func exactEntryWinsOverPrefix() async {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: "http://example.org/", to: "file:///general/")
        await resourceSet.mapURI(from: "http://example.org/base", to: "file:///models/base.ecore")
        #expect(await resourceSet.convertURI("http://example.org/base") == "file:///models/base.ecore")
        #expect(await resourceSet.convertURI("http://example.org/basement") == "file:///general/basement")
    }

    @Test("entries chain, through exact and prefix entries alike")
    func entriesChain() async {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: "urn:example:base", to: "http://example.org/models/base.ecore")
        await resourceSet.mapURI(from: "http://example.org/models/", to: "file:///repository/")
        await resourceSet.mapURI(from: "file:///repository/base.ecore", to: "file:///release/base.ecore")
        #expect(await resourceSet.convertURI("urn:example:base") == "file:///release/base.ecore")
        #expect(await resourceSet.convertURI("http://example.org/models/other.ecore") == "file:///repository/other.ecore")
    }

    @Test("a loop of entries leaves the URI unchanged and makes reading it fail with the chain")
    func loopIsReported() async throws {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: "urn:example:a", to: "urn:example:b")
        await resourceSet.mapURI(from: "urn:example:b", to: "urn:example:c")
        await resourceSet.mapURI(from: "urn:example:c", to: "urn:example:a")
        #expect(await resourceSet.convertURI("urn:example:b") == "urn:example:b")
        let error = await #expect(throws: URIMapError.self) {
            _ = try await resourceSet.loadEcoreResource(uri: "urn:example:b")
        }
        #expect(error == .loop(["urn:example:b", "urn:example:c", "urn:example:a", "urn:example:b"]))
        #expect(error?.failureReason?.contains("urn:example:b -> urn:example:c -> urn:example:a") == true)
    }

    @Test("an entry whose target starts with its own key ends the chain with an error that names the URI and the entry",
        arguments: [
            ("http://example.org/", "http://example.org/mirror/", "http://example.org/base.ecore"),
            ("file:///m/", "file:///m/v2/", "file:///m/base.ecore"),
        ])
    func growingChainIsBounded(key: String, target: String, uri: String) async throws {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: key, to: target)
        #expect(await resourceSet.convertURI(uri) == uri)
        let error = await #expect(throws: URIMapError.self) {
            _ = try await resourceSet.loadEcoreResource(uri: uri)
        }
        #expect(error == .unbounded(uri: uri, logicalURI: key, physicalURI: target))
        let description = error?.errorDescription ?? ""
        #expect(description.contains(uri) && description.contains(key + URIMapError.chainSeparator + target), "\(description)")
        #expect(error?.failureReason?.contains(key + URIMapError.chainSeparator + target) == true)
        #expect(URIMap.maximumChainLength > 0)
    }

    @Test("an unbounded chain names its URIs without their user information")
    func unboundedChainIsRedacted() {
        let error = URIMapError.unbounded(
            uri: "https://user:secret@example.org/a.ecore", logicalURI: "https://user:secret@example.org/",
            physicalURI: "https://user:secret@example.org/mirror/")
        for text in [error.errorDescription, error.failureReason] {
            #expect(text?.contains("secret") == false, "\(text ?? "")")
            #expect(text?.contains("https://example.org/mirror/") == true, "\(text ?? "")")
        }
    }

    @Test("a URI that maps to itself is no loop")
    func identityEntryIsNoLoop() async {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: "file:///models/base.ecore", to: "file:///models/base.ecore")
        #expect(await resourceSet.convertURI("file:///models/base.ecore") == "file:///models/base.ecore")
    }

    @Test("keys and looked-up URIs are compared in canonical form", arguments: [
        ("file:///models/./sub/../base.ecore", "file:///models/base.ecore"),
        ("file:///models/base.ecore", "file:///models//base.ecore"),
        ("file:///c:/models/base.ecore", "file:///C:/models/base.ecore"),
    ])
    func keysAreCanonicalised(key: String, lookup: String) async {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: key, to: "urn:example:mapped")
        #expect(await resourceSet.convertURI(lookup) == "urn:example:mapped")
    }

    @Test("a relative key maps exactly the same relative text")
    func relativeKeysMapTheirText() async {
        let resourceSet = ResourceSet()
        await resourceSet.mapURI(from: "base.ecore", to: "file:///models/base.ecore")
        #expect(await resourceSet.convertURI("base.ecore") == "file:///models/base.ecore")
        #expect(await resourceSet.convertURI("./base.ecore") == "./base.ecore")
        #expect(await resourceSet.convertURI("file:///elsewhere/base.ecore") == "file:///elsewhere/base.ecore")
    }
}
