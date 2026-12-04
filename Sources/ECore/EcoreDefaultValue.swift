//
// EcoreDefaultValue.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
public import EMFBase
import Foundation

/// Computes the value that a structural feature reads as while it is unset.
///
/// A many-valued feature reads as an empty list. A single-valued attribute reads as its
/// default value literal converted to the type of the attribute or, without a literal, as the
/// intrinsic default of its type: `false` for booleans, zero for numbers, and the name of the
/// first literal for enumerations. Strings, dates, arbitrary-precision numbers and references
/// have no intrinsic default, so they read as `nil`.
///
/// This is the value reflective reads return for an unset feature. It never changes whether a
/// feature counts as set.
public enum EcoreDefaultValue {
    /// The value an unset feature reads as.
    ///
    /// - Parameter feature: The attribute or reference to inspect. Other kinds of feature
    ///   read as `nil`.
    /// - Returns: The empty list, converted default, or intrinsic default; `nil` if the feature
    ///   has none.
    public static func value(for feature: some EStructuralFeature) -> (any EcoreValue)? {
        switch feature {
        case let attribute as EAttribute:
            return attribute.isMany ? emptyList(of: attribute.eType) : singleValue(of: attribute)
        case let reference as EReference:
            return reference.isMany ? [EUUID]() : nil
        default:
            return nil
        }
    }

    /// Whether a literal can be converted to a value of a data type.
    ///
    /// Built-in numeric, Boolean, character, and date types convert only well-formed
    /// literals. Strings and custom data types accept any literal, because only their own
    /// conversion logic could reject one.
    ///
    /// - Parameters:
    ///   - literal: The literal text.
    ///   - type: The data type that the literal is meant to denote a value of.
    /// - Returns: `true` if the literal converts, or if the type has no conversion that could fail.
    static func isConvertible(_ literal: String, to type: EDataType) -> Bool {
        switch dataType(type) {
        case .eBoolean, .eBooleanObject, .eInt, .eIntegerObject, .eFloat, .eFloatObject, .eDouble,
            .eDoubleObject, .eByte, .eByteObject, .eShort, .eShortObject, .eLong, .eLongObject,
            .eBigDecimal, .eBigInteger, .eChar, .eCharacterObject:
            return convert(literal, to: type) != nil
        case .eDate:
            return dateFactory.createFromString(type, literal) != nil
        default:
            return true
        }
    }

    /// The Java primitive instance class names, whose values always exist.
    static let primitiveInstanceClassNames: Set<String> = [
        "boolean", "byte", "char", "double", "float", "int", "long", "short",
    ]

    /// The built-in Ecore data types whose instances are primitive values.
    static let primitiveDataTypes: Set<EcoreDataType> = [
        .eBoolean, .eByte, .eChar, .eDouble, .eFloat, .eInt, .eLong, .eShort,
    ]

    /// Whether an unset single-valued feature reads as a value in the Eclipse Modeling Framework.
    ///
    /// A feature with a default value literal reads as the value that the literal denotes,
    /// provided the literal names a literal of an enumeration or converts to a built-in data
    /// type; a literal of any other data type is taken to denote a value. Without a literal,
    /// an enumeration reads as its first literal, and a primitive data type reads as `false`,
    /// zero or the null character. A data type is primitive if it is one of the built-in
    /// primitive Ecore types or if its instance class name is a Java primitive type. Other
    /// data types and references have no default, and nor does an enumeration without literals.
    ///
    /// - Parameter feature: The single-valued attribute or reference to inspect.
    /// - Returns: `true` if the feature reads as a value while it is unset.
    static func readsAsValueWhileUnset(_ feature: some EStructuralFeature) -> Bool {
        guard let attribute = feature as? EAttribute else { return false }
        if let literal = attribute.defaultValueLiteral {
            switch attribute.eType {
            case let eEnum as EEnum: return eEnum.getLiteral(text: literal) != nil
            case let type as EDataType: return isConvertible(literal, to: type)
            default: return true
            }
        }
        switch attribute.eType {
        case let eEnum as EEnum:
            return !eEnum.literals.isEmpty
        case let type as EDataType:
            if let builtIn = dataType(type), primitiveDataTypes.contains(builtIn) { return true }
            return type.instanceClassName.map(primitiveInstanceClassNames.contains) ?? false
        default:
            return false
        }
    }

    private static let dateFactory = EFactory(ePackage: EcorePackage.instance)

    private static func singleValue(of attribute: EAttribute) -> (any EcoreValue)? {
        let type = attribute.eType
        if let literal = attribute.defaultValueLiteral {
            return convert(literal, to: type) ?? literal
        }
        if let eEnum = type as? EEnum { return eEnum.literals.first?.name }
        return intrinsicDefault(of: type)
    }

    private static func dataType(_ type: any EClassifier) -> EcoreDataType? {
        EcoreDataType(rawValue: type.name)
    }

    private static func intrinsicDefault(of type: any EClassifier) -> (any EcoreValue)? {
        switch dataType(type) {
        case .eBoolean: return false
        case .eInt: return 0 as EInt
        case .eFloat: return 0 as EFloat
        case .eDouble: return 0 as EDouble
        case .eByte: return 0 as EByte
        case .eShort: return 0 as EShort
        case .eLong: return 0 as ELong
        default: return nil
        }
    }

    private static func convert(_ literal: String, to type: any EClassifier) -> (any EcoreValue)? {
        switch dataType(type) {
        case .eBoolean, .eBooleanObject: return BooleanString.fromString(literal)
        case .eInt, .eIntegerObject: return EInt(literal)
        case .eFloat, .eFloatObject: return EFloat(literal)
        case .eDouble, .eDoubleObject: return EDouble(literal)
        case .eByte, .eByteObject: return EByte(literal)
        case .eShort, .eShortObject: return EShort(literal)
        case .eLong, .eLongObject: return ELong(literal)
        case .eBigDecimal: return EcoreTypeConverter.exactBigDecimal(from: literal)
        case .eBigInteger: return EcoreTypeConverter.exactBigInteger(from: literal)
        case .eChar, .eCharacterObject: return literal.count == 1 ? literal.first : nil
        case .eDate: return EcoreDateCoding.emfDate(from: literal)
        default: return nil
        }
    }

    private static func emptyList(of type: any EClassifier) -> any EcoreValue {
        switch dataType(type) {
        case .eInt, .eIntegerObject: return [EInt]()
        case .eBoolean, .eBooleanObject: return [EBoolean]()
        case .eFloat, .eFloatObject: return [EFloat]()
        case .eDouble, .eDoubleObject: return [EDouble]()
        case .eByte, .eByteObject: return [EByte]()
        case .eShort, .eShortObject: return [EShort]()
        case .eLong, .eLongObject: return [ELong]()
        case .eChar, .eCharacterObject: return [EChar]()
        case .eDate: return [EDate]()
        case .eBigDecimal: return [EBigDecimal]()
        case .eBigInteger: return [EBigInteger]()
        default: return [EString]()
        }
    }
}
