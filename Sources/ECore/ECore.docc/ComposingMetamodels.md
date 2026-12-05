# Composing Metamodels

Compose the packages of a metamodel family into one metamodel, and convert models between the
modular and the composed form.

## Overview

A metamodel family is often kept as small packages in separate documents: a package of
abstract concepts, a vocabulary package whose classes extend them, and further packages that
refer to both. Tools that expect a single package, such as transformation engines, can be given
a composed metamodel instead. ``MetamodelComposer`` builds it from root packages that were
loaded into one resource set, so that the references between them resolve:

```swift
let resourceSet = ResourceSet()
let packages = try await ModelIO.registerMetamodels(at: [baseURL, shapesURL, drawingURL], in: resourceSet)
let options = MetamodelCompositionOptions(mode: .flatten, name: "picture", nsURI: "http://example.org/picture")
let composition = try MetamodelComposer.compose(packages, options: options)
let picture = composition.package
let text = XMISerializer().serialize(composition.packages)
```

The documents may refer to each other by file or by namespace URI, in any order, and even in a
cycle; ``ModelIO/registerMetamodels(at:in:options:registry:)`` loads them so that every such
reference resolves. The namespace prefix of the composed package is its name unless the options
give another.

### Modes

- ``MetamodelCompositionMode/flatten`` creates one package that holds a copy of every
  classifier of the inputs and of their nested packages, in input order.
  ``MetamodelCompositionOptions/classifierOrder`` can prescribe another order.
- ``MetamodelCompositionMode/nest`` creates one package with a copy of each input as a
  subpackage.
- ``MetamodelCompositionMode/multiRoot`` copies the inputs as several root packages of one
  document.

The composed metamodel consists of copies, with identifiers of their own. Every reference
between the inputs refers to the copies; references to packages that are not among the inputs,
such as the data types of Ecore, stay as they are. A classifier keeps its features, operations,
type parameters, annotations and documentation as its input defines them, and its name unless
the rename map gives another. What changes is the package around it:

- Flattening moves every classifier into the new package, whose name, namespace URI and prefix
  the options give. The input packages and their nesting are gone: their annotations are merged
  into the new package, and the namespace URIs under which their classifiers were known survive
  only in the trace and, if asked for, in origin annotations.
- Nesting keeps each input package, with its name, namespace URI and prefix unless the rename
  map gives others, as a subpackage of the new package.
- Several roots keep each input package, renamed only as the rename map says, as a root of
  the document.

Composing the same packages with the same options always serialises to the same text.

### Clashes and renames

Two classifiers of one name in one composed package, two subpackages of one name in one
package, two root packages of one name in a multi-root composition, and two packages of one
namespace URI anywhere in a nested or multi-root composition are never resolved silently. This
includes clashes that renames create, such as two packages renamed to one namespace URI, and in
the nest mode a clash between the namespace URI of the new package and that of an input.
``MetamodelCompositionError/nameClashes(_:)`` lists every clash with its origins, all kinds
together, and a ``CompositionRenames`` map gives the elements new names or namespace URIs.

Every error of a composition is found before anything is copied, except a clash of package
annotations, which is found while the flattened package is built; either way, a composition that
fails returns nothing (see ``MetamodelCompositionError``). A flattened package
carries the annotations of the input packages, merged in input order; when two inputs give a
detail different values, ``PackageAnnotationPolicy`` decides whether that is an error, which
package wins, or whether the annotations are left out.

### Traces and retyping

``MetamodelComposition/trace`` relates each classifier of the inputs to its composed
classifier in both directions, and can be written as stable JSON with
``CompositionTrace/encoded()``. The JSON form records its version
(``CompositionTrace/formatVersion``); a document without a version is read as version 1, and one
of a newer version is rejected with ``CompositionTraceError``. ``ModelRetyper`` follows a trace to convert a model of the
modular packages into a model of the composed metamodel, or back, keeping containment,
references, order, values and identifiers; a reference from the model to an object of another
resource keeps its target. The retyped model is placed in a resource of its own, which names no
file unless it is given a URI: its URI follows from the direction and the last path segment of
the URI of the model, such as `resource://to-composed/sketch.xmi`, so that retyping the same
model in the same direction always gives the same URI. A trace can also map the classifiers of one namespace to those of
another without a composition (see ``CompositionTrace/init(mappingNamespace:to:in:)``), which
moves a model between two versions of a metamodel whose namespace URI differs. With
``MetamodelCompositionOptions/addsOriginAnnotations``, each composed classifier also records its
origin in a ``CompositionOriginAnnotation``.

## Topics

### Composing

- ``MetamodelComposer``
- ``MetamodelCompositionOptions``
- ``MetamodelCompositionMode``
- ``MetamodelComposition``
- ``CompositionRenames``
- ``PackageAnnotationPolicy``
- ``CompositionOriginAnnotation``
- ``MetamodelElementKey``

### Errors

- ``MetamodelCompositionError``
- ``CompositionClash``
- ``PackageAnnotationClash``

### Traces and Retyping

- ``CompositionTrace``
- ``CompositionTraceError``
- ``ModelRetyper``
- ``RetypingDirection``
- ``ModelRetypingError``
