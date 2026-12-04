//
// OCLNumberNormalisationTests.swift
// OCLTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import OCL

/// Verifies that normalised integers compute as `Int` values, that integer operations
/// that overflow give exact normalised results, and that no integer operation traps.
@Suite("OCL number normalisation")
struct OCLNumberNormalisationTests {
    /// The integer one beyond the largest `Int`.
    static let beyondInt = BigInt(Int.max) + 1

    /// The decimal number that a text denotes.
    ///
    /// - Parameter text: The text.
    /// - Returns: The decimal number.
    /// - Throws: An error of the test if the text is not a decimal number.
    static func decimal(_ text: String) throws -> Decimal {
        try #require(Decimal(string: text))
    }

    // MARK: - Big integers within the range of Int

    @Test("A normalised big integer computes, prints and tests its type as an Int")
    func normalisedValuesComputeAsInts() throws {
        let value = EcoreNumber.normalised(BigInt(41))
        let result = try add(value, 1 as EInt)
        #expect(result as? EInt == 42)
        #expect(try oclTypeName(result) == "EInt")
        #expect(try oclIsTypeOfName(result, "EInt"))
        #expect(try oclIsTypeOf(result, EInt.self))
        #expect(try oclIsKindOf(result, EInt.self))
        #expect("\(result)" == "42")
        #expect(equals(result, 42 as EInt))
        #expect(try lessThan(value, 42 as EInt))
    }

    @Test("Arithmetic on a big integer gives a big integer")
    func bigIntegerOperandsGiveBigIntegers() throws {
        let value = BigInt(41)
        #expect(try add(value, 1 as EInt) as? EBigInteger == 42)
        #expect(try subtract(value, -1 as EInt) as? EBigInteger == 42)
        #expect(try add(1 as EByte, value) as? EBigInteger == 42)
        #expect(try multiply(value, 1 as EInt) as? EBigInteger == 41)
        #expect(try negate(value) as? EBigInteger == -41)
        #expect(try abs(-value) as? EBigInteger == 41)
        #expect("\(try add(value, 1 as EInt))" == "\(try add(41 as EInt, 1 as EInt))")
        #expect(equals(try add(value, 1 as EInt), 42 as EInt))
        #expect(try subtract(Self.beyondInt, 1 as EInt) as? EBigInteger == BigInt(Int.max))
    }

    // MARK: - Overflow of fixed-width integers

    @Test("Int arithmetic that overflows gives the exact big integer instead of trapping")
    func intOverflowIsExact() throws {
        let maximum = BigInt(Int.max)
        let minimum = BigInt(Int.min)
        #expect(try add(Int.max, 1 as EInt) as? EBigInteger == maximum + 1)
        #expect(try subtract(Int.min, 1 as EInt) as? EBigInteger == minimum - 1)
        #expect(try multiply(Int.max, 2 as EInt) as? EBigInteger == maximum * 2)
        #expect(try divide(Int.min, -1 as EInt) as? EBigInteger == -minimum)
        #expect(try modulo(Int.min, -1 as EInt) as? EInt == 0)
        #expect(try negate(Int.min) as? EBigInteger == -minimum)
        #expect(try abs(Int.min) as? EBigInteger == -minimum)
    }

    @Test("Arithmetic of fixed-width integers that does not overflow keeps its type")
    func fixedWidthResultsKeepTheirTypes() throws {
        #expect(try add(1 as EByte, 2 as EByte) as? EByte == 3)
        #expect(try add(1 as EByte, 2 as EShort) as? EShort == 3)
        #expect(try subtract(5 as ELong, 2 as EInt) as? ELong == 3)
        #expect(try add(Int.max - 1, 1 as EInt) as? EInt == Int.max)
        #expect(try negate(-5 as EShort) as? EShort == 5)
        #expect(try abs(-5 as EByte) as? EByte == 5)
    }

    @Test("Arithmetic of smaller integers that overflows gives the exact integer")
    func smallerOverflowIsExact() throws {
        #expect(try add(127 as EByte, 1 as EByte) as? EInt == 128)
        #expect(try subtract(EShort.min, 1 as EShort) as? EInt == Int(EShort.min) - 1)
        #expect(try add(ELong.max, 1 as ELong) as? EBigInteger == BigInt(ELong.max) + 1)
        #expect(try add(ELong.max, 1 as EInt) as? EBigInteger == BigInt(ELong.max) + 1)
        #expect(try negate(EByte.min) as? EInt == 128)
        #expect(try abs(ELong.min) as? EBigInteger == -BigInt(ELong.min))
    }

    // MARK: - Powers

    @Test("Integer powers are exact and keep the types of their results")
    func integerPowersAreExact() throws {
        #expect(try power(3 as EInt, 39 as EInt) as? ELong == 4_052_555_153_018_976_267)
        #expect(try power(2 as EByte, 3 as EByte) as? EInt == 8)
        #expect(try power(2 as EShort, 10 as EInt) as? ELong == 1024)
        #expect(try power(10 as EInt, 20 as EInt) as? EBigInteger == BigInt(10).power(20))
        #expect(try power(2 as ELong, 63 as ELong) as? EBigInteger == BigInt(1) << 63)
        #expect(try power(2 as EInt, -1 as EInt) as? EDouble == 0.5)
    }

    @Test("Integer powers with a negative exponent never trap")
    func negativeExponentsDoNotTrap() throws {
        #expect(try power(2 as ELong, -1 as ELong) as? ELong == 0)
        #expect(try power(2 as EByte, -1 as EByte) as? EInt == 0)
        #expect(try power(0 as EByte, -1 as EByte) as? EDouble == .infinity)
        #expect(try power(0 as ELong, -1 as ELong) as? EDouble == .infinity)
    }

    // MARK: - Rounding to integers

    /// Checks that a rounding operation gives an exact integer where `Int` holds it on the
    /// platform, and reports an error instead of trapping where it does not.
    ///
    /// - Parameters:
    ///   - operation: The rounding operation.
    ///   - value: The number to round.
    ///   - expected: The exact integer that the operation gives.
    ///   - sourceLocation: Where the check is made.
    /// - Throws: The error of the operation where `Int` holds the expected integer.
    static func expectRounding(
        _ operation: (any EcoreValue) throws -> EInt, of value: any EcoreValue, is expected: Int64,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        if let int = EInt(exactly: expected) {
            #expect(try operation(value) == int, sourceLocation: sourceLocation)
        } else {
            #expect(throws: OCLError.self, sourceLocation: sourceLocation) { try operation(value) }
        }
    }

    @Test("Rounding a decimal number to an integer is exact")
    func decimalRoundingIsExact() throws {
        let value = try Self.decimal("\(Int.max - 1).5")
        #expect(try floor(value) == Int.max - 1)
        #expect(try ceiling(value) == Int.max)
        #expect(try round(value) == Int.max)
        let beyondDouble = try Self.decimal("9007199254740993.5")
        try Self.expectRounding(floor, of: beyondDouble, is: 9_007_199_254_740_993)
        try Self.expectRounding(ceiling, of: beyondDouble, is: 9_007_199_254_740_994)
        try Self.expectRounding(round, of: beyondDouble, is: 9_007_199_254_740_994)
        #expect(try floor(try Self.decimal("-2.5")) == -3)
        #expect(try ceiling(try Self.decimal("-2.5")) == -2)
        #expect(try round(try Self.decimal("-2.5")) == -2)
        #expect(try round(try Self.decimal("2.5")) == 3)
        #expect(try floor(try Self.decimal("7")) == 7)
    }

    @Test("Rounding a number beyond the range of Int reports an error instead of trapping")
    func roundingBeyondIntThrows() throws {
        let beyond: [any EcoreValue] = [1e300 as EDouble, EDouble.infinity, EDouble.nan, Float.infinity, try Self.decimal("1e30")]
        for value in beyond {
            #expect(throws: OCLError.self) { try floor(value) }
            #expect(throws: OCLError.self) { try ceiling(value) }
            #expect(throws: OCLError.self) { try round(value) }
        }
        #expect(try floor(-0.5 as EDouble) == -1)
        #expect(try round(2.5 as EFloat) == 3)
    }

    // MARK: - Ordering

    @Test("Mixed numbers order by their exact values")
    func mixedNumbersOrderExactly() throws {
        let large = try Self.decimal("1e50")
        let exact = BigInt(10).power(50)
        #expect(try lessThan(large, exact + 1))
        #expect(try lessThanOrEqual(large, exact))
        #expect(try !greaterThan(Self.beyondInt, Self.beyondInt + 1))
        #expect(try greaterThanOrEqual(Self.beyondInt, Int.max))
        #expect(try lessThan(3 as EByte, BigInt(4)))
    }
}
