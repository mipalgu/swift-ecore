//
// OCLExactArithmetic.swift
// OCL
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
public import EMFBase
import Foundation

/// Computes with numbers of mixed types exactly, and never traps.
///
/// Integers of any two integer types combine exactly: fixed-width integers as the wider of
/// their types, giving the exact result normalised as ``EcoreNumber`` describes if it
/// overflows that type, and any integer with an ``EBigInteger`` as an ``EBigInteger``. An
/// ``EBigDecimal`` combines with an integer or another ``EBigDecimal`` exactly, and an
/// operation whose exact result an ``EBigDecimal`` cannot hold reports an error. A binary
/// floating point operand promotes the other operand as addition does: to an ``EBigDecimal``
/// beside a decimal number, otherwise to an ``EDouble`` beside an ``EDouble`` and to an
/// ``EFloat`` beside an ``EFloat``, so that such results round as floating point arithmetic does.
///
/// A floating point operand that a decimal number cannot hold, such as an infinity, a value
/// that is not a number value (NaN) or a magnitude beyond the range of decimal numbers, and
/// a result beyond that range, give the ``EDouble`` that IEEE floating point arithmetic gives
/// for the `Double` values of the operands.
@usableFromInline
enum OCLExactArithmetic {
    /// The largest number of bits that an exact power may have.
    ///
    /// A power of an integer that would have more bits is computed as a floating point
    /// number, as powers of other integers are.
    @usableFromInline
    static let maximumPowerBits = 1 << 20

    /// The exact value of an integer that an `Int` holds.
    ///
    /// - Parameter value: The value, such as a string index.
    /// - Returns: The `Int`, or `nil` if the value is not an integer within the range of `Int`.
    @usableFromInline
    static func int(_ value: any EcoreValue) -> Int? {
        if let int = value as? Int { return int }
        guard let big = value as? BigInt else { return nil }
        return Int(exactly: big)
    }

    // MARK: - Fixed-width integers

    /// The sum of two fixed-width integers.
    ///
    /// - Parameters:
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The sum, of the type of the operands, or the normalised exact sum if it
    ///   overflows that type.
    @usableFromInline
    static func sum<Integer: FixedWidthInteger & EcoreValue>(_ left: Integer, _ right: Integer) -> any EcoreValue {
        let (value, overflow) = left.addingReportingOverflow(right)
        return overflow ? EcoreNumber.normalised(BigInt(left) + BigInt(right)) : value
    }

    /// The difference of two fixed-width integers.
    ///
    /// - Parameters:
    ///   - left: The minuend.
    ///   - right: The subtrahend.
    /// - Returns: The difference, of the type of the operands, or the normalised exact
    ///   difference if it overflows that type.
    @usableFromInline
    static func difference<Integer: FixedWidthInteger & EcoreValue>(_ left: Integer, _ right: Integer) -> any EcoreValue {
        let (value, overflow) = left.subtractingReportingOverflow(right)
        return overflow ? EcoreNumber.normalised(BigInt(left) - BigInt(right)) : value
    }

    /// The product of two fixed-width integers.
    ///
    /// - Parameters:
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The product, of the type of the operands, or the normalised exact product
    ///   if it overflows that type.
    @usableFromInline
    static func product<Integer: FixedWidthInteger & EcoreValue>(_ left: Integer, _ right: Integer) -> any EcoreValue {
        let (value, overflow) = left.multipliedReportingOverflow(by: right)
        return overflow ? EcoreNumber.normalised(BigInt(left) * BigInt(right)) : value
    }

    /// The quotient of two fixed-width integers, truncated towards zero.
    ///
    /// - Parameters:
    ///   - left: The dividend.
    ///   - right: The divisor, which is not zero.
    /// - Returns: The quotient, of the type of the operands, or the normalised exact quotient
    ///   if it overflows that type, as the smallest integer divided by -1 does.
    @usableFromInline
    static func quotient<Integer: FixedWidthInteger & EcoreValue>(_ left: Integer, _ right: Integer) -> any EcoreValue {
        let (value, overflow) = left.dividedReportingOverflow(by: right)
        return overflow ? EcoreNumber.normalised(BigInt(left) / BigInt(right)) : value
    }

    /// The remainder of dividing two fixed-width integers.
    ///
    /// - Parameters:
    ///   - left: The dividend.
    ///   - right: The divisor, which is not zero.
    /// - Returns: The remainder, with the sign of the dividend and of the type of the operands;
    ///   zero for the smallest integer divided by -1.
    @usableFromInline
    static func remainder<Integer: FixedWidthInteger & EcoreValue>(_ left: Integer, _ right: Integer) -> any EcoreValue {
        left.remainderReportingOverflow(dividingBy: right).partialValue
    }

    /// The negation of a fixed-width integer.
    ///
    /// - Parameter value: The integer.
    /// - Returns: The negation, of the type of the integer, or the normalised exact negation
    ///   of the smallest integer of that type.
    @usableFromInline
    static func negation<Integer: FixedWidthInteger & EcoreValue>(_ value: Integer) -> any EcoreValue {
        difference(Integer.zero, value)
    }

    /// The absolute value of a fixed-width integer.
    ///
    /// - Parameter value: The integer.
    /// - Returns: The absolute value, of the type of the integer, or the normalised exact
    ///   absolute value of the smallest integer of that type.
    @usableFromInline
    static func magnitude<Integer: FixedWidthInteger & EcoreValue>(_ value: Integer) -> any EcoreValue {
        value < 0 ? negation(value) : value
    }

    /// The exact power of two integers, of a fixed-width type if it holds the power.
    ///
    /// - Parameters:
    ///   - base: The base.
    ///   - exponent: The exponent.
    ///   - type: The type of the result if it holds the power.
    /// - Returns: The power for a non-negative exponent whose result has at most
    ///   ``maximumPowerBits`` bits, as the given type if it holds the power and normalised
    ///   otherwise, or `nil` for any other exponent.
    @usableFromInline
    static func power<Result: FixedWidthInteger & EcoreValue>(
        _ base: some BinaryInteger, _ exponent: some BinaryInteger, as type: Result.Type
    ) -> (any EcoreValue)? {
        guard let exact = integerPower(BigInt(base), BigInt(exponent)) else { return nil }
        return Result(exactly: exact) ?? EcoreNumber.normalised(exact)
    }

    /// The integer that a floating point power truncates to, as integer powers with a
    /// negative exponent give it.
    ///
    /// - Parameters:
    ///   - real: The floating point power.
    ///   - type: The type of the integer.
    /// - Returns: The power truncated towards zero as the given type if that type holds it,
    ///   otherwise the floating point power itself.
    @usableFromInline
    static func truncated<Result: FixedWidthInteger & EcoreValue>(_ real: Double, as type: Result.Type) -> any EcoreValue {
        Result(exactly: real.rounded(.towardZero)) ?? real
    }

    /// Whether two values are both numbers.
    ///
    /// - Parameters:
    ///   - left: The first value.
    ///   - right: The second value.
    /// - Returns: `true` if both values are numbers of any numeric type, including values
    ///   that are not number values (NaN), otherwise `false`.
    @usableFromInline
    static func areNumbers(_ left: any EcoreValue, _ right: any EcoreValue) -> Bool {
        EcoreNumber.kind(of: left) != nil && EcoreNumber.kind(of: right) != nil
    }

    // MARK: - Rounding to integers

    /// The `Integer` that a real number rounds to.
    ///
    /// The number rounds exactly, as ``EcoreNumber/bigInteger(rounding:_:)`` rounds it.
    ///
    /// - Parameters:
    ///   - value: The real number.
    ///   - rule: The rule by which the number rounds.
    ///   - operation: The name of the operation, which errors report.
    /// - Returns: The integer.
    /// - Throws: ``OCLError/invalidArguments(_:)`` if the value is not a real number, is not
    ///   finite, or rounds to an integer beyond the range of `Int`.
    @usableFromInline
    static func integral(_ value: any EcoreValue, _ rule: EcoreNumberRoundingRule, operation: String) throws -> Int {
        guard EcoreNumber.kind(of: value) == .real else {
            throw OCLError.invalidArguments("\(operation) requires a Real value, got \(type(of: value))")
        }
        let rounded: any EcoreValue
        do {
            rounded = try EcoreNumber.normalisedInteger(rounding: value, rule)
        } catch {
            throw OCLError.invalidArguments("\(operation) of \(value) is not an Integer: \(error)")
        }
        guard let int = rounded as? Int else {
            throw OCLError.invalidArguments("\(operation) of \(value) is not within the range of Integer")
        }
        return int
    }

    // MARK: - Operations

    /// An arithmetic operation on two numbers.
    @usableFromInline
    enum Arithmetic: String, Sendable {
        /// The sum.
        case sum
        /// The difference.
        case difference
        /// The product.
        case product
        /// The quotient, which for integers is truncated towards zero.
        case quotient
        /// The remainder of integer division, with the sign of the dividend.
        case remainder
    }

    /// The result of an arithmetic operation on two numbers of any types.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The result as ``OCLExactArithmetic`` describes it, or `nil` if either operand
    ///   is not a number, or the operation is a remainder and an operand is not an integer.
    /// - Throws: ``OCLError/divisionByZero`` for a zero divisor, and
    ///   ``OCLError/invalidArguments(_:)`` if an ``EBigDecimal`` cannot hold the exact result
    ///   of an operation without a floating point operand.
    @usableFromInline
    static func combine(_ operation: Arithmetic, _ left: any EcoreValue, _ right: any EcoreValue) throws -> (any EcoreValue)? {
        guard let leftKind = EcoreNumber.kind(of: left), let rightKind = EcoreNumber.kind(of: right) else { return nil }
        if leftKind == .integer, rightKind == .integer { return try integers(operation, left, right) }
        guard operation != .remainder else { return nil }
        switch (left, right) {
        case (is EDouble, is EBigDecimal), (is EFloat, is EBigDecimal), (is EBigDecimal, is EDouble), (is EBigDecimal, is EFloat):
            return try promoted(operation, left, right)
        case (is EDouble, _), (_, is EDouble):
            guard let l = EcoreNumber.double(left), let r = EcoreNumber.double(right) else { return nil }
            return try real(operation, l, r)
        case (is EFloat, _), (_, is EFloat):
            guard let l = float(left), let r = float(right) else { return nil }
            return try real(operation, l, r)
        default:
            return try exactDecimal(operation, left, right)
        }
    }

    /// The result of an arithmetic operation on two integers of any integer types.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The exact result, or `nil` if an operand is not an integer.
    /// - Throws: ``OCLError/divisionByZero`` for a zero divisor.
    @usableFromInline
    static func integers(_ operation: Arithmetic, _ left: any EcoreValue, _ right: any EcoreValue) throws -> (any EcoreValue)? {
        if left is EBigInteger || right is EBigInteger {
            guard let l = EcoreNumber.bigInteger(left), let r = EcoreNumber.bigInteger(right) else { return nil }
            switch operation {
            case .sum: return l + r
            case .difference: return l - r
            case .product: return l * r
            case .quotient, .remainder:
                guard !r.isZero else { throw OCLError.divisionByZero }
                return operation == .quotient ? l / r : l % r
            }
        }
        guard let l = fixedWidth(left), let r = fixedWidth(right) else { return nil }
        switch Swift.max(l.width, r.width) {
        case EByte.bitWidth:
            return try fixedWidth(operation, EByte(truncatingIfNeeded: l.value), EByte(truncatingIfNeeded: r.value))
        case EShort.bitWidth:
            return try fixedWidth(operation, EShort(truncatingIfNeeded: l.value), EShort(truncatingIfNeeded: r.value))
        case _ where left is ELong || right is ELong:
            return try fixedWidth(operation, l.value, r.value)
        default:
            return try fixedWidth(operation, EInt(truncatingIfNeeded: l.value), EInt(truncatingIfNeeded: r.value))
        }
    }

    /// The value and bit width of a fixed-width integer.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value of an ``EByte``, ``EShort``, ``EInt`` or ``ELong`` and the bit
    ///   width of its type, or `nil` for any other value.
    @usableFromInline
    static func fixedWidth(_ value: any EcoreValue) -> (value: ELong, width: Int)? {
        switch value {
        case let int as EInt: return (ELong(int), EInt.bitWidth)
        case let long as ELong: return (long, ELong.bitWidth)
        case let short as EShort: return (ELong(short), EShort.bitWidth)
        case let byte as EByte: return (ELong(byte), EByte.bitWidth)
        default: return nil
        }
    }

    /// The result of an arithmetic operation on two fixed-width integers of the same type.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The result, of the type of the operands, or the normalised exact result if
    ///   it overflows that type.
    /// - Throws: ``OCLError/divisionByZero`` for a zero divisor.
    @usableFromInline
    static func fixedWidth<Integer: FixedWidthInteger & EcoreValue>(
        _ operation: Arithmetic, _ left: Integer, _ right: Integer
    ) throws -> any EcoreValue {
        switch operation {
        case .sum: return sum(left, right)
        case .difference: return difference(left, right)
        case .product: return product(left, right)
        case .quotient:
            guard right != 0 else { throw OCLError.divisionByZero }
            return quotient(left, right)
        case .remainder:
            guard right != 0 else { throw OCLError.divisionByZero }
            return remainder(left, right)
        }
    }

    /// The exact result of an arithmetic operation on two numbers that are integers or
    /// decimal numbers, at least one of which is a decimal number.
    ///
    /// - Parameters:
    ///   - operation: The operation, which is not a remainder.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The exact result.
    /// - Throws: ``OCLError/divisionByZero`` for a zero divisor, and
    ///   ``OCLError/invalidArguments(_:)`` if an ``EBigDecimal`` cannot hold an operand or the
    ///   exact result.
    @usableFromInline
    static func exactDecimal(_ operation: Arithmetic, _ left: any EcoreValue, _ right: any EcoreValue) throws -> EBigDecimal {
        guard let l = scaled(left), let r = scaled(right) else {
            throw OCLError.invalidArguments("The \(operation.rawValue) of \(left) and \(right) is not a number")
        }
        let digits: BigInt, scale: Int
        switch operation {
        case .sum, .difference:
            let common = Swift.max(l.scale, r.scale)
            let a = l.digits * BigInt(10).power(common - l.scale), b = r.digits * BigInt(10).power(common - r.scale)
            (digits, scale) = (operation == .sum ? a + b : a - b, common)
        case .product:
            (digits, scale) = (l.digits * r.digits, l.scale + r.scale)
        case .quotient, .remainder:
            guard !r.digits.isZero else { throw OCLError.divisionByZero }
            guard let quotient = decimalQuotient(l.digits, r.digits) else {
                throw OCLError.invalidArguments(
                    "The \(operation.rawValue) of \(left) and \(right) has no exact decimal value")
            }
            (digits, scale) = (quotient.digits, quotient.scale + l.scale - r.scale)
        }
        guard let result = EcoreNumber.bigDecimal(parsing: "\(digits)e\(-scale)") else {
            throw OCLError.invalidArguments(
                "The \(operation.rawValue) of \(left) and \(right) has more digits than an EBigDecimal holds")
        }
        return result
    }

    /// The exact value of an integer or a decimal number as an integer scaled by a power of ten.
    ///
    /// - Parameter value: The value.
    /// - Returns: The digits and the number of them that follow the decimal point, or `nil`
    ///   if the value is neither an integer nor a decimal number that is a number value.
    @usableFromInline
    static func scaled(_ value: any EcoreValue) -> (digits: BigInt, scale: Int)? {
        if let integer = EcoreNumber.bigInteger(value) { return (integer, 0) }
        guard let decimal = value as? EBigDecimal, let parts = EcoreNumber.scaledParts(of: decimal) else { return nil }
        return (parts.numerator, parts.scale)
    }

    /// The exact quotient of two integers as an integer scaled by a power of ten.
    ///
    /// A quotient has a finite decimal expansion exactly when the divisor, without the
    /// factors it shares with the dividend, has no prime factors other than two and five.
    ///
    /// - Parameters:
    ///   - dividend: The dividend.
    ///   - divisor: The divisor, which is not zero.
    /// - Returns: The digits of the quotient and the number of them that follow the decimal
    ///   point, or `nil` if the quotient has no finite decimal expansion.
    @usableFromInline
    static func decimalQuotient(_ dividend: BigInt, _ divisor: BigInt) -> (digits: BigInt, scale: Int)? {
        let common = dividend.greatestCommonDivisor(with: divisor)
        var remaining = (divisor / common).magnitude
        var twos = 0, fives = 0
        while remaining % 2 == 0 {
            remaining /= 2
            twos += 1
        }
        while remaining % 5 == 0 {
            remaining /= 5
            fives += 1
        }
        guard remaining == 1 else { return nil }
        let scale = Swift.max(twos, fives)
        let digits = dividend * BigInt(10).power(scale) / divisor
        return (digits, scale)
    }

    /// The decimal value of a number as a floating point operand promotes it.
    ///
    /// - Parameter value: The value.
    /// - Returns: The decimal number itself, the decimal number nearest to a floating point
    ///   number, or the exact decimal value of an integer; `nil` for a floating point number
    ///   that a decimal number cannot hold and for any value that is not a number.
    @usableFromInline
    static func promotedDecimal(_ value: any EcoreValue) -> Decimal? {
        switch value {
        case let double as EDouble: return EcoreNumber.bigDecimal(converting: double)
        case let float as EFloat: return EcoreNumber.bigDecimal(converting: Double(float))
        default: return EcoreNumber.bigDecimal(value)
        }
    }

    /// The number of significant digits to which a decimal result of promoted operands is
    /// rounded: the most that a decimal number holds whatever its digits are.
    @usableFromInline
    static let promotedDigits = 38

    /// The result of an arithmetic operation on a decimal number and a binary floating point
    /// number, which promotes both operands to decimal numbers.
    ///
    /// The result is computed exactly and rounded to ``promotedDigits`` significant digits,
    /// a tie rounding away from zero, without the arithmetic of decimal numbers, which differs
    /// between platforms beyond the range of decimal numbers.
    ///
    /// - Parameters:
    ///   - operation: The operation, which is not a remainder.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The ``EBigDecimal`` result, or the ``EDouble`` result of IEEE floating point
    ///   arithmetic if a decimal number cannot hold an operand or the rounded result.
    /// - Throws: ``OCLError/divisionByZero`` for a zero divisor.
    @usableFromInline
    static func promoted(_ operation: Arithmetic, _ left: any EcoreValue, _ right: any EcoreValue) throws -> any EcoreValue {
        guard let l = EcoreNumber.double(left), let r = EcoreNumber.double(right) else {
            throw OCLError.invalidArguments("The \(operation.rawValue) of \(left) and \(right) is not a number")
        }
        let ieee = try real(operation, l, r)
        guard let leftDecimal = promotedDecimal(left), let rightDecimal = promotedDecimal(right),
            let a = scaled(leftDecimal), let b = scaled(rightDecimal)
        else { return ieee }
        let digits: BigInt, scale: Int
        switch operation {
        case .sum, .difference:
            let common = Swift.max(a.scale, b.scale)
            let x = a.digits * BigInt(10).power(common - a.scale), y = b.digits * BigInt(10).power(common - b.scale)
            (digits, scale) = (operation == .sum ? x + y : x - y, common)
        case .product:
            (digits, scale) = (a.digits * b.digits, a.scale + b.scale)
        case .quotient, .remainder:
            let extra = Swift.max(0, promotedDigits + 2 + b.digits.description.count - a.digits.description.count)
            (digits, scale) = (a.digits * BigInt(10).power(extra) / b.digits, a.scale - b.scale + extra)
        }
        return roundedDecimal(digits, scale: scale) ?? ieee
    }

    /// The decimal number nearest to an integer scaled by a power of ten, rounded to
    /// ``promotedDigits`` significant digits.
    ///
    /// - Parameters:
    ///   - digits: The integer.
    ///   - scale: The number of its digits that follow the decimal point.
    /// - Returns: The decimal number, or `nil` if its exponent is beyond the range of decimal
    ///   numbers.
    @usableFromInline
    static func roundedDecimal(_ digits: BigInt, scale: Int) -> Decimal? {
        guard !digits.isZero else { return Decimal.zero }
        var magnitude = digits.magnitude
        var scale = scale
        let excess = magnitude.description.count - promotedDigits
        if excess > 0 {
            let divisor = BigUInt(10).power(excess)
            let (quotient, remainder) = magnitude.quotientAndRemainder(dividingBy: divisor)
            magnitude = remainder * 2 >= divisor ? quotient + 1 : quotient
            scale -= excess
        }
        let sign = digits.signum() < 0 ? "-" : ""
        return EcoreNumber.bigDecimal(parsing: "\(sign)\(magnitude)e\(-scale)")
    }

    /// The single precision value of a number as a floating point operand promotes it.
    ///
    /// - Parameter value: The value.
    /// - Returns: The nearest `Float`, or `nil` if the value is not a number.
    @usableFromInline
    static func float(_ value: any EcoreValue) -> Float? {
        if let float = value as? EFloat { return float }
        if let integer = fixedWidth(value) { return Float(integer.value) }
        return EcoreNumber.double(value).map { Float($0) }
    }

    /// The result of an arithmetic operation on two floating point numbers.
    ///
    /// - Parameters:
    ///   - operation: The operation, which is not a remainder.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The result.
    /// - Throws: ``OCLError/divisionByZero`` for a zero divisor.
    @usableFromInline
    static func real<Real: BinaryFloatingPoint & EcoreValue>(_ operation: Arithmetic, _ left: Real, _ right: Real) throws -> Real {
        switch operation {
        case .sum: return left + right
        case .difference: return left - right
        case .product: return left * right
        case .quotient, .remainder:
            guard right != 0 else { throw OCLError.divisionByZero }
            return left / right
        }
    }

    // MARK: - Largest and smallest

    /// The larger or the smaller of two numbers of any types.
    ///
    /// The exact order of the numbers chooses the operand. The result is the chosen operand
    /// converted to the type that the operation gives for the types of the operands, if that
    /// type holds its value exactly, and the chosen operand itself otherwise, so that no digit
    /// is lost. Of two equal numbers, the larger is the right operand and the smaller the left
    /// one, and if either is not a number value (NaN), the left operand is chosen.
    ///
    /// - Parameters:
    ///   - left: The left operand.
    ///   - right: The right operand.
    ///   - larger: `true` for the larger number, `false` for the smaller one.
    /// - Returns: The result, or `nil` if either operand is not a number.
    @usableFromInline
    static func extreme(_ left: any EcoreValue, _ right: any EcoreValue, larger: Bool) -> (any EcoreValue)? {
        guard EcoreNumber.kind(of: left) != nil, EcoreNumber.kind(of: right) != nil else { return nil }
        let order = EcoreNumber.compare(left, right)
        let chosen: any EcoreValue
        switch order {
        case .orderedAscending?: chosen = larger ? right : left
        case .orderedDescending?: chosen = larger ? left : right
        case .orderedSame?: chosen = larger ? right : left
        case nil: chosen = left
        }
        return converted(chosen, like: left, right) ?? chosen
    }

    /// A number converted to the type that the larger or smaller of two operands has.
    ///
    /// Two operands of the same type give that type. Fixed-width integers give an ``EInt`` if
    /// either is one and the wider of their types otherwise; an ``EBigInteger`` gives an
    /// ``EInt`` beside an ``EInt`` and an ``EBigInteger`` beside another integer; an
    /// ``EBigDecimal`` operand gives an ``EBigDecimal``, an ``EDouble`` operand an ``EDouble``,
    /// and an ``EFloat`` operand an ``EFloat``.
    ///
    /// - Parameters:
    ///   - value: The number, one of the operands.
    ///   - left: The left operand.
    ///   - right: The right operand.
    /// - Returns: The number as that type, or `nil` if that type does not hold its value exactly.
    @usableFromInline
    static func converted(_ value: any EcoreValue, like left: any EcoreValue, _ right: any EcoreValue) -> (any EcoreValue)? {
        if type(of: left) == type(of: right) { return value }
        if left is EBigDecimal || right is EBigDecimal {
            if let decimal = EcoreNumber.bigDecimal(value) { return decimal }
            guard let real = EcoreNumber.double(value), let decimal = EcoreNumber.bigDecimal(converting: real) else {
                return nil
            }
            return EcoreNumber.compare(decimal, value) == .orderedSame ? decimal : nil
        }
        if left is EDouble || right is EDouble {
            if let integer = EcoreNumber.bigInteger(value) { return EDouble(exactly: integer) }
            return EcoreNumber.double(value)
        }
        if left is EFloat || right is EFloat {
            if let float = value as? EFloat { return float }
            return EcoreNumber.bigInteger(value).flatMap { EFloat(exactly: $0) }
        }
        guard let integer = EcoreNumber.bigInteger(value) else { return nil }
        if left is EInt || right is EInt { return EInt(exactly: integer) }
        if left is EBigInteger || right is EBigInteger { return integer }
        if left is ELong || right is ELong { return ELong(exactly: integer) }
        return EShort(exactly: integer)
    }

    /// The negation of an arbitrary precision number.
    ///
    /// - Parameter value: The value.
    /// - Returns: The negated number, or `nil` if the value is not such a number.
    @usableFromInline
    static func negate(_ value: any EcoreValue) -> (any EcoreValue)? {
        switch value {
        case let big as BigInt: return -big
        case let decimal as Decimal: return -decimal
        default: return nil
        }
    }

    /// The exact power of two integers, at least one of which is an arbitrary precision integer.
    ///
    /// - Parameters:
    ///   - base: The base.
    ///   - exponent: The exponent.
    /// - Returns: The exact power for a non-negative exponent whose result has at most
    ///   ``maximumPowerBits`` bits, otherwise `nil`.
    @usableFromInline
    static func power(_ base: any EcoreValue, _ exponent: any EcoreValue) -> (any EcoreValue)? {
        guard let b = EcoreNumber.bigInteger(base), let e = EcoreNumber.bigInteger(exponent) else { return nil }
        return integerPower(b, e)
    }

    /// The exact power of two arbitrary precision integers.
    ///
    /// - Parameters:
    ///   - base: The base.
    ///   - exponent: The exponent.
    /// - Returns: The power for a non-negative exponent whose result has at most
    ///   ``maximumPowerBits`` bits, otherwise `nil`.
    @usableFromInline
    static func integerPower(_ base: BigInt, _ exponent: BigInt) -> BigInt? {
        guard exponent.signum() >= 0, let count = Int(exactly: exponent) else { return nil }
        let bits = Swift.max(base.magnitude.bitWidth, 1)
        guard base.magnitude <= 1 || count <= maximumPowerBits / bits else { return nil }
        return base.power(count)
    }
}
