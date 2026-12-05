import BigInt
//
// OCLNumericOperations.swift
// OCL
//
//  Created by Rene Hexel on 18/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//
public import EMFBase
import Foundation

// MARK: - Numeric Operations

/// Returns the absolute value of a number.
///
/// Computes the absolute value (magnitude) of the given numeric value.
/// Follows OCL type rules: Integer→Integer, Real→Real.
///
/// ## Examples
/// ```swift
/// let result1 = try abs(-5 as EInt)      // Result: 5 as EInt
/// let result2 = try abs(-3.14 as EDouble) // Result: 3.14 as EDouble
/// ```
///
/// The absolute value has the type of the value, an ``EBigInteger`` included, even within
/// the range of `Int`. The absolute value of the smallest integer of a fixed-width type,
/// which that type cannot hold, is exact and normalised as ``EcoreNumber`` describes.
///
/// - Parameter value: The numeric value to compute absolute value for
/// - Returns: The absolute value
/// - Throws: `OCLError.invalidArguments` if the value is not numeric
@inlinable
public func abs(_ value: any EcoreValue) throws -> any EcoreValue {
    switch value {
    case let int as EInt:
        return OCLExactArithmetic.magnitude(int)
    case let double as EDouble:
        return Swift.abs(double)
    case let float as EFloat:
        return Swift.abs(float)
    case let byte as EByte:
        return OCLExactArithmetic.magnitude(byte)
    case let short as EShort:
        return OCLExactArithmetic.magnitude(short)
    case let long as ELong:
        return OCLExactArithmetic.magnitude(long)
    case let bigInt as EBigInteger:
        return bigInt < 0 ? -bigInt : bigInt
    case let bigDecimal as EBigDecimal:
        return Swift.abs(bigDecimal)
    default:
        throw OCLError.invalidArguments("abs requires a numeric value, got \(type(of: value))")
    }
}

/// Returns the largest integer less than or equal to the value (OCL Real.floor()).
///
/// Computes the floor function as defined in OCL specification.
/// Only accepts Real (Double) values as per OCL standard.
///
/// ## Examples
/// ```swift
/// let result1 = try floor(3.7 as EDouble)  // Result: 3
/// let result2 = try floor(-2.3 as EDouble) // Result: -3
/// ```
///
/// The value rounds exactly, to the largest integer not greater than the value, as
/// ``EcoreNumber/bigInteger(rounding:_:)`` rounds it under
/// ``EcoreNumberRoundingRule/down``: a floating point number by its binary value and a
/// decimal number by all of its digits.
///
/// - Parameter value: The Real value to compute floor for
/// - Returns: The floor as an Integer
/// - Throws: `OCLError.invalidArguments` if the value is not a Real, or if its floor is not
///   within the range of Integer, as for an infinite value or one that is not a number
@inlinable
public func floor(_ value: any EcoreValue) throws -> EInt {
    try OCLExactArithmetic.integral(value, .down, operation: "floor")
}

/// Returns the rounded value to the nearest integer (OCL Real.round()).
///
/// Computes rounding as defined in OCL specification: "The integer that is closest to self.
/// When there are two such integers, the largest one."
/// Only accepts Real (Double) values as per OCL standard.
///
/// ## Examples
/// ```swift
/// let result1 = try round(3.6 as EDouble)  // Result: 4
/// let result2 = try round(3.5 as EDouble)  // Result: 4 (ties go to larger)
/// let result3 = try round(-2.3 as EDouble) // Result: -2
/// let result4 = try round(-2.5 as EDouble) // Result: -2 (ties go to larger)
/// ```
///
/// The value rounds exactly, as ``EcoreNumber/bigInteger(rounding:_:)`` rounds it under
/// ``EcoreNumberRoundingRule/toNearestOrUp``: a floating point number by its binary value
/// and a decimal number by all of its digits, a tie going to the larger integer, so that
/// `-2.5` rounds to `-2`.
///
/// - Parameter value: The Real value to round
/// - Returns: The rounded value as an Integer
/// - Throws: `OCLError.invalidArguments` if the value is not a Real, or if the rounded value
///   is not within the range of Integer, as for an infinite value or one that is not a number
@inlinable
public func round(_ value: any EcoreValue) throws -> EInt {
    try OCLExactArithmetic.integral(value, .toNearestOrUp, operation: "round")
}

/// Returns the ceiling (smallest integer not smaller than the input) of a real value.
///
/// Computes the ceiling as defined in OCL specification: "The smallest integer that is not less than self."
/// Only accepts Real (Float, Double, BigDecimal) values as per OCL standard.
///
/// ## Examples
/// ```swift
/// let result1 = try ceiling(3.2 as EDouble)   // Result: 4
/// let result2 = try ceiling(-2.7 as EDouble)  // Result: -2
/// let result3 = try ceiling(5.0 as EDouble)   // Result: 5
/// ```
///
/// The value rounds exactly, to the smallest integer not less than the value, as
/// ``EcoreNumber/bigInteger(rounding:_:)`` rounds it under
/// ``EcoreNumberRoundingRule/up``: a floating point number by its binary value and a
/// decimal number by all of its digits.
///
/// - Parameter value: The Real value to compute ceiling for
/// - Returns: The ceiling value as an Integer
/// - Throws: `OCLError.invalidArguments` if the value is not a Real, or if its ceiling is not
///   within the range of Integer, as for an infinite value or one that is not a number
@inlinable
public func ceiling(_ value: any EcoreValue) throws -> EInt {
    try OCLExactArithmetic.integral(value, .up, operation: "ceiling")
}

/// Returns the maximum of two numeric values (OCL Integer/Real.max()).
///
/// Compares two numeric values and returns the larger one.
///
/// The exact values of the numbers, as ``EcoreNumber/compare(_:_:)`` orders them, choose
/// the operand; of two equal numbers, the right operand is chosen, and if either operand is
/// not a number value (NaN), the left one. The result is the chosen operand converted to
/// the type that the types of the operands give, if that type holds its value exactly, and
/// the chosen operand itself otherwise, so that no digit is lost:
///
/// - Two operands of one type give that type, an ``EBigInteger`` included, even within the
///   range of `Int`.
/// - Fixed-width integers give an ``EInt`` if either operand is one, and the wider of their
///   types otherwise; an ``EBigInteger`` gives an ``EInt`` beside an ``EInt`` and an
///   ``EBigInteger`` beside another integer type.
/// - An ``EBigDecimal`` operand gives an ``EBigDecimal``, otherwise an ``EDouble`` operand an
///   ``EDouble``, otherwise an ``EFloat`` operand an ``EFloat``.
///
/// ## Examples
/// ```swift
/// let result1 = try max(5 as EInt, 3 as EInt)         // Result: 5 as EInt
/// let result2 = try max(2.5 as EDouble, 3.1 as EDouble) // Result: 3.1 as EDouble
/// let result3 = try max(7 as EInt, 6.5 as EDouble)    // Result: 7.0 as EDouble
/// ```
///
/// - Parameters:
///   - left: The first numeric value
///   - right: The second numeric value
/// - Returns: The maximum of the two values
/// - Throws: `OCLError.invalidArguments` if either value is not numeric
@inlinable
public func max(_ left: any EcoreValue, _ right: any EcoreValue) throws -> any EcoreValue {
    if let result = OCLExactArithmetic.extreme(left, right, larger: true) { return result }
    throw OCLError.invalidArguments(
        "max requires numeric values, got \(type(of: left)) and \(type(of: right))")
}

/// Returns the minimum of two numeric values (OCL Integer/Real.min()).
///
/// Compares two numeric values and returns the smaller one.
///
/// The exact values of the numbers, as ``EcoreNumber/compare(_:_:)`` orders them, choose
/// the operand; of two equal numbers, the left operand is chosen, and if either operand is
/// not a number value (NaN), the left one. The result is the chosen operand converted to
/// the type that the types of the operands give, if that type holds its value exactly, and
/// the chosen operand itself otherwise, so that no digit is lost:
///
/// - Two operands of one type give that type, an ``EBigInteger`` included, even within the
///   range of `Int`.
/// - Fixed-width integers give an ``EInt`` if either operand is one, and the wider of their
///   types otherwise; an ``EBigInteger`` gives an ``EInt`` beside an ``EInt`` and an
///   ``EBigInteger`` beside another integer type.
/// - An ``EBigDecimal`` operand gives an ``EBigDecimal``, otherwise an ``EDouble`` operand an
///   ``EDouble``, otherwise an ``EFloat`` operand an ``EFloat``.
///
/// ## Examples
/// ```swift
/// let result1 = try min(5 as EInt, 3 as EInt)         // Result: 3 as EInt
/// let result2 = try min(2.5 as EDouble, 3.1 as EDouble) // Result: 2.5 as EDouble
/// let result3 = try min(7 as EInt, 6.5 as EDouble)    // Result: 6.5 as EDouble
/// ```
///
/// - Parameters:
///   - left: The first numeric value
///   - right: The second numeric value
/// - Returns: The minimum of the two values
/// - Throws: `OCLError.invalidArguments` if either value is not numeric
@inlinable
public func min(_ left: any EcoreValue, _ right: any EcoreValue) throws -> any EcoreValue {
    if let result = OCLExactArithmetic.extreme(left, right, larger: false) { return result }
    throw OCLError.invalidArguments(
        "min requires numeric arguments, got \(type(of: left)) and \(type(of: right))")
}

/// Raises a numeric value to the power of another numeric value.
///
/// Computes the power operation as defined in OCL specification.
/// Supports all numeric types with appropriate type coercion.
/// Result type follows OCL rules: if either operand is Real, result is Real; otherwise Integer.
///
/// ## Type Coercion Rules
/// - Integer ^ Integer → Integer, computed exactly for a non-negative exponent: an `ELong`
///   for an `EInt` or `ELong` operand, an `EInt` for `EByte` and `EShort` operands, or,
///   if that type does not hold the power, the normalised power as ``EcoreNumber`` describes
/// - EInt ^ EInt with a negative exponent → Real
/// - Other fixed-width Integer ^ Integer with a negative exponent → the Real power truncated
///   towards zero as the Integer type, or the Real power if that type does not hold it
/// - Real ^ Any → Real
/// - Any ^ Real → Real
/// - EBigInteger ^ Integer (or Integer ^ EBigInteger) → the exact power as an
///   ``EBigInteger``, even within the range of `Int`, for a non-negative exponent
/// - A power too large to compute exactly → Real
///
/// ## Examples
/// ```swift
/// let result1 = try power(2 as EInt, 3 as EInt)        // Result: 8 as ELong
/// let result2 = try power(2.5 as EDouble, 2 as EInt)   // Result: 6.25 as EDouble
/// let result3 = try power(4 as EInt, 0.5 as EDouble)   // Result: 2.0 as EDouble
/// ```
///
/// - Parameters:
///   - base: The base value
///   - exponent: The exponent value
/// - Returns: The result of base raised to the power of exponent
/// - Throws: `OCLError.invalidArguments` if operands are not numeric
@inlinable
public func power(_ base: any EcoreValue, _ exponent: any EcoreValue) throws -> any EcoreValue {
    // Handle Real base or Real exponent -> Real result
    switch (base, exponent) {
    // Real base cases
    case (let b as EDouble, let e as EDouble):
        return Foundation.pow(b, e)
    case (let b as EDouble, let e as EFloat):
        return Foundation.pow(b, EDouble(e))
    case (let b as EFloat, let e as EDouble):
        return Foundation.pow(EDouble(b), e)
    case (let b as EFloat, let e as EFloat):
        return Foundation.pow(EDouble(b), EDouble(e))
    case (let b as EBigDecimal, let e as EDouble):
        let baseDouble = Double(b.description) ?? 0
        return Foundation.pow(baseDouble, e)
    case (let b as EDouble, let e as EBigDecimal):
        let expDouble = Double(e.description) ?? 0
        return Foundation.pow(b, expDouble)
    case (let b as EBigDecimal, let e as EBigDecimal):
        let baseDouble = Double(b.description) ?? 0
        let expDouble = Double(e.description) ?? 0
        return Foundation.pow(baseDouble, expDouble)

    // Real base with integer exponent
    case (let b as EDouble, let e as EInt):
        return Foundation.pow(b, EDouble(e))
    case (let b as EDouble, let e as EByte):
        return Foundation.pow(b, EDouble(e))
    case (let b as EDouble, let e as EShort):
        return Foundation.pow(b, EDouble(e))
    case (let b as EDouble, let e as ELong):
        return Foundation.pow(b, EDouble(e))
    case (let b as EFloat, let e as EInt):
        return Foundation.pow(EDouble(b), EDouble(e))
    case (let b as EFloat, let e as EByte):
        return Foundation.pow(EDouble(b), EDouble(e))
    case (let b as EFloat, let e as EShort):
        return Foundation.pow(EDouble(b), EDouble(e))
    case (let b as EFloat, let e as ELong):
        return Foundation.pow(EDouble(b), EDouble(e))

    // Integer base with Real exponent -> Real result
    case (let b as EInt, let e as EDouble):
        return Foundation.pow(EDouble(b), e)
    case (let b as EInt, let e as EFloat):
        return Foundation.pow(EDouble(b), EDouble(e))
    case (let b as EByte, let e as EDouble):
        return Foundation.pow(EDouble(b), e)
    case (let b as EByte, let e as EFloat):
        return Foundation.pow(EDouble(b), EDouble(e))
    case (let b as EShort, let e as EDouble):
        return Foundation.pow(EDouble(b), e)
    case (let b as EShort, let e as EFloat):
        return Foundation.pow(EDouble(b), EDouble(e))
    case (let b as ELong, let e as EDouble):
        return Foundation.pow(EDouble(b), e)
    case (let b as ELong, let e as EFloat):
        return Foundation.pow(EDouble(b), EDouble(e))

    // Integer ^ Integer cases -> Integer result (if possible)
    case (let b as EInt, let e as EInt):
        // A negative exponent, or a power too large to compute exactly, gives a Real
        return OCLExactArithmetic.power(b, e, as: ELong.self) ?? Foundation.pow(EDouble(b), EDouble(e))

    case (let b as EByte, let e as EByte):
        return OCLExactArithmetic.power(b, e, as: EInt.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: EInt.self)
    case (let b as EByte, let e as EShort):
        return OCLExactArithmetic.power(b, e, as: EInt.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: EInt.self)
    case (let b as EByte, let e as EInt):
        return OCLExactArithmetic.power(b, e, as: ELong.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: ELong.self)
    case (let b as EShort, let e as EByte):
        return OCLExactArithmetic.power(b, e, as: EInt.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: EInt.self)
    case (let b as EShort, let e as EShort):
        return OCLExactArithmetic.power(b, e, as: EInt.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: EInt.self)
    case (let b as EShort, let e as EInt):
        return OCLExactArithmetic.power(b, e, as: ELong.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: ELong.self)
    case (let b as ELong, let e as EByte):
        return OCLExactArithmetic.power(b, e, as: ELong.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: ELong.self)
    case (let b as ELong, let e as EShort):
        return OCLExactArithmetic.power(b, e, as: ELong.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: ELong.self)
    case (let b as ELong, let e as EInt):
        return OCLExactArithmetic.power(b, e, as: ELong.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: ELong.self)
    case (let b as ELong, let e as ELong):
        return OCLExactArithmetic.power(b, e, as: ELong.self)
            ?? OCLExactArithmetic.truncated(Foundation.pow(EDouble(b), EDouble(e)), as: ELong.self)

    // An EBigInteger operand: the exact power, otherwise the Real power
    case (let b as EBigInteger, let e as EInt):
        if let exact = OCLExactArithmetic.power(b, e) { return exact }
        let baseDouble = Double(b.description) ?? 0
        return Foundation.pow(baseDouble, EDouble(e))
    case (let b as EInt, let e as EBigInteger):
        if let exact = OCLExactArithmetic.power(b, e) { return exact }
        let expDouble = Double(e.description) ?? 0
        return Foundation.pow(EDouble(b), expDouble)
    case (let b as EBigInteger, let e as EBigInteger):
        if let exact = OCLExactArithmetic.power(b, e) { return exact }
        let baseDouble = Double(b.description) ?? 0
        let expDouble = Double(e.description) ?? 0
        return Foundation.pow(baseDouble, expDouble)

    default:
        throw OCLError.invalidArguments(
            "power requires numeric arguments, got \(type(of: base)) and \(type(of: exponent))")
    }
}
