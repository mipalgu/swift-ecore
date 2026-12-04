//
// RetainedSupertypeOrderTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

@testable import ECore

/// Tests that a supertype which its document could not resolve keeps its position.
@Suite("Metamodel composition - positions of retained supertypes")
struct RetainedSupertypeOrderTests {
    /// The namespace URI of the package that the user package refers to by namespace URI.
    static let libraryNamespace = "http://example.org/retained/library"

    /// A package whose class extends a local class, a class of the library and another local class.
    static let user = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="user" nsURI="http://example.org/retained/user" nsPrefix="user">
          <eClassifiers xsi:type="ecore:EClass" name="Local" abstract="true"/>
          <eClassifiers xsi:type="ecore:EClass" name="Other" abstract="true"/>
          <eClassifiers xsi:type="ecore:EClass" name="User" eSuperTypes="#//Local \(libraryNamespace)#//Middle #//Other"/>
        </ecore:EPackage>
        """

    /// The library package, which declares `Middle`.
    static let library = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="library" nsURI="\(libraryNamespace)" nsPrefix="library">
          <eClassifiers xsi:type="ecore:EClass" name="Middle" abstract="true"/>
        </ecore:EPackage>
        """

    @Test("the loader records where each unresolved supertype was written")
    func loaderRecordsPositions() async throws {
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            ClosureURIHandler(canHandle: { _ in true }, read: { throw URIHandlerError.notFound($0) })
        ])
        let resource = try await resourceSet.loadEcoreResource(text: Self.user, uri: "file:///toy/user.ecore")
        let package = try #require(await resource.getRootObjects().first as? EPackage)
        let user = try #require(package.getEClass("User"))
        #expect(user.eSuperTypes.map(\.name) == ["Local", "Other"])
        #expect(package.origin?.unresolvedSuperTypePositions[user.id] == [1])
    }

    @Test("a composed class lists a supertype that was unresolved at its written position", arguments: [
        MetamodelCompositionMode.flatten, .nest, .multiRoot,
    ])
    func composedClassKeepsWrittenOrder(mode: MetamodelCompositionMode) async throws {
        let userSet = ResourceSet()
        await userSet.setURIHandlers([
            ClosureURIHandler(canHandle: { _ in true }, read: { throw URIHandlerError.notFound($0) })
        ])
        let userResource = try await userSet.loadEcoreResource(text: Self.user, uri: "file:///toy/user.ecore")
        let libraryResource = try await ResourceSet().loadEcoreResource(text: Self.library, uri: "file:///toy/library.ecore")
        let user = try #require(await userResource.getRootObjects().first as? EPackage)
        let library = try #require(await libraryResource.getRootObjects().first as? EPackage)
        let options = MetamodelCompositionOptions(mode: mode, name: "all", nsURI: "http://example.org/retained/all")
        let composition = try MetamodelComposer.compose([library, user], options: options)
        let composed = try #require(
            composition.packages.lazy.compactMap { $0.getClassifier("User", includingSubpackages: true) as? EClass }.first)
        #expect(composed.eSuperTypes.map(\.name) == ["Local", "Middle", "Other"])
    }
}
