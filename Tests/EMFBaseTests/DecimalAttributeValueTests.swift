//
// DecimalAttributeValueTests.swift
// EMFBaseTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import Foundation
import Testing

@testable import EMFBase

/// Verifies how the text of an arbitrary precision decimal attribute is represented.
@Suite("Decimal attribute values")
struct DecimalAttributeValueTests {
    /// The decimal number that a text denotes.
    ///
    /// - Parameter text: The text.
    /// - Returns: The decimal number.
    /// - Throws: An error of the test if the text is not a decimal number.
    static func decimal(_ text: String) throws -> Decimal {
        try #require(Decimal(string: text))
    }

    /// The value of a text, with its type.
    ///
    /// - Parameter text: The text.
    /// - Returns: The value, or `nil` if no number represents the text.
    static func value(_ text: String) -> (any EcoreValue)? {
        EcoreTypeConverter.decimalAttributeValue(from: text)
    }

    @Test("Integer numerals within the range of Int stay Int", arguments: ["42", "+42", "-0", "007", String(Int.max), String(Int.min)])
    func integersStayInt(text: String) {
        #expect(Self.value(text) as? Int == Int(text))
    }

    @Test(
        "Numerals with at most fifteen significant digits stay Double",
        arguments: ["1.5", "0.1", "10.0", "-12.50", "1.23456789012345", "12345678901234.5e-1", "5.", ".5"])
    func shortNumeralsStayDouble(text: String) {
        #expect(Self.value(text) as? Double == Double(text))
    }

    @Test("Exponent forms stay Double, as type inference reads them")
    func exponentFormsStayDouble() {
        #expect(Self.value("1e3") as? Double == 1000)
        #expect(Self.value("1E-7") as? Double == 1e-7)
        #expect(Self.value("-2.5E+2") as? Double == -250)
        #expect(Self.value("100000000000000000000") as? Double == 1e20)
    }

    @Test("Numerals with sixteen or seventeen significant digits stay Double only if faithful")
    func longerNumeralsStayDoubleIfFaithful() throws {
        #expect(Self.value("1.234567890123456") as? Double == 1.234567890123456)
        #expect(Self.value("9.007199254740993") as? Double == 9.007199254740993)
        #expect(Self.value("1.000000000000001") as? Double == 1.000000000000001)
        #expect(Self.value("9007199254740993.0") as? Decimal == (try Self.decimal("9007199254740993")))
        #expect(Self.value("0.10000000000000001") as? Decimal == (try Self.decimal("0.10000000000000001")))
        #expect(Self.value("1.0000000000000001") as? Decimal == (try Self.decimal("1.0000000000000001")))
    }

    @Test("Numerals with eighteen significant digits are never faithful Doubles")
    func eighteenDigitsAreDecimal() throws {
        #expect(Self.value("1.00000000000000001") as? Decimal == (try Self.decimal("1.00000000000000001")))
        #expect(Self.value("0.123456789012345678") as? Decimal == (try Self.decimal("0.123456789012345678")))
        #expect(EcoreTypeConverter.faithfulDouble(from: "1.00000000000000001") == nil)
    }

    @Test("The neighbours of the greatest finite Double")
    func greatestFiniteMagnitude() {
        #expect(Self.value("1.7976931348623157e308") as? Double == .greatestFiniteMagnitude)
        #expect(Self.value("1.79769313486231e308") as? Double == 1.79769313486231e308)
        #expect(Self.value("1.7976931348623158e308") == nil)
        #expect(Self.value("1.8e308") == nil)
        #expect(Self.value("1e400") == nil)
    }

    @Test("Subnormal numerals stay Double only if faithful, and underflow is not faithful")
    func subnormals() {
        #expect(Self.value("5e-324") as? Double == .leastNonzeroMagnitude)
        #expect(Self.value("2.2250738585072014e-308") as? Double == .leastNormalMagnitude)
        #expect(Self.value("4.9e-324") == nil)
        #expect(Self.value("1e-400") == nil)
    }

    @Test("Negative zero stays a negative zero Double, and every zero is faithful")
    func zeros() throws {
        let negative = try #require(Self.value("-0.0") as? Double)
        #expect(negative == 0 && negative.sign == .minus)
        #expect(Self.value("0e999999999999") as? Double == 0)
        #expect((Self.value("-0e5") as? Double)?.sign == .minus)
    }

    @Test("Integer numerals beyond Int that a Double does not hold faithfully are decimal numbers")
    func largeIntegersAreDecimal() throws {
        let text = "123456789012345678901234567890"
        let value = try #require(Self.value(text))
        #expect(value as? Decimal == (try Self.decimal(text)))
        #expect(EcoreNumber.kind(of: value) == .real)
        #expect(Self.value("9223372036854775808") as? Decimal == (try Self.decimal("9223372036854775808")))
        #expect(Self.value(String(repeating: "7", count: 45)) == nil)
    }

    @Test("Texts that type inference reads as Double but that are not numerals keep that Double")
    func nonNumeralsKeepInference() throws {
        #expect(Self.value("inf") as? Double == .infinity)
        #expect(try #require(Self.value("nan") as? Double).isNaN)
        #expect(Self.value("0x1p3") as? Double == 8)
        #expect(Self.value("true") == nil)
        #expect(Self.value("1.5.2") == nil)
        #expect(Self.value("") == nil)
    }

    @Test("Lists keep Int or Double elements when every element is faithful in that type")
    func homogeneousLists() {
        #expect(EcoreTypeConverter.decimalAttributeValues(from: ["1", "-2"]) as? [Int] == [1, -2])
        #expect(EcoreTypeConverter.decimalAttributeValues(from: ["1.5", "1e3"]) as? [Double] == [1.5, 1000])
        #expect(EcoreTypeConverter.decimalAttributeValues(from: []) as? [Int] == [])
    }

    @Test("Mixed lists take the first of Double and decimal number that represents every element")
    func mixedLists() throws {
        #expect(EcoreTypeConverter.decimalAttributeValues(from: ["1", "2.5"]) as? [Double] == [1, 2.5])
        #expect(
            EcoreTypeConverter.decimalAttributeValues(from: ["1", "2.5", "0.10000000000000001"]) as? [Decimal]
                == [1, 2.5, try Self.decimal("0.10000000000000001")])
        #expect(
            EcoreTypeConverter.decimalAttributeValues(from: ["9007199254740993", "0.5"]) as? [Decimal]
                == [try Self.decimal("9007199254740993"), 0.5])
        #expect(EcoreTypeConverter.decimalAttributeValues(from: ["1e200", "0.10000000000000001"]) == nil)
        #expect(EcoreTypeConverter.decimalAttributeValues(from: ["1", "x"]) == nil)
    }

    @Test("The shape of a numeral counts significant digits and places the first one")
    func numeralShapes() throws {
        let shape = try #require(NumeralShape("-0012.3400e-3"))
        #expect(shape.significantDigits == 4)
        #expect(shape.leadingExponent == -2)
        #expect(try #require(NumeralShape("0.000")).significantDigits == 0)
        #expect(try #require(NumeralShape("1e1234567890")).leadingExponent == nil)
        for text in ["", "+", ".", "1e", "1e+", "1.2.3", "1 ", "e5", "--1"] {
            #expect(NumeralShape(text) == nil, "\(text)")
        }
    }
}
