//
// MetamodelComposerTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Tests for composing the documents of a metamodel family into one flat package.
@Suite("Metamodel composition - flatten")
struct MetamodelFlattenTests {
    /// Flattens the toy family.
    ///
    /// - Parameter fixture: The loaded family.
    /// - Returns: The composition.
    /// - Throws: The error of the composer.
    private func flatten(_ fixture: CompositionFixtures) throws -> MetamodelComposition {
        try MetamodelComposer.compose(fixture.packages, options: CompositionFixtures.options(.flatten))
    }

    @Test("the flattened family equals the hand-written single package")
    func equalsExpectedPackage() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composed = try #require(try flatten(fixture).packages.first)
        let expected = try await fixture.expectedFlattened()
        let serialiser = XMISerializer()
        #expect(serialiser.serialize(composed) == serialiser.serialize(expected))
        #expect(composed.name == CompositionFixtures.composedName)
        #expect(composed.nsURI == CompositionFixtures.composedURI)
        #expect(composed.nsPrefix == CompositionFixtures.composedName)
    }

    @Test("classifiers keep input order and classifier order, with nested packages flattened")
    func flattensNestedPackagesInOrder() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composition = try flatten(fixture)
        #expect(composition.packages.count == 1)
        let composed = try #require(composition.packages.first)
        #expect(composed.eClassifiers.map { $0.name } == CompositionFixtures.flattenedNames)
        #expect(composed.eSubpackages.isEmpty)
        #expect(composed.getEClass("Style") != nil)
    }

    @Test("supertypes, feature types, opposites and enumeration defaults refer to the copies")
    func rewritesReferencesBetweenPackages() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composed = try #require(try flatten(fixture).packages.first)
        let named = try #require(composed.getEClass("Named"))
        let shape = try #require(composed.getEClass("Shape"))
        let drawing = try #require(composed.getEClass("Drawing"))
        let style = try #require(composed.getEClass("Style"))
        let colour = try #require(composed.getEEnum("Colour"))
        let label = try #require(composed.getEDataType("Label"))
        let originals = Set(fixture.packages.flatMap(\.allPackages).flatMap { $0.eClassifiers.map { $0.id } })

        #expect(originals.isDisjoint(with: composed.eClassifiers.map { $0.id }))
        #expect(shape.eSuperTypes.map(\.id) == [named.id])
        #expect(drawing.eSuperTypes.map(\.id) == [named.id])
        #expect(style.eSuperTypes.map(\.id) == [named.id])
        #expect(composed.getEClass("Circle")?.eSuperTypes.map(\.id) == [shape.id])

        let colourAttribute = try #require(shape.getEAttribute(name: "colour"))
        #expect(colourAttribute.eType.id == colour.id)
        #expect(colourAttribute.defaultValueLiteral == "GREEN")
        #expect(shape.getEAttribute(name: "label")?.eType.id == label.id)
        let background = try #require(drawing.getEAttribute(name: "background"))
        #expect(background.eType.id == colour.id)
        #expect(background.defaultValueLiteral == "blue")
        #expect((background.eType as? EEnum)?.getLiteral(text: "blue")?.value == 2)
        #expect(style.getEAttribute(name: "fill")?.eType.id == colour.id)

        let shapes = try #require(drawing.getEReference(name: "shapes"))
        let owner = try #require(shape.getEReference(name: "drawing"))
        #expect(shapes.eType.id == shape.id)
        #expect(shapes.containment)
        #expect(owner.eType.id == drawing.id)
        #expect(shapes.opposite == owner.id)
        #expect(owner.opposite == shapes.id)
        #expect(owner.container)
        #expect(drawing.getEReference(name: "selected")?.eType.id == shape.id)
        #expect(drawing.getEReference(name: "styles")?.eType.id == style.id)
    }

    @Test("references to the data types of Ecore stay external")
    func keepsEcoreTypesExternal() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composed = try #require(try flatten(fixture).packages.first)
        let name = try #require(composed.getEClass("Named")?.getEAttribute(name: "name"))
        #expect(name.eType.id == EcorePackage.dataType(.eString)?.id)
        #expect(composed.getEClass("Circle")?.getEAttribute(name: "radius")?.eType.id == EcorePackage.dataType(.eDouble)?.id)
        let text = XMISerializer().serialize(composed)
        #expect(text.contains("eType=\"ecore:EDataType \(EcoreURI.ecoreNamespace.rawValue)#//EString\""))
    }

    @Test("references to a metamodel that is not an input stay external and unchanged")
    func keepsOtherMetamodelsExternal() async throws {
        let fixture = try await CompositionFixtures(loading: ["shapes.ecore", "drawing.ecore"])
        defer { fixture.cleanUp() }
        let base = try #require(await fixture.resourceSet.getMetamodel(uri: CompositionFixtures.baseURI))
        let named = try #require(base.getEClass("Named"))
        let label = try #require(base.getEDataType("Label"))
        let composed = try #require(try flatten(fixture).packages.first)

        #expect(composed.eClassifiers.map { $0.name } == ["Colour", "Shape", "Circle", "Square", "Style", "Drawing"])
        #expect(composed.getEClass("Shape")?.eSuperTypes.map(\.id) == [named.id])
        #expect(composed.getEClass("Shape")?.getEAttribute(name: "label")?.eType.id == label.id)
        let output = fixture.directory.appendingPathComponent("composed.ecore")
        let text = XMISerializer().serialize(composed, relativeTo: output)
        #expect(text.contains("eSuperTypes=\"base.ecore#//Named\""))
        #expect(text.contains("eType=\"ecore:EDataType base.ecore#//Label\""))
        #expect(text.contains("eOpposite=\"#//Drawing/shapes\""))
    }

    @Test("annotations and documentation survive")
    func keepsAnnotations() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composed = try #require(try flatten(fixture).packages.first)
        let key = AnnotationSource.GenModelKey.documentation
        #expect(composed.getEAnnotationDetail(source: AnnotationSource.genModel, key: key) == "Shared vocabulary.")
        let named = try #require(composed.getEClass("Named"))
        #expect(named.getEAnnotationDetail(source: AnnotationSource.genModel, key: key) == "Anything that has a name.")
    }

    @Test("every property of the copied elements is preserved and every kind of reference rewritten")
    func preservesProperties() throws {
        let sources = CompositionModels.crossReferencing()
        let options = MetamodelCompositionOptions(mode: .flatten, name: "all", nsURI: "http://example.org/all", nsPrefix: "all")
        let composed = try #require(try MetamodelComposer.compose(sources, options: options).packages.first)
        let entry = try #require(composed.getEClass("Entry"))
        let box = try #require(composed.getEClass("Box"))
        let failure = try #require(composed.getEClass("Failure"))
        let stamp = try #require(composed.getEDataType("Stamp"))
        let level = try #require(composed.getEEnum("Level"))
        let holder = try #require(composed.getEClass("Holder"))

        #expect(holder.isAbstract)
        #expect(!holder.isInterface)
        #expect(box.isInterface)
        #expect(box.instanceClassName == "example.Box")
        #expect(box.eTypeParameters.map(\.name) == ["T"])
        #expect(!stamp.serialisable)
        #expect(stamp.instanceClassName == "java.util.Date")
        #expect(level.literals.map(\.name) == ["LOW", "HIGH"])
        #expect(level.literals.map(\.value) == [3, 7])
        #expect(level.literals.map(\.literal) == (sources[0].getEEnum("Level")?.literals.map(\.literal) ?? []))
        #expect(level.getLiteral(text: "high")?.name == "HIGH")

        #expect(holder.eSuperTypes.map(\.id) == [box.id])
        #expect(holder.eGenericSuperTypes.first?.eClassifier?.id == box.id)
        #expect(holder.eGenericSuperTypes.first?.eTypeArguments.first?.eClassifier?.id == entry.id)
        #expect(holder.eStructuralFeatures.map { $0.name } == ["entries", "level", "stamp", "boxed"])

        let entries = try #require(holder.getEReference(name: "entries"))
        let owner = try #require(entry.getEReference(name: "owner"))
        let code = try #require(entry.getEAttribute(name: "code"))
        #expect(entries.eType.id == entry.id)
        #expect(owner.eType.id == holder.id)
        #expect(entries.opposite == owner.id)
        #expect(owner.opposite == entries.id)
        #expect(entries.eKeys == [code.id])
        #expect(code.isID)
        #expect(entries.lowerBound == 1)
        #expect(entries.upperBound == -1)
        #expect(!entries.changeable)
        #expect(entries.volatile)
        #expect(entries.transient)
        #expect(entries.containment)
        #expect(!entries.resolveProxies)
        #expect(!entries.ordered)
        #expect(!entries.unique)
        #expect(entries.unsettable)
        #expect(entries.derived)

        let levelAttribute = try #require(holder.getEAttribute(name: "level"))
        #expect(levelAttribute.eType.id == level.id)
        #expect(levelAttribute.defaultValueLiteral == "high")
        #expect(levelAttribute.lowerBound == 1)
        #expect(levelAttribute.upperBound == 4)
        #expect(!levelAttribute.changeable)
        #expect(levelAttribute.volatile)
        #expect(levelAttribute.transient)
        #expect(!levelAttribute.ordered)
        #expect(!levelAttribute.unique)
        #expect(levelAttribute.unsettable)
        #expect(levelAttribute.derived)
        let documentation = try #require(levelAttribute.eAnnotations.first)
        #expect(documentation.details[AnnotationSource.GenModelKey.documentation] == "Holds entries.")
        #expect(documentation.references == [.local(entry.id)])
        #expect(holder.getEAttribute(name: "stamp")?.eType.id == stamp.id)

        let boxed = try #require(holder.getEReference(name: "boxed"))
        #expect(boxed.eType.id == box.id)
        #expect(boxed.eGenericType?.eClassifier?.id == box.id)
        #expect(boxed.eGenericType?.eTypeArguments.first?.eClassifier?.id == entry.id)

        let find = try #require(holder.getOperation(name: "find"))
        #expect(find.eType?.id == entry.id)
        #expect(find.lowerBound == 1)
        #expect(find.upperBound == 2)
        #expect(!find.ordered)
        #expect(!find.unique)
        #expect(find.eExceptions.map { $0.id } == [failure.id])
        #expect(find.eTypeParameters.first?.eBounds.first?.eClassifier?.id == entry.id)
        let parameter = try #require(find.eParameters.first)
        #expect(parameter.name == "stamp")
        #expect(parameter.eType?.id == stamp.id)
        #expect(parameter.lowerBound == 1)
        #expect(parameter.upperBound == 3)
        #expect(!parameter.ordered)
        #expect(!parameter.unique)
    }

    @Test("the same inputs compose to identical bytes, equal to the expected documents")
    func isDeterministic() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let serialiser = XMISerializer()
        for mode in MetamodelCompositionMode.allCases {
            var options = CompositionFixtures.options(mode)
            options.addsOriginAnnotations = true
            let first = try MetamodelComposer.compose(fixture.packages, options: options)
            let second = try MetamodelComposer.compose(fixture.packages, options: options)
            let text = serialiser.serialize(first.packages)
            #expect(Data(text.utf8) == Data(serialiser.serialize(second.packages).utf8))
            #expect(try first.trace.encoded() == second.trace.encoded())
            let expected = try CompositionFixtures.expectedDocument(for: mode)
            #expect(text == expected.metamodel, "\(mode)")
            #expect(String(decoding: try first.trace.encoded(), as: UTF8.self) == expected.trace, "\(mode)")
        }
    }
}

/// Tests for name clashes, the rename map and the origin annotations.
@Suite("Metamodel composition - clashes, renames and origins")
struct MetamodelCompositionRenameTests {
    /// The options that flatten the clashing packages.
    private var options: MetamodelCompositionOptions {
        MetamodelCompositionOptions(mode: .flatten, name: "merged", nsURI: "http://example.org/merged", nsPrefix: "merged")
    }

    /// The key of a classifier of the package `left`.
    private func left(_ name: String) -> MetamodelElementKey {
        MetamodelElementKey(packageURI: CompositionModels.leftURI, name: name)
    }

    /// The key of a classifier of the package `right`.
    private func right(_ name: String) -> MetamodelElementKey {
        MetamodelElementKey(packageURI: CompositionModels.rightURI, name: name)
    }

    @Test("a clash error lists every clash with both origins")
    func listsEveryClash() throws {
        let expected = [
            CompositionClash(kind: .classifier, name: "Item", container: "http://example.org/merged", origins: [left("Item"), right("Item")]),
            CompositionClash(kind: .classifier, name: "Node", container: "http://example.org/merged", origins: [left("Node"), right("Node")]),
        ]
        #expect(throws: MetamodelCompositionError.nameClashes(expected)) {
            try MetamodelComposer.compose(CompositionModels.clashing(), options: options)
        }
        let message = MetamodelCompositionError.nameClashes(expected).description
        for fragment in ["Item", "Node", CompositionModels.leftURI, CompositionModels.rightURI] {
            #expect(message.contains(fragment))
        }
    }

    @Test("the rename map resolves a clash and renamed classifiers stay referenced")
    func renameResolvesClash() throws {
        var options = options
        options.renames.classifiers = [
            .init(package: CompositionModels.rightURI, name: "Item", newName: "RightItem"),
            .init(package: CompositionModels.rightURI, name: "Node", newName: "RightNode"),
        ]
        let composition = try MetamodelComposer.compose(CompositionModels.clashing(), options: options)
        let composed = try #require(composition.packages.first)
        #expect(composed.eClassifiers.map { $0.name } == ["Item", "Node", "RightItem", "RightNode", "Other"])
        let renamed = try #require(composed.getEClass("RightItem"))
        let reference = try #require(composed.getEClass("Other")?.getEReference(name: "item"))
        #expect(reference.eType.id == renamed.id)
        #expect(reference.eType.name == "RightItem")
        #expect(XMISerializer().serialize(composed).contains("eType=\"#//RightItem\""))
        let key = MetamodelElementKey(packageURI: "http://example.org/merged", name: "RightItem")
        #expect(composition.trace.composed(for: right("Item")) == key)
        #expect(composition.trace.source(for: key) == right("Item"))
    }

    @Test("a rename that creates a clash is an error")
    func renameCreatesClash() throws {
        var options = options
        options.renames.classifiers = [
            .init(package: CompositionModels.rightURI, name: "Item", newName: "Node"),
            .init(package: CompositionModels.rightURI, name: "Node", newName: "RightNode"),
        ]
        let clash = CompositionClash(
            kind: .classifier, name: "Node", container: "http://example.org/merged", origins: [left("Node"), right("Item")])
        #expect(throws: MetamodelCompositionError.nameClashes([clash])) {
            try MetamodelComposer.compose(CompositionModels.clashing(), options: options)
        }
    }

    @Test("renames that name no classifier, or one twice, are errors")
    func rejectsUnusableRenames() throws {
        var unknown = options
        unknown.renames.classifiers = [
            .init(package: CompositionModels.rightURI, name: "Item", newName: "RightItem"),
            .init(package: CompositionModels.rightURI, name: "Node", newName: "RightNode"),
            .init(package: CompositionModels.rightURI, name: "Missing", newName: "Found"),
        ]
        #expect(throws: MetamodelCompositionError.unknownRenameSources([right("Missing")])) {
            try MetamodelComposer.compose(CompositionModels.clashing(), options: unknown)
        }
        var twice = options
        twice.renames.classifiers = [
            .init(package: CompositionModels.rightURI, name: "Item", newName: "RightItem"),
            .init(package: CompositionModels.rightURI, name: "Item", newName: "OtherItem"),
        ]
        #expect(throws: MetamodelCompositionError.duplicateRenames([right("Item")])) {
            try MetamodelComposer.compose(CompositionModels.clashing(), options: twice)
        }
        var packages = options
        packages.renames.packages = [.init(package: CompositionModels.rightURI, name: "east")]
        #expect(throws: MetamodelCompositionError.packageRenamesWhenFlattening([CompositionModels.rightURI])) {
            try MetamodelComposer.compose(CompositionModels.clashing(), options: packages)
        }
    }

    @Test("composing nothing, or without the name or namespace of the composed package, is an error")
    func rejectsIncompleteRequests() throws {
        #expect(throws: MetamodelCompositionError.noPackages) {
            try MetamodelComposer.compose([], options: options)
        }
        #expect(throws: MetamodelCompositionError.missingPackageName(.nest)) {
            try MetamodelComposer.compose(CompositionModels.clashing(), options: MetamodelCompositionOptions(mode: .nest))
        }
        #expect(throws: MetamodelCompositionError.missingNamespaceURI(.flatten)) {
            try MetamodelComposer.compose(
                CompositionModels.clashing(), options: MetamodelCompositionOptions(mode: .flatten, name: "merged"))
        }
    }

    @Test("classifiers that cannot be told apart by namespace and name are an error")
    func rejectsAmbiguousSources() throws {
        let packages = CompositionModels.clashing()
        #expect(throws: MetamodelCompositionError.ambiguousSources([left("Item"), left("Node")])) {
            try MetamodelComposer.compose([packages[0], packages[0]], options: options)
        }
    }

    @Test("origin annotations appear only when requested")
    func originAnnotations() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        var options = CompositionFixtures.options(.flatten)
        let plain = try #require(try MetamodelComposer.compose(fixture.packages, options: options).packages.first)
        #expect(plain.eClassifiers.allSatisfy {
            ($0 as? any EModelElement)?.getEAnnotation(source: CompositionOriginAnnotation.source) == nil
        })
        #expect(!XMISerializer().serialize(plain).contains(CompositionOriginAnnotation.source))

        options.addsOriginAnnotations = true
        options.renames.classifiers = [.init(package: CompositionFixtures.stylesURI, name: "Style", newName: "Look")]
        let annotated = try #require(try MetamodelComposer.compose(fixture.packages, options: options).packages.first)
        for classifier in annotated.eClassifiers {
            let element = try #require(classifier as? any EModelElement)
            #expect(element.getEAnnotation(source: CompositionOriginAnnotation.source) != nil, "\(classifier.name)")
        }
        let look = try #require(annotated.getEClass("Look"))
        let source = CompositionOriginAnnotation.source
        #expect(look.getEAnnotationDetail(source: source, key: CompositionOriginAnnotation.Key.packageURI) == CompositionFixtures.stylesURI)
        #expect(look.getEAnnotationDetail(source: source, key: CompositionOriginAnnotation.Key.name) == "Style")
        let named = try #require(annotated.getEClass("Named"))
        #expect(named.eAnnotations.map(\.source) == [AnnotationSource.genModel, source])
        #expect(named.getEAnnotationDetail(source: source, key: CompositionOriginAnnotation.Key.packageURI) == CompositionFixtures.baseURI)
        #expect(CompositionOriginAnnotation.origin(of: look) == MetamodelElementKey(packageURI: CompositionFixtures.stylesURI, name: "Style"))
        #expect(CompositionOriginAnnotation.origin(of: try #require(plain.getEClass("Style"))) == nil)
    }
}

/// Tests for composing a family into nested packages and into several roots of one document.
@Suite("Metamodel composition - nest and multi-root")
struct MetamodelNestingTests {
    /// The retained references of a package that no document resolved.
    ///
    /// - Parameter package: A loaded package.
    /// - Returns: The number of references that the package kept as proxies.
    private func retainedReferences(of package: EPackage) -> Int {
        guard let origin = package.origin else { return 0 }
        return origin.unresolvedTypes.count + origin.externalOpposites.count
            + origin.unresolvedReferences.values.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } }
    }

    /// Checks that the references between the packages of a reloaded family are resolved.
    ///
    /// - Parameter packages: The reloaded packages `base`, `shapes` and `drawing`.
    /// - Throws: An expectation failure if a classifier is missing.
    private func expectResolved(_ packages: [EPackage]) throws {
        let named = try CompositionFixtures.eClass("Named", in: packages)
        let shape = try CompositionFixtures.eClass("Shape", in: packages)
        let drawing = try CompositionFixtures.eClass("Drawing", in: packages)
        let style = try CompositionFixtures.eClass("Style", in: packages)
        #expect(shape.eSuperTypes.map(\.id) == [named.id])
        #expect(drawing.eSuperTypes.map(\.id) == [named.id])
        #expect(style.eSuperTypes.map(\.id) == [named.id])
        let shapes = try #require(drawing.getEReference(name: "shapes"))
        let owner = try #require(shape.getEReference(name: "drawing"))
        #expect(shapes.eType.id == shape.id)
        #expect(owner.eType.id == drawing.id)
        #expect(shapes.opposite == owner.id)
        #expect(owner.opposite == shapes.id)
        #expect(drawing.getEReference(name: "styles")?.eType.id == style.id)
        #expect(drawing.getEAttribute(name: "background")?.eType is EEnum)
        #expect(shape.getEAttribute(name: "label")?.eType.name == "Label")
        #expect(shape.getEAttribute(name: "label")?.eType.id != EcorePackage.dataType(.eString)?.id)
    }

    @Test("nested packages keep their names and namespaces and reload with all references resolved")
    func nestReloads() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composition = try MetamodelComposer.compose(fixture.packages, options: CompositionFixtures.options(.nest))
        #expect(composition.packages.count == 1)
        let root = try #require(composition.packages.first)
        #expect(root.name == CompositionFixtures.composedName)
        #expect(root.nsURI == CompositionFixtures.composedURI)
        #expect(root.eClassifiers.isEmpty)
        #expect(root.eSubpackages.map(\.name) == ["base", "shapes", "drawing"])
        #expect(root.eSubpackages.map(\.nsURI) == [
            CompositionFixtures.baseURI, CompositionFixtures.shapesURI, CompositionFixtures.drawingURI,
        ])
        #expect(root.eSubpackages.map(\.nsPrefix) == ["base", "shapes", "drawing"])
        #expect(root.getSubpackage("shapes")?.getSubpackage("styles")?.nsURI == CompositionFixtures.stylesURI)
        try expectResolved(composition.packages)

        let url = fixture.directory.appendingPathComponent("nested.ecore")
        try XMISerializer().serialize(root, to: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.contains(".ecore#"))
        let reloaded = try await EPackage.rootPackages(url: url)
        #expect(reloaded.count == 1)
        #expect(reloaded.first?.eSubpackages.map(\.name) == ["base", "shapes", "drawing"])
        #expect(retainedReferences(of: try #require(reloaded.first)) == 0)
        try expectResolved(reloaded)
        #expect(XMISerializer().serialize(try #require(reloaded.first)) == XMISerializer().serialize(root))
    }

    @Test("several roots share one document and reload with all references resolved")
    func multiRootReloads() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composition = try MetamodelComposer.compose(fixture.packages, options: MetamodelCompositionOptions(mode: .multiRoot))
        #expect(composition.packages.map(\.name) == ["base", "shapes", "drawing"])
        #expect(composition.packages.map(\.nsURI) == [
            CompositionFixtures.baseURI, CompositionFixtures.shapesURI, CompositionFixtures.drawingURI,
        ])
        #expect(Set(composition.packages.map(\.id)).isDisjoint(with: fixture.packages.map(\.id)))
        try expectResolved(composition.packages)

        let url = fixture.directory.appendingPathComponent("roots.ecore")
        let text = XMISerializer().serialize(composition.packages, relativeTo: url)
        try CompositionFixtures.write(text, to: url)
        #expect(!text.contains(".ecore#"))
        #expect(text.contains("eSuperTypes=\"#/0/Named\""))
        let reloaded = try await EPackage.rootPackages(url: url)
        #expect(reloaded.map(\.name) == ["base", "shapes", "drawing"])
        #expect(reloaded.allSatisfy { retainedReferences(of: $0) == 0 })
        try expectResolved(reloaded)
        #expect(XMISerializer().serialize(reloaded, relativeTo: url) == text)
    }

    @Test("packages and classifiers are renamed in nested and multi-root compositions")
    func renamesPackages() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        for mode in [MetamodelCompositionMode.nest, .multiRoot] {
            var options = CompositionFixtures.options(mode)
            options.renames.packages = [
                .init(package: CompositionFixtures.shapesURI, name: "geometry", nsURI: "http://example.org/geometry", nsPrefix: "geo"),
                .init(package: CompositionFixtures.stylesURI, name: "looks"),
            ]
            options.renames.classifiers = [.init(package: CompositionFixtures.shapesURI, name: "Circle", newName: "Disc")]
            let composition = try MetamodelComposer.compose(fixture.packages, options: options)
            let packages = mode == .nest ? try #require(composition.packages.first).eSubpackages : composition.packages
            #expect(packages.map(\.name) == ["base", "geometry", "drawing"])
            let geometry = try #require(packages.first { $0.name == "geometry" })
            #expect(geometry.nsURI == "http://example.org/geometry")
            #expect(geometry.nsPrefix == "geo")
            #expect(geometry.getEClass("Disc") != nil)
            #expect(geometry.getEClass("Circle") == nil)
            #expect(geometry.eSubpackages.map(\.name) == ["looks"])
            #expect(geometry.eSubpackages.map(\.nsURI) == [CompositionFixtures.stylesURI])
            #expect(geometry.eSubpackages.map(\.nsPrefix) == ["styles"])
            let source = MetamodelElementKey(packageURI: CompositionFixtures.shapesURI, name: "Circle")
            let composed = MetamodelElementKey(packageURI: "http://example.org/geometry", name: "Disc")
            #expect(composition.trace.composed(for: source) == composed)
            #expect(composition.trace.source(for: composed) == source)
            let style = MetamodelElementKey(packageURI: CompositionFixtures.stylesURI, name: "Style")
            #expect(composition.trace.composed(for: style) == style)
        }
    }

    @Test("two nested packages of one name are a clash that a package rename resolves")
    func nestedPackageClash() throws {
        let first = EPackage(name: "parts", nsURI: "http://example.org/parts/1", nsPrefix: "p1", eClassifiers: [EClass(name: "Bolt")])
        let second = EPackage(name: "parts", nsURI: "http://example.org/parts/2", nsPrefix: "p2", eClassifiers: [EClass(name: "Nut")])
        var options = MetamodelCompositionOptions(mode: .nest, name: "kit", nsURI: "http://example.org/kit", nsPrefix: "kit")
        let clash = CompositionClash(
            kind: .package, name: "parts", container: "http://example.org/kit",
            origins: [
                MetamodelElementKey(packageURI: "http://example.org/parts/1", name: "parts"),
                MetamodelElementKey(packageURI: "http://example.org/parts/2", name: "parts"),
            ])
        #expect(throws: MetamodelCompositionError.nameClashes([clash])) {
            try MetamodelComposer.compose([first, second], options: options)
        }
        options.renames.packages = [.init(package: "http://example.org/parts/2", name: "spares")]
        let composed = try #require(try MetamodelComposer.compose([first, second], options: options).packages.first)
        #expect(composed.eSubpackages.map(\.name) == ["parts", "spares"])
        #expect(composed.eSubpackages.map(\.nsURI) == ["http://example.org/parts/1", "http://example.org/parts/2"])
        options.renames.packages = [.init(package: "http://example.org/parts/3", name: "spares")]
        #expect(throws: MetamodelCompositionError.unknownPackageRenames(["http://example.org/parts/3"])) {
            try MetamodelComposer.compose([first, second], options: options)
        }
    }
}

/// Tests for the trace from source classifiers to composed classifiers.
@Suite("Metamodel composition - trace")
struct CompositionTraceTests {
    @Test("the trace maps every source classifier to its composed classifier and back")
    func mapsBothDirections() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let trace = try MetamodelComposer.compose(fixture.packages, options: CompositionFixtures.options(.flatten)).trace
        #expect(trace.mode == .flatten)
        #expect(trace.entries.count == CompositionFixtures.flattenedNames.count)
        let sources: [(String, String)] = [
            (CompositionFixtures.baseURI, "Named"), (CompositionFixtures.baseURI, "Label"),
            (CompositionFixtures.shapesURI, "Colour"), (CompositionFixtures.shapesURI, "Shape"),
            (CompositionFixtures.shapesURI, "Circle"), (CompositionFixtures.shapesURI, "Square"),
            (CompositionFixtures.stylesURI, "Style"), (CompositionFixtures.drawingURI, "Drawing"),
        ]
        for (uri, name) in sources {
            let source = MetamodelElementKey(packageURI: uri, name: name)
            let composed = MetamodelElementKey(packageURI: CompositionFixtures.composedURI, name: name)
            #expect(trace.composed(for: source) == composed)
            #expect(trace.source(for: composed) == source)
        }
        #expect(trace.composed(for: MetamodelElementKey(packageURI: CompositionFixtures.baseURI, name: "Missing")) == nil)
        #expect(trace.source(for: MetamodelElementKey(packageURI: CompositionFixtures.baseURI, name: "Named")) == nil)
    }

    @Test("the trace survives a round trip through its stable JSON form")
    func jsonRoundTrip() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let trace = try MetamodelComposer.compose(fixture.packages, options: CompositionFixtures.options(.flatten)).trace
        let data = try trace.encoded()
        let decoded = try CompositionTrace(jsonData: data)
        #expect(decoded == trace)
        #expect(try decoded.encoded() == data)
        let text = try #require(String(data: data, encoding: .utf8))
        let composed = try #require(text.range(of: "\"composed\""))
        let source = try #require(text.range(of: "\"source\""))
        #expect(composed.lowerBound < source.lowerBound)
        #expect(text.hasSuffix("\n"))
        let named = try #require(text.range(of: "\"Named\""))
        let drawing = try #require(text.range(of: "\"Drawing\""))
        #expect(named.lowerBound < drawing.lowerBound)

        let shuffled = CompositionTrace(mode: trace.mode, entries: trace.entries.reversed())
        #expect(shuffled == trace)
        #expect(try shuffled.encoded() == data)
    }

    @Test("a rename map survives a round trip through JSON and tolerates missing lists")
    func renameMapJSON() throws {
        let renames = CompositionRenames(
            classifiers: [.init(package: "http://example.org/a", name: "A", newName: "B")],
            packages: [.init(package: "http://example.org/a", name: "b", nsURI: "http://example.org/b", nsPrefix: nil)])
        let data = try JSONEncoder().encode(renames)
        #expect(try JSONDecoder().decode(CompositionRenames.self, from: data) == renames)
        let partial = Data(#"{"classifiers":[{"package":"http://example.org/a","name":"A","newName":"B"}]}"#.utf8)
        let decoded = try JSONDecoder().decode(CompositionRenames.self, from: partial)
        #expect(decoded.classifiers == renames.classifiers)
        #expect(decoded.packages.isEmpty)
        #expect(!decoded.isEmpty)
        #expect(CompositionRenames().isEmpty)
    }
}

/// Tests for the conveniences of the composition interface.
@Suite("Metamodel composition - conveniences")
struct MetamodelCompositionConvenienceTests {
    @Test("the namespace prefix of the composed package defaults to its name")
    func prefixDefaultsToName() {
        let options = MetamodelCompositionOptions(mode: .flatten, name: "picture", nsURI: CompositionFixtures.composedURI)
        #expect(options.nsPrefix == "picture")
        #expect(MetamodelCompositionOptions(mode: .nest, name: "family", nsPrefix: "fam").nsPrefix == "fam")
    }

    @Test("a flattened or nested composition gives its one package directly", arguments: MetamodelCompositionMode.allCases)
    func singlePackageAccessor(mode: MetamodelCompositionMode) async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let composition = try MetamodelComposer.compose(fixture.packages, options: CompositionFixtures.options(mode))
        if mode == .multiRoot {
            #expect(composition.package == nil)
        } else {
            #expect(composition.package?.id == composition.packages.first?.id)
            #expect(composition.package?.name == CompositionFixtures.composedName)
        }
    }

    @Test("a trace that maps one namespace to another needs no composition mode")
    func namespaceMappingTrace() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let base = try #require(fixture.packages.first)
        let renamed = "http://example.org/base/2"
        let trace = CompositionTrace(mappingNamespace: CompositionFixtures.baseURI, to: renamed, in: [base])

        #expect(trace.mode == nil)
        #expect(trace.entries.map(\.source.name) == ["Label", "Named"])
        #expect(
            trace.composed(for: MetamodelElementKey(packageURI: CompositionFixtures.baseURI, name: "Named"))
                == MetamodelElementKey(packageURI: renamed, name: "Named"))
        let data = try trace.encoded()
        #expect(!(String(data: data, encoding: .utf8) ?? "").contains("\"mode\""))
        #expect(try CompositionTrace(jsonData: data) == trace)
        #expect(CompositionTrace(entries: trace.entries) == trace)
    }
}
