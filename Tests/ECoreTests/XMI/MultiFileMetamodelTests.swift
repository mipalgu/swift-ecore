//
// MultiFileMetamodelTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// The URIs other than file URIs that a resource set was asked to read.
private actor RemoteReads {
    /// The URIs, in the order in which they were requested.
    private(set) var uris: [String] = []

    /// Records a request.
    ///
    /// - Parameter uri: The URI that was requested.
    func record(_ uri: String) {
        uris.append(uri)
    }
}

/// The fixtures of a metamodel that is split over several documents.
///
/// The `base` package declares `Named`, `Tag`, `Failure`, the data type `Label` and the
/// enumeration `Kind`. The `shapes` package extends and uses them from another document, and
/// the `scene` package builds on both.
private enum MultiFileFixtures {
    /// The directory of the fixtures within the test resources.
    static let directory = "multifile"

    /// The namespace URI of the `base` package.
    static let baseNamespace = "http://example.org/multifile/base"

    /// The namespace URI of the `shapes` package.
    static let shapesNamespace = "http://example.org/multifile/shapes"

    /// The reference to the document of the `base` package, as the `shapes` documents write it.
    static let baseDocument = "base.ecore"

    /// The location of a fixture.
    ///
    /// - Parameter name: The file name of the fixture.
    /// - Returns: The location of the file.
    static func url(_ name: String) throws -> URL {
        try ReflectionFixtures.resourcesURL().appendingPathComponent(directory).appendingPathComponent(name)
    }

    /// The documents that the tests write into a temporary directory, by file name.
    ///
    /// They are not files of the fixtures, which are all expected to validate cleanly each on
    /// its own: `cycle-left.ecore` and `cycle-right.ecore` refer to each other in a cycle,
    /// through supertypes, exceptions, types and opposites, and `shapes-namespace.ecore`
    /// refers to the `base` package by its namespace URI.
    static let generatedDocuments: [String: String] = [
        "cycle-left.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="left" nsURI="http://example.org/multifile/cycle/left" nsPrefix="left">
          <eClassifiers xsi:type="ecore:EClass" name="Root" abstract="true"/>
          <eClassifiers xsi:type="ecore:EClass" name="Panel" eSuperTypes="cycle-right.ecore#//Widget #//Root cycle-right.ecore#//Styled">
            <eOperations name="render" eType="ecore:EClass cycle-right.ecore#//Window" eExceptions="cycle-right.ecore#//Fault #//Problem cycle-right.ecore#//Glitch"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="owner" eType="ecore:EClass cycle-right.ecore#//Window"
                eOpposite="cycle-right.ecore#//Window/panels"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="tone" eType="ecore:EEnum cycle-right.ecore#//Tone"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Problem"/>
        </ecore:EPackage>
        """,
        "cycle-right.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="right" nsURI="http://example.org/multifile/cycle/right" nsPrefix="right">
          <eClassifiers xsi:type="ecore:EClass" name="Widget" abstract="true"/>
          <eClassifiers xsi:type="ecore:EClass" name="Styled" abstract="true" interface="true"/>
          <eClassifiers xsi:type="ecore:EClass" name="Fault"/>
          <eClassifiers xsi:type="ecore:EClass" name="Glitch"/>
          <eClassifiers xsi:type="ecore:EEnum" name="Tone">
            <eLiterals name="light"/>
            <eLiterals name="dark" value="1"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Window" eSuperTypes="#//Widget cycle-left.ecore#//Root">
            <eOperations name="open" eExceptions="cycle-left.ecore#//Problem #//Fault"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="panels" upperBound="-1" eType="ecore:EClass cycle-left.ecore#//Panel"
                containment="true" eOpposite="cycle-left.ecore#//Panel/owner"/>
          </eClassifiers>
        </ecore:EPackage>
        """,
        "shapes-namespace.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="shapes" nsURI="http://example.org/multifile/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape" abstract="true" eSuperTypes="http://example.org/multifile/base#//Named">
            <eStructuralFeatures xsi:type="ecore:EReference" name="tags" upperBound="-1" eType="ecore:EClass http://example.org/multifile/base#//Tag" containment="true"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="kind" eType="ecore:EEnum http://example.org/multifile/base#//Kind"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Circle" eSuperTypes="#//Shape"/>
        </ecore:EPackage>
        """,
        "chain-top.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="top" nsURI="http://example.org/multifile/chain/top" nsPrefix="top">
          <eClassifiers xsi:type="ecore:EClass" name="Top" eSuperTypes="http://example.org/multifile/chain/middle#//Middle"/>
        </ecore:EPackage>
        """,
        "chain-middle.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="middle" nsURI="http://example.org/multifile/chain/middle" nsPrefix="middle">
          <eClassifiers xsi:type="ecore:EClass" name="Middle" eSuperTypes="chain-bottom.ecore#//Bottom"/>
        </ecore:EPackage>
        """,
        "chain-bottom.ecore": """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="bottom" nsURI="http://example.org/multifile/chain/bottom" nsPrefix="bottom">
          <eClassifiers xsi:type="ecore:EClass" name="Bottom" abstract="true"/>
        </ecore:EPackage>
        """,
    ]

    /// Writes documents into a new temporary directory.
    ///
    /// - Parameter names: The file names of the documents, which are generated documents or
    ///   fixtures.
    /// - Returns: The directory.
    /// - Throws: The error of the file system.
    static func temporaryDirectory(with names: [String]) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in names {
            let target = directory.appendingPathComponent(name)
            if let text = generatedDocuments[name] {
                try text.write(to: target, atomically: testWritesAtomically, encoding: .utf8)
            } else {
                try FileManager.default.copyItem(at: try url(name), to: target)
            }
        }
        return directory
    }

    /// The canonical URI of a fixture.
    ///
    /// - Parameter name: The file name of the fixture.
    /// - Returns: The URI under which a resource set holds the document.
    static func uri(_ name: String) throws -> String {
        URIReference.canonicalise(try url(name).absoluteString)
    }

    /// The text of the `shapes` document with its references to `base` written by namespace URI.
    ///
    /// - Parameter name: The fixture whose references are rewritten.
    /// - Returns: The document, referring to `http://example.org/multifile/base#//Name`.
    static func namespaceText(of name: String) throws -> String {
        try String(contentsOf: try url(name), encoding: .utf8)
            .replacingOccurrences(of: baseDocument + "#", with: baseNamespace + "#")
    }

    /// A document whose references to other documents partly cannot be resolved.
    ///
    /// It is not a file of the fixtures, which are all expected to validate cleanly, but is
    /// loaded with a URI in their directory, so that `base.ecore` is the fixture.
    static let dangling = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="dangling" nsURI="http://example.org/multifile/dangling" nsPrefix="dangling">
          <eClassifiers xsi:type="ecore:EClass" name="Orphan" eSuperTypes="missing.ecore#//Gone">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="lost" eType="ecore:EDataType missing.ecore#//Vanished"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="nowhere" eType="ecore:EClass urn:example:multifile:absent#//Nowhere"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="renamed" eType="ecore:EClass base.ecore#//Renamed"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="found" eType="ecore:EClass base.ecore#//Tag"/>
          </eClassifiers>
        </ecore:EPackage>
        """

    /// A resource set that reads no document over the network, with the record of its reads.
    ///
    /// Every URI that has a scheme other than `file` is served by a handler that records the
    /// URI and fails, so that no such document is read from anywhere, and a test can check
    /// that resolution asked for none.
    ///
    /// - Returns: The resource set and the record of the URIs that it was asked to read.
    static func offlineResourceSet() async -> (ResourceSet, RemoteReads) {
        let reads = RemoteReads()
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            ClosureURIHandler(
                canHandle: { uri in URL(string: uri)?.scheme.map { $0.lowercased() != FileURIHandler.scheme } ?? false },
                read: { uri in
                    await reads.record(uri)
                    throw URIHandlerError.notFound(uri)
                })
        ])
        return (resourceSet, reads)
    }

    /// The namespace URI of the `left` package of the cycle.
    static let leftNamespace = "http://example.org/multifile/cycle/left"

    /// The namespace URI of the `right` package of the cycle.
    static let rightNamespace = "http://example.org/multifile/cycle/right"

    /// The registered packages of the cycle with the classes and references that the tests use.
    struct Cycle {
        /// The `left` package.
        let left: EPackage

        /// The `right` package.
        let right: EPackage

        /// The classes of `left`.
        let root: EClass, panel: EClass, problem: EClass

        /// The classes of `right`.
        let widget: EClass, styled: EClass, fault: EClass, glitch: EClass, window: EClass

        /// The reference from a panel to its window, whose opposite is `panels`.
        let owner: EReference

        /// The containment of the panels of a window, whose opposite is `owner`.
        let panels: EReference

        /// Finds the registered packages of the cycle.
        ///
        /// - Parameter resourceSet: The resource set with which both packages are registered.
        /// - Throws: An expectation failure if a package, class or reference is missing.
        init(in resourceSet: ResourceSet) async throws {
            left = try #require(await resourceSet.getMetamodel(uri: MultiFileFixtures.leftNamespace))
            right = try #require(await resourceSet.getMetamodel(uri: MultiFileFixtures.rightNamespace))
            root = try MultiFileFixtures.eClass("Root", in: left)
            panel = try MultiFileFixtures.eClass("Panel", in: left)
            problem = try MultiFileFixtures.eClass("Problem", in: left)
            widget = try MultiFileFixtures.eClass("Widget", in: right)
            styled = try MultiFileFixtures.eClass("Styled", in: right)
            fault = try MultiFileFixtures.eClass("Fault", in: right)
            glitch = try MultiFileFixtures.eClass("Glitch", in: right)
            window = try MultiFileFixtures.eClass("Window", in: right)
            owner = try #require(panel.getEReference(name: "owner"))
            panels = try #require(window.getEReference(name: "panels"))
        }
    }

    /// The class of a name in a package.
    static func eClass(_ name: String, in package: EPackage) throws -> EClass {
        try #require(package.getEClass(name), "\(package.name) declares no class \(name)")
    }

    /// The names of the types of the features and operations of a class, by element name.
    static func typeNames(of eClass: EClass) -> [String: String] {
        var names: [String: String] = [:]
        for attribute in eClass.eAttributes { names[attribute.name] = attribute.eType.name }
        for reference in eClass.eReferences { names[reference.name] = reference.eType.name }
        for operation in eClass.eOperations {
            names[operation.name] = operation.eType?.name ?? ""
            names[operation.name + "!"] = operation.eExceptions.map { $0.name }.joined(separator: ",")
        }
        return names
    }
}

/// Tests that the documents of a metamodel split over several files load as one metamodel.
@Suite("Metamodels split over several documents")
struct MultiFileMetamodelTests {
    // MARK: - One shared resource set

    @Test("classes of documents registered together keep their identity")
    func registeredTogetherShareIdentity() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let packages = try await ModelIO.registerMetamodels(
            at: [try MultiFileFixtures.url("base.ecore"), try MultiFileFixtures.url("shapes.ecore")], in: resourceSet)
        let base = try #require(packages.first { $0.name == "base" })
        let shapes = try #require(packages.first { $0.name == "shapes" })
        let named = try MultiFileFixtures.eClass("Named", in: base)
        let tag = try MultiFileFixtures.eClass("Tag", in: base)
        let shape = try MultiFileFixtures.eClass("Shape", in: shapes)
        let circle = try MultiFileFixtures.eClass("Circle", in: shapes)

        #expect(shape.eSuperTypes.map(\.id) == [named.id])
        #expect(named.isSuperTypeOf(circle))
        #expect(circle.conforms(to: named))
        #expect(shape.getEReference(name: "tags")?.eType.id == tag.id)
        #expect(await resourceSet.count() == 2)
        #expect(await reads.uris.isEmpty)
    }

    @Test("the order of registration does not change the identity of classes", arguments: [
        ["base.ecore", "shapes.ecore"], ["shapes.ecore", "base.ecore"],
    ])
    func registrationOrderKeepsIdentity(names: [String]) async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let packages = try await ModelIO.registerMetamodels(
            at: try names.map(MultiFileFixtures.url), in: resourceSet)
        let base = try #require(packages.first { $0.name == "base" })
        let shapes = try #require(packages.first { $0.name == "shapes" })
        let registered = try #require(await resourceSet.getMetamodel(uri: MultiFileFixtures.baseNamespace))

        #expect(registered.id == base.id)
        #expect(
            try MultiFileFixtures.eClass("Shape", in: shapes).eSuperTypes.map(\.id)
                == [try MultiFileFixtures.eClass("Named", in: base).id])
        #expect(await resourceSet.count() == 2)
        #expect(await reads.uris.isEmpty)
    }

    // MARK: - Transitive loading

    @Test("a referenced document is loaded and registered with the document that refers to it")
    func referencedDocumentIsRegistered() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let packages = try await ModelIO.registerMetamodels(at: [try MultiFileFixtures.url("scene.ecore")], in: resourceSet)
        let scene = try #require(packages.first)
        let base = try #require(await resourceSet.getMetamodel(uri: MultiFileFixtures.baseNamespace))
        let shapes = try #require(await resourceSet.getMetamodel(uri: MultiFileFixtures.shapesNamespace))
        let named = try MultiFileFixtures.eClass("Named", in: base)
        let sphere = try MultiFileFixtures.eClass("Sphere", in: scene)

        #expect(packages.map(\.name) == ["scene"])
        #expect(sphere.eSuperTypes.map(\.id) == [try MultiFileFixtures.eClass("Circle", in: shapes).id])
        #expect(named.isSuperTypeOf(sphere))
        #expect(try MultiFileFixtures.eClass("Scene", in: scene).eSuperTypes.map(\.id) == [named.id])
        #expect(Set(await resourceSet.getResources().map(\.uri)) == Set([
            try MultiFileFixtures.uri("scene.ecore"), try MultiFileFixtures.uri("shapes.ecore"),
            try MultiFileFixtures.uri("base.ecore"),
        ]))
        #expect(await reads.uris.isEmpty)
    }

    @Test("documents that refer to each other load once each")
    func cycleOfDocumentsTerminates() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let packages = try await ModelIO.registerMetamodels(
            at: [try MultiFileFixtures.url("ring-first.ecore"), try MultiFileFixtures.url("ring-second.ecore")],
            in: resourceSet)
        let first = try #require(packages.first { $0.name == "first" })
        let second = try #require(packages.first { $0.name == "second" })

        #expect(await resourceSet.count() == 2)
        #expect(
            try MultiFileFixtures.eClass("Head", in: first).getEReference(name: "next")?.eType.id
                == (try MultiFileFixtures.eClass("Tail", in: second).id))
        #expect(
            try MultiFileFixtures.eClass("Tail", in: second).getEReference(name: "previous")?.eType.id
                == (try MultiFileFixtures.eClass("Head", in: first).id))
        for resource in await resourceSet.getResources() {
            #expect(await resource.loadDiagnostics.isEmpty, "\(resource.uri)")
        }
        #expect(await reads.uris.isEmpty)
    }

    @Test("the references that close a cycle resolve to the real classifiers in either order", arguments: [
        ["cycle-left.ecore", "cycle-right.ecore"], ["cycle-right.ecore", "cycle-left.ecore"], ["cycle-left.ecore"],
        ["cycle-right.ecore"],
    ])
    func cycleClosingReferencesResolve(names: [String]) async throws {
        let directory = try MultiFileFixtures.temporaryDirectory(with: ["cycle-left.ecore", "cycle-right.ecore"])
        defer { try? FileManager.default.removeItem(at: directory) }
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        try await ModelIO.registerMetamodels(at: names.map(directory.appendingPathComponent), in: resourceSet)
        let cycle = try await MultiFileFixtures.Cycle(in: resourceSet)

        #expect(cycle.panel.eSuperTypes.map(\.id) == [cycle.widget.id, cycle.root.id, cycle.styled.id])
        #expect(cycle.window.eSuperTypes.map(\.id) == [cycle.widget.id, cycle.root.id])
        #expect(cycle.root.isSuperTypeOf(cycle.window))
        #expect(cycle.styled.isSuperTypeOf(cycle.panel))
        let render = try #require(cycle.panel.getOperation(name: "render"))
        #expect(render.eType?.id == cycle.window.id)
        #expect(render.eExceptions.map { $0.id } == [cycle.fault.id, cycle.problem.id, cycle.glitch.id])
        let open = try #require(cycle.window.getOperation(name: "open"))
        #expect(open.eExceptions.map { $0.id } == [cycle.problem.id, cycle.fault.id])
        #expect(cycle.owner.eType.id == cycle.window.id)
        #expect(cycle.panels.eType.id == cycle.panel.id)
        #expect(cycle.panel.getEAttribute(name: "tone")?.eType.id == cycle.right.getEEnum("Tone")?.id)

        let panelSnapshot = try #require(cycle.panels.eType as? EClass)
        #expect(panelSnapshot.eSuperTypes.map(\.id) == [cycle.widget.id, cycle.root.id, cycle.styled.id])
        let windowSnapshot = try #require(cycle.owner.eType as? EClass)
        #expect(windowSnapshot.getEReference(name: "panels")?.eType.id == cycle.panel.id)
        #expect(windowSnapshot.eSuperTypes.map(\.id) == [cycle.widget.id, cycle.root.id])

        for package in [cycle.left, cycle.right] {
            #expect(package.origin?.unresolvedTypes.isEmpty == true, "\(package.name)")
            let retained = Set(package.origin?.unresolvedReferences.values.flatMap(\.keys) ?? [])
            #expect(retained.isSubset(of: [.eOpposite]), "\(package.name): \(retained)")
        }
        for resource in await resourceSet.getResources() {
            #expect(await resource.loadDiagnostics.isEmpty, "\(resource.uri)")
        }
        #expect(await resourceSet.count() == 2)
        #expect(await reads.uris.isEmpty)
    }

    @Test("references that close a cycle leave no stand-in, whatever the policy for unresolved references")
    func cycleLeavesNoStandIns() async throws {
        let directory = try MultiFileFixtures.temporaryDirectory(with: ["cycle-left.ecore", "cycle-right.ecore"])
        defer { try? FileManager.default.removeItem(at: directory) }
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        try await ModelIO.registerMetamodels(
            at: [directory.appendingPathComponent("cycle-right.ecore")], in: resourceSet,
            options: EcoreLoadOptions(unresolvedReferences: .keepAsProxies))
        let cycle = try await MultiFileFixtures.Cycle(in: resourceSet)

        #expect(cycle.panels.eType.id == cycle.panel.id)
        #expect(cycle.owner.eType.id == cycle.window.id)
        #expect(cycle.owner.eType.id != EcorePackage.metaClass(.eObject).id)
        #expect(await reads.uris.isEmpty)
    }

    @Test("the opposites of references across a cycle name the real references in either order", arguments: [
        ["cycle-left.ecore", "cycle-right.ecore"], ["cycle-right.ecore", "cycle-left.ecore"],
    ])
    func oppositesAcrossCycle(names: [String]) async throws {
        let directory = try MultiFileFixtures.temporaryDirectory(with: names)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        try await ModelIO.registerMetamodels(at: names.map(directory.appendingPathComponent), in: resourceSet)
        let cycle = try await MultiFileFixtures.Cycle(in: resourceSet)

        let ownerOpposite = try #require(cycle.left.origin?.externalOpposites[cycle.owner.id])
        let panelsOpposite = try #require(cycle.right.origin?.externalOpposites[cycle.panels.id])
        #expect(await resourceSet.nativeElement(for: ownerOpposite)?.id == cycle.panels.id)
        #expect(await resourceSet.nativeElement(for: panelsOpposite)?.id == cycle.owner.id)
        #expect(cycle.panels.containment)

        let text = XMISerializer().serialize(cycle.left, relativeTo: directory.appendingPathComponent("cycle-left.ecore"))
        #expect(text.contains(#"eOpposite="cycle-right.ecore#//Window/panels""#), "\(text)")
        #expect(text.contains(#"eSuperTypes="cycle-right.ecore#//Widget #//Root cycle-right.ecore#//Styled""#), "\(text)")
        #expect(
            text.contains(
                #"eExceptions="ecore:EClass cycle-right.ecore#//Fault #//Problem ecore:EClass cycle-right.ecore#//Glitch""#),
            "\(text)")
        #expect(await reads.uris.isEmpty)
    }

    // MARK: - References written as child elements

    @Test("a supertype written as a child element resolves as the attribute does")
    func childElementSupertypeResolves() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let packages = try await ModelIO.registerMetamodels(
            at: [try MultiFileFixtures.url("base.ecore"), try MultiFileFixtures.url("shapes-elements.ecore")],
            in: resourceSet)
        let base = try #require(packages.first { $0.name == "base" })
        let shapes = try #require(packages.first { $0.name == "shapes" })
        let named = try MultiFileFixtures.eClass("Named", in: base)
        let shape = try MultiFileFixtures.eClass("Shape", in: shapes)
        let circle = try MultiFileFixtures.eClass("Circle", in: shapes)

        #expect(shape.eSuperTypes.map(\.id) == [named.id])
        #expect(circle.eSuperTypes.map(\.id) == [shape.id])
        #expect(named.isSuperTypeOf(circle))
        #expect(await reads.uris.isEmpty)
    }

    @Test("types and exceptions written as child elements resolve as the attributes do")
    func childElementFormsMatchAttributeForms() async throws {
        let (attributeSet, attributeReads) = await MultiFileFixtures.offlineResourceSet()
        let attributes = try await ModelIO.registerMetamodels(
            at: [try MultiFileFixtures.url("shapes.ecore")], in: attributeSet)
        let (elementSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let elements = try await ModelIO.registerMetamodels(
            at: [try MultiFileFixtures.url("shapes-elements.ecore")], in: elementSet)
        let written = try #require(attributes.first)
        let read = try #require(elements.first)
        let base = try #require(await elementSet.getMetamodel(uri: MultiFileFixtures.baseNamespace))

        for name in ["Shape", "Circle", "Drawing"] {
            let expected = try MultiFileFixtures.eClass(name, in: written)
            let actual = try MultiFileFixtures.eClass(name, in: read)
            #expect(actual.eSuperTypes.map(\.name) == expected.eSuperTypes.map(\.name), "supertypes of \(name)")
            #expect(MultiFileFixtures.typeNames(of: actual) == MultiFileFixtures.typeNames(of: expected), "types of \(name)")
        }
        let shape = try MultiFileFixtures.eClass("Shape", in: read)
        #expect(shape.getEReference(name: "tags")?.eType.id == (try MultiFileFixtures.eClass("Tag", in: base).id))
        #expect(shape.getEAttribute(name: "label")?.eType.id == base.getEDataType("Label")?.id)
        #expect(shape.getEAttribute(name: "kind")?.eType.id == base.getEEnum("Kind")?.id)
        #expect(
            shape.getOperation(name: "check")?.eExceptions.map { $0.id }
                == [try MultiFileFixtures.eClass("Failure", in: base).id])
        #expect(read.origin?.unresolvedTypes.isEmpty == true)
        #expect(await attributeReads.uris.isEmpty)
        #expect(await reads.uris.isEmpty)
    }

    // MARK: - References by namespace URI

    @Test("a reference by namespace URI resolves against a registered package", arguments: [
        "shapes.ecore", "shapes-elements.ecore",
    ])
    func namespaceReferenceResolvesAgainstRegisteredPackage(name: String) async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let base = try #require(
            try await ModelIO.registerMetamodels(at: [try MultiFileFixtures.url("base.ecore")], in: resourceSet).first)
        let resource = try await resourceSet.loadEcoreResource(
            text: try MultiFileFixtures.namespaceText(of: name), uri: try MultiFileFixtures.uri("by-namespace.ecore"))
        let shapes = try #require(await resource.getRootObjects().first as? EPackage)
        let named = try MultiFileFixtures.eClass("Named", in: base)
        let shape = try MultiFileFixtures.eClass("Shape", in: shapes)

        #expect(shape.eSuperTypes.map(\.id) == [named.id])
        #expect(named.isSuperTypeOf(try MultiFileFixtures.eClass("Circle", in: shapes)))
        #expect(shape.getEReference(name: "tags")?.eType.id == (try MultiFileFixtures.eClass("Tag", in: base).id))
        #expect(shape.getEAttribute(name: "label")?.eType.id == base.getEDataType("Label")?.id)
        #expect(shapes.origin?.unresolvedTypes.isEmpty == true)
        #expect(await resourceSet.count() == 2)
        #expect(await reads.uris.isEmpty)
    }

    @Test("a reference by namespace URI resolves whatever the order of the documents", arguments: [
        ["shapes-namespace.ecore", "base.ecore"], ["base.ecore", "shapes-namespace.ecore"],
    ])
    func namespaceReferenceIsOrderIndependent(names: [String]) async throws {
        let directory = try MultiFileFixtures.temporaryDirectory(with: names)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let packages = try await ModelIO.registerMetamodels(at: names.map(directory.appendingPathComponent), in: resourceSet)
        let base = try #require(packages.first { $0.name == "base" })
        let shapes = try #require(packages.first { $0.name == "shapes" })
        let named = try MultiFileFixtures.eClass("Named", in: base)
        let shape = try MultiFileFixtures.eClass("Shape", in: shapes)

        #expect(shape.eSuperTypes.map(\.id) == [named.id])
        #expect(shape.getEReference(name: "tags")?.eType.id == (try MultiFileFixtures.eClass("Tag", in: base).id))
        #expect(shape.getEAttribute(name: "kind")?.eType.id == base.getEEnum("Kind")?.id)
        #expect(await resourceSet.getMetamodel(uri: MultiFileFixtures.baseNamespace)?.id == base.id)
        for resource in await resourceSet.getResources() {
            #expect(await resource.loadDiagnostics.isEmpty, "\(resource.uri)")
        }
        #expect(await resourceSet.count() == 2)
        #expect(await reads.uris.isEmpty)
    }

    @Test("a document loaded through its namespace URI resolves its relative references against its file", arguments: [
        ["chain-top.ecore", "chain-middle.ecore", "chain-bottom.ecore"],
        ["chain-top.ecore", "chain-bottom.ecore", "chain-middle.ecore"],
        ["chain-bottom.ecore", "chain-top.ecore", "chain-middle.ecore"],
    ])
    func namespaceTargetResolvesRelativeReferencesAgainstItsFile(names: [String]) async throws {
        let directory = try MultiFileFixtures.temporaryDirectory(with: names)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let packages = try await ModelIO.registerMetamodels(at: names.map(directory.appendingPathComponent), in: resourceSet)
        let top = try MultiFileFixtures.eClass("Top", in: try #require(packages.first { $0.name == "top" }))
        let middle = try MultiFileFixtures.eClass("Middle", in: try #require(packages.first { $0.name == "middle" }))
        let bottom = try MultiFileFixtures.eClass("Bottom", in: try #require(packages.first { $0.name == "bottom" }))

        #expect(top.eSuperTypes.map(\.id) == [middle.id])
        #expect(middle.eSuperTypes.map(\.id) == [bottom.id])
        for resource in await resourceSet.getResources() {
            let messages = await resource.loadDiagnostics.map(\.message)
            #expect(messages.isEmpty, "\(resource.uri): \(messages)")
            #expect(DocumentLocation.scheme(of: resource.uri) == DocumentLocation.fileScheme, "\(resource.uri)")
        }
        let middleURI = URIReference.canonicalise(directory.appendingPathComponent("chain-middle.ecore").absoluteString)
        #expect(await resourceSet.loadedResource(at: "http://example.org/multifile/chain/middle")?.uri == middleURI)
        #expect(await resourceSet.count() == 3)
        let remoteReads = await reads.uris
        #expect(remoteReads.isEmpty, "\(remoteReads)")
    }

    @Test("the namespace URIs of the root packages of documents map to the documents")
    func namespacesOfDocumentsAreMapped() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let explicit = "file:///elsewhere/shapes.ecore"
        await resourceSet.mapURI(from: MultiFileFixtures.shapesNamespace, to: explicit)
        let missing = try MultiFileFixtures.url("missing.ecore")
        await resourceSet.mapNamespaceURIs(
            ofMetamodelsAt: [try MultiFileFixtures.url("base.ecore"), try MultiFileFixtures.url("shapes.ecore"), missing])

        #expect(await resourceSet.convertURI(MultiFileFixtures.baseNamespace) == (try MultiFileFixtures.uri("base.ecore")))
        #expect(await resourceSet.convertURI(MultiFileFixtures.shapesNamespace) == explicit)
        #expect(await resourceSet.count() == 0)
        #expect(await reads.uris.isEmpty)
    }

    @Test("a reference by namespace URI resolves through the URI map")
    func namespaceReferenceResolvesThroughURIMap() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        await resourceSet.mapURI(from: MultiFileFixtures.baseNamespace, to: try MultiFileFixtures.uri("base.ecore"))
        let resource = try await resourceSet.loadEcoreResource(
            text: try MultiFileFixtures.namespaceText(of: "shapes.ecore"),
            uri: try MultiFileFixtures.uri("by-namespace.ecore"))
        let shapes = try #require(await resource.getRootObjects().first as? EPackage)
        let base = try #require(await resourceSet.getMetamodel(uri: MultiFileFixtures.baseNamespace))
        let named = try MultiFileFixtures.eClass("Named", in: base)

        #expect(try MultiFileFixtures.eClass("Shape", in: shapes).eSuperTypes.map(\.id) == [named.id])
        #expect(shapes.origin?.unresolvedTypes.isEmpty == true)

        let again = try #require(
            try await ModelIO.registerMetamodels(at: [try MultiFileFixtures.url("base.ecore")], in: resourceSet).first)
        #expect(try MultiFileFixtures.eClass("Named", in: again).id == named.id)
        #expect(await resourceSet.count() == 2)
        #expect(await reads.uris.isEmpty)
    }

    @Test("a reference by namespace URI resolves through the URI map of the load options")
    func namespaceReferenceResolvesThroughLoadOptions() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let options = EcoreLoadOptions(
            uriMap: [MultiFileFixtures.baseNamespace: try MultiFileFixtures.uri("base.ecore")])
        let resource = try await resourceSet.loadEcoreResource(
            text: try MultiFileFixtures.namespaceText(of: "shapes-elements.ecore"),
            uri: try MultiFileFixtures.uri("by-namespace.ecore"), options: options)
        let shapes = try #require(await resource.getRootObjects().first as? EPackage)
        let base = try #require(await resourceSet.getMetamodel(uri: MultiFileFixtures.baseNamespace))

        #expect(
            try MultiFileFixtures.eClass("Shape", in: shapes).eSuperTypes.map(\.id)
                == [try MultiFileFixtures.eClass("Named", in: base).id])
        #expect(await resource.loadDiagnostics.isEmpty)
        #expect(await resourceSet.convertURI(MultiFileFixtures.baseNamespace) == (try MultiFileFixtures.uri("base.ecore")))
        #expect(await reads.uris.isEmpty)
    }

    // MARK: - References that cannot be resolved

    @Test("a reference that cannot be resolved is reported with its element, feature and URI")
    func unresolvedReferencesAreReported() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        let resource = try await resourceSet.loadEcoreResource(
            text: MultiFileFixtures.dangling, uri: try MultiFileFixtures.uri("dangling.ecore"))
        let warnings = await resource.loadDiagnostics.filter { $0.severity == .warning }
        let details = warnings.flatMap(\.related)
        func reported(element: String, feature: String, target: String) -> Bool {
            details.contains {
                $0.severity == .information && $0.message.contains("'\(element)'") && $0.message.contains("'\(feature)'")
                    && $0.message.contains(target)
            }
        }
        func summary(of document: String) -> String? {
            warnings.first { $0.message.contains("to '\(document)' cannot be resolved") }?.message
        }

        #expect(reported(element: "dangling::Orphan", feature: "eSuperTypes", target: "missing.ecore#//Gone"))
        #expect(reported(element: "dangling::Orphan::lost", feature: "eType", target: "missing.ecore#//Vanished"))
        #expect(reported(
            element: "dangling::Orphan::nowhere", feature: "eType", target: "urn:example:multifile:absent#//Nowhere"))
        #expect(reported(element: "dangling::Orphan::renamed", feature: "eType", target: "base.ecore#//Renamed"))
        #expect(!details.contains { $0.message.contains("base.ecore#//Tag") })
        #expect(details.count == 4)
        #expect(warnings.count == 3)
        let missing = try #require(summary(of: try MultiFileFixtures.uri("missing.ecore")))
        #expect(missing.hasPrefix("2 references to "))
        #expect(missing.contains("the first in 'eSuperTypes' of 'dangling::Orphan': the document does not exist"))
        let absent = try #require(summary(of: "urn:example:multifile:absent"))
        #expect(absent.hasPrefix("1 reference to "))
        #expect(absent.hasSuffix(": the document does not exist"))
        let renamed = try #require(summary(of: try MultiFileFixtures.uri("base.ecore")))
        #expect(renamed.hasSuffix(": the document holds no element that the reference names"))
        #expect(warnings.allSatisfy { $0.document == resource.uri && $0.code == EcoreLoadDiagnostic.unresolvedReference })
        #expect(await reads.uris == ["urn:example:multifile:absent"])
    }

    @Test("documents whose references all resolve report nothing")
    func resolvedReferencesAreNotReported() async throws {
        let (resourceSet, reads) = await MultiFileFixtures.offlineResourceSet()
        try await ModelIO.registerMetamodels(
            at: [try MultiFileFixtures.url("scene.ecore"), try MultiFileFixtures.url("shapes-elements.ecore")],
            in: resourceSet)
        for resource in await resourceSet.getResources() {
            #expect(await resource.loadDiagnostics.isEmpty, "\(resource.uri)")
        }
        #expect(await reads.uris.isEmpty)
    }
}
