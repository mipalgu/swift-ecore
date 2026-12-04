//
// PackageAnnotationMerge.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import OrderedCollections

/// Merges the annotations of the input packages of a flattened composition.
///
/// Annotations of one source become one annotation, in the order in which their sources
/// first appear. A detail keeps the position at which its key first appears; equal values are
/// kept once, and different values clash unless the preferred package gives one of them.
struct PackageAnnotationMerge {
    /// The merged annotations, in the order in which their sources first appear.
    private var merged: [EAnnotation] = []

    /// The position of the merged annotation of each source.
    private var positions: [String: Int] = [:]

    /// The value of every package for each detail, by source and key, in order of appearance.
    private var values: OrderedDictionary<String, OrderedDictionary<String, [PackageAnnotationClash.Value]>> = [:]

    /// The namespace URI or name of the package whose values win a clash, if any.
    private let preferred: String?

    /// Creates a merge.
    ///
    /// - Parameter preferred: The namespace URI or name of the package whose values win a
    ///   clash in which it takes part, or `nil` if every clash is an error.
    private init(preferred: String?) {
        self.preferred = preferred
    }

    /// Names a package by its namespace URI, or by its name if it has no namespace URI.
    ///
    /// - Parameter package: A package.
    /// - Returns: The label of the package.
    static func label(of package: EPackage) -> String {
        package.nsURI.isEmpty ? package.name : package.nsURI
    }

    /// Merges the annotations of packages according to a policy.
    ///
    /// - Parameters:
    ///   - packages: The packages whose annotations are merged, in input order.
    ///   - policy: What happens to the annotations.
    /// - Returns: The merged annotations, or none if the policy drops them.
    /// - Throws: ``MetamodelCompositionError/packageAnnotationClashes(_:)`` if packages give
    ///   a detail different values and the policy does not decide between them.
    static func merged(_ packages: [EPackage], policy: PackageAnnotationPolicy) throws -> [EAnnotation] {
        var merge: PackageAnnotationMerge
        switch policy {
        case .drop:
            return []
        case .merge:
            merge = PackageAnnotationMerge(preferred: nil)
        case .prefer(let uri):
            merge = PackageAnnotationMerge(preferred: uri)
        }
        for package in packages {
            for annotation in package.eAnnotations { merge.add(annotation, from: label(of: package)) }
        }
        let clashes = merge.clashes
        guard clashes.isEmpty else { throw MetamodelCompositionError.packageAnnotationClashes(clashes) }
        return merge.merged
    }

    /// Adds the annotation of one package.
    ///
    /// - Parameters:
    ///   - annotation: An annotation of the package.
    ///   - package: The namespace URI or name of the package.
    private mutating func add(_ annotation: EAnnotation, from package: String) {
        for (key, value) in annotation.details {
            values[annotation.source, default: [:]][key, default: []]
                .append(PackageAnnotationClash.Value(packageURI: package, value: value))
        }
        guard let position = positions[annotation.source] else {
            positions[annotation.source] = merged.count
            merged.append(annotation)
            return
        }
        var target = merged[position]
        for (key, value) in annotation.details where target.details[key] == nil || package == preferred {
            target.details[key] = value
        }
        target.references += annotation.references.filter { !target.references.contains($0) }
        target.eAnnotations += annotation.eAnnotations
        target.contents += annotation.contents
        merged[position] = target
    }

    /// The details to which packages give different values without a preferred value.
    private var clashes: [PackageAnnotationClash] {
        values.flatMap { source, details in
            details.compactMap { key, values -> PackageAnnotationClash? in
                guard Set(values.map(\.value)).count > 1, !values.contains(where: { $0.packageURI == preferred })
                else { return nil }
                return PackageAnnotationClash(source: source, key: key, values: values)
            }
        }
    }
}
