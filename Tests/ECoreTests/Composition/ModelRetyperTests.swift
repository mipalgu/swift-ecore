//
// ModelRetyperTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Tests for converting models between the modular and the composed form of a metamodel family.
@Suite("Model retyping")
struct ModelRetyperTests {
    /// A model of the modular family together with a composition of the family.
    private struct Scenario {
        /// The loaded family.
        let fixture: CompositionFixtures

        /// The model, whose objects conform to the modular packages.
        let model: Resource

        /// The composition of the family.
        let composition: MetamodelComposition

        /// Retypes the model to the composed metamodel.
        ///
        /// - Returns: The retyped resource, in a resource set of its own.
        /// - Throws: The error of the retyper.
        func composed() async throws -> Resource {
            try await ModelRetyper.retype(
                model, using: composition.trace, direction: .toComposed, from: fixture.packages,
                to: composition.packages, in: await fixture.offlineResourceSet())
        }

        /// Retypes a composed model back to the modular metamodels.
        ///
        /// - Parameter resource: A resource whose objects conform to the composed metamodel.
        /// - Returns: The retyped resource, in a resource set of its own.
        /// - Throws: The error of the retyper.
        func modular(_ resource: Resource) async throws -> Resource {
            try await ModelRetyper.retype(
                resource, using: composition.trace, direction: .toModular, from: composition.packages,
                to: fixture.packages, in: await fixture.offlineResourceSet())
        }
    }

    /// Loads the family and its model and composes the family.
    ///
    /// - Parameters:
    ///   - mode: The composition mode.
    ///   - renames: The rename map of the composition (default: empty).
    /// - Returns: The scenario.
    /// - Throws: The error of the loader or of the composer.
    private func scenario(
        _ mode: MetamodelCompositionMode, renames: CompositionRenames = CompositionRenames()
    ) async throws -> Scenario {
        let fixture = try await CompositionFixtures()
        var options = CompositionFixtures.options(mode)
        options.renames = renames
        let composition = try MetamodelComposer.compose(fixture.packages, options: options)
        return Scenario(fixture: fixture, model: try await fixture.loadModel(), composition: composition)
    }

    /// The objects of a resource, as dynamic objects in resource order.
    ///
    /// - Parameter resource: The resource.
    /// - Returns: The objects.
    private func objects(of resource: Resource) async -> [DynamicEObject] {
        await resource.getAllObjects().compactMap { $0 as? DynamicEObject }
    }

    /// The object whose `name` is a value.
    ///
    /// - Parameters:
    ///   - name: The name of the object.
    ///   - resource: The resource to search.
    /// - Returns: The object.
    /// - Throws: An expectation failure if no object has that name.
    private func object(named name: String, in resource: Resource) async throws -> DynamicEObject {
        try #require(await objects(of: resource).first { ($0.eGet("name") as? String) == name }, "no object \(name)")
    }

    @Test("retyping to the composed metamodel keeps containment, references, order, values and identifiers")
    func retypesToComposed() async throws {
        let scenario = try await scenario(.flatten)
        defer { scenario.fixture.cleanUp() }
        let retyped = try await scenario.composed()
        let composed = try #require(scenario.composition.packages.first)

        let original = await objects(of: scenario.model)
        let converted = await objects(of: retyped)
        #expect(converted.map(\.id) == original.map(\.id))
        #expect(converted.map(\.eClass.name) == original.map(\.eClass.name))
        for object in converted {
            #expect(object.eClass.id == composed.getEClass(object.eClass.name)?.id, "\(object.eClass.name)")
        }
        #expect(await retyped.getRootObjects().map { $0.id } == scenario.model.getRootObjects().map { $0.id })

        let sketch = try await object(named: "sketch", in: retyped)
        let sun = try await object(named: "sun", in: retyped)
        let box = try await object(named: "box", in: retyped)
        let plain = try await object(named: "plain", in: retyped)
        #expect(sketch.eClass.name == "Drawing")
        #expect(await retyped.eContents(of: sketch).map { $0.id } == [sun.id, box.id, plain.id])
        #expect(await retyped.eContainer(of: sun)?.id == sketch.id)
        #expect(await retyped.eGet(objectId: sketch.id, feature: "selected") as? EUUID == box.id)
        #expect(sketch.eGet("background") as? String == "RED")
        #expect(sun.eGet("colour") as? String == "RED")
        #expect(sun.eGet("radius") as? Double == 2.5)
        #expect(box.eGet("colour") as? String == "BLUE")
        #expect(box.eGet("label") as? String == "crate")
        #expect(plain.eGet("fill") as? String == "GREEN")
        #expect(await retyped.identifier(of: box.id) == "box")
        #expect(await retyped.object(identifiedBy: "sun") == sun.id)

        let text = try await XMISerializer().serialize(retyped)
        #expect(text.contains("<picture:Drawing"))
        #expect(text.contains("xmlns:picture=\"\(CompositionFixtures.composedURI)\""))
        #expect(text.contains("xsi:type=\"picture:Circle\""))
        #expect(!text.contains(CompositionFixtures.shapesURI))
        #expect(text.contains("colour=\"blue\""))
    }

    @Test("retyping to the composed metamodel and back gives a model equal to the original")
    func roundTrip() async throws {
        for mode in MetamodelCompositionMode.allCases {
            let scenario = try await scenario(mode)
            defer { scenario.fixture.cleanUp() }
            let composed = try await scenario.composed()
            let restored = try await scenario.modular(composed)
            let serialiser = XMISerializer()
            let original = try await serialiser.serialize(scenario.model)
            #expect(try await serialiser.serialize(restored) == original, "\(mode)")
            for (object, source) in zip(await objects(of: restored), await objects(of: scenario.model)) {
                #expect(object.eClass.id == source.eClass.id)
                #expect(object.getFeatureNames() == source.getFeatureNames())
            }
            let json = JSONSerializer()
            #expect(try await json.serialize(restored) == json.serialize(scenario.model), "\(mode)")
        }
    }

    @Test("a composed model read back from its file retypes to a model equal to the original")
    func roundTripThroughFiles() async throws {
        let scenario = try await scenario(.flatten)
        defer { scenario.fixture.cleanUp() }
        let composed = try await scenario.composed()
        let url = scenario.fixture.directory.appendingPathComponent("sketch-picture.xmi")
        _ = try await ModelIO.save(composed, to: url)
        let composedSet = await scenario.fixture.offlineResourceSet()
        for package in scenario.composition.packages { await composedSet.registerMetamodel(package) }
        let reloaded = try await ModelIO.load(url: url, resourceSet: composedSet).resource
        let restored = try await scenario.modular(reloaded)
        let serialiser = XMISerializer()
        let text = try await serialiser.serialize(restored)
        #expect(text == (try await serialiser.serialize(scenario.model)))
        #expect(!text.contains("<drawing href"))
        let sun = try await object(named: "sun", in: restored)
        #expect(await restored.eContainer(of: sun)?.id == (try await object(named: "sketch", in: restored)).id)
    }

    @Test("renamed classifiers are retyped by the trace in both directions")
    func followsRenames() async throws {
        let renames = CompositionRenames(classifiers: [
            .init(package: CompositionFixtures.shapesURI, name: "Circle", newName: "Disc"),
            .init(package: CompositionFixtures.shapesURI, name: "Colour", newName: "Tint"),
        ])
        let scenario = try await scenario(.flatten, renames: renames)
        defer { scenario.fixture.cleanUp() }
        let composed = try await scenario.composed()
        let sun = try await object(named: "sun", in: composed)
        #expect(sun.eClass.name == "Disc")
        #expect(sun.eGet("colour") as? String == "RED")
        #expect((sun.eClass.getEAttribute(name: "colour")?.eType as? EEnum)?.name == "Tint")
        #expect(try await XMISerializer().serialize(composed).contains("xsi:type=\"picture:Disc\""))
        let restored = try await scenario.modular(composed)
        #expect(try await object(named: "sun", in: restored).eClass.name == "Circle")
        let serialiser = XMISerializer()
        #expect(try await serialiser.serialize(restored) == serialiser.serialize(scenario.model))
    }

    @Test("an object whose class the trace does not cover is an error naming the object and the class")
    func rejectsUncoveredClass() async throws {
        let scenario = try await scenario(.flatten)
        defer { scenario.fixture.cleanUp() }
        let entries = scenario.composition.trace.entries.filter { $0.source.name != "Square" }
        let partial = CompositionTrace(mode: .flatten, entries: entries)
        let expected = ModelRetypingError.uncoveredClass(
            object: "//@shapes.1", className: "Square", packageURI: CompositionFixtures.shapesURI)
        await #expect(throws: expected) {
            try await ModelRetyper.retype(
                scenario.model, using: partial, direction: .toComposed, from: scenario.fixture.packages,
                to: scenario.composition.packages, in: await scenario.fixture.offlineResourceSet())
        }
        #expect(expected.description.contains("//@shapes.1"))
        #expect(expected.description.contains("Square"))
        #expect(expected.description.contains(CompositionFixtures.shapesURI))
    }

    @Test("a class or feature that the target metamodel lacks is an error")
    func rejectsIncompleteTargets() async throws {
        let scenario = try await scenario(.flatten)
        defer { scenario.fixture.cleanUp() }
        var composed = try #require(scenario.composition.packages.first)
        composed.eClassifiers.removeAll { $0.name == "Square" }
        let missingClass = ModelRetypingError.missingTargetClass(
            object: "//@shapes.1", className: "Square", packageURI: CompositionFixtures.composedURI)
        await #expect(throws: missingClass) {
            try await ModelRetyper.retype(
                scenario.model, using: scenario.composition.trace, direction: .toComposed,
                from: scenario.fixture.packages, to: [composed], in: await scenario.fixture.offlineResourceSet())
        }

        var incomplete = try #require(scenario.composition.packages.first)
        incomplete.eClassifiers = incomplete.eClassifiers.map { classifier in
            guard var circle = classifier as? EClass, circle.name == "Circle" else { return classifier }
            circle.eStructuralFeatures.removeAll { $0.name == "radius" }
            return circle
        }
        let missingFeature = ModelRetypingError.missingTargetFeature(object: "//@shapes.0", className: "Circle", feature: "radius")
        await #expect(throws: missingFeature) {
            try await ModelRetyper.retype(
                scenario.model, using: scenario.composition.trace, direction: .toComposed,
                from: scenario.fixture.packages, to: [incomplete], in: await scenario.fixture.offlineResourceSet())
        }
        #expect(missingFeature.description.contains("radius"))
    }

    @Test("a model cannot be retyped into its own resource set")
    func rejectsOwnResourceSet() async throws {
        let scenario = try await scenario(.flatten)
        defer { scenario.fixture.cleanUp() }
        await #expect(throws: ModelRetypingError.sameResourceSet(scenario.model.uri)) {
            try await ModelRetyper.retype(
                scenario.model, using: scenario.composition.trace, direction: .toComposed,
                from: scenario.fixture.packages, to: scenario.composition.packages, in: scenario.fixture.resourceSet)
        }
    }
}

/// Tests that composing and retyping stay within the file system.
@Suite("Composition and retyping offline")
struct CompositionOfflineTests {
    @Test("the offline guard refuses and records URIs outside the file system")
    func guardRefusesRemoteURIs() async throws {
        let recorder = RefusedURIs()
        let handler = OfflineURIHandler(recorder: recorder)
        let probe = "http://example.org/probe.ecore"
        #expect(handler.canHandle(probe))
        #expect(!handler.canHandle(FileManager.default.temporaryDirectory.appendingPathComponent("a.ecore").absoluteString))
        let set = await CompositionFixtures.offlineResourceSet(recordingIn: recorder)
        #expect(await !set.documentExists(uri: probe))
        #expect(await recorder.uris == [probe])
    }

    @Test("loading, composing, retyping and reloading read no URI outside the file system")
    func readsNoRemoteURI() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let model = try await fixture.loadModel()
        for mode in MetamodelCompositionMode.allCases {
            var options = CompositionFixtures.options(mode)
            options.addsOriginAnnotations = true
            let composition = try MetamodelComposer.compose(fixture.packages, options: options)
            let composed = try await ModelRetyper.retype(
                model, using: composition.trace, direction: .toComposed, from: fixture.packages,
                to: composition.packages, in: await fixture.offlineResourceSet())
            let url = fixture.directory.appendingPathComponent("offline-\(mode.rawValue).xmi")
            _ = try await ModelIO.save(composed, to: url)
            let composedSet = await fixture.offlineResourceSet()
            for package in composition.packages { await composedSet.registerMetamodel(package) }
            let reloaded = try await ModelIO.load(url: url, resourceSet: composedSet).resource
            _ = try await ModelRetyper.retype(
                reloaded, using: composition.trace, direction: .toModular, from: composition.packages,
                to: fixture.packages, in: await fixture.offlineResourceSet())
        }
        let partial = try await CompositionFixtures(loading: ["shapes.ecore", "drawing.ecore"])
        defer { partial.cleanUp() }
        _ = try MetamodelComposer.compose(partial.packages, options: CompositionFixtures.options(.flatten))
        #expect(await fixture.refusedURIs.uris.isEmpty)
        #expect(await partial.refusedURIs.uris.isEmpty)
    }

    @Test("a reference to an unregistered remote namespace is reported and never read")
    func remoteNamespaceIsNeverRead() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let url = fixture.directory.appendingPathComponent("extras.ecore")
        try CompositionFixtures.write(CompositionFixtures.extras, to: url)
        let resourceSet = ResourceSet()
        let packages = try await ModelIO.registerMetamodels(
            at: CompositionFixtures.documentNames.map { fixture.directory.appendingPathComponent($0) } + [url],
            in: resourceSet)
        let extras = try #require(await resourceSet.loadedResource(at: url.absoluteString))
        let codes = [EcoreLoadDiagnostic.unresolvedReference, EcoreLoadDiagnostic.remoteDocumentNotRead]
        let warnings = await extras.loadDiagnostics.filter { codes.contains($0.code) }
        let references = warnings.flatMap(\.related)
        #expect(references.count == 2, "\(warnings)")
        #expect(references.allSatisfy { $0.message.contains(CompositionFixtures.unregisteredURI + "#//Thing") })
        #expect(await !resourceSet.allowsRemoteLoading)
        #expect(await resourceSet.count() == 4)

        var options = CompositionFixtures.options(.flatten)
        options.addsOriginAnnotations = true
        let composition = try MetamodelComposer.compose(packages, options: options)
        let composed = try #require(composition.package)
        let sticker = try #require(composed.getEClass("Sticker"))
        #expect(sticker.eSuperTypes.map(\.name) == ["Named"])
        let text = XMISerializer().serialize(composition.packages)
        #expect(text.contains(CompositionFixtures.unregisteredURI + "#//Thing"), "\(text)")
        #expect(await resourceSet.count() == 4)
    }

    @Test("a retyped model does not take the location of the model it was retyped from")
    func retypedModelHasItsOwnURI() async throws {
        let fixture = try await CompositionFixtures()
        defer { fixture.cleanUp() }
        let model = try await fixture.loadModel()
        let composition = try MetamodelComposer.compose(fixture.packages, options: CompositionFixtures.options(.flatten))
        let retyped = try await ModelRetyper.retype(
            model, using: composition.trace, direction: .toComposed, from: fixture.packages,
            to: composition.packages, in: await fixture.offlineResourceSet())
        #expect(retyped.uri != model.uri)
        #expect(!DocumentLocation.isLocal(retyped.uri))
        #expect(retyped.uri.hasSuffix(CompositionFixtures.modelName))
        let explicit = fixture.directory.appendingPathComponent("explicit.xmi").absoluteString
        let named = try await ModelRetyper.retype(
            model, using: composition.trace, direction: .toComposed, from: fixture.packages,
            to: composition.packages, in: await fixture.offlineResourceSet(), uri: explicit)
        #expect(named.uri == URIReference.canonicalise(explicit))
    }
}
