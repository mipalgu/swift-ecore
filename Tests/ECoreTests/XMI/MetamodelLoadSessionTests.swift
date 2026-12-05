//
// MetamodelLoadSessionTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Small metamodel documents written into temporary directories for the tests of load sessions.
private enum SessionFixtures {
    /// The text of an Ecore document with one root package.
    ///
    /// - Parameters:
    ///   - name: The name of the package.
    ///   - namespace: The namespace URI of the package.
    ///   - classifiers: The `eClassifiers` elements of the package.
    /// - Returns: The document.
    static func package(_ name: String, namespace: String, _ classifiers: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="\(name)" nsURI="\(namespace)" nsPrefix="\(name)">
        \(classifiers)
        </ecore:EPackage>
        """
    }

    /// Writes documents into a new temporary directory.
    ///
    /// - Parameter documents: The text of each document, by file name.
    /// - Returns: The directory.
    /// - Throws: The error of the file system.
    static func directory(with documents: [String: String]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (name, text) in documents {
            try text.write(to: directory.appendingPathComponent(name), atomically: testWritesAtomically, encoding: .utf8)
        }
        return directory
    }

    /// The canonical URI of a document in a directory.
    ///
    /// - Parameters:
    ///   - name: The file name.
    ///   - directory: The directory.
    /// - Returns: The URI under which a resource set holds the document.
    static func uri(_ name: String, in directory: URL) -> String {
        URIReference.canonicalise(directory.appendingPathComponent(name).absoluteString)
    }

    /// A cycle of two documents, a document that refers to the cycle and one that the cycle
    /// refers to without referring back.
    static let cycle: [String: String] = [
        "outer.ecore": package(
            "outer", namespace: "http://example.org/session/outer",
            #"<eClassifiers xsi:type="ecore:EClass" name="Outer" eSuperTypes="first.ecore#//Head"/>"#),
        "first.ecore": package(
            "first", namespace: "http://example.org/session/first",
            """
              <eClassifiers xsi:type="ecore:EClass" name="Root" abstract="true"/>
              <eClassifiers xsi:type="ecore:EClass" name="Head" eSuperTypes="#//Root">
                <eStructuralFeatures xsi:type="ecore:EReference" name="next" eType="ecore:EClass second.ecore#//Tail"/>
              </eClassifiers>
            """),
        "second.ecore": package(
            "second", namespace: "http://example.org/session/second",
            """
              <eClassifiers xsi:type="ecore:EClass" name="Tail" eSuperTypes="first.ecore#//Root">
                <eStructuralFeatures xsi:type="ecore:EReference" name="leaf" eType="ecore:EClass leaf.ecore#//Leaf"/>
              </eClassifiers>
            """),
        "leaf.ecore": package(
            "leaf", namespace: "http://example.org/session/leaf",
            #"<eClassifiers xsi:type="ecore:EClass" name="Leaf"/>"#),
    ]

    /// A remote location that no test can reach.
    static let remoteBase = "https://models.invalid/"

    /// A transport that serves documents from memory and reports any other request as missing.
    ///
    /// - Parameter documents: The text of each document, by URL.
    /// - Returns: The transport.
    static func transport(serving documents: [String: String]) -> RemoteURIHandler.Transport {
        { request in
            guard let text = documents[request.url.absoluteString] else { return .init(statusCode: 404) }
            return .init(statusCode: 200, data: Data(text.utf8))
        }
    }

    /// The warnings of the load diagnostics of a resource.
    ///
    /// - Parameter resource: The resource.
    /// - Returns: The diagnostics of severity warning, in order.
    static func warnings(of resource: Resource) async -> [SourceDiagnostic] {
        await resource.loadDiagnostics.filter { $0.severity == .warning }
    }
}

/// Tests of what a load of Ecore documents costs and how documents of one load affect each other.
@Suite("Metamodel load sessions")
struct MetamodelLoadSessionTests {
    // MARK: - Cost of a load

    @Test("a document whose references to itself fail is converted once and linked nowhere")
    func failingSelfReferencesDoNotReconvert() async throws {
        let directory = try SessionFixtures.directory(with: [
            "self.ecore": SessionFixtures.package(
                "self", namespace: "http://example.org/session/self",
                """
                  <eClassifiers xsi:type="ecore:EClass" name="Item">
                    <eAnnotations source="http://example.org/session/notes" references="#//Item/%duplicates%/missing"/>
                    <eStructuralFeatures xsi:type="ecore:EReference" name="other" eType="ecore:EClass #//Item"
                        eOpposite="#//Missing/back"/>
                  </eClassifiers>
                """),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        _ = try await resourceSet.loadEcoreResource(uri: SessionFixtures.uri("self.ecore", in: directory))
        let statistics = await resourceSet.ecoreLoadStatistics
        #expect(statistics.conversions == 1)
        #expect(statistics.reconversions == 0)
        #expect(statistics.relinkedDocuments == 0)
    }

    @Test("documents that do not refer to each other in a cycle are converted once each and linked nowhere")
    func acyclicDocumentsAreNotRelinked() async throws {
        let directory = try SessionFixtures.directory(with: SessionFixtures.cycle.filter { $0.key == "leaf.ecore" }.merging([
            "user.ecore": SessionFixtures.package(
                "user", namespace: "http://example.org/session/user",
                #"<eClassifiers xsi:type="ecore:EClass" name="User" eSuperTypes="leaf.ecore#//Leaf"/>"#),
            "top.ecore": SessionFixtures.package(
                "top", namespace: "http://example.org/session/top",
                #"<eClassifiers xsi:type="ecore:EClass" name="Top" eSuperTypes="user.ecore#//User http://example.org/session/leaf#//Leaf"/>"#),
        ]) { first, _ in first })
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        try await ModelIO.registerMetamodels(
            at: ["top.ecore", "user.ecore", "leaf.ecore"].map(directory.appendingPathComponent), in: resourceSet)
        let statistics = await resourceSet.ecoreLoadStatistics
        #expect(statistics.conversions == 3)
        #expect(statistics.reconversions == 0)
        #expect(statistics.relinkedDocuments == 0)
        let top = try #require(await resourceSet.getMetamodel(uri: "http://example.org/session/top"))
        #expect(top.getEClass("Top")?.eSuperTypes.map(\.name) == ["User", "Leaf"])
    }

    @Test("a cycle links again only its documents and the documents that refer to them")
    func cycleRelinksOnlyItsDocuments() async throws {
        let directory = try SessionFixtures.directory(with: SessionFixtures.cycle)
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        _ = try await resourceSet.loadEcoreResource(uri: SessionFixtures.uri("outer.ecore", in: directory))
        let statistics = await resourceSet.ecoreLoadStatistics
        #expect(statistics.conversions == 4)
        #expect(statistics.reconversions == 1)
        #expect(statistics.relinkedDocuments == 3)

        let first = try #require(await resourceSet.getMetamodel(uri: "http://example.org/session/first"))
        let second = try #require(await resourceSet.getMetamodel(uri: "http://example.org/session/second"))
        let root = try #require(first.getEClass("Root"))
        let tail = try #require(second.getEClass("Tail"))
        #expect(tail.eSuperTypes.map(\.id) == [root.id])
        #expect(first.getEClass("Head")?.getEReference(name: "next")?.eType.id == tail.id)
        #expect((first.getEClass("Head")?.getEReference(name: "next")?.eType as? EClass)?.eSuperTypes.map(\.id) == [root.id])
    }

    // MARK: - Scanning namespace URIs

    @Test("the namespace scan reads only the start tag of a root package")
    func scanReadsOnlyTheStartTag() {
        let truncated = Data(
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <!-- <ecore:EPackage nsURI="http://example.org/scan/comment"> -->
            <ecore:EPackage xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="a"
                nsURI="http://example.org/scan/a?x=1&amp;y=2" nsPrefix="a">
              <eClassifiers name="Cut off
            """.utf8)
        #expect(MetamodelNamespaceScan.rootNamespaceURIs(in: truncated) == ["http://example.org/scan/a?x=1&y=2"])
        #expect(MetamodelNamespaceScan.parsedNamespaceURIs(in: truncated).isEmpty)
    }

    @Test("the namespace scan finds the packages of an XMI root element and skips their content")
    func scanFindsMultipleRoots() {
        let document = Data(
            """
            <?xml version='1.0' encoding='utf-8'?>
            <!DOCTYPE xmi [ <!ENTITY e "x"> ]>
            <xmi:XMI xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore">
              <ecore:EPackage name="one" nsURI='http://example.org/scan/one' nsPrefix="one">
                <eSubpackages name="inner" nsURI="http://example.org/scan/inner" nsPrefix="inner"/>
                <eAnnotations source="a > b"><details key="k" value="<![CDATA[x]]>"/></eAnnotations>
                <!-- <ecore:EPackage nsURI="http://example.org/scan/comment"/> -->
                <![CDATA[ <ecore:EPackage nsURI="http://example.org/scan/data"/> ]]>
              </ecore:EPackage>
              <ecore:EPackage name="two" nsURI="http://example.org/scan/two" nsPrefix="two"/>
              <ecore:EPackage name="none" nsPrefix="none"/>
            </xmi:XMI>
            """.utf8)
        #expect(MetamodelNamespaceScan.rootNamespaceURIs(in: document)
            == ["http://example.org/scan/one", "http://example.org/scan/two"])
    }

    @Test("a document in an encoding whose markup is not ASCII is parsed instead of scanned")
    func scanFallsBackToTheParser() throws {
        let text = SessionFixtures.package("wide", namespace: "http://example.org/scan/wide", "")
            .replacingOccurrences(of: "UTF-8", with: "UTF-16")
        let data = try #require(text.data(using: .utf16))
        #expect(MetamodelNamespaceScan.rootNamespaceURIs(in: data) == ["http://example.org/scan/wide"])
    }

    @Test("documents in other formats have no namespace URIs that the scan finds", arguments: [
        "package scan;\nclass Thing {}\n",
        "@namespace(uri=\"http://example.org/scan/emfatic\", prefix=\"e\")\npackage e;\nclass Thing {}\n",
        "<?xml version=\"1.0\"?>\n<lib:Library xmlns:lib=\"http://example.org/scan/library\" name=\"city\"/>\n",
        "",
    ])
    func otherFormatsHaveNoNamespaces(text: String) {
        #expect(MetamodelNamespaceScan.rootNamespaceURIs(in: Data(text.utf8)).isEmpty)
    }

    @Test("a reference by namespace URI to an Emfatic metamodel resolves only once that metamodel is loaded",
        arguments: [true, false])
    func namespaceReferenceToOtherFormatDependsOnOrder(emfaticFirst: Bool) async throws {
        let directory = try SessionFixtures.directory(with: [
            "base.emf": "@namespace(uri=\"http://example.org/session/emfatic\", prefix=\"base\")\npackage base;\n\nclass Named {\n}\n",
            "user.ecore": SessionFixtures.package(
                "user", namespace: "http://example.org/session/emfatic-user",
                #"<eClassifiers xsi:type="ecore:EClass" name="User" eSuperTypes="http://example.org/session/emfatic#//Named"/>"#),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        let names = emfaticFirst ? ["base.emf", "user.ecore"] : ["user.ecore", "base.emf"]
        try await ModelIO.registerMetamodels(at: names.map(directory.appendingPathComponent), in: resourceSet)
        let user = try #require(await resourceSet.getMetamodel(uri: "http://example.org/session/emfatic-user"))
        #expect(user.getEClass("User")?.eSuperTypes.map(\.name) == (emfaticFirst ? ["Named"] : []))
    }

    // MARK: - Namespace mappings

    @Test("a namespace URI that ends with a slash maps only itself")
    func slashTerminatedNamespaceIsExact() async throws {
        let directory = try SessionFixtures.directory(with: [
            "slash.ecore": SessionFixtures.package(
                "slash", namespace: "http://example.org/session/", #"<eClassifiers xsi:type="ecore:EClass" name="A"/>"#),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        await resourceSet.mapNamespaceURIs(ofMetamodelsAt: [directory.appendingPathComponent("slash.ecore")])
        #expect(await resourceSet.convertURI("http://example.org/session/") == SessionFixtures.uri("slash.ecore", in: directory))
        #expect(await resourceSet.convertURI("http://example.org/session/other.ecore") == "http://example.org/session/other.ecore")
    }

    @Test("of two documents with one namespace URI, the first keeps it in the mapping and the registry",
        arguments: [["one.ecore", "two.ecore"], ["two.ecore", "one.ecore"]])
    func firstOfDuplicateNamespacesWins(order: [String]) async throws {
        let namespace = "http://example.org/session/same"
        let directory = try SessionFixtures.directory(with: [
            "one.ecore": SessionFixtures.package("one", namespace: namespace, #"<eClassifiers xsi:type="ecore:EClass" name="A"/>"#),
            "two.ecore": SessionFixtures.package("two", namespace: namespace, #"<eClassifiers xsi:type="ecore:EClass" name="B"/>"#),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        try await ModelIO.registerMetamodels(at: order.map(directory.appendingPathComponent), in: resourceSet)
        let first = order[0], later = order[1]
        #expect(await resourceSet.convertURI(namespace) == SessionFixtures.uri(first, in: directory))
        #expect(await resourceSet.getMetamodel(uri: namespace)?.name == String(first.dropLast(".ecore".count)))
        let laterResource = try #require(await resourceSet.getResource(uri: SessionFixtures.uri(later, in: directory)))
        let warnings = await SessionFixtures.warnings(of: laterResource)
        #expect(warnings.map(\.code) == [EcoreLoadDiagnostic.duplicateNamespace])
        #expect(warnings.first?.message.contains(directory.appendingPathComponent(first).path) == true)
        #expect(warnings.first?.message.contains(directory.appendingPathComponent(later).path) == true)
        let firstResource = try #require(await resourceSet.getResource(uri: SessionFixtures.uri(first, in: directory)))
        #expect(await SessionFixtures.warnings(of: firstResource).isEmpty)
    }

    // MARK: - Concurrent loads

    @Test("concurrent loads of the documents of a cycle into one resource set convert each document once")
    func concurrentLoadsOfACycle() async throws {
        let directory = try SessionFixtures.directory(with: SessionFixtures.cycle)
        defer { try? FileManager.default.removeItem(at: directory) }
        for _ in 0..<20 {
            let resourceSet = ResourceSet()
            async let first = resourceSet.loadEcoreResource(uri: SessionFixtures.uri("first.ecore", in: directory))
            async let second = resourceSet.loadEcoreResource(uri: SessionFixtures.uri("second.ecore", in: directory))
            _ = try await (first, second)
            #expect(await resourceSet.ecoreLoadStatistics.conversions == 3)
            #expect(await resourceSet.count() == 3)
            let firstPackage = try #require(await resourceSet.getMetamodel(uri: "http://example.org/session/first"))
            let secondPackage = try #require(await resourceSet.getMetamodel(uri: "http://example.org/session/second"))
            let root = try #require(firstPackage.getEClass("Root"))
            let tail = try #require(secondPackage.getEClass("Tail"))
            #expect(tail.eSuperTypes.map(\.id) == [root.id])
            #expect(firstPackage.getEClass("Head")?.getEReference(name: "next")?.eType.id == tail.id)
            let firstResource = try #require(await resourceSet.getResource(uri: SessionFixtures.uri("first.ecore", in: directory)))
            #expect((await firstResource.getRootObjects().first as? EPackage)?.getEClass("Head")?.getEReference(name: "next")?.eType.id == tail.id)
        }
    }

    // MARK: - Failures within a cycle

    @Test("a document that refers to a document that cannot be parsed loads with a warning, and the other fails to load")
    func cycleWithUnparsableDocument() async throws {
        let directory = try SessionFixtures.directory(with: [
            "good.ecore": SessionFixtures.package(
                "good", namespace: "http://example.org/session/good",
                #"<eClassifiers xsi:type="ecore:EClass" name="Good" eSuperTypes="broken.ecore#//Broken"/>"#),
            "broken.ecore": "<?xml version=\"1.0\"?>\n<ecore:EPackage name=\"broken\" eSuperTypes=\"good.ecore#//Good\"\n",
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        let good = try await resourceSet.loadEcoreResource(uri: SessionFixtures.uri("good.ecore", in: directory))
        let warnings = await SessionFixtures.warnings(of: good)
        #expect(warnings.count == 1)
        #expect(
            warnings.first?.message.hasSuffix(": the document cannot be loaded as a metamodel") == true,
            "\(warnings.map(\.message))")
        await #expect(throws: (any Error).self) {
            _ = try await ResourceSet().loadEcoreResource(uri: SessionFixtures.uri("broken.ecore", in: directory))
        }
    }

    @Test("a document that cannot be converted again keeps its packages and reports why")
    func failedReconversionIsReported() async throws {
        let directory = try SessionFixtures.directory(with: SessionFixtures.cycle.filter { $0.key == "leaf.ecore" })
        defer { try? FileManager.default.removeItem(at: directory) }
        let resourceSet = ResourceSet()
        let uri = SessionFixtures.uri("leaf.ecore", in: directory)
        let resource = try await resourceSet.loadEcoreResource(uri: uri)
        let parsed = Resource(uri: uri)
        await parsed.add(DynamicEObject(eClass: EClass(name: "NotAPackage")))
        await resourceSet.convertAgain(uri, .init(parsed: parsed, options: EcoreLoadOptions()))
        #expect((await resource.getRootObjects().first as? EPackage)?.name == "leaf")
        let warnings = await SessionFixtures.warnings(of: resource)
        #expect(warnings.map(\.code) == [EcoreLoadDiagnostic.reconversionFailed])
    }

    // MARK: - Remote documents

    @Test("a remote document does not make a resource set read a local document")
    func remoteDocumentCannotReadLocalFiles() async throws {
        let directory = try SessionFixtures.directory(with: SessionFixtures.cycle.filter { $0.key == "leaf.ecore" })
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = SessionFixtures.uri("leaf.ecore", in: directory)
        let remote = SessionFixtures.remoteBase + "remote.ecore"
        let documents = [
            remote: SessionFixtures.package(
                "remote", namespace: "http://example.org/session/remote",
                """
                  <eClassifiers xsi:type="ecore:EClass" name="Local" eSuperTypes="\(local)#//Leaf"/>
                  <eClassifiers xsi:type="ecore:EClass" name="Path" eSuperTypes="\(directory.appendingPathComponent("leaf.ecore").path)#//Leaf"/>
                  <eClassifiers xsi:type="ecore:EClass" name="Near" eSuperTypes="sibling.ecore#//Sibling"/>
                """),
            SessionFixtures.remoteBase + "sibling.ecore": SessionFixtures.package(
                "sibling", namespace: "http://example.org/session/sibling",
                #"<eClassifiers xsi:type="ecore:EClass" name="Sibling"/>"#),
        ]
        let resourceSet = ResourceSet()
        await resourceSet.allowRemoteLoading(through: RemoteURIHandler(transport: SessionFixtures.transport(serving: documents)))
        let resource = try await resourceSet.loadEcoreResource(uri: remote)
        let package = try #require(await resource.getRootObjects().first as? EPackage)
        #expect(package.getEClass("Local")?.eSuperTypes.isEmpty == true)
        #expect(package.getEClass("Path")?.eSuperTypes.isEmpty == true)
        #expect(package.getEClass("Near")?.eSuperTypes.map(\.name) == ["Sibling"])
        #expect(await resourceSet.getResources().map(\.uri).allSatisfy { !$0.hasPrefix("file:") })
        let warnings = await SessionFixtures.warnings(of: resource).map(\.message)
        #expect(warnings.count == 2)
        #expect(warnings.first == "1 reference to '\(local)' cannot be resolved, the first in 'eSuperTypes' of "
            + "'remote::Local': a remote document may not refer to a local document")
        #if os(Windows)
        // A path that starts with a drive letter names a local document wherever it is written.
        #expect(warnings.last?.hasSuffix("'remote::Path': " + EcoreLoadDiagnostic.Reason.localDocumentFromRemote) == true, "\(warnings)")
        #else
        // A path that starts at the root names a document of the remote host.
        #expect(warnings.last?.hasPrefix("1 reference to '\(SessionFixtures.remoteBase)") == true, "\(warnings)")
        #expect(warnings.last?.hasSuffix(": HTTP status 404") == true, "\(warnings)")
        #endif
    }

    @Test("a remote model does not make a resource set read a local model")
    func remoteModelCannotReadLocalFiles() async throws {
        let namespace = "http://example.org/session/nodes"
        let model = { (name: String, next: String) in
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <nodes:Node xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:nodes="\(namespace)" name="\(name)">
              <next href="\(next)#/"/>
            </nodes:Node>
            """
        }
        let directory = try SessionFixtures.directory(with: [
            "nodes.ecore": SessionFixtures.package(
                "nodes", namespace: namespace,
                """
                  <eClassifiers xsi:type="ecore:EClass" name="Node">
                    <eStructuralFeatures xsi:type="ecore:EAttribute" name="name" eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
                    <eStructuralFeatures xsi:type="ecore:EReference" name="next" eType="#//Node"/>
                  </eClassifiers>
                """),
            "local.xmi": model("local", "local.xmi"),
        ])
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = SessionFixtures.uri("local.xmi", in: directory)
        let documents = [
            SessionFixtures.remoteBase + "far.xmi": model("far", local),
            SessionFixtures.remoteBase + "near.xmi": model("near", "sibling.xmi"),
            SessionFixtures.remoteBase + "sibling.xmi": model("sibling", "sibling.xmi"),
        ]
        let resourceSet = ResourceSet()
        try await ModelIO.registerMetamodels(at: [directory.appendingPathComponent("nodes.ecore")], in: resourceSet)
        await resourceSet.allowRemoteLoading(through: RemoteURIHandler(transport: SessionFixtures.transport(serving: documents)))
        let far = try await resourceSet.loadXMIResource(uri: SessionFixtures.remoteBase + "far.xmi")
        let farRoot = try #require(await far.getRootObjects().first)
        #expect(await far.eGetResolving(objectId: farRoot.id, feature: "next") is ResourceProxy)
        #expect(await resourceSet.getResources().map(\.uri).allSatisfy { $0 != local })
        let near = try await resourceSet.loadXMIResource(uri: SessionFixtures.remoteBase + "near.xmi")
        let nearRoot = try #require(await near.getRootObjects().first)
        #expect(await near.eGetResolving(objectId: nearRoot.id, feature: "next") is EUUID)
        #expect(await resourceSet.getResources().map(\.uri).contains(SessionFixtures.remoteBase + "sibling.xmi"))
    }

    @Test("an unresolved remote document names why it was not read", arguments: [
        (404, "HTTP status 404"), (0, "timed out"),
    ])
    func remoteFailureReasons(status: Int, reason: String) async throws {
        let target = "https://user:secret@models.invalid/base.ecore"
        let transport: RemoteURIHandler.Transport = { _ in
            if status == 0 { throw URLError(.timedOut) }
            return .init(statusCode: status)
        }
        let resourceSet = ResourceSet()
        await resourceSet.allowRemoteLoading(through: RemoteURIHandler(transport: transport))
        let resource = try await resourceSet.loadEcoreResource(
            text: SessionFixtures.package(
                "user", namespace: "http://example.org/session/user",
                """
                  <eClassifiers xsi:type="ecore:EClass" name="A" eSuperTypes="\(target)#//Named"/>
                  <eClassifiers xsi:type="ecore:EClass" name="B" eSuperTypes="\(target)#//Other"/>
                """),
            uri: "file:///models/user.ecore")
        let warnings = await SessionFixtures.warnings(of: resource)
        #expect(warnings.count == 1)
        let warning = try #require(warnings.first)
        #expect(warning.code == EcoreLoadDiagnostic.unresolvedReference)
        #expect(warning.message
            == "2 references to 'https://models.invalid/base.ecore' cannot be resolved, the first in 'eSuperTypes' of "
            + "'user::A': \(reason)")
        #expect(warning.related.count == 2)
        #expect(warning.related.allSatisfy { $0.severity == .information && !$0.message.contains("secret") })
    }
}
