//
// ExactNumberTextTests.swift
// EMFBaseTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import Foundation
import Testing

@testable import EMFBase

/// Verifies that the texts of arbitrary precision numbers read as exactly the numbers they denote.
@Suite("Exact number text")
struct ExactNumberTextTests {
    /// The largest mantissa that a decimal number holds.
    static let largestMantissa = "340282366920938463463374607431768211455"

    /// Integer texts and the values that they denote.
    static let integerTexts: [(text: String, value: BigInt)] = [
        ("0", 0), ("-0", 0), ("+7", 7), ("-42", -42), ("007", 7),
        ("9223372036854775807", BigInt(Int64.max)), ("-9223372036854775808", BigInt(Int64.min)),
        ("9223372036854775808", BigInt(Int64.max) + 1),
        (String(Int.max), BigInt(Int.max)), (String(Int.min), BigInt(Int.min)),
        ((BigInt(Int.max) + 1).description, BigInt(Int.max) + 1),
        ("18446744073709551616", BigInt(1) << 64),
        ("-340282366920938463463374607431768211457", -((BigInt(1) << 128) + 1)),
        ("123456789012345678901234567890123456789012345678901234567890",
         BigInt("123456789012345678901234567890123456789012345678901234567890", radix: 10)!),
    ]

    @Test("Integer texts read as the integers they denote", arguments: integerTexts.indices)
    func integerText(index: Int) {
        let (text, value) = Self.integerTexts[index]
        #expect(EcoreTypeConverter.exactBigInteger(from: text) == value)
        #expect(EcoreTypeConverter.fromString(text, as: EBigInteger.self) == value)
    }

    @Test(
        "Texts that are not integers are refused",
        arguments: ["", "-", "+", "-+5", "+-5", "5+123456789012345678", "1.0", "1e3", " 5", "5 ", "0x10", "١٢", "5_000"])
    func malformedInteger(text: String) {
        #expect(EcoreTypeConverter.exactBigInteger(from: text) == nil)
        #expect(EcoreTypeConverter.fromString(text, as: EBigInteger.self) == nil)
    }

    @Test(
        "Decimal texts read as exactly the numbers they denote",
        arguments: [
            ("12.5", "12.5"), ("-0.000123", "-0.000123"), ("+7.25", "7.25"), (".5", "0.5"), ("5.", "5"),
            ("1E+3", "1000"), ("1e-20", "0.00000000000000000001"), ("-12.50", "-12.5"), ("1.0", "1"),
            ("0.0000", "0"), ("-0.000", "0"), (largestMantissa, largestMantissa),
            ("3402823669209384634633746074317682114.55", "3402823669209384634633746074317682114.55"),
            ("123456789012345678901234567890.12345678", "123456789012345678901234567890.12345678"),
            ("1e127", "1" + String(repeating: "0", count: 127)), ("0E+999999999999", "0"),
        ])
    func decimalText(text: String, expected: String) throws {
        let value = try #require(EcoreTypeConverter.exactBigDecimal(from: text))
        #expect(value.description == expected)
        #expect(EcoreTypeConverter.fromString(text, as: EBigDecimal.self) == value)
    }

    @Test(
        "Decimal texts that a decimal number cannot hold exactly are refused",
        arguments: [
            "340282366920938463463374607431768211456", "1234567890123456789012345678901234567891",
            "0.1234567890123456789012345678901234567891", "1e128", "1e-130", "1e99999999999999999999",
        ])
    func unrepresentableDecimal(text: String) {
        #expect(EcoreTypeConverter.exactBigDecimal(from: text) == nil)
        #expect(EcoreTypeConverter.fromString(text, as: EBigDecimal.self) == nil)
    }

    @Test(
        "Texts that are not decimal numbers are refused",
        arguments: ["", ".", "-", "+.", "e5", "1e", "1e+", "12abc", "1,5", " 1.5", "1.5 ", "--1", "1..2", "NaN", "inf", "0x1p3"])
    func malformedDecimal(text: String) {
        #expect(EcoreTypeConverter.exactBigDecimal(from: text) == nil)
    }

    @Test("Big numbers equal to an Int give that Int")
    func exactInt() throws {
        #expect(EcoreTypeConverter.exactInt(BigInt(-42)) == -42)
        #expect(EcoreTypeConverter.exactInt(Decimal(42)) == 42)
        #expect(EcoreTypeConverter.exactInt(BigInt(1) << 64) == nil)
        #expect(EcoreTypeConverter.exactInt(try #require(Decimal(string: "2.5"))) == nil)
        #expect(EcoreTypeConverter.exactInt(42 as EInt) == nil)
    }

    // MARK: - Equality

    @Test("Big integers equal the same integers of another integer type")
    func bigIntegerEquality() {
        #expect(areEqual(BigInt(5), 5 as EInt))
        #expect(areEqual(5 as EInt, BigInt(5)))
        #expect(!areEqual(BigInt(6), 5 as EInt))
        #expect(!areEqual(BigInt(1) << 70, Int.max as EInt))
        #expect(!areEqual(BigInt(5), "5" as EString))
        #expect(areEqual(BigInt(5), 5.0 as EDouble))
        #expect(!areEqual(BigInt(5), 5.5 as EDouble))
    }

    @Test("Decimal numbers equal the same numbers of other numeric types")
    func decimalEquality() throws {
        let half = try #require(Decimal(string: "2.5"))
        let five = Decimal(5)
        #expect(areEqual(five, 5 as EInt))
        #expect(areEqual(5 as EInt, five))
        #expect(areEqual(half, 2.5 as EDouble))
        #expect(areEqual(2.5 as EDouble, half))
        #expect(areEqual(five, BigInt(5)))
        #expect(areEqual(BigInt(5), five))
        #expect(!areEqual(half, 2 as EInt))
        #expect(!areEqual(half, 2.75 as EDouble))
        #expect(!areEqual(five, "5" as EString))
    }

    @Test("Values that are equal across numeric types hash alike")
    func equalValuesHashAlike() throws {
        let pairs: [(any EcoreValue, any EcoreValue)] = [
            (BigInt(5), 5 as EInt), (Decimal(5), 5 as EInt), (try #require(Decimal(string: "2.5")), 2.5 as EDouble),
            (Decimal(5), 5.0 as EDouble), (BigInt(5), Decimal(5)),
        ]
        for (left, right) in pairs {
            #expect(areEqual(left, right))
            #expect(hashValue(of: left) == hashValue(of: right))
        }
    }

    /// The hash value of an Ecore value.
    ///
    /// - Parameter value: The value.
    /// - Returns: The value that ``hash(_:into:)`` gives it.
    private func hashValue(of value: any EcoreValue) -> Int {
        var hasher = Hasher()
        hash(value, into: &hasher)
        return hasher.finalize()
    }

    @Test("Short and long significands, and small and large powers, read as the parser reads them")
    func significandsAndPowersAgreeWithTheParser() throws {
        let texts = [
            "1234567890123456789", "-9999999999999999999", "18446744073709551615", "12345678901234567890",
            "1.5", "-12.50", "0.000123", "1e100", "1e-100", "7e101", "7e-101", "3e120", "-3e-120",
            "123456789.0123456789e-90", "4.4e50", "0.1", "100", "-0.25e2",
        ]
        for text in texts {
            let parsed = try #require(Decimal(string: text), "\(text)")
            let exact = try #require(EcoreTypeConverter.exactBigDecimal(from: text), "\(text)")
            #expect(exact == parsed, "\(text)")
            #expect(exact.description == parsed.description, "\(text)")
        }
    }
}
