//
// OCLExactNumberTests.swift
// OCLTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import OCL

/// Verifies that the operations of the standard library compute exactly with arbitrary
/// precision numbers and give the results of the same `Int` values within the range of `Int`.
@Suite("OCL exact numbers")
struct OCLExactNumberTests {
    /// Two to the power of 128.
    static let twoTo128 = BigInt(1) << 128

    /// The decimal number that a text denotes.
    static func decimal(_ text: String) throws -> Decimal {
        try #require(Decimal(string: text))
    }

    // MARK: - Compatibility within the range of Int

    @Test("Arithmetic with big integers prints as the same arithmetic with Int")
    func arithmeticMatchesInt() throws {
        let pairs: [(EInt, EInt)] = [(7, 2), (-7, 2), (6, -3), (0, 5)]
        for (l, r) in pairs {
            for (big, int) in [(BigInt(l), l)] {
                #expect("\(try add(big, r))" == "\(try add(int, r))")
                #expect("\(try subtract(big, r))" == "\(try subtract(int, r))")
                #expect("\(try multiply(big, r))" == "\(try multiply(int, r))")
                #expect("\(try divide(big, r))" == "\(try divide(int, r))")
                #expect("\(try modulo(big, r))" == "\(try modulo(int, r))")
                #expect("\(try multiply(r, big))" == "\(try multiply(r, int))")
                #expect("\(try divide(r == 0 ? 1 : r, BigInt(r == 0 ? 1 : r)))" == "1")
                #expect("\(try negate(big))" == "\(try negate(int))")
                #expect("\(try power(big, 3 as EInt))" == "\(try power(int, 3 as EInt))")
            }
        }
    }

    @Test("Comparisons of big integers with Int give the results of Int")
    func comparisonsMatchInt() throws {
        for (l, r) in [(1, 2), (2, 1), (3, 3), (-4, 4)] as [(EInt, EInt)] {
            let big = BigInt(l)
            #expect(try lessThan(big, r) == (try lessThan(l, r)))
            #expect(try lessThanOrEqual(big, r) == (try lessThanOrEqual(l, r)))
            #expect(try greaterThan(big, r) == (try greaterThan(l, r)))
            #expect(try greaterThanOrEqual(big, r) == (try greaterThanOrEqual(l, r)))
            #expect(try lessThan(r, big) == (try lessThan(r, l)))
            #expect(try greaterThan(r, big) == (try greaterThan(r, l)))
            #expect(equals(big, r) == equals(l, r))
            #expect(notEquals(big, r) == notEquals(l, r))
            #expect(try lessThan(big, EDouble(r) + 0.5) == (try lessThan(l, EDouble(r) + 0.5)))
        }
    }

    @Test("Big integers index strings as Int does")
    func stringIndices() throws {
        #expect(try at("model", BigInt(2)) == (try at("model", 2 as EInt)))
        #expect(try substring("modelling", BigInt(1), BigInt(6)) == (try substring("modelling", 1 as EInt, 6 as EInt)))
        #expect(throws: OCLError.self) { try at("model", Self.twoTo128) }
    }

    @Test("Collections treat big integers as the Int of the same value")
    func collections() throws {
        let values = EcoreValueArray([BigInt(1), 1 as EInt, BigInt(2)])
        #expect(try asSet(values).count == 2)
        #expect(try includes([1, 2] as [EInt], BigInt(2)))
        #expect(try excluding([1, 2] as [EInt], BigInt(2)).count == 1)
        #expect("\(try max(BigInt(4), 3 as EInt))" == "4")
        #expect(try max(Self.twoTo128, 3 as EInt) as? EBigInteger == Self.twoTo128)
        #expect(try min(-Self.twoTo128, 3 as EInt) as? EBigInteger == -Self.twoTo128)
    }

    // MARK: - Exact results

    @Test("Arithmetic beyond the range of Int is exact")
    func exactIntegers() throws {
        let big = Self.twoTo128
        #expect(try multiply(big, big) as? EBigInteger == big * big)
        #expect(try multiply(big, 3 as EInt) as? EBigInteger == big * 3)
        #expect(try divide(big + 1, 2 as EInt) as? EBigInteger == (big + 1) / 2)
        #expect(try modulo(big + 1, BigInt(7)) as? EBigInteger == (big + 1) % 7)
        #expect(try negate(big) as? EBigInteger == -big)
        #expect(try power(BigInt(2), 128 as EInt) as? EBigInteger == big)
        #expect(try power(2 as EInt, BigInt(3)) as? EBigInteger == 8)
        #expect(try lessThan(big, big + 1))
        #expect(try greaterThan(big, Int.max as EInt))
        #expect(!equals(big, Int.max as EInt))
        #expect(throws: OCLError.self) { try divide(big, BigInt(0)) }
        #expect(throws: OCLError.self) { try modulo(big, 0 as EInt) }
    }

    @Test("Big integers and decimal numbers combine exactly")
    func exactMixed() throws {
        let big = BigInt(10).power(30) + 1
        let half = try Self.decimal("0.5")
        let expected = try Self.decimal("1000000000000000000000000000001.5")
        #expect(try add(big, half) as? EBigDecimal == expected)
        #expect(try add(half, big) as? EBigDecimal == expected)
        #expect(try subtract(big, half) as? EBigDecimal == (try Self.decimal("1000000000000000000000000000000.5")))
        #expect(try multiply(try Self.decimal("1.5"), BigInt(3)) as? EBigDecimal == (try Self.decimal("4.5")))
        #expect(try divide(try Self.decimal("4.5"), 3 as EInt) as? EBigDecimal == (try Self.decimal("1.5")))
        #expect(try lessThan(try Self.decimal("2.5"), BigInt(3)))
        #expect(try greaterThan(try Self.decimal("2.5"), 2.25 as EDouble))
        #expect(try lessThanOrEqual(try Self.decimal("2.5"), 2.5 as EDouble))
        #expect(try negate(try Self.decimal("2.5")) as? EBigDecimal == (try Self.decimal("-2.5")))
        #expect(throws: OCLError.self) { try divide(try Self.decimal("1"), Decimal(0)) }
        #expect(throws: OCLError.self) { try modulo(try Self.decimal("4.5"), 2 as EInt) }
    }

    @Test("Big integers combine with floating point numbers as floating point numbers")
    func floatingPoint() throws {
        #expect(try multiply(BigInt(3), 0.5 as EDouble) as? EDouble == 1.5)
        #expect(try divide(BigInt(3), 2 as EFloat) as? EFloat == 1.5)
        #expect(try greaterThanOrEqual(BigInt(3), 2.5 as EFloat))
    }
}
