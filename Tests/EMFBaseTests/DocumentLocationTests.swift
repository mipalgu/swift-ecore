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
}
