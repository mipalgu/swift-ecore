//
// EcoreNumber.swift
// EMFBase
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
public import BigInt
public import Foundation

/// The kind of number that an Ecore value is.
///
/// Integers of every integer type that an ``EcoreValue`` can be, including ``EBigInteger``,
/// are of the ``integer`` kind; floating point numbers and ``EBigDecimal`` values are of the
/// ``real`` kind. A Boolean is not a number.
public enum EcoreNumberKind: String, Sendable, Hashable, CaseIterable {
    /// An integer: an ``EInt``, ``EByte``, ``EShort``, ``ELong`` or ``EBigInteger``.
    case integer

    /// A real number: an ``EFloat``, ``EDouble`` or ``EBigDecimal``.
    case real
}

/// Classifies, views, parses, rounds, normalises and orders the numbers that Ecore values hold.
///
/// Values of models can be numbers of several Swift types: an attribute of an arbitrary
/// precision type holds an ``EBigInteger`` or an ``EBigDecimal`` beside the fixed-width
/// integers and floating point numbers of other attributes and of expression literals. The
/// functions of this namespace treat all of them alike, without trapping and without losing
/// digits silently:
///
/// - ``kind(of:)`` tells integers from real numbers and from values that are not numbers,
///   and ``isArbitraryPrecision(_:)`` tells the arbitrary precision types from the others;
/// - ``bigInteger(_:)``, ``int(_:)`` and ``bigDecimal(_:)`` view a number exactly, or not at
///   all, and ``double(_:)`` views it as the nearest floating point number;
/// - ``bigInteger(parsing:)`` and ``bigDecimal(parsing:)`` read the exact number of a numeral;
/// - ``bigInteger(rounding:_:)`` and ``normalisedInteger(rounding:_:)`` round a number of any
///   type exactly to an integer under an ``EcoreNumberRoundingRule``;
/// - ``normalised(_:)-(EcoreValue)`` gives an integer the representation that
///   expressions compute with: an `Int` within the range of `Int`, an ``EBigInteger``
///   beyond it;
/// - ``compare(_:_:)`` orders two numbers of any types by their exact values, which
///   ``areEqual(_:_:)`` and ``hash(_:into:)`` agree with.
///
/// ## Values that documents hold
///
/// The readers of model documents give an arbitrary precision attribute value the type that
/// plain type inference gives its text wherever that type represents it faithfully, so that
/// such a value prints, compares, indexes and tests its type as a value of that type does:
///
/// - an ``EBigInteger`` attribute value within the range of `Int` is that `Int`, and one
///   beyond it an ``EBigInteger``; a list holds `Int` values if every value is within that
///   range, and ``EBigInteger`` values otherwise;
/// - an ``EBigDecimal`` attribute value is an `Int` if its text is an integer within the
///   range of `Int`, otherwise a `Double` if the shortest text of the `Double` denotes
///   exactly the number written, otherwise an ``EBigDecimal`` if a decimal number holds it
///   exactly, including an integer beyond the range of `Int`, which thus stays a real
///   number; a list holds `Int`, `Double` or ``EBigDecimal`` values, the first of these that
///   represents every value faithfully.
///
/// A text that no number represents faithfully stays a `String`, which validation reports.
/// Default values and the Ecore factory keep their own types.
///
/// ## Expressions
///
/// Expressions normalise only the results that a fixed-width type cannot hold: an operation
/// on fixed-width integers that overflows gives the exact result in the form of
/// ``normalised(_:)-(EcoreValue)``. A result that involves an ``EBigInteger`` operand stays
/// an ``EBigInteger`` even within the range of `Int`, and every other result keeps the type
/// of its operands. The documentation of each operation of the OCL module states the type of
/// its result.
public enum EcoreNumber: Sendable {
    /// The kind of number that a value is.
    ///
    /// - Parameter value: The value.
    /// - Returns: ``EcoreNumberKind/integer`` for an integer of any integer type,
    ///   ``EcoreNumberKind/real`` for a floating point or decimal number, or `nil` for any
    ///   other value, including a Boolean and a list of numbers.
    public static func kind(of value: any EcoreValue) -> EcoreNumberKind? {
        let type = Swift.type(of: value)
        if type == EInt.self || type == ELong.self || type == EBigInteger.self || type == EShort.self || type == EByte.self {
            return .integer
        }
        if type == EDouble.self || type == EBigDecimal.self || type == EFloat.self { return .real }
        return nil
    }

    /// Whether a value is a number of an arbitrary precision type.
    ///
    /// The test looks at the type of the value only, so that it is cheap enough for every
    /// value that an expression computes with.
    ///
    /// - Parameter value: The value.
    /// - Returns: `true` for an ``EBigInteger`` or an ``EBigDecimal``, whatever its value, and
    ///   `false` for any other value, including a list of such numbers.
    public static func isArbitraryPrecision(_ value: any EcoreValue) -> Bool {
        let type = Swift.type(of: value)
        return type == EBigInteger.self || type == EBigDecimal.self
    }

    /// The arbitrary precision integer that an integer numeral denotes.
    ///
    /// The numeral is an optional sign followed by one or more ASCII decimal digits, as
    /// `java.math.BigInteger` writes and reads integers, so that `+7`, `-0` and `007` are
    /// integers of any magnitude. Any other text, such as one with white space, a decimal
    /// point, an exponent or a second sign, denotes no integer.
    ///
    /// - Parameter text: The numeral.
    /// - Returns: The integer, or `nil` if the text is not an integer numeral.
    public static func bigInteger(parsing text: String) -> EBigInteger? {
        EcoreTypeConverter.exactBigInteger(from: text)
    }

    /// The decimal number that a decimal numeral denotes exactly.
    ///
    /// The numeral is an optional sign, ASCII decimal digits with an optional decimal point
    /// and at least one digit, and an optional exponent of `e` or `E`, an optional sign and
    /// digits, as `java.math.BigDecimal` writes and reads numbers. A decimal number keeps
    /// neither the scale of the numeral nor the sign of zero, so `1.50` reads as `1.5` and
    /// `-0.0` as `0`.
    ///
    /// - Parameter text: The numeral.
    /// - Returns: The decimal number, or `nil` if the text is not a decimal numeral or a
    ///   decimal number cannot hold its value exactly, as for a numeral with more significant
    ///   digits than a decimal number has.
    public static func bigDecimal(parsing text: String) -> EBigDecimal? {
        EcoreTypeConverter.exactBigDecimal(from: text)
    }

    /// The exact value of an integer as an arbitrary precision integer.
    ///
    /// - Parameter value: The value.
    /// - Returns: The integer that an integer of any integer type holds, or `nil` for a real
    ///   number, even one without a fraction, and for any value that is not a number.
    public static func bigInteger(_ value: any EcoreValue) -> EBigInteger? {
        switch value {
        case let int as EInt: return EBigInteger(int)
        case let byte as EByte: return EBigInteger(byte)
        case let short as EShort: return EBigInteger(short)
        case let long as ELong: return EBigInteger(long)
        case let big as EBigInteger: return big
        default: return nil
        }
    }

    /// The exact value of an integer as an `Int`.
    ///
    /// Use this view wherever an integer serves as an index, a count or a level, so that an
    /// integer of any integer type is accepted and one beyond the range of `Int` is refused
    /// rather than truncated or trapped.
    ///
    /// - Parameter value: The value.
    /// - Returns: The `Int` that holds the integer exactly, or `nil` for an integer beyond the
    ///   range of `Int`, for a real number, even one without a fraction, and for any value
    ///   that is not a number.
    public static func int(_ value: any EcoreValue) -> Int? {
        switch value {
        case let int as EInt: return int
        case let byte as EByte: return Int(byte)
        case let short as EShort: return Int(short)
        case let long as ELong: return Int(exactly: long)
        case let big as EBigInteger: return Int(exactly: big)
        default: return nil
        }
    }

    /// The exact value of a number as a decimal number.
    ///
    /// - Parameter value: The value.
    /// - Returns: An ``EBigDecimal`` itself, or the decimal number that holds an integer
    ///   exactly; `nil` for an integer with more significant digits than a decimal number
    ///   holds, for a floating point number, whose binary value a decimal number does not hold
    ///   in general, and for any value that is not a number.
    public static func bigDecimal(_ value: any EcoreValue) -> EBigDecimal? {
        if let decimal = value as? EBigDecimal { return decimal }
        if let int = Self.int(value) { return EBigDecimal(int) }
        return bigInteger(value).flatMap { EcoreTypeConverter.exactBigDecimal(from: $0.description) }
    }

    /// The decimal number nearest to a binary floating point number.
    ///
    /// A decimal number holds a binary floating point number only approximately in general,
    /// and only within its own, narrower range of magnitudes; this conversion rounds the
    /// number to the decimal number nearest to it within that range, as decimal arithmetic
    /// with a floating point operand does, and refuses any other number rather than trapping
    /// or giving a decimal number that is not a number value.
    ///
    /// - Parameter double: The floating point number.
    /// - Returns: The decimal number, or `nil` if the floating point number is not finite or
    ///   its magnitude is beyond the range of decimal numbers.
    package static func bigDecimal(converting double: Double) -> EBigDecimal? {
        guard double.isFinite else { return nil }
        let decimal = EBigDecimal(double)
        guard !decimal.isNaN, decimal.isZero == double.isZero else { return nil }
        return decimal
    }

    /// The value of a number as the nearest floating point number.
    ///
    /// The view is exact for an `EFloat` and an `EDouble`, and for integers and decimal numbers
    /// that a `Double` holds; any other number is rounded to the nearest `Double`, and one
    /// beyond the range of `Double` becomes an infinity.
    ///
    /// - Parameter value: The value.
    /// - Returns: The nearest `Double`, or `nil` for any value that is not a number.
    public static func double(_ value: any EcoreValue) -> Double? {
        switch value {
        case let double as EDouble: return double
        case let float as EFloat: return Double(float)
        case let decimal as EBigDecimal: return Double(decimal.description) ?? .nan
        case let int as EInt: return Double(int)
        case let byte as EByte: return Double(byte)
        case let short as EShort: return Double(short)
        case let long as ELong: return Double(long)
        case let big as EBigInteger: return Double(big.description) ?? (big.signum() < 0 ? -.infinity : .infinity)
        default: return nil
        }
    }

    /// The representation of a value that expressions compute with.
    ///
    /// An ``EBigInteger`` within the range of `Int` becomes that `Int`, and a list of
    /// ``EBigInteger`` values becomes a list of `Int` values if every one of them is within
    /// that range. Every other value, including an ``EBigInteger`` beyond the range of `Int`,
    /// an integer of another fixed-width type and a real number, is returned as it is.
    ///
    /// - Parameter value: The value.
    /// - Returns: The normalised value.
    public static func normalised(_ value: any EcoreValue) -> any EcoreValue {
        switch value {
        case let big as EBigInteger: return Int(exactly: big) ?? big
        case let integers as [EBigInteger]: return normalised(integers)
        default: return value
        }
    }

    /// The representation of a list of arbitrary precision integers that expressions compute with.
    ///
    /// - Parameter integers: The integers.
    /// - Returns: The list of `Int` values that hold the integers if every one of them is
    ///   within the range of `Int`, otherwise the integers as they are.
    public static func normalised(_ integers: [EBigInteger]) -> any EcoreValue {
        var ints: [Int] = []
        ints.reserveCapacity(integers.count)
        for integer in integers {
            guard let int = Int(exactly: integer) else { return integers }
            ints.append(int)
        }
        return ints
    }

    /// Orders two numbers of any types by their exact values.
    ///
    /// Every pair of numbers orders exactly, whatever their types: an integer with more
    /// digits than a `Double` holds orders with a `Double` by its own value, and a decimal
    /// number orders with a binary floating point number by the exact binary value, so that
    /// the decimal number `0.1` is less than the `Double` nearest to it. An infinity is
    /// greater, or less, than every finite number. The order is a total order of the numbers
    /// that are number values, which ``areEqual(_:_:)`` and ``hash(_:into:)`` agree with.
    ///
    /// - Parameters:
    ///   - lhs: The first value.
    ///   - rhs: The second value.
    /// - Returns: `.orderedAscending` if the first number is less than the second,
    ///   `.orderedSame` if they are equal, `.orderedDescending` if it is greater, or `nil`
    ///   if either value is not a number or is not a number value (NaN).
    public static func compare(_ lhs: any EcoreValue, _ rhs: any EcoreValue) -> ComparisonResult? {
        guard let leftKind = kind(of: lhs), let rightKind = kind(of: rhs) else { return nil }
        if leftKind == .integer, rightKind == .integer {
            if let l = int(lhs), let r = int(rhs) { return order(l, r) }
            guard let l = bigInteger(lhs), let r = bigInteger(rhs) else { return nil }
            return order(l, r)
        }
        switch (binaryValue(of: lhs), binaryValue(of: rhs)) {
        case (let l?, let r?):
            guard !l.isNaN, !r.isNaN else { return nil }
            return order(l, r)
        case (let l?, nil):
            return order(rhs, binary: l).map(reversed)
        case (nil, let r?):
            return order(lhs, binary: r)
        case (nil, nil):
            break
        }
        if let l = bigDecimal(lhs), let r = bigDecimal(rhs) {
            guard !l.isNaN, !r.isNaN else { return nil }
            return order(l, r)
        }
        if let big = lhs as? EBigInteger, let decimal = rhs as? EBigDecimal { return order(big, decimal) }
        if let decimal = lhs as? EBigDecimal, let big = rhs as? EBigInteger {
            return order(big, decimal).map(reversed)
        }
        return nil
    }

    /// The value of a binary floating point number.
    ///
    /// - Parameter value: The value.
    /// - Returns: The `Double` that holds an ``EFloat`` or an ``EDouble`` exactly, or `nil`
    ///   for any other value.
    static func binaryValue(of value: any EcoreValue) -> Double? {
        switch value {
        case let double as EDouble: return double
        case let float as EFloat: return Double(float)
        default: return nil
        }
    }

    /// The largest magnitude up to which every integer is a `Double`.
    static let exactDoubleIntegers: UInt64 = 1 << (Double.significandBitCount + 1)

    /// The exact order of an integer or a decimal number and a binary floating point number.
    ///
    /// - Parameters:
    ///   - value: The integer or decimal number.
    ///   - double: The floating point number.
    /// - Returns: The order of the numbers, or `nil` if either is not a number value (NaN).
    static func order(_ value: any EcoreValue, binary double: Double) -> ComparisonResult? {
        guard !double.isNaN else { return nil }
        if let int = int(value), UInt64(int.magnitude) <= exactDoubleIntegers { return order(Double(int), double) }
        let numerator: EBigInteger, scale: Int
        if let big = bigInteger(value) {
            (numerator, scale) = (big, 0)
        } else if let decimal = value as? EBigDecimal, let parts = scaledParts(of: decimal) {
            (numerator, scale) = parts
        } else {
            return nil
        }
        guard double.isFinite else { return double < 0 ? .orderedDescending : .orderedAscending }
        let (significand, power) = binaryParts(of: double)
        var left = numerator
        var right = significand * EBigInteger(10).power(scale)
        if power >= 0 { right <<= power } else { left <<= -power }
        return order(left, right)
    }

    /// The exact binary parts of a finite floating point number.
    ///
    /// - Parameter double: The number.
    /// - Returns: The integer significand, with the sign of the number, and the power of two
    ///   that it is scaled by.
    static func binaryParts(of double: Double) -> (significand: EBigInteger, power: Int) {
        let bits = EBigInteger(double.significandBitPattern)
        let isNormal = double.isNormal
        let significand = isNormal ? bits | (EBigInteger(1) << Double.significandBitCount) : bits
        let exponent = isNormal ? Int(double.exponent) : Int(Double.leastNormalMagnitude.exponent)
        return (double.sign == .minus ? -significand : significand, exponent - Double.significandBitCount)
    }

    /// The exact parts of a decimal number.
    ///
    /// - Parameter decimal: The decimal number.
    /// - Returns: The integer of all digits of the number, with its sign, and the number of
    ///   them that follow the decimal point, or `nil` if the decimal number is not a number
    ///   value (NaN).
    package static func scaledParts(of decimal: EBigDecimal) -> (numerator: EBigInteger, scale: Int)? {
        guard !decimal.isNaN else { return nil }
        let parts = decimal.description.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let fraction = parts.count > 1 ? parts[1] : ""
        guard let whole = parts.first, let numerator = EcoreTypeConverter.exactBigInteger(from: String(whole) + fraction)
        else { return nil }
        return (numerator, fraction.count)
    }

    /// The order of two comparable values.
    ///
    /// - Parameters:
    ///   - lhs: The first value.
    ///   - rhs: The second value.
    /// - Returns: The order of the values.
    static func order<Value: Comparable>(_ lhs: Value, _ rhs: Value) -> ComparisonResult {
        lhs < rhs ? .orderedAscending : lhs == rhs ? .orderedSame : .orderedDescending
    }

    /// The reverse of an order.
    ///
    /// - Parameter order: The order of two values.
    /// - Returns: The order of the same values the other way round.
    static func reversed(_ order: ComparisonResult) -> ComparisonResult {
        switch order {
        case .orderedAscending: return .orderedDescending
        case .orderedDescending: return .orderedAscending
        case .orderedSame: return .orderedSame
        }
    }

    /// The exact order of an integer and a decimal number.
    ///
    /// The decimal number is split into its integer part, which the text of a decimal number
    /// holds in full, and whether it has a fraction, so that the integer need not be held by
    /// a decimal number.
    ///
    /// - Parameters:
    ///   - integer: The integer.
    ///   - decimal: The decimal number.
    /// - Returns: The order of the integer and the decimal number, or `nil` if the decimal
    ///   number is not a number value (NaN).
    static func order(_ integer: EBigInteger, _ decimal: EBigDecimal) -> ComparisonResult? {
        guard let (truncated, hasFraction) = integerPart(of: decimal) else { return nil }
        guard integer == truncated else { return order(integer, truncated) }
        guard hasFraction else { return .orderedSame }
        return decimal.sign == .minus ? .orderedDescending : .orderedAscending
    }

    /// The integer part of a decimal number.
    ///
    /// The text of a decimal number holds all of its digits, so that its integer part is
    /// exact however many digits it has.
    ///
    /// - Parameter decimal: The decimal number.
    /// - Returns: The number truncated towards zero, and whether it has a fraction, or `nil`
    ///   if the decimal number is not a number value (NaN).
    package static func integerPart(of decimal: EBigDecimal) -> (truncated: EBigInteger, hasFraction: Bool)? {
        guard !decimal.isNaN else { return nil }
        let parts = decimal.description.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard let whole = parts.first, let truncated = EcoreTypeConverter.exactBigInteger(from: String(whole))
        else { return nil }
        return (truncated, parts.count > 1 && parts[1].contains { $0 != "0" })
    }
}
