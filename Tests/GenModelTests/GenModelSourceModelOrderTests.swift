//
// GenModelSourceModelOrderTests.swift
// GenModelTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import GenModel

/// Verifies that a generator model whose source models refer to each other loads each once.
@Suite("GenModel source models that refer to each other")
struct GenModelSourceModelOrderTests {
    /// The Ecore model that the other one extends.
    static let base = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
            name="base" nsURI="http://example.org/base" nsPrefix="base">
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true"/>
        </ecore:EPackage>
        """

    /// The Ecore model whose class extends a class of the other.
    static let shapes = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
            name="shapes" nsURI="http://example.org/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape" eSuperTypes="base.ecore#//Named"/>
        </ecore:EPackage>
        """

    /// A generator model that lists the two source models in a given order.
    ///
    /// - Parameter order: The file names of the source models, in the order of the document.
    /// - Returns: The text of the generator model.
    static func genModel(listing order: [String]) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <genmodel:GenModel xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:genmodel="http://www.eclipse.org/emf/2002/GenModel" modelName="Shapes">
          <foreignModel>\(order[0])</foreignModel>
          <foreignModel>\(order[1])</foreignModel>
          <genPackages prefix="Shapes" ecorePackage="shapes.ecore#/"/>
          <genPackages prefix="Base" ecorePackage="base.ecore#/"/>
        </genmodel:GenModel>
        """
    }

    @Test("source models of which one refers to the other load once each, in either order", arguments: [
        ["shapes.ecore", "base.ecore"], ["base.ecore", "shapes.ecore"],
    ])
    func sourceModelsReferringToEachOther(order: [String]) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Self.base.write(
            to: directory.appendingPathComponent("base.ecore"), atomically: testWritesAtomically, encoding: .utf8)
        try Self.shapes.write(
            to: directory.appendingPathComponent("shapes.ecore"), atomically: testWritesAtomically, encoding: .utf8)
        let url = directory.appendingPathComponent("shapes.genmodel")
        try Self.genModel(listing: order).write(to: url, atomically: testWritesAtomically, encoding: .utf8)
        for resolution in [EcoreReferenceResolution.deferred, .nameFragments] {
            let resourceSet = ResourceSet()
            let document = try await GenModelResource.loadDocument(
                url: url, resourceSet: resourceSet, resolution: resolution)
            let packages = Dictionary(uniqueKeysWithValues: document.foreignPackages.values.map { ($0.name, $0) })
            #expect(Set(packages.keys) == ["base", "shapes"], "\(resolution)")
            let documents = await resourceSet.getResources().map(\.uri).filter { $0.hasSuffix(".ecore") }
            for name in order {
                #expect(documents.filter { $0.hasSuffix("/" + name) }.count == 1, "\(name) \(resolution)")
            }
            guard resolution == .nameFragments else { continue }
            let named = try #require(packages["base"]?.getClassifier("Named") as? EClass)
            let shape = try #require(packages["shapes"]?.getClassifier("Shape") as? EClass)
            #expect(shape.eSuperTypes.map(\.id) == [named.id], "\(order)")
        }
    }
}
