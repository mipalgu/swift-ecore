//
// OCLUnaryOperations.swift
// OCL
//
//  Created by Rene Hexel on 18/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//
public import EMFBase
import Foundation

// MARK: - Logical Operations

/// Performs logical NOT operation on a boolean value.
///
/// The operand must be a boolean value. The result is the logical negation of the operand.
///
/// - Parameter operand: The boolean operand to negate
/// - Returns: The logical negation of the operand
/// - Throws: `OCLError.typeError` if the operand is not a boolean
@inlinable
public func not(_ operand: any EcoreValue) throws -> EBoolean {
    guard let boolValue = operand as? EBoolean else {
        throw OCLError.typeError("Operand of 'not' must be boolean, got \(type(of: operand))")
    }
    return !boolValue
}

// MARK: - Arithmetic Operations

/// Performs numeric negation on a numeric value.
///
/// Supports negation of all numeric types (Int, Double, Float, and the arbitrary precision
/// ``EBigInteger`` and ``EBigDecimal``) and returns the same type as the input operand. The
/// negation of the smallest integer of a fixed-width type is exact and normalised as
/// ``EcoreNumber`` describes, rather than trapping.
///
/// - Parameter operand: The numeric operand to negate
/// - Returns: The numeric negation of the operand
/// - Throws: `OCLError.typeError` if the operand is not numeric
@inlinable
public func negate(_ operand: any EcoreValue) throws -> any EcoreValue {
    switch operand {
    case let intValue as EInt:
        return OCLExactArithmetic.negation(intValue)
    case let doubleValue as EDouble:
        return -doubleValue
    case let floatValue as EFloat:
        return -floatValue
    case let byteValue as EByte:
        return OCLExactArithmetic.negation(byteValue)
    case let shortValue as EShort:
        return OCLExactArithmetic.negation(shortValue)
    case let longValue as ELong:
        return OCLExactArithmetic.negation(longValue)
    default:
        if let negation = OCLExactArithmetic.negate(operand) { return negation }
        throw OCLError.typeError("Operand of negation must be numeric, got \(type(of: operand))")
    }
}
