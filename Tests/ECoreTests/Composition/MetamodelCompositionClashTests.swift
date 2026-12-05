//
// MetamodelCompositionClashTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Hand-built packages for the tests of package name and namespace URI clashes.
private enum ClashModels {
    /// The namespace URI of the package `parts`.
    static let partsURI = "http://example.org/parts"

    /// The namespace URI of the package `spares`.
    static let sparesURI = "http://example.org/spares"

    /// The namespace URI of the package `tools`.
    static let toolsURI = "http://example.org/tools"

    /// A namespace URI that no input has.
    static let sharedURI = "http://example.org/shared"

    /// The namespace URI of the package that the nest mode creates.
    static let kitURI = "http://example.org/kit"

    /// Three packages of distinct names and namespace URIs, each with one class.
    ///
    /// - Returns: The packages `parts` (class `Bolt`), `spares` (class `Nut`) and `tools`
    ///   (class `Wrench`).
    static func packages() -> [EPackage] {
        [
            EPackage(name: "parts", nsURI: partsURI, nsPrefix: "parts", eClassifiers: [EClass(name: "Bolt")]),
            EPackage(name: "spares", nsURI: sparesURI, nsPrefix: "spares", eClassifiers: [EClass(name: "Nut")]),
            EPackage(name: "tools", nsURI: toolsURI, nsPrefix: "tools", eClassifiers: [EClass(name: "Wrench")]),
        ]
    }

    /// The key of an input package.
    ///
    /// - Parameters:
    ///   - name: The name of the package.
    ///   - uri: The namespace URI of the package.
    /// - Returns: The key that names the package among the origins of a clash.
    static func key(_ name: String, _ uri: String) -> MetamodelElementKey {
        MetamodelElementKey(packageURI: uri, name: name)
    }

    /// The options of a composition in a mode with a rename map.
    ///
    /// - Parameters:
    ///   - mode: The composition mode.
    ///   - renames: The package renames.
    ///   - nsURI: The namespace URI of the package that the nest mode creates.
    /// - Returns: The options.
    static func options(
        _ mode: MetamodelCompositionMode, renames: [CompositionRenames.Package] = [], nsURI: String = kitURI
    ) -> MetamodelCompositionOptions {
        MetamodelCompositionOptions(
            mode: mode, name: "kit", nsURI: nsURI, nsPrefix: "kit", renames: CompositionRenames(packages: renames))
    }
}

/// Tests for the package name and namespace URI clashes of nested and multi-root compositions.
@Suite("Metamodel composition - package and namespace clashes")
struct MetamodelCompositionPackageClashTests {
    @Test("two roots of one name are a clash in the multi-root mode")
    func rootNameClash() throws {
        var packages = ClashModels.packages()
        packages[1].name = "parts"
        let clash = CompositionClash(
            kind: .package, name: "parts", container: "",
            origins: [ClashModels.key("parts", ClashModels.partsURI), ClashModels.key("parts", ClashModels.sparesURI)])
        #expect(throws: MetamodelCompositionError.nameClashes([clash])) {
            try MetamodelComposer.compose(packages, options: ClashModels.options(.multiRoot))
        }
    }

    @Test("two packages renamed to one name are a clash", arguments: [MetamodelCompositionMode.nest, .multiRoot])
    func renamedNameClash(mode: MetamodelCompositionMode) throws {
        let renames: [CompositionRenames.Package] = [
            .init(package: ClashModels.partsURI, name: "stock"), .init(package: ClashModels.sparesURI, name: "stock"),
        ]
        let clash = CompositionClash(
            kind: .package, name: "stock", container: mode == .nest ? ClashModels.kitURI : "",
            origins: [ClashModels.key("parts", ClashModels.partsURI), ClashModels.key("spares", ClashModels.sparesURI)])
        #expect(throws: MetamodelCompositionError.nameClashes([clash])) {
            try MetamodelComposer.compose(ClashModels.packages(), options: ClashModels.options(mode, renames: renames))
        }
    }

    @Test("two packages renamed to one namespace URI are a clash", arguments: [MetamodelCompositionMode.nest, .multiRoot])
    func renamedNamespaceClash(mode: MetamodelCompositionMode) throws {
        let renames: [CompositionRenames.Package] = [
            .init(package: ClashModels.partsURI, nsURI: ClashModels.sharedURI),
            .init(package: ClashModels.sparesURI, nsURI: ClashModels.sharedURI),
        ]
        let clash = CompositionClash(
            kind: .namespaceURI, name: ClashModels.sharedURI, container: "",
            origins: [ClashModels.key("parts", ClashModels.partsURI), ClashModels.key("spares", ClashModels.sparesURI)])
        #expect(throws: MetamodelCompositionError.nameClashes([clash])) {
            try MetamodelComposer.compose(ClashModels.packages(), options: ClashModels.options(mode, renames: renames))
        }
    }

    @Test("a package renamed to the namespace URI of another input is a clash",
        arguments: [MetamodelCompositionMode.nest, .multiRoot])
    func renamedOntoUntouchedClash(mode: MetamodelCompositionMode) throws {
        let renames: [CompositionRenames.Package] = [.init(package: ClashModels.sparesURI, nsURI: ClashModels.toolsURI)]
        let clash = CompositionClash(
            kind: .namespaceURI, name: ClashModels.toolsURI, container: "",
            origins: [ClashModels.key("spares", ClashModels.sparesURI), ClashModels.key("tools", ClashModels.toolsURI)])
        #expect(throws: MetamodelCompositionError.nameClashes([clash])) {
            try MetamodelComposer.compose(ClashModels.packages(), options: ClashModels.options(mode, renames: renames))
        }
    }

    @Test("the package that the nest mode creates clashes with an input of its namespace URI")
    func containerNamespaceClash() throws {
        let clash = CompositionClash(
            kind: .namespaceURI, name: ClashModels.toolsURI, container: "",
            origins: [ClashModels.key("kit", ClashModels.toolsURI), ClashModels.key("tools", ClashModels.toolsURI)])
        #expect(throws: MetamodelCompositionError.nameClashes([clash])) {
            try MetamodelComposer.compose(
                ClashModels.packages(), options: ClashModels.options(.nest, nsURI: ClashModels.toolsURI))
        }
        let renamed = try MetamodelComposer.compose(
            ClashModels.packages(),
            options: ClashModels.options(
                .nest, renames: [.init(package: ClashModels.toolsURI, nsURI: ClashModels.sharedURI)],
                nsURI: ClashModels.toolsURI))
        #expect(renamed.package?.eSubpackages.map(\.nsURI) == [ClashModels.partsURI, ClashModels.sparesURI, ClashModels.sharedURI])
    }

    @Test("classifier, package and namespace URI clashes are reported together")
    func reportsEveryKindTogether() throws {
        var packages = ClashModels.packages()
        packages[1].eClassifiers.append(EClass(name: "Bolt"))
        let renames: [CompositionRenames.Package] = [
            .init(package: ClashModels.sparesURI, name: "parts", nsURI: ClashModels.partsURI)
        ]
        let parts = ClashModels.key("parts", ClashModels.partsURI)
        let spares = ClashModels.key("spares", ClashModels.sparesURI)
        let expected = [
            CompositionClash(
                kind: .classifier, name: "Bolt", container: ClashModels.partsURI,
                origins: [
                    MetamodelElementKey(packageURI: ClashModels.partsURI, name: "Bolt"),
                    MetamodelElementKey(packageURI: ClashModels.sparesURI, name: "Bolt"),
                ]),
            CompositionClash(kind: .package, name: "parts", container: "", origins: [parts, spares]),
            CompositionClash(kind: .namespaceURI, name: ClashModels.partsURI, container: "", origins: [parts, spares]),
        ]
        #expect(throws: MetamodelCompositionError.nameClashes(expected)) {
            try MetamodelComposer.compose(packages, options: ClashModels.options(.multiRoot, renames: renames))
        }
        let message = MetamodelCompositionError.nameClashes(expected).description
        #expect(message.contains("3 name clash(es)"), "\(message)")
        #expect(message.contains("namespace URI \(ClashModels.partsURI) in the composed metamodel"), "\(message)")
    }

    @Test("packages without a namespace URI do not clash by namespace URI")
    func emptyNamespacesDoNotClash() throws {
        let packages = [
            EPackage(name: "left", eClassifiers: [EClass(name: "Left")]),
            EPackage(name: "right", eClassifiers: [EClass(name: "Right")]),
        ]
        let composition = try MetamodelComposer.compose(packages, options: ClashModels.options(.multiRoot))
        #expect(composition.packages.map(\.name) == ["left", "right"])
    }
}

/// Tests for the order of the supertypes of a composed class.
@Suite("Metamodel composition - supertype order")
struct MetamodelCompositionSupertypeOrderTests {
    /// The URI of the document of the package `library`.
    private static let libraryDocument = "file:///toy/library.ecore"

    /// The URI of the document of the package `user`.
    private static let userDocument = "file:///toy/user.ecore"

    /// The options that flatten the packages.
    private static let options = MetamodelCompositionOptions(mode: .flatten, name: "all", nsURI: "http://example.org/all")

    @Test("a retained generic supertype keeps its position among the supertypes")
    func retainedGenericSupertypeKeepsPosition() throws {
        let first = EClass(name: "First")
        let middle = EClass(name: "Middle")
        let last = EClass(name: "Last")
        var library = EPackage(
            name: "library", nsURI: "http://example.org/library", nsPrefix: "library",
            eClassifiers: [first, middle, last])
        library.origin = EPackageOrigin(documentURI: Self.libraryDocument)
        let proxy = ResourceProxy(uri: Self.libraryDocument, fragment: "//Middle")
        let placeholder = EGenericType(eClassifier: EClass(name: "Middle"))
        var user = EClass(name: "User", eSuperTypes: [first, last])
        user.eGenericSuperTypes = [EGenericType(eClassifier: first), placeholder, EGenericType(eClassifier: last)]
        var package = EPackage(name: "user", nsURI: "http://example.org/user", nsPrefix: "user", eClassifiers: [user])
        package.origin = EPackageOrigin(
            documentURI: Self.userDocument, unresolvedTypes: [placeholder.id: proxy],
            unresolvedReferences: [user.id: [.eSuperTypes: [proxy]]])

        let composed = try #require(try MetamodelComposer.compose([library, package], options: Self.options).package)
        let result = try #require(composed.getEClass("User"))
        let ids = ["First", "Middle", "Last"].map { composed.getEClass($0)?.id }
        #expect(result.eSuperTypes.map(\.name) == ["First", "Middle", "Last"])
        #expect(result.eSuperTypes.map { Optional($0.id) } == ids)
        #expect(result.eGenericSuperTypes.map { $0.eClassifier?.id } == ids)
    }

    @Test("supertypes of other metamodels keep their position among remapped supertypes")
    func externalSupertypesKeepPosition() throws {
        let first = EClass(name: "First")
        let last = EClass(name: "Last")
        let library = EPackage(
            name: "library", nsURI: "http://example.org/library", nsPrefix: "library", eClassifiers: [first, last])
        let outside = EClass(name: "Outside")
        _ = EPackage(name: "other", nsURI: "http://example.org/other", nsPrefix: "other", eClassifiers: [outside])
        let user = EPackage(
            name: "user", nsURI: "http://example.org/user", nsPrefix: "user",
            eClassifiers: [EClass(name: "User", eSuperTypes: [first, outside, last])])

        let composed = try #require(try MetamodelComposer.compose([library, user], options: Self.options).package)
        let result = try #require(composed.getEClass("User"))
        #expect(result.eSuperTypes.map(\.name) == ["First", "Outside", "Last"])
        #expect(result.eSuperTypes.map(\.id) == [
            composed.getEClass("First")?.id ?? EUUID(), outside.id, composed.getEClass("Last")?.id ?? EUUID(),
        ])
    }
}

/// Tests for the version of the JSON form of a trace.
@Suite("Metamodel composition - trace version")
struct CompositionTraceVersionTests {
    /// The entries of a small trace.
    private static let entries = [
        CompositionTrace.Entry(
            source: MetamodelElementKey(packageURI: "http://example.org/a", name: "A"),
            composed: MetamodelElementKey(packageURI: "http://example.org/b", name: "A"))
    ]

    /// The JSON form of a trace with a version.
    ///
    /// - Parameter version: The version, or `nil` to leave it out.
    /// - Returns: The bytes of the document.
    private static func document(version: Int?) -> Data {
        let member = version.map { #", "version": \#($0)"# } ?? ""
        return Data(
            (#"{"entries": [{"composed": {"name": "A", "packageURI": "http://example.org/b"}, "#
                + #""source": {"name": "A", "packageURI": "http://example.org/a"}}], "mode": "flatten""#
                + member + "}").utf8)
    }

    @Test("the JSON form always records the current version")
    func writesVersion() throws {
        let trace = CompositionTrace(mode: .flatten, entries: Self.entries)
        let text = String(decoding: try trace.encoded(), as: UTF8.self)
        #expect(text.contains("\"version\" : \(CompositionTrace.formatVersion)"), "\(text)")
        #expect(CompositionTrace.formatVersion == 1)
        let unnamed = String(decoding: try CompositionTrace(entries: Self.entries).encoded(), as: UTF8.self)
        #expect(unnamed.contains("\"version\" : \(CompositionTrace.formatVersion)"), "\(unnamed)")
    }

    @Test("a trace without a version is read as version 1")
    func readsTraceWithoutVersion() throws {
        let decoded = try CompositionTrace(jsonData: Self.document(version: nil))
        #expect(decoded == CompositionTrace(mode: .flatten, entries: Self.entries))
        #expect(try CompositionTrace(jsonData: Self.document(version: 1)) == decoded)
    }

    @Test("a trace of a newer version is rejected with an error that names both versions")
    func rejectsNewerVersion() throws {
        let newer = CompositionTrace.formatVersion + 1
        #expect(throws: CompositionTraceError.unsupportedVersion(newer)) {
            try CompositionTrace(jsonData: Self.document(version: newer))
        }
        let message = CompositionTraceError.unsupportedVersion(newer).description
        #expect(message.contains("\(newer)"), "\(message)")
        #expect(message.contains("\(CompositionTrace.formatVersion)"), "\(message)")
        #expect(throws: CompositionTraceError.unsupportedVersion(0)) {
            try CompositionTrace(jsonData: Self.document(version: 0))
        }
    }
}

/// Tests for the URI of a retyped model that is given none.
@Suite("Model retyping - default URI")
struct ModelRetyperDefaultURITests {
    @Test("the default URI follows from the name of the model and the direction")
    func defaultURIIsDeterministic() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let model = try await fixture.loadModel()
        let composition = try MetamodelComposer.compose(fixture.packages, options: CompositionFixtures.options(.flatten))
        var uris: [String] = []
        for _ in 1...2 {
            let retyped = try await ModelRetyper.retype(
                model, using: composition.trace, direction: .toComposed, from: fixture.packages,
                to: composition.packages, in: await fixture.offlineResourceSet())
            uris.append(retyped.uri)
        }
        #expect(uris[0] == uris[1])
        #expect(uris[0] == "resource://to-composed/" + CompositionFixtures.modelName)
        let back = try await ModelRetyper.retype(
            await fixture.offlineResourceSet().createResource(uri: uris[0]), using: composition.trace,
            direction: .toModular, from: composition.packages, to: fixture.packages,
            in: await fixture.offlineResourceSet())
        #expect(back.uri == "resource://to-modular/" + CompositionFixtures.modelName)
    }
}
