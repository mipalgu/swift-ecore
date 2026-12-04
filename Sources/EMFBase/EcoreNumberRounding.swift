//
// EcoreNumberRounding.swift
// EMFBase
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
public import BigInt
import Foundation

/// A rule by which a number rounds to an integer.
///
/// The rules that round to the nearest integer differ only in how they break a tie, the case
/// of a number exactly halfway between two integers.
public enum EcoreNumberRoundingRule: String, Sendable, Hashable, CaseIterable {
    /// Rounds towards negative infinity, to the largest integer not greater than the number,
    /// as a floor function does.
    case down

    /// Rounds towards positive infinity, to the smallest integer not less than the number,
    /// as a ceiling function does.
    case up

    /// Rounds towards zero, dropping the fraction of the number.
    case towardZero

    /// Rounds away from zero, to the next integer of larger magnitude.
    case awayFromZero

    /// Rounds to the nearest integer, a tie going to the integer of larger magnitude, so that
    /// `2.5` rounds to `3` and `-2.5` to `-3`, as the AQL `round` operation does.
    case toNearestOrAwayFromZero

    /// Rounds to the nearest integer, a tie going to the larger integer, so that `2.5` rounds
    /// to `3` and `-2.5` to `-2`, as the OCL `round` operation does.
    case toNearestOrUp

    /// Rounds to the nearest integer, a tie going to the even integer, so that `2.5` rounds
    /// to `2` and `3.5` to `4`.
    case toNearestOrEven

    /// The rule of the standard library that rounds a floating point number alike.
    ///
    /// `nil` for ``toNearestOrUp``, which the standard library has no rule for.
    var floatingPointRule: FloatingPointRoundingRule? {
        switch self {
        case .down: return .down
        case .up: return .up
        case .towardZero: return .towardZero
        case .awayFromZero: return .awayFromZero
        case .toNearestOrAwayFromZero: return .toNearestOrAwayFromZero
        case .toNearestOrEven: return .toNearestOrEven
        case .toNearestOrUp: return nil
        }
    }
}

/// An error of an operation on an Ecore number.
public enum EcoreNumberError: Error, Sendable, Hashable, CustomStringConvertible {
    /// The value is not a number.
    ///
    /// The associated value describes the value.
    case notANumber(String)

    /// The number is not finite: an infinity, or not a number value (NaN).
    ///
    /// The associated value describes the number.
    case notFinite(String)

    /// A description of the error that names the value.
    public var description: String {
        switch self {
        case .notANumber(let value): return "\(value) is not a number"
        case .notFinite(let value): return "\(value) is not a finite number"
        }
    }
}

extension EcoreNumber {
    /// The integer that a number rounds to, exactly, as an arbitrary precision integer.
    ///
    /// A number of any type rounds by its exact value: a floating point number by its binary
    /// value, however large, and a decimal number by all of its digits. An integer of any
    /// integer type is its own result under every rule. The result is an ``EBigInteger``
    /// even if it lies within the range of `Int`; ``normalisedInteger(rounding:_:)`` gives
    /// the normalised result instead.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - rule: The rule by which the number rounds.
    /// - Returns: The integer.
    /// - Throws: ``EcoreNumberError/notFinite(_:)`` for an infinity or a value that is not a
    ///   number value (NaN), and ``EcoreNumberError/notANumber(_:)`` for a value that is not a
    ///   number.
    public static func bigInteger(rounding value: any EcoreValue, _ rule: EcoreNumberRoundingRule) throws -> EBigInteger {
        if let integer = bigInteger(value) { return integer }
        let numerator: EBigInteger, denominator: EBigInteger
        if let double = binaryValue(of: value) {
            guard double.isFinite else { throw EcoreNumberError.notFinite("\(value)") }
            if let int = roundedInt(double, rule) { return EBigInteger(int) }
            let (significand, power) = binaryParts(of: double)
            guard power < 0 else { return significand << power }
            (numerator, denominator) = (significand, EBigInteger(1) << -power)
        } else if let decimal = value as? EBigDecimal {
            guard let (digits, scale) = scaledParts(of: decimal) else { throw EcoreNumberError.notFinite("\(value)") }
            (numerator, denominator) = (digits, EBigInteger(10).power(scale))
        } else {
            throw EcoreNumberError.notANumber("\(value)")
        }
        return rounded(numerator, dividedBy: denominator, rule)
    }

    /// The integer that a number rounds to, exactly, in normalised form.
    ///
    /// The number rounds as ``bigInteger(rounding:_:)`` rounds it, and the result is
    /// normalised as ``normalised(_:)-(EcoreValue)`` normalises an integer: an `Int` within
    /// the range of `Int`, and an ``EBigInteger`` beyond it, whatever the type of the number.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - rule: The rule by which the number rounds.
    /// - Returns: The `Int` or ``EBigInteger``.
    /// - Throws: ``EcoreNumberError/notFinite(_:)`` for an infinity or a value that is not a
    ///   number value (NaN), and ``EcoreNumberError/notANumber(_:)`` for a value that is not a
    ///   number.
    public static func normalisedInteger(rounding value: any EcoreValue, _ rule: EcoreNumberRoundingRule) throws -> any EcoreValue {
        if let int = int(value) { return int }
        if let double = binaryValue(of: value), let int = roundedInt(double, rule) { return int }
        return normalised(try bigInteger(rounding: value, rule))
    }

    /// The magnitude below which a floating point number rounds to an `Int` directly.
    ///
    /// It is half the magnitude of `Int.min`, whatever the width of `Int`, so that every
    /// number of smaller magnitude rounds, by any rule, to an integer well within the range
    /// of `Int`. A number of this magnitude or more rounds exactly as an ``EBigInteger``.
    static let roundedIntLimit = Double(Int.max / 2 + 1)

    /// The `Int` that a floating point number of moderate magnitude rounds to.
    ///
    /// - Parameters:
    ///   - value: The number.
    ///   - rule: The rule by which the number rounds.
    /// - Returns: The integer, or `nil` if the magnitude of the number is not less than
    ///   ``roundedIntLimit`` or the number is not finite.
    static func roundedInt(_ value: Double, _ rule: EcoreNumberRoundingRule) -> Int? {
        guard Swift.abs(value) < roundedIntLimit else { return nil }
        if let standard = rule.floatingPointRule { return Int(exactly: value.rounded(standard)) }
        let truncated = value.rounded(.towardZero)
        switch value - truncated {
        case 0.5: return Int(exactly: truncated + 1)
        case -0.5: return Int(exactly: truncated)
        default: return Int(exactly: value.rounded(.toNearestOrAwayFromZero))
        }
    }

    /// The integer that an exact fraction rounds to.
    ///
    /// - Parameters:
    ///   - numerator: The numerator, with the sign of the fraction.
    ///   - denominator: The positive denominator.
    ///   - rule: The rule by which the fraction rounds.
    /// - Returns: The integer.
    static func rounded(_ numerator: EBigInteger, dividedBy denominator: EBigInteger, _ rule: EcoreNumberRoundingRule) -> EBigInteger {
        let isNegative = numerator.signum() < 0
        let divisor = denominator.magnitude
        let (quotient, remainder) = numerator.magnitude.quotientAndRemainder(dividingBy: divisor)
        guard !remainder.isZero else { return isNegative ? -EBigInteger(quotient) : EBigInteger(quotient) }
        let twice = remainder << 1
        let isAway: Bool
        switch rule {
        case .down: isAway = isNegative
        case .up: isAway = !isNegative
        case .towardZero: isAway = false
        case .awayFromZero: isAway = true
        case .toNearestOrAwayFromZero: isAway = twice >= divisor
        case .toNearestOrUp: isAway = twice > divisor || (twice == divisor && !isNegative)
        case .toNearestOrEven: isAway = twice > divisor || (twice == divisor && !(quotient % 2).isZero)
        }
        let magnitude = EBigInteger(isAway ? quotient + 1 : quotient)
        return isNegative ? -magnitude : magnitude
    }
}
