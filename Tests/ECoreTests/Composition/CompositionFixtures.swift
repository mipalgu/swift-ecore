//
// CompositionFixtures.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// The toy metamodel family of the composition and retyping tests.
///
/// The family consists of three documents that refer to each other. `base` defines the
/// abstract class `Named` and the data type `Label`. `shapes` defines the enumeration
/// `Colour`, the abstract class `Shape` (which extends `Named` and refers back to `Drawing`),
/// the classes `Circle` and `Square`, and a nested package `styles` with the class `Style`.
/// `drawing` defines the class `Drawing`, which contains shapes and styles and is the
/// opposite of the reference from `Shape`. The documents `shapes` and `drawing` therefore
/// refer to each other in a cycle.
struct CompositionFixtures {
    /// The file names of the documents of the family, in composition order.
    static let documentNames = ["base.ecore", "shapes.ecore", "drawing.ecore"]

    /// The namespace URI of the `base` package.
    static let baseURI = "http://example.org/base"

    /// The namespace URI of the `shapes` package.
    static let shapesURI = "http://example.org/shapes"

    /// The namespace URI of the `styles` package nested in `shapes`.
    static let stylesURI = "http://example.org/shapes/styles"

    /// The namespace URI of the `drawing` package.
    static let drawingURI = "http://example.org/drawing"

    /// The name of the composed package.
    static let composedName = "picture"

    /// The namespace URI of the composed package.
    static let composedURI = "http://example.org/picture"

    /// The names of the classifiers of the flattened family, in order.
    static let flattenedNames = ["Named", "Label", "Colour", "Shape", "Circle", "Square", "Style", "Drawing"]

    /// The XML declaration and the opening of a package element, up to its own attributes.
    private static let packageOpening = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
        """

    /// The `base` document.
    static let base = packageOpening + """
         name="base" nsURI="http://example.org/base" nsPrefix="base">
          <eAnnotations source="http://www.eclipse.org/emf/2002/GenModel">
            <details key="documentation" value="Shared vocabulary."/>
          </eAnnotations>
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true">
            <eAnnotations source="http://www.eclipse.org/emf/2002/GenModel">
              <details key="documentation" value="Anything that has a name."/>
            </eAnnotations>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="name" lowerBound="1" eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"
                iD="true"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EDataType" name="Label" instanceClassName="java.lang.String"/>
        </ecore:EPackage>

        """

    /// The `shapes` document, which refers to `base` and to `drawing`.
    static let shapes = packageOpening + """
         name="shapes" nsURI="http://example.org/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EEnum" name="Colour">
            <eLiterals name="RED"/>
            <eLiterals name="GREEN" value="1"/>
            <eLiterals name="BLUE" value="2" literal="blue"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Shape" abstract="true" eSuperTypes="base.ecore#//Named">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="colour" eType="#//Colour" defaultValueLiteral="GREEN"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="label" eType="ecore:EDataType base.ecore#//Label"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="drawing" eType="ecore:EClass drawing.ecore#//Drawing"
                eOpposite="drawing.ecore#//Drawing/shapes"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Circle" eSuperTypes="#//Shape">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="radius" eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EDouble"
                defaultValueLiteral="1.0"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Square" eSuperTypes="#//Shape">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="side" eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EDouble"/>
          </eClassifiers>
          <eSubpackages name="styles" nsURI="http://example.org/shapes/styles" nsPrefix="styles">
            <eClassifiers xsi:type="ecore:EClass" name="Style" eSuperTypes="base.ecore#//Named">
              <eStructuralFeatures xsi:type="ecore:EAttribute" name="fill" eType="#//Colour" defaultValueLiteral="RED"/>
            </eClassifiers>
          </eSubpackages>
        </ecore:EPackage>

        """

    /// The `drawing` document, which refers to `base` and to `shapes`.
    static let drawing = packageOpening + """
         name="drawing" nsURI="http://example.org/drawing" nsPrefix="drawing">
          <eClassifiers xsi:type="ecore:EClass" name="Drawing" eSuperTypes="base.ecore#//Named">
            <eStructuralFeatures xsi:type="ecore:EReference" name="shapes" upperBound="-1" eType="ecore:EClass shapes.ecore#//Shape"
                containment="true" eOpposite="shapes.ecore#//Shape/drawing"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="selected" eType="ecore:EClass shapes.ecore#//Shape"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="background" eType="ecore:EEnum shapes.ecore#//Colour"
                defaultValueLiteral="blue"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="styles" upperBound="-1" eType="ecore:EClass shapes.ecore#//styles/Style"
                containment="true"/>
          </eClassifiers>
        </ecore:EPackage>

        """

    /// The hand-written single package that flattening the family must be equal to.
    static let flattened = packageOpening + """
         name="picture" nsURI="http://example.org/picture" nsPrefix="picture">
          <eAnnotations source="http://www.eclipse.org/emf/2002/GenModel">
            <details key="documentation" value="Shared vocabulary."/>
          </eAnnotations>
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true">
            <eAnnotations source="http://www.eclipse.org/emf/2002/GenModel">
              <details key="documentation" value="Anything that has a name."/>
            </eAnnotations>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="name" lowerBound="1" eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"
                iD="true"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EDataType" name="Label" instanceClassName="java.lang.String"/>
          <eClassifiers xsi:type="ecore:EEnum" name="Colour">
            <eLiterals name="RED"/>
            <eLiterals name="GREEN" value="1"/>
            <eLiterals name="BLUE" value="2" literal="blue"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Shape" abstract="true" eSuperTypes="#//Named">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="colour" eType="#//Colour" defaultValueLiteral="GREEN"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="label" eType="#//Label"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="drawing" eType="#//Drawing" eOpposite="#//Drawing/shapes"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Circle" eSuperTypes="#//Shape">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="radius" eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EDouble"
                defaultValueLiteral="1.0"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Square" eSuperTypes="#//Shape">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="side" eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EDouble"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Style" eSuperTypes="#//Named">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="fill" eType="#//Colour" defaultValueLiteral="RED"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Drawing" eSuperTypes="#//Named">
            <eStructuralFeatures xsi:type="ecore:EReference" name="shapes" upperBound="-1" eType="#//Shape" containment="true"
                eOpposite="#//Shape/drawing"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="selected" eType="#//Shape"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="background" eType="#//Colour" defaultValueLiteral="blue"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="styles" upperBound="-1" eType="#//Style" containment="true"/>
          </eClassifiers>
        </ecore:EPackage>

        """

    /// A model of the modular family: a drawing with two shapes and a style.
    static let model = """
        <?xml version="1.0" encoding="UTF-8"?>
        <drawing:Drawing xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:drawing="http://example.org/drawing" xmlns:shapes="http://example.org/shapes"
            xmlns:styles="http://example.org/shapes/styles" name="sketch" selected="box" background="RED">
          <shapes xsi:type="shapes:Circle" name="sun" colour="RED" radius="2.5"/>
          <shapes xsi:type="shapes:Square" name="box" colour="blue" label="crate" side="4.0"/>
          <styles xsi:type="styles:Style" name="plain" fill="GREEN"/>
        </drawing:Drawing>

        """

    /// The name of the model document.
    static let modelName = "sketch.xmi"

    /// The directory that holds the documents of this fixture.
    let directory: URL

    /// The resource set into which the documents of the family were loaded.
    let resourceSet: ResourceSet

    /// The root packages of the family, in the order of ``documentNames``.
    let packages: [EPackage]

    /// The URIs outside the file system that the resource sets of this fixture were asked for.
    let refusedURIs: RefusedURIs

    /// Creates a resource set that reads only from the file system.
    ///
    /// Every URI outside the file system that the set is asked to read, write or test is
    /// refused and recorded in ``refusedURIs``, so that no test reaches the network.
    ///
    /// - Returns: The resource set.
    func offlineResourceSet() async -> ResourceSet {
        await Self.offlineResourceSet(recordingIn: refusedURIs)
    }

    /// Creates a resource set that reads only from the file system.
    ///
    /// - Parameter recorder: Records the URIs outside the file system that the set refuses.
    /// - Returns: The resource set.
    static func offlineResourceSet(recordingIn recorder: RefusedURIs) async -> ResourceSet {
        let set = ResourceSet()
        await set.setURIHandlers([OfflineURIHandler(recorder: recorder)])
        return set
    }

    /// Writes the documents to a new temporary directory and loads them into one resource set.
    ///
    /// - Parameter names: The documents to load, in order (default: all of them).
    /// - Throws: The error of the file system or of the loader.
    init(loading names: [String] = CompositionFixtures.documentNames) async throws {
        let location = try Self.temporaryDirectory()
        for (name, text) in [("base.ecore", Self.base), ("shapes.ecore", Self.shapes), ("drawing.ecore", Self.drawing)] {
            try Self.write(text, to: location.appendingPathComponent(name))
        }
        let recorder = RefusedURIs()
        let set = await Self.offlineResourceSet(recordingIn: recorder)
        refusedURIs = recorder
        directory = location
        resourceSet = set
        packages = try await ModelIO.registerMetamodels(
            at: names.map { location.appendingPathComponent($0) }, in: set)
    }

    /// Creates an empty temporary directory.
    ///
    /// - Returns: The location of the directory.
    /// - Throws: The error of the file system.
    static func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("swift-ecore-composition-tests")
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes a document.
    ///
    /// - Parameters:
    ///   - text: The text of the document.
    ///   - url: The location of the file.
    /// - Throws: The error of the file system.
    static func write(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: testWritesAtomically, encoding: .utf8)
    }

    /// Removes the directory of the fixture.
    func cleanUp() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The options that compose the family into the package `picture`.
    ///
    /// - Parameter mode: The composition mode.
    /// - Returns: The options, with the name, namespace URI and prefix of the composed package.
    static func options(_ mode: MetamodelCompositionMode) -> MetamodelCompositionOptions {
        MetamodelCompositionOptions(mode: mode, name: composedName, nsURI: composedURI, nsPrefix: composedName)
    }

    /// Loads the hand-written flattened package from a document in the fixture directory.
    ///
    /// - Returns: The package.
    /// - Throws: The error of the file system or of the loader.
    func expectedFlattened() async throws -> EPackage {
        let url = directory.appendingPathComponent("expected.ecore")
        try Self.write(Self.flattened, to: url)
        return try await EPackage(url: url)
    }

    /// The directory of the expected compositions within the test resources.
    static let expectedDirectory = "composition"

    /// The checked-in documents that composing the family with origin annotations writes.
    ///
    /// - Parameter mode: The composition mode.
    /// - Returns: The text of the composed metamodel and of its trace.
    /// - Throws: The error of reading the resources.
    static func expectedDocument(for mode: MetamodelCompositionMode) throws -> (metamodel: String, trace: String) {
        let directory = try ReflectionFixtures.resourcesURL().appendingPathComponent(expectedDirectory)
        let metamodel = directory.appendingPathComponent("picture-\(mode.rawValue).ecore")
        let trace = directory.appendingPathComponent("picture-\(mode.rawValue)-trace.json")
        return (try String(contentsOf: metamodel, encoding: .utf8), try String(contentsOf: trace, encoding: .utf8))
    }

    /// The namespace URI of a metamodel that no test registers and that no document defines.
    static let unregisteredURI = "http://example.org/unregistered/remote"

    /// A document of the family that refers to a classifier of an unregistered namespace.
    static let extras = packageOpening + """
         name="extras" nsURI="http://example.org/extras" nsPrefix="extras">
          <eClassifiers xsi:type="ecore:EClass" name="Sticker" eSuperTypes="base.ecore#//Named http://example.org/unregistered/remote#//Thing">
            <eStructuralFeatures xsi:type="ecore:EReference" name="thing" eType="ecore:EClass http://example.org/unregistered/remote#//Thing"/>
          </eClassifiers>
        </ecore:EPackage>

        """

    /// Writes the model of the modular family and loads it with the modular metamodels.
    ///
    /// - Returns: The resource of the model, in the resource set of the fixture.
    /// - Throws: The error of the file system or of the loader.
    func loadModel() async throws -> Resource {
        let url = directory.appendingPathComponent(Self.modelName)
        try Self.write(Self.model, to: url)
        return try await ModelIO.load(url: url, resourceSet: resourceSet).resource
    }

    /// The class of a name among the classifiers of some packages and their nested packages.
    ///
    /// - Parameters:
    ///   - name: The name of the class.
    ///   - packages: The root packages to search.
    /// - Returns: The first class of that name.
    /// - Throws: An expectation failure if no package defines the class.
    static func eClass(_ name: String, in packages: [EPackage]) throws -> EClass {
        let found = packages.lazy.compactMap { $0.getClassifier(name, includingSubpackages: true) as? EClass }.first
        return try #require(found, "no class \(name)")
    }
}

/// Hand-built packages for the tests of clashes, renames and preserved properties.
enum CompositionModels {
    /// The namespace URI of the first clashing package.
    static let leftURI = "http://example.org/left"

    /// The namespace URI of the second clashing package.
    static let rightURI = "http://example.org/right"

    /// Two packages that both define `Item` and `Node`.
    ///
    /// The package `right` also defines `Other`, which refers to its own `Item`.
    ///
    /// - Returns: The packages `left` and `right`.
    static func clashing() -> [EPackage] {
        let left = EPackage(
            name: "left", nsURI: leftURI, nsPrefix: "left",
            eClassifiers: [EClass(name: "Item"), EClass(name: "Node")])
        let item = EClass(name: "Item")
        let other = EClass(name: "Other", eStructuralFeatures: [EReference(name: "item", eType: item)])
        let right = EPackage(
            name: "right", nsURI: rightURI, nsPrefix: "right",
            eClassifiers: [item, EClass(name: "Node"), other])
        return [left, right]
    }

    /// Two packages in which every kind of reference crosses from `user` to `library`.
    ///
    /// The package `library` defines the class `Entry` with the attribute `code`, the
    /// generic class `Box` with the type parameter `T`, the exception class `Failure`, the
    /// data type `Stamp` and the enumeration `Level`. The class `Holder` of `user` sets
    /// every property of its features to a non-default value and refers to the classifiers
    /// of `library` as supertype, feature type, opposite, key, generic type argument, bound,
    /// operation type, parameter type, exception and enumeration default.
    ///
    /// - Returns: The packages `library` and `user`.
    static func crossReferencing() -> [EPackage] {
        let string: any EClassifier = EcorePackage.dataType(.eString) ?? EDataType(name: EcoreDataType.eString.rawValue)
        let code = EAttribute(name: "code", eType: string, isID: true)
        let parameter = ETypeParameter(name: "T")
        var box = EClass(name: "Box", isInterface: true, instanceClassName: "example.Box")
        box.eTypeParameters = [parameter]
        let failure = EClass(name: "Failure")
        let stamp = EDataType(name: "Stamp", serialisable: false, instanceClassName: "java.util.Date")
        let level = EEnum(
            name: "Level",
            literals: [EEnumLiteral(name: "LOW", value: 3), EEnumLiteral(name: "HIGH", value: 7, literal: "high")])
        let holderID = EUUID()
        var owner = EReference(name: "owner", eType: EClass(id: holderID, name: "Holder"))
        var entries = EReference(
            name: "entries", eType: EClass(name: "Entry"), lowerBound: 1, upperBound: -1, changeable: false,
            volatile: true, transient: true, containment: true, resolveProxies: false, ordered: false, unique: false,
            unsettable: true, derived: true)
        owner.opposite = entries.id
        entries.opposite = owner.id
        entries.eKeys = [code.id]
        let entry = EClass(name: "Entry", eStructuralFeatures: [code, owner])
        entries.eType = entry
        let library = EPackage(
            name: "library", nsURI: "http://example.org/library", nsPrefix: "lib",
            eClassifiers: [entry, box, failure, stamp, level])

        let documentation = EAnnotation(
            source: AnnotationSource.genModel,
            orderedDetails: [AnnotationSource.GenModelKey.documentation: "Holds entries."],
            references: [.local(entry.id)])
        let levelAttribute = EAttribute(
            name: "level", eType: level, lowerBound: 1, upperBound: 4, changeable: false, volatile: true,
            transient: true, defaultValueLiteral: "high", isID: false, eAnnotations: [documentation], ordered: false,
            unique: false, unsettable: true, derived: true)
        let stampAttribute = EAttribute(name: "stamp", eType: stamp)
        var boxed = EReference(name: "boxed", eType: box)
        boxed.eGenericType = EGenericType(eClassifier: box, eTypeArguments: [EGenericType(eClassifier: entry)])
        var bounded = ETypeParameter(name: "E")
        bounded.eBounds = [EGenericType(eClassifier: entry)]
        var find = EOperation(
            name: "find", eType: entry, lowerBound: 1, upperBound: 2, ordered: false, unique: false,
            eParameters: [EParameter(name: "stamp", eType: stamp, lowerBound: 1, upperBound: 3, ordered: false, unique: false)],
            eExceptions: [failure])
        find.eTypeParameters = [bounded]
        var holder = EClass(
            id: holderID, name: "Holder", isAbstract: true, eSuperTypes: [box],
            eStructuralFeatures: [entries, levelAttribute, stampAttribute, boxed], eOperations: [find])
        holder.eGenericSuperTypes = [EGenericType(eClassifier: box, eTypeArguments: [EGenericType(eClassifier: entry)])]
        let user = EPackage(name: "user", nsURI: "http://example.org/user", nsPrefix: "user", eClassifiers: [holder])
        return [library, user]
    }
}

/// The URIs outside the file system that a test asked a resource set for.
actor RefusedURIs {
    /// The URIs, in the order in which they were asked for.
    private(set) var uris: [String] = []

    /// Records a URI.
    ///
    /// - Parameter uri: The URI that was refused.
    func record(_ uri: String) {
        uris.append(uri)
    }
}

/// A URI handler that refuses and records every URI outside the file system.
///
/// Installed first in a resource set, it serves every URI with a scheme other than `file`,
/// so that such a URI is never read from the network.
struct OfflineURIHandler: URIHandler {
    /// The scheme of the URIs that are left to the file handler.
    static let fileScheme = "file"

    /// Records the refused URIs.
    let recorder: RefusedURIs

    /// Whether a URI lies outside the file system.
    ///
    /// - Parameter uri: The URI.
    /// - Returns: `true` if the URI has a scheme other than `file`.
    func canHandle(_ uri: String) -> Bool {
        guard let scheme = URL(string: uri)?.scheme?.lowercased() else { return false }
        return scheme != Self.fileScheme
    }

    /// Refuses to read a document.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: Never.
    /// - Throws: ``URIHandlerError/notFound(_:)`` always.
    func read(_ uri: String) async throws -> Data {
        await recorder.record(uri)
        throw URIHandlerError.notFound(uri)
    }

    /// Refuses to write a document.
    ///
    /// - Parameters:
    ///   - data: The bytes of the document.
    ///   - uri: The URI of the document.
    /// - Throws: ``URIHandlerError/notFound(_:)`` always.
    func write(_ data: Data, to uri: String) async throws {
        await recorder.record(uri)
        throw URIHandlerError.notFound(uri)
    }

    /// Reports that no document exists outside the file system.
    ///
    /// - Parameter uri: The URI of the document.
    /// - Returns: `false`.
    func exists(_ uri: String) async -> Bool {
        await recorder.record(uri)
        return false
    }
}
