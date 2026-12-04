//
// GenModelRemoteOriginTests.swift
// GenModelTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import GenModel

/// The URIs of the local documents that a resource set read, in order.
private actor LocalReads {
    /// The URIs, in the order in which they were read.
    private(set) var uris: [String] = []

    /// Records a read.
    ///
    /// - Parameter uri: The URI that was read.
    func record(_ uri: String) {
        uris.append(uri)
    }
}

/// Verifies that a generator model read from a remote location does not load local source models.
@Suite("GenModel documents read from a remote location")
struct GenModelRemoteOriginTests {
    /// The remote location of the generator model, on a host that cannot exist.
    static let remoteURI = "https://models.invalid/origin/shapes.genmodel"

    /// The Ecore model that the generator model names.
    static let shapes = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
            name="shapes" nsURI="http://example.org/origin/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape"/>
        </ecore:EPackage>
        """

    /// A generator model whose package is that of an Ecore model at a location.
    ///
    /// - Parameter ecore: The URI of the Ecore model.
    /// - Returns: The text of the generator model.
    static func genModel(naming ecore: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <genmodel:GenModel xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:genmodel="http://www.eclipse.org/emf/2002/GenModel" modelName="Shapes">
          <genPackages prefix="Shapes" ecorePackage="\(ecore)#/"/>
        </genmodel:GenModel>
        """
    }

    @Test("a remote generator model does not load a local Ecore model that it names", arguments: [
        EcoreReferenceResolution.deferred, .nameFragments,
    ])
    func remoteGenModelLeavesLocalSourceModelsUnread(resolution: EcoreReferenceResolution) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let ecore = directory.appendingPathComponent("shapes.ecore")
        try Self.shapes.write(to: ecore, atomically: testWritesAtomically, encoding: .utf8)
        let genModel = Self.genModel(naming: URIReference.canonicalise(ecore.absoluteString))
        let reads = LocalReads()
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            ClosureURIHandler(canHandle: { DocumentLocation.isLocal($0) }, read: { uri in
                await reads.record(uri)
                return try await FileURIHandler().read(uri)
            }),
            RemoteURIHandler(transport: { request in
                guard request.url.absoluteString == Self.remoteURI else { return .init(statusCode: 404) }
                return .init(statusCode: 200, data: Data(genModel.utf8))
            }),
        ])

        let document = try await GenModelResource.loadDocument(
            url: try #require(URL(string: Self.remoteURI)), resourceSet: resourceSet, resolution: resolution)

        #expect(document.foreignPackages.isEmpty, "\(document.foreignPackages.keys)")
        let localReads = await reads.uris
        #expect(localReads.isEmpty, "\(localReads)")
    }
}
