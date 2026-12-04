//
// MetamodelCompositionPolicyTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Tests for the order of the classifiers of a flattened composition.
@Suite("Metamodel composition - classifier order")
struct MetamodelCompositionOrderTests {
    /// Flattens the toy family with an explicit classifier order.
    ///
    /// - Parameters:
    ///   - fixture: The loaded family.
    ///   - order: The names of the composed classifiers that come first, in order.
    ///   - renames: The rename map (default: empty).
    /// - Returns: The flattened package.
    /// - Throws: The error of the composer.
    private func flatten(
        _ fixture: CompositionFixtures, order: [String], renames: CompositionRenames = CompositionRenames()
    ) throws -> EPackage {
        var options = CompositionFixtures.options(.flatten)
        options.classifierOrder = order
        options.renames = renames
        return try #require(try MetamodelComposer.compose(fixture.packages, options: options).packages.first)
    }

    @Test("an explicit order reproduces a prescribed interleaving")
    func reproducesInterleaving() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let prescribed = ["Named", "Colour", "Shape", "Label", "Drawing", "Circle", "Style", "Square"]
        let composed = try flatten(fixture, order: prescribed)
        #expect(composed.eClassifiers.map { $0.name } == prescribed)
        let shape = try #require(composed.getEClass("Shape"))
        #expect(composed.getEClass("Circle")?.eSuperTypes.map(\.id) == [shape.id])
        #expect(composed.getEClass("Drawing")?.getEReference(name: "shapes")?.eType.id == shape.id)
        let text = XMISerializer().serialize(composed)
        let named = try #require(text.range(of: "name=\"Named\""))
        let colour = try #require(text.range(of: "name=\"Colour\""))
        let label = try #require(text.range(of: "name=\"Label\""))
        #expect(named.lowerBound < colour.lowerBound)
        #expect(colour.lowerBound < label.lowerBound)
    }

    @Test("classifiers that the order does not list follow in their default order")
    func unlistedFollowInDefaultOrder() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composed = try flatten(fixture, order: ["Drawing", "Style"])
        #expect(composed.eClassifiers.map { $0.name } == [
            "Drawing", "Style", "Named", "Label", "Colour", "Shape", "Circle", "Square",
        ])
    }

    @Test("the order names classifiers by their composed names")
    func usesComposedNames() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let renames = CompositionRenames(classifiers: [
            .init(package: CompositionFixtures.shapesURI, name: "Circle", newName: "Disc")
        ])
        let composed = try flatten(fixture, order: ["Disc", "Named"], renames: renames)
        #expect(composed.eClassifiers.prefix(2).map { $0.name } == ["Disc", "Named"])
    }

    @Test("an order that names an unknown classifier, or one twice, is an error")
    func rejectsUnusableOrders() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        #expect(throws: MetamodelCompositionError.unknownClassifierOrderNames(["Missing", "Circle"])) {
            try flatten(
                fixture, order: ["Missing", "Named", "Circle"],
                renames: CompositionRenames(classifiers: [
                    .init(package: CompositionFixtures.shapesURI, name: "Circle", newName: "Disc")
                ]))
        }
        #expect(throws: MetamodelCompositionError.duplicateClassifierOrderNames(["Shape"])) {
            try flatten(fixture, order: ["Shape", "Named", "Shape"])
        }
        let message = MetamodelCompositionError.unknownClassifierOrderNames(["Missing"]).description
        #expect(message.contains("Missing"))
    }

    @Test("an order is an error unless the composition is flattened")
    func rejectsOrderWhenNotFlattening() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        for mode in [MetamodelCompositionMode.nest, .multiRoot] {
            var options = CompositionFixtures.options(mode)
            options.classifierOrder = ["Named"]
            #expect(throws: MetamodelCompositionError.classifierOrderWithoutFlattening(mode)) {
                try MetamodelComposer.compose(fixture.packages, options: options)
            }
        }
    }
}

/// Tests for the annotations of the input packages.
@Suite("Metamodel composition - package annotations")
struct MetamodelCompositionAnnotationTests {
    /// The source of the annotations of the tests.
    private static let source = "http://example.org/notes"

    /// The namespace URI of the first package.
    private static let firstURI = "http://example.org/first"

    /// The namespace URI of the second package.
    private static let secondURI = "http://example.org/second"

    /// The namespace URI of the third package.
    private static let thirdURI = "http://example.org/third"

    /// The documentation key of the GenModel annotation.
    private static let documentation = AnnotationSource.GenModelKey.documentation

    /// A package with one class and some annotations.
    ///
    /// - Parameters:
    ///   - name: The name of the package and the prefix of its class.
    ///   - uri: The namespace URI of the package.
    ///   - annotations: The annotations of the package.
    /// - Returns: The package.
    private static func package(_ name: String, _ uri: String, _ annotations: [EAnnotation]) -> EPackage {
        EPackage(
            name: name, nsURI: uri, nsPrefix: name, eClassifiers: [EClass(name: name.capitalized)],
            eAnnotations: annotations)
    }

    /// Three packages whose annotations agree.
    ///
    /// `first` documents itself and notes `owner`, `second` notes `owner` with the same value
    /// and `status`, and `third` documents itself with the same text as `first`.
    private static var agreeing: [EPackage] {
        [
            package("first", firstURI, [
                EAnnotation(source: AnnotationSource.genModel, orderedDetails: [documentation: "Shared."]),
                EAnnotation(source: source, orderedDetails: ["owner": "team"]),
            ]),
            package("second", secondURI, [
                EAnnotation(source: source, orderedDetails: ["owner": "team", "status": "draft"])
            ]),
            package("third", thirdURI, [
                EAnnotation(source: AnnotationSource.genModel, orderedDetails: [documentation: "Shared."])
            ]),
        ]
    }

    /// Three packages whose annotations disagree on `owner` and on the documentation.
    private static var disagreeing: [EPackage] {
        [
            package("first", firstURI, [
                EAnnotation(source: AnnotationSource.genModel, orderedDetails: [documentation: "First."]),
                EAnnotation(source: source, orderedDetails: ["owner": "team"]),
            ]),
            package("second", secondURI, [
                EAnnotation(source: source, orderedDetails: ["owner": "group", "status": "draft"])
            ]),
            package("third", thirdURI, [
                EAnnotation(source: AnnotationSource.genModel, orderedDetails: [documentation: "Third."]),
                EAnnotation(source: source, orderedDetails: ["owner": "team"]),
            ]),
        ]
    }

    /// The options that flatten the packages with a policy for their annotations.
    ///
    /// - Parameters:
    ///   - mode: The composition mode (default: flatten).
    ///   - policy: The policy for the annotations of the input packages.
    /// - Returns: The options.
    private func options(
        _ mode: MetamodelCompositionMode = .flatten, policy: PackageAnnotationPolicy = .merge
    ) -> MetamodelCompositionOptions {
        MetamodelCompositionOptions(
            mode: mode, name: "all", nsURI: "http://example.org/all", nsPrefix: "all", packageAnnotations: policy)
    }

    @Test("annotations that agree are carried to the flattened package in input order")
    func carriesAgreeingAnnotations() throws {
        let composed = try #require(try MetamodelComposer.compose(Self.agreeing, options: options()).packages.first)
        #expect(composed.eAnnotations.map(\.source) == [AnnotationSource.genModel, Self.source])
        #expect(composed.getEAnnotationDetail(source: AnnotationSource.genModel, key: Self.documentation) == "Shared.")
        let notes = try #require(composed.getEAnnotation(source: Self.source))
        #expect(Array(notes.details.keys) == ["owner", "status"])
        #expect(notes.details["owner"] == "team")
        #expect(notes.details["status"] == "draft")
        let text = XMISerializer().serialize(composed)
        #expect(text.components(separatedBy: "value=\"Shared.\"").count == 2)
    }

    @Test("annotations that disagree are a clash that lists every value")
    func reportsClashes() throws {
        let expected = [
            PackageAnnotationClash(
                source: AnnotationSource.genModel, key: Self.documentation,
                values: [.init(packageURI: Self.firstURI, value: "First."), .init(packageURI: Self.thirdURI, value: "Third.")]),
            PackageAnnotationClash(
                source: Self.source, key: "owner",
                values: [
                    .init(packageURI: Self.firstURI, value: "team"), .init(packageURI: Self.secondURI, value: "group"),
                    .init(packageURI: Self.thirdURI, value: "team"),
                ]),
        ]
        #expect(throws: MetamodelCompositionError.packageAnnotationClashes(expected)) {
            try MetamodelComposer.compose(Self.disagreeing, options: options())
        }
        let message = MetamodelCompositionError.packageAnnotationClashes(expected).description
        for fragment in ["owner", "group", "First.", "Third.", Self.firstURI, Self.secondURI, Self.thirdURI] {
            #expect(message.contains(fragment), "\(fragment)")
        }
    }

    @Test("a preferred package wins the clashes in which it takes part")
    func preferredPackageWins() throws {
        let preferred = try #require(
            try MetamodelComposer.compose(Self.disagreeing, options: options(policy: .prefer(Self.thirdURI)))
                .packages.first)
        #expect(preferred.getEAnnotationDetail(source: AnnotationSource.genModel, key: Self.documentation) == "Third.")
        #expect(preferred.getEAnnotationDetail(source: Self.source, key: "owner") == "team")
        #expect(preferred.getEAnnotationDetail(source: Self.source, key: "status") == "draft")
        #expect(preferred.eAnnotations.map(\.source) == [AnnotationSource.genModel, Self.source])

        let second = try #require(
            try MetamodelComposer.compose(
                Array(Self.disagreeing.prefix(2)), options: options(policy: .prefer(Self.secondURI))
            ).packages.first)
        #expect(second.getEAnnotationDetail(source: Self.source, key: "owner") == "group")
        #expect(second.getEAnnotationDetail(source: AnnotationSource.genModel, key: Self.documentation) == "First.")

        let remaining = PackageAnnotationClash(
            source: AnnotationSource.genModel, key: Self.documentation,
            values: [.init(packageURI: Self.firstURI, value: "First."), .init(packageURI: Self.thirdURI, value: "Third.")])
        #expect(throws: MetamodelCompositionError.packageAnnotationClashes([remaining])) {
            try MetamodelComposer.compose(Self.disagreeing, options: options(policy: .prefer(Self.secondURI)))
        }
    }

    @Test("a preferred package must be an input")
    func rejectsUnknownPreferredPackage() throws {
        let uri = "http://example.org/missing"
        #expect(throws: MetamodelCompositionError.unknownAnnotationPackage(uri)) {
            try MetamodelComposer.compose(Self.disagreeing, options: options(policy: .prefer(uri)))
        }
    }

    @Test("dropping package annotations leaves the flattened package without them")
    func dropsAnnotations() throws {
        let composed = try #require(
            try MetamodelComposer.compose(Self.disagreeing, options: options(policy: .drop)).packages.first)
        #expect(composed.eAnnotations.isEmpty)
        let first = try #require(composed.getEClass("First"))
        #expect(first.name == "First")
    }

    @Test("nested and multi-root compositions keep the annotations on the copied packages")
    func keepsAnnotationsOnCopies() throws {
        for mode in [MetamodelCompositionMode.nest, .multiRoot] {
            let composition = try MetamodelComposer.compose(Self.disagreeing, options: options(mode))
            let packages = mode == .nest ? try #require(composition.packages.first).eSubpackages : composition.packages
            #expect(packages.map { $0.getEAnnotationDetail(source: Self.source, key: "owner") } == ["team", "group", "team"])
            #expect(packages.first?.getEAnnotationDetail(source: AnnotationSource.genModel, key: Self.documentation) == "First.")
            if mode == .nest { #expect(composition.packages.first?.eAnnotations.isEmpty == true) }
        }
    }
}
