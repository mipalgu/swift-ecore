//
// EcoreNumberTests.swift
// EMFBaseTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

/// Verifies the classification, exact views, normalisation and ordering of Ecore numbers.
@Suite("Ecore numbers")
struct EcoreNumberTests {
    /// An integer one beyond the largest `Int`.
    static let beyondInt = BigInt(Int.max) + 1

    /// An integer with more digits than a decimal number holds.
    static let longInteger = BigInt("1234567890123456789012345678901234567890123", radix: 10)!

    /// The integers of every integer type that an Ecore value can be.
    static let integers: [any EcoreValue] = [
        3 as EInt, 3 as EByte, 3 as EShort, 3 as ELong, BigInt(3), beyondInt,
    ]

    /// The real numbers of every real type that an Ecore value can be.
    static let reals: [any EcoreValue] = [1.5 as EFloat, 1.5 as EDouble, Decimal(string: "1.5")!]

    /// Values that are not numbers.
    static let others: [any EcoreValue] = [
        true, false, "3", Character("3"), Date(timeIntervalSince1970: 3), EUUID(), [3 as EInt],
    ]

    @Test("Integers of every integer type are integer numbers")
    func integerKind() {
        for value in Self.integers {
            #expect(EcoreNumber.kind(of: value) == .integer, "\(type(of: value))")
        }
    }

    @Test("Floating point and decimal numbers are real numbers")
    func realKind() {
        for value in Self.reals {
            #expect(EcoreNumber.kind(of: value) == .real, "\(type(of: value))")
        }
    }

    @Test("Booleans, texts, characters, dates, identifiers and lists are not numbers")
    func notNumbers() {
        for value in Self.others {
            #expect(EcoreNumber.kind(of: value) == nil, "\(type(of: value))")
            #expect(EcoreNumber.bigInteger(value) == nil)
            #expect(EcoreNumber.int(value) == nil)
            #expect(EcoreNumber.bigDecimal(value) == nil)
            #expect(EcoreNumber.double(value) == nil)
            #expect(EcoreNumber.compare(value, 3 as EInt) == nil)
        }
    }

    @Test("Every integer is viewed exactly as a big integer, and real numbers are not")
    func bigIntegerView() {
        #expect(EcoreNumber.bigInteger(-7 as EByte) == -7)
        #expect(EcoreNumber.bigInteger(ELong.min) == BigInt(ELong.min))
        #expect(EcoreNumber.bigInteger(Self.longInteger) == Self.longInteger)
        for value in Self.reals { #expect(EcoreNumber.bigInteger(value) == nil) }
        #expect(EcoreNumber.bigInteger(Decimal(5)) == nil)
    }

    @Test("An integer is viewed as an Int only if an Int holds it exactly")
    func intView() {
        #expect(EcoreNumber.int(3 as EShort) == 3)
        #expect(EcoreNumber.int(BigInt(Int.max)) == Int.max)
        #expect(EcoreNumber.int(BigInt(Int.min)) == Int.min)
        #expect(EcoreNumber.int(Self.beyondInt) == nil)
        #expect(EcoreNumber.int(-Self.beyondInt - 1) == nil)
        #expect(EcoreNumber.int(3.0 as EDouble) == nil)
        #expect(EcoreNumber.int(Decimal(3)) == nil)
    }

    @Test("A number is viewed as a decimal number only if the decimal number is exact")
    func bigDecimalView() {
        #expect(EcoreNumber.bigDecimal(Decimal(string: "0.1")!) == Decimal(string: "0.1"))
        #expect(EcoreNumber.bigDecimal(42 as EInt) == Decimal(42))
        #expect(EcoreNumber.bigDecimal(Self.beyondInt) == Decimal(string: Self.beyondInt.description))
        #expect(EcoreNumber.bigDecimal(Self.longInteger) == nil)
        #expect(EcoreNumber.bigDecimal(0.5 as EDouble) == nil)
        #expect(EcoreNumber.bigDecimal(0.5 as EFloat) == nil)
    }

    @Test("Every number is viewed as the nearest floating point number")
    func doubleView() {
        #expect(EcoreNumber.double(3 as EByte) == 3)
        #expect(EcoreNumber.double(1.5 as EFloat) == 1.5)
        #expect(EcoreNumber.double(Decimal(string: "0.1")!) == 0.1)
        #expect(EcoreNumber.double(Self.beyondInt) == -Double(Int.min))
        #expect(EcoreNumber.double(BigInt(10).power(400)) == .infinity)
    }

    @Test("A big integer within the range of Int normalises to that Int, any other value stays")
    func normalisation() {
        #expect(EcoreNumber.normalised(BigInt(42)) as? EInt == 42)
        #expect(EcoreNumber.normalised(BigInt(Int.min)) as? EInt == Int.min)
        #expect(EcoreNumber.normalised(Self.beyondInt) as? EBigInteger == Self.beyondInt)
        #expect(EcoreNumber.normalised(3 as EByte) as? EByte == 3)
        #expect(EcoreNumber.normalised(3 as ELong) as? ELong == 3)
        #expect(EcoreNumber.normalised(Decimal(5)) as? EBigDecimal == 5)
        #expect(EcoreNumber.normalised(2.5 as EDouble) as? EDouble == 2.5)
        #expect(EcoreNumber.normalised("42") as? String == "42")
        #expect(EcoreNumber.normalised(true) as? Bool == true)
    }

    @Test("A list of big integers normalises to Ints if every one fits, and stays otherwise")
    func listNormalisation() {
        #expect(EcoreNumber.normalised([BigInt(1), BigInt(-2)]) as? [EInt] == [1, -2])
        #expect(EcoreNumber.normalised([BigInt]()) as? [EInt] == [])
        let mixed = [BigInt(1), Self.beyondInt]
        #expect(EcoreNumber.normalised(mixed) as? [EBigInteger] == mixed)
    }

    @Test("Integers of any types order exactly")
    func integerOrder() {
        #expect(EcoreNumber.compare(3 as EByte, BigInt(4)) == .orderedAscending)
        #expect(EcoreNumber.compare(Self.beyondInt, Int.max) == .orderedDescending)
        #expect(EcoreNumber.compare(BigInt(7), 7 as ELong) == .orderedSame)
        #expect(EcoreNumber.compare(Int.min, -Self.beyondInt) == .orderedSame)
        #expect(EcoreNumber.compare(Int.min, -Self.beyondInt - 1) == .orderedDescending)
    }

    @Test("Decimal numbers order exactly with integers, even beyond the precision of a decimal number")
    func decimalOrder() throws {
        let tenth = try #require(Decimal(string: "0.1"))
        #expect(EcoreNumber.compare(tenth, 0 as EInt) == .orderedDescending)
        #expect(EcoreNumber.compare(Decimal(5), BigInt(5)) == .orderedSame)
        let large = try #require(Decimal(string: "1e50"))
        let exact = BigInt(10).power(50)
        #expect(EcoreNumber.compare(large, exact) == .orderedSame)
        #expect(EcoreNumber.compare(large, exact + 1) == .orderedAscending)
        #expect(EcoreNumber.compare(exact - 1, large) == .orderedAscending)
        let negative = try #require(Decimal(string: "-1e40"))
        let power = BigInt(10).power(40)
        #expect(EcoreNumber.compare(negative, -power - 1) == .orderedDescending)
        #expect(EcoreNumber.compare(negative, -power + 1) == .orderedAscending)
        #expect(EcoreNumber.compare(Decimal(string: "-12.5")!, -Self.longInteger) == .orderedDescending)
    }

    @Test("Numbers order with floating point numbers by the exact binary value")
    func floatingOrder() {
        #expect(EcoreNumber.compare(BigInt(2), 2.5 as EDouble) == .orderedAscending)
        #expect(EcoreNumber.compare(Decimal(string: "0.1")!, 0.1 as EDouble) == .orderedAscending)
        #expect(EcoreNumber.compare(Decimal(string: "0.5")!, 0.5 as EDouble) == .orderedSame)
        #expect(EcoreNumber.compare(3 as EInt, 2.5 as EFloat) == .orderedDescending)
        #expect(EcoreNumber.compare(Double.nan, 1 as EInt) == nil)
    }

    @Test("Ordering agrees with equality for the numbers that equality relates")
    func orderAgreesWithEquality() {
        let pairs: [(any EcoreValue, any EcoreValue)] = [
            (BigInt(5), 5 as EInt), (Decimal(5), 5 as EInt), (Decimal(5), BigInt(5)),
            (Decimal(string: "0.1")!, 0.1 as EDouble), (BigInt(5), 6 as EInt),
        ]
        for (lhs, rhs) in pairs {
            #expect((EcoreNumber.compare(lhs, rhs) == .orderedSame) == areEqual(lhs, rhs), "\(lhs) \(rhs)")
        }
    }
}
