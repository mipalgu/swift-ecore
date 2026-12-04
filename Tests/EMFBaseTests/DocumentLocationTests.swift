//
// DocumentLocationTests.swift
// EMFBaseTests
//
// Copyright © 2026 Rene Hexel. All rights reserved.
//

import Foundation
import Testing

@testable import EMFBase

/// Verifies the one definition of which locations name documents of the local file system.
@Suite("Document locations")
struct DocumentLocationTests {
    @Test("a reference without a scheme names a local document", arguments: [
        "base.ecore", "models/base.ecore", "../base.ecore", "/models/base.ecore", "base.ecore#//Named",
        "my models/base.ecore",
    ])
    func schemelessReferencesAreLocal(reference: String) {
        #expect(DocumentLocation.scheme(of: reference) == nil)
        #expect(DocumentLocation.isLocal(reference))
    }

    @Test("a file URI names a local document", arguments: [
        "file:///models/base.ecore", "FILE:///models/base.ecore", "file:/models/base.ecore",
    ])
    func fileURIsAreLocal(reference: String) throws {
        #expect(DocumentLocation.scheme(of: reference) == DocumentLocation.fileScheme)
        #expect(DocumentLocation.isLocal(reference))
        #expect(DocumentLocation.isLocal(try #require(URL(string: reference))))
    }

    @Test("a path that starts with a drive letter names a local document and has no scheme", arguments: [
        "C:/models/base.ecore", "c:/models/base.ecore", "c:\\models\\base.ecore", "D:\\models\\base.ecore",
        "C:relative/base.ecore", "C:base.ecore",
    ])
    func driveLetterPathsAreLocal(reference: String) {
        #expect(DocumentLocation.scheme(of: reference) == nil)
        #expect(DocumentLocation.isLocal(reference))
        #expect(!DocumentLocation.isNetworkLocation(reference))
    }

    @Test("a URL whose one-letter scheme is the letter of a drive names a local document", arguments: [
        "C:/models/base.ecore", "c:/models/base.ecore", "C:relative/base.ecore",
    ])
    func driveLetterURLsAreLocal(reference: String) throws {
        let url = try #require(URL(string: reference))
        #expect(url.scheme?.count == 1, "\(url.absoluteString)")
        #expect(DocumentLocation.isLocal(url))
    }

    @Test("a file URI without a remote authority names a local document", arguments: [
        "file:///x", "file:/x", "file://localhost/x", "file://LOCALHOST/models/base.ecore",
        "file:///C:/models/base.ecore", "file://localhost/C:/models/base.ecore", "file:base.ecore",
        "file:///models/base.ecore#//Named",
    ])
    func fileURIsWithoutRemoteAuthorityAreLocal(reference: String) throws {
        #expect(DocumentLocation.isLocal(reference))
        #expect(!DocumentLocation.isNetworkLocation(reference))
        #expect(DocumentLocation.isLocal(try #require(URL(string: reference))))
    }

    @Test("a file URI with the authority of another host names a network document", arguments: [
        "file://server/share/base.ecore", "FILE://Server/share/base.ecore", "file://models.invalid/base.ecore",
        "file://user@localhost/base.ecore", "file://localhost:445/base.ecore", "file://server",
        "file:////server/share/base.ecore", "file://localhost//server/share/base.ecore",
        "file:///%2F%2Fserver/share/base.ecore", "file://///server/share/base.ecore",
        "file:///%5C%5Cserver/share/base.ecore", "file://server/share/base.ecore#//Named",
    ])
    func fileURIsWithRemoteAuthorityAreNetworkLocations(reference: String) {
        #expect(DocumentLocation.scheme(of: reference) == DocumentLocation.fileScheme)
        #expect(!DocumentLocation.isLocal(reference))
        #expect(DocumentLocation.isNetworkLocation(reference))
        if let url = URL(string: reference) { #expect(!DocumentLocation.isLocal(url), "\(url.absoluteString)") }
    }

    @Test("a UNC path names a network document", arguments: [
        "\\\\server\\share\\base.ecore", "//server/share/base.ecore", "\\\\server/share/base.ecore",
        "\\/server/share/base.ecore", "\\\\?\\UNC\\server\\share\\base.ecore", "//?/unc/server/share/base.ecore",
        "\\\\models.invalid\\share",
    ])
    func uncPathsAreNetworkLocations(reference: String) {
        #expect(DocumentLocation.scheme(of: reference) == nil)
        #expect(!DocumentLocation.isLocal(reference))
        #expect(DocumentLocation.isNetworkLocation(reference))
    }

    @Test("a URL that names another host without a scheme names a network document")
    func schemelessURLWithHostIsNetworkLocation() throws {
        let url = try #require(URL(string: "//server/share/base.ecore"))
        #expect(!DocumentLocation.isLocal(url))
    }

    @Test("a device path of a drive names a local document", arguments: [
        "\\\\?\\C:\\models\\base.ecore", "\\\\.\\C:\\models\\base.ecore", "//?/C:/models/base.ecore",
        "///models/base.ecore", "//",
    ])
    func devicePathsOfDrivesAreLocal(reference: String) {
        #expect(DocumentLocation.isLocal(reference))
        #expect(!DocumentLocation.isNetworkLocation(reference))
    }

    @Test("a URI of a scheme other than file is remote but not a network file location", arguments: [
        "http://server/share/base.ecore", "https://models.invalid/base.ecore", "urn:example:base",
    ])
    func otherSchemesAreNotNetworkFileLocations(reference: String) {
        #expect(!DocumentLocation.isLocal(reference))
        #expect(!DocumentLocation.isNetworkLocation(reference))
    }

    @Test("the host of a network file location is named in lowercase without user information", arguments: [
        ("file://Server/share/base.ecore", "server"), ("file://user:secret@server/share/base.ecore", "server"),
        ("file:////server/share/base.ecore", "server"), ("file://///server/share/base.ecore", "server"),
        ("//server/share/base.ecore", "server"), ("\\\\SERVER\\share\\base.ecore", "server"),
        ("\\\\?\\UNC\\server\\share\\base.ecore", "server"), ("file://server", "server"),
    ])
    func networkHostIsNamed(reference: String, host: String) {
        #expect(DocumentLocation.isNetworkLocation(reference))
        #expect(DocumentLocation.networkHost(of: reference) == host)
    }

    @Test("a location that is not a network file location has no network host", arguments: [
        "file:///models/base.ecore", "file://localhost/models/base.ecore", "base.ecore", "C:/models/base.ecore",
        "\\\\?\\C:\\models\\base.ecore", "https://server/base.ecore", "urn:example:base",
    ])
    func otherLocationsHaveNoNetworkHost(reference: String) {
        #expect(!DocumentLocation.isNetworkLocation(reference))
        #expect(DocumentLocation.networkHost(of: reference) == nil)
    }

    @Test("a URI of another scheme names a remote document", arguments: [
        ("http://example.org/base.ecore", "http"), ("HTTPS://example.org/base.ecore", "https"),
        ("urn:example:base", "urn"), ("platform:/resource/base.ecore", "platform"),
        ("remote-test+v1.2://example.org/base.ecore", "remote-test+v1.2"),
    ])
    func otherSchemesAreRemote(reference: String, scheme: String) throws {
        #expect(DocumentLocation.scheme(of: reference) == scheme)
        #expect(!DocumentLocation.isLocal(reference))
        #expect(!DocumentLocation.isLocal(try #require(URL(string: reference))))
    }

    @Test("redaction removes the user information of every URI in a text", arguments: [
        ("https://user:secret@example.org/base.ecore", "https://example.org/base.ecore"),
        ("http://token@example.org:8080/a#//B", "http://example.org:8080/a#//B"),
        ("The request for https://u:p@example.org/x failed, see http://v@example.org/y",
         "The request for https://example.org/x failed, see http://example.org/y"),
        ("https://example.org/a@b.ecore", "https://example.org/a@b.ecore"),
        ("mailto:someone@example.org", "mailto:someone@example.org"),
        ("file:///models/base.ecore", "file:///models/base.ecore"),
        ("base.ecore", "base.ecore"),
    ])
    func redactionRemovesUserInformation(text: String, expected: String) {
        #expect(DocumentLocation.redactingUserInformation(in: text) == expected)
    }

    @Test("decoding a text document refuses a remote location and reads a local one")
    func decodedTextUsesTheSameDefinition() throws {
        let remote = try #require(URL(string: "https://models.invalid/base.ecore"))
        #expect(throws: CocoaError.self) { try DecodedText(contentsOf: remote) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("note.txt")
        try "local".write(to: file, atomically: testWritesAtomically, encoding: .utf8)
        #expect(try DecodedText(contentsOf: file).text == "local")
    }

    @Test("decoding a text document refuses a network location without reading it")
    func decodedTextRefusesNetworkLocations() throws {
        let network = try #require(URL(string: "file://models.invalid/share/base.ecore"))
        #expect(throws: CocoaError.self) { try DecodedText(contentsOf: network) }
    }

    @Test("decoding a text document does not echo the credentials of a refused location")
    func decodedTextRedactsRefusedLocation() throws {
        let remote = try #require(URL(string: "https://user:secret@models.invalid/base.ecore"))
        do {
            _ = try DecodedText(contentsOf: remote)
            Issue.record("expected a failure")
        } catch {
            #expect(!String(describing: error).contains("secret"), "\(error)")
            #expect(!error.localizedDescription.contains("secret"), "\(error.localizedDescription)")
        }
    }
}
