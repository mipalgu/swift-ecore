//
// EcoreNumberRoundingTests.swift
// EMFBaseTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

/// A number and the integers that it rounds to under each rule.
struct RoundingCase: Sendable, CustomTestStringConvertible {
    /// The number.
    let value: any EcoreValue
    /// The integers, in the order of ``RoundingCase/rules``.
    let expected: [BigInt]

    var testDescription: String { "\(value) (\(type(of: value)))" }

    /// The rules that ``expected`` lists the results of, in order.
    static let rules: [EcoreNumberRoundingRule] = [
        .down, .up, .towardZero, .awayFromZero, .toNearestOrAwayFromZero, .toNearestOrUp, .toNearestOrEven,
    ]

    /// The integer part and one more of a long decimal number.
    static let longWhole = BigInt("12345678901234567890", radix: 10)!

    /// The numbers to round.
    static let all: [RoundingCase] = [
        RoundingCase(value: 2.5 as EDouble, expected: [2, 3, 2, 3, 3, 3, 2]),
        RoundingCase(value: -2.5 as EDouble, expected: [-3, -2, -2, -3, -3, -2, -2]),
        RoundingCase(value: 2.4 as EDouble, expected: [2, 3, 2, 3, 2, 2, 2]),
        RoundingCase(value: -2.6 as EDouble, expected: [-3, -2, -2, -3, -3, -3, -3]),
        RoundingCase(value: 3.5 as EDouble, expected: [3, 4, 3, 4, 4, 4, 4]),
        RoundingCase(value: 0.49999999999999994 as EDouble, expected: [0, 1, 0, 1, 0, 0, 0]),
        RoundingCase(value: -0.5 as EDouble, expected: [-1, 0, 0, -1, -1, 0, 0]),
        RoundingCase(value: 0x1p-1074 as EDouble, expected: [0, 1, 0, 1, 0, 0, 0]),
        RoundingCase(value: 1e300 as EDouble, expected: Array(repeating: BigInt(exactly: 1e300)!, count: 7)),
        RoundingCase(value: 2.5 as EFloat, expected: [2, 3, 2, 3, 3, 3, 2]),
        RoundingCase(value: -1.5 as EFloat, expected: [-2, -1, -1, -2, -2, -1, -2]),
        RoundingCase(value: Decimal(string: "12345678901234567890.5")!, expected: [
            longWhole, longWhole + 1, longWhole, longWhole + 1, longWhole + 1, longWhole + 1, longWhole,
        ]),
        RoundingCase(value: Decimal(string: "-12345678901234567890.5")!, expected: [
            -longWhole - 1, -longWhole, -longWhole, -longWhole - 1, -longWhole - 1, -longWhole, -longWhole,
        ]),
        RoundingCase(value: Decimal(string: "0.0000000000000000000000000000000000001")!, expected: [0, 1, 0, 1, 0, 0, 0]),
        RoundingCase(value: Decimal(string: "7")!, expected: Array(repeating: 7, count: 7)),
        RoundingCase(value: 7 as EInt, expected: Array(repeating: 7, count: 7)),
        RoundingCase(value: -7 as EByte, expected: Array(repeating: -7, count: 7)),
        RoundingCase(value: BigInt(1) << 100, expected: Array(repeating: BigInt(1) << 100, count: 7)),
    ]
}

/// Verifies exact rounding to integers, strict parsing and the arbitrary precision predicate.
@Suite("Ecore number rounding and parsing")
struct EcoreNumberRoundingTests {
    // MARK: - Rounding

    @Test("Numbers of every type round exactly under every rule", arguments: RoundingCase.all)
    func rounding(_ example: RoundingCase) throws {
        for (rule, expected) in zip(RoundingCase.rules, example.expected) {
            #expect(try EcoreNumber.bigInteger(rounding: example.value, rule) == expected, "\(rule)")
        }
    }

    @Test("Every rule has an expected result")
    func everyRuleIsTested() {
        #expect(Set(RoundingCase.rules) == Set(EcoreNumberRoundingRule.allCases))
    }

    @Test("A normalised rounded integer is an Int within the range of Int and a big integer beyond it")
    func normalisedRounding() throws {
        #expect(try EcoreNumber.normalisedInteger(rounding: 2.5 as EDouble, .down) as? EInt == 2)
        #expect(try EcoreNumber.normalisedInteger(rounding: BigInt(5), .up) as? EInt == 5)
        let large = try EcoreNumber.normalisedInteger(rounding: 1e300 as EDouble, .down)
        #expect(large as? EBigInteger == BigInt(exactly: 1e300))
        #expect(try EcoreNumber.bigInteger(rounding: 2.5 as EDouble, .down) == 2)
    }

    @Test("Values that are not finite numbers report an error instead of trapping")
    func notFinite() {
        let values: [any EcoreValue] = [Double.infinity, -Double.infinity, Double.nan, Float.infinity, Float.nan, Decimal.nan]
        for value in values {
            for rule in EcoreNumberRoundingRule.allCases {
                #expect(throws: EcoreNumberError.notFinite("\(value)")) { try EcoreNumber.bigInteger(rounding: value, rule) }
                #expect(throws: EcoreNumberError.notFinite("\(value)")) {
                    try EcoreNumber.normalisedInteger(rounding: value, rule)
                }
            }
        }
    }

    @Test("Values that are not numbers report an error")
    func notNumbers() {
        let values: [any EcoreValue] = ["2.5" as EString, true as EBoolean, [2.5] as [EDouble]]
        for value in values {
            #expect(throws: EcoreNumberError.notANumber("\(value)")) { try EcoreNumber.bigInteger(rounding: value, .down) }
        }
    }

    @Test("Errors describe the value")
    func errorDescriptions() {
        #expect(EcoreNumberError.notFinite("inf").description.contains("inf"))
        #expect(EcoreNumberError.notANumber("text").description.contains("text"))
    }

    // MARK: - Parsing

    @Test("Integer numerals parse exactly", arguments: [
        ("42", BigInt(42)), ("-0", BigInt(0)), ("+7", BigInt(7)), ("007", BigInt(7)),
        ("123456789012345678901234567890123456789012345", BigInt("123456789012345678901234567890123456789012345", radix: 10)!),
    ])
    func integerParsing(_ text: String, _ expected: BigInt) {
        #expect(EcoreNumber.bigInteger(parsing: text) == expected)
    }

    @Test("Texts that are not integer numerals do not parse as integers", arguments: [
        "", " 42", "42 ", "4 2", "1.0", "1e3", "0x10", "--1", "+-1", "abc", "inf", "nan", "\u{0661}\u{0662}",
    ])
    func integerParsingRefuses(_ text: String) {
        #expect(EcoreNumber.bigInteger(parsing: text) == nil)
    }

    @Test("Decimal numerals parse exactly", arguments: [
        ("2.5", "2.5"), ("-0.0", "0"), ("1e-3", "0.001"), ("42", "42"), ("1.50", "1.5"), ("-12.5E2", "-1250"),
        ("12345678901234567890.123456789", "12345678901234567890.123456789"),
    ])
    func decimalParsing(_ text: String, _ expected: String) {
        #expect(EcoreNumber.bigDecimal(parsing: text) == Decimal(string: expected))
    }

    @Test("Texts that are not decimal numerals, or that a decimal number cannot hold exactly, do not parse", arguments: [
        "", " 1", "1 ", "1e", "1.2.3", "inf", "NaN", "0x1p3", "abc",
        "1234567890123456789012345678901234567891", "1e1000",
    ])
    func decimalParsingRefuses(_ text: String) {
        #expect(EcoreNumber.bigDecimal(parsing: text) == nil)
    }

    // MARK: - Arbitrary precision

    @Test("Big integers and decimal numbers are of arbitrary precision, and no other value is")
    func arbitraryPrecision() {
        #expect(EcoreNumber.isArbitraryPrecision(BigInt(1)))
        #expect(EcoreNumber.isArbitraryPrecision(Decimal(1)))
        let others: [any EcoreValue] = [
            1 as EInt, 1 as ELong, 1 as EShort, 1 as EByte, 1.0 as EDouble, 1.0 as EFloat, "1" as EString, true,
            [BigInt(1)] as [EBigInteger],
        ]
        for value in others {
            #expect(!EcoreNumber.isArbitraryPrecision(value), "\(type(of: value))")
        }
    }
}
