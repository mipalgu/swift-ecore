//
// GenModelSelfUseTests.swift
// GenModelTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import GenModel

/// Verifies that a generator model that lists one of its own packages as used loads.
@Suite("GenModel that uses its own packages")
struct GenModelSelfUseTests {
    /// The Ecore model of the generator model.
    static let ecoreText = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
            name="garden" nsURI="http://example.org/garden" nsPrefix="garden">
          <eClassifiers xsi:type="ecore:EClass" name="Bed"/>
        </ecore:EPackage>
        """

    /// A generator model whose used packages name its own package.
    ///
    /// - Parameter used: The reference to the used package, as the document writes it.
    /// - Returns: The text of the generator model.
    static func genModelText(used: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <genmodel:GenModel xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:genmodel="http://www.eclipse.org/emf/2002/GenModel" modelName="Garden"
            usedGenPackages="\(used)">
          <foreignModel>garden.ecore</foreignModel>
          <genPackages prefix="Garden" ecorePackage="garden.ecore#/"/>
        </genmodel:GenModel>
        """
    }

    @Test(
        "A generator model whose used packages name its own package loads and keeps the reference",
        arguments: ["Garden.genmodel#//garden", "#//garden"])
    func selfUse(used: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try Self.ecoreText.write(
            to: directory.appendingPathComponent("garden.ecore"), atomically: testWritesAtomically, encoding: .utf8)
        let url = directory.appendingPathComponent("Garden.genmodel")
        try Self.genModelText(used: used).write(to: url, atomically: testWritesAtomically, encoding: .utf8)

        for resolution in [EcoreReferenceResolution.deferred, .nameFragments] {
            let resourceSet = ResourceSet()
            let document = try await GenModelResource.loadDocument(
                url: url, resourceSet: resourceSet, resolution: resolution)
            let objects = await document.resource.getAllObjects().compactMap { $0 as? DynamicEObject }
            let genModel = try #require(objects.first { $0.eClass.name == "GenModel" })
            let genPackage = try #require(objects.first { $0.eClass.name == "GenPackage" })
            let genModels = await resourceSet.getResources().map(\.uri).filter { $0.hasSuffix(".genmodel") }
            #expect(genModels.count == 1, "\(resolution)")
            guard resolution == .nameFragments else { continue }
            let used = genModel.eGet("usedGenPackages")
            let identifiers = (used as? [EUUID]) ?? (used as? EUUID).map { [$0] } ?? []
            #expect(identifiers == [genPackage.id], "\(used.map { "\($0)" } ?? "nil")")

            let text = try await GenModelResource.serialised(document.resource, for: url)
            #expect(text.contains("usedGenPackages=\"#//garden\""), "\(text)")
        }
    }
}
