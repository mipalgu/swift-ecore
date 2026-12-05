//
// CrossDocumentOppositeTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Verifies that the opposite of a reference in another document of a cycle resolves.
@Suite("Opposites across documents")
struct CrossDocumentOppositeTests {
    /// The documents of the tests, by file name.
    ///
    /// `loop-a.ecore` and `loop-b.ecore` refer to each other, and each of their references is
    /// the opposite of the other; `lone.ecore` names an opposite in a document that does not exist.
    static let documents: [String: String] = [
        "loop-a.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="a" nsURI="http://example.org/opposites/a" nsPrefix="a">
          <eClassifiers xsi:type="ecore:EClass" name="Author">
            <eStructuralFeatures xsi:type="ecore:EReference" name="books" upperBound="-1"
                eType="ecore:EClass loop-b.ecore#//Book" eOpposite="loop-b.ecore#//Book/authors"/>
          </eClassifiers>
        </ecore:EPackage>
        """,
        "loop-b.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="b" nsURI="http://example.org/opposites/b" nsPrefix="b">
          <eClassifiers xsi:type="ecore:EClass" name="Book">
            <eStructuralFeatures xsi:type="ecore:EReference" name="authors" upperBound="-1"
                eType="ecore:EClass loop-a.ecore#//Author" eOpposite="loop-a.ecore#//Author/books"/>
          </eClassifiers>
        </ecore:EPackage>
        """,
        "lone.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="lone" nsURI="http://example.org/opposites/lone" nsPrefix="lone">
          <eClassifiers xsi:type="ecore:EClass" name="Reader">
            <eStructuralFeatures xsi:type="ecore:EReference" name="shelf" eType="ecore:EClass #//Reader"
                eOpposite="absent.ecore#//Shelf/readers"/>
          </eClassifiers>
        </ecore:EPackage>
        """,
    ]

    /// Writes the documents into a new temporary directory.
    ///
    /// - Returns: The directory.
    /// - Throws: The error of the file system.
    static func directory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, text) in documents {
            try text.write(to: directory.appendingPathComponent(name), atomically: testWritesAtomically, encoding: .utf8)
        }
        return directory
    }

    /// The messages of the errors that validating packages on their own reports.
    ///
    /// - Parameter packages: The packages to validate.
    /// - Returns: The messages of the unresolved references.
    static func unresolvedMessages(_ packages: [EPackage]) -> [String] {
        EcoreValidator().validate(MetamodelIndex(roots: packages))
            .filter { $0.code == .everyProxyResolves }.map(\.message)
    }

    @Test(
        "An opposite in another document of a cycle resolves when one document is loaded alone",
        arguments: [["loop-a.ecore"], ["loop-b.ecore"], ["loop-a.ecore", "loop-b.ecore"], ["loop-b.ecore", "loop-a.ecore"]])
    func oppositeResolves(names: [String]) async throws {
        let directory = try Self.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        try await ModelIO.registerMetamodels(at: names.map(directory.appendingPathComponent), in: resourceSet)
        let a = try #require(await resourceSet.getMetamodel(uri: "http://example.org/opposites/a"))
        let b = try #require(await resourceSet.getMetamodel(uri: "http://example.org/opposites/b"))

        for package in [a, b] {
            let retained = package.origin?.unresolvedReferences.values.flatMap(\.keys) ?? []
            #expect(!retained.contains(.eOpposite), "\(package.name)")
            #expect(package.origin?.externalOpposites.count == 1, "\(package.name)")
            #expect(Self.unresolvedMessages([package]).isEmpty, "\(package.name)")
        }
        #expect(Self.unresolvedMessages([a, b]).isEmpty)
    }

    @Test("An opposite in a document that does not exist stays unresolved and is reported")
    func missingOppositeIsReported() async throws {
        let directory = try Self.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        let packages = try await ModelIO.registerMetamodels(
            at: [directory.appendingPathComponent("lone.ecore")], in: resourceSet)
        let lone = try #require(packages.first)
        let retained = lone.origin?.unresolvedReferences.values.flatMap(\.keys) ?? []
        #expect(retained.contains(.eOpposite))
        #expect(Self.unresolvedMessages([lone]).contains { $0.contains("absent.ecore#//Shelf/readers") })
    }

    @Test("An opposite that names a class rather than a reference stays unresolved")
    func oppositeNamingAClassIsReported() async throws {
        let directory = try Self.directory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let text = try #require(Self.documents["loop-a.ecore"])
            .replacingOccurrences(of: "eOpposite=\"loop-b.ecore#//Book/authors\"", with: "eOpposite=\"loop-b.ecore#//Book\"")
        try text.write(to: directory.appendingPathComponent("loop-a.ecore"), atomically: testWritesAtomically, encoding: .utf8)
        let resourceSet = ResourceSet()
        try await ModelIO.registerMetamodels(at: [directory.appendingPathComponent("loop-a.ecore")], in: resourceSet)
        let a = try #require(await resourceSet.getMetamodel(uri: "http://example.org/opposites/a"))
        let retained = a.origin?.unresolvedReferences.values.flatMap(\.keys) ?? []
        #expect(retained.contains(.eOpposite))
    }
}
