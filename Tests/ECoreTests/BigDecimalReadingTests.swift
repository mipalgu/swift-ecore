//
// BigDecimalReadingTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Verifies that documents give an arbitrary precision decimal attribute value the type that
/// type inference gives it wherever that type is faithful, and the exact type otherwise.
@Suite("Big decimal reading")
struct BigDecimalReadingTests {
    /// The ledger fixtures of the big number tests.
    typealias Ledger = BigNumberAttributeTests

    /// A numeral that a `Double` does not hold faithfully.
    static let seventeenDigits = "0.10000000000000001"

    /// The decimal number that a text denotes.
    ///
    /// - Parameter text: The text.
    /// - Returns: The decimal number.
    /// - Throws: An error of the test if the text is not a decimal number.
    static func decimal(_ text: String) throws -> Decimal {
        try #require(Decimal(string: text))
    }

    @Test("XMI attributes keep the types of type inference where those are faithful")
    func xmiAttributes() async throws {
        let cases: [(String, (any EcoreValue) -> Bool)] = [
            ("10", { $0 as? EInt == 10 }), ("10.0", { $0 as? EDouble == 10 }),
            ("-12.50", { $0 as? EDouble == -12.5 }), ("1E-7", { $0 as? EDouble == 1e-7 }),
            ("1e3", { $0 as? EDouble == 1000 }),
            (Self.seventeenDigits, { $0 as? EBigDecimal == (try? Self.decimal(Self.seventeenDigits)) }),
            ("1e400", { $0 as? String == "1e400" }),
        ]
        for (text, check) in cases {
            let (_, account) = try await Ledger.xmiAccount(Ledger.xmi(attributes: #"rate="\#(text)""#), in: await Ledger.ledgerSet())
            let value = try #require(account.eGet("rate"), "\(text)")
            #expect(check(value), "\(text): \(type(of: value)) \(value)")
        }
    }

    @Test("XMI lists keep one element type that loses no digit")
    func xmiLists() async throws {
        let set = await Ledger.ledgerSet()
        let (_, ints) = try await Ledger.xmiAccount(Ledger.xmi(attributes: #"rates="1 2""#), in: set)
        #expect(ints.eGet("rates") as? [EInt] == [1, 2])
        let (_, doubles) = try await Ledger.xmiAccount(Ledger.xmi(attributes: #"rates="1.5 2""#), in: await Ledger.ledgerSet())
        #expect(doubles.eGet("rates") as? [EDouble] == [1.5, 2])
        let text = Ledger.xmi(attributes: "", children: "<rates>1.5</rates><rates>\(Self.seventeenDigits)</rates>")
        let (_, decimals) = try await Ledger.xmiAccount(text, in: await Ledger.ledgerSet())
        #expect(decimals.eGet("rates") as? [EBigDecimal] == [1.5, try Self.decimal(Self.seventeenDigits)])
        let (_, texts) = try await Ledger.xmiAccount(Ledger.xmi(attributes: #"rates="1.5 1e400""#), in: await Ledger.ledgerSet())
        #expect(texts.eGet("rates") as? [String] == ["1.5", "1e400"])
    }

    @Test("JSON numbers and strings follow the rule of the XMI reader")
    func jsonValues() async throws {
        let set = await Ledger.ledgerSet()
        let (_, account) = try await Ledger.jsonAccount(
            Ledger.json(#""rate": 0.1, "rates": [1, 2.5, "3"]"#), in: set)
        #expect(account.eGet("rate") as? EDouble == 0.1)
        #expect(account.eGet("rates") as? [EDouble] == [1, 2.5, 3])
        let (_, strings) = try await Ledger.jsonAccount(
            Ledger.json(#""rate": "7", "rates": ["\#(Self.seventeenDigits)", 2]"#), in: await Ledger.ledgerSet())
        #expect(strings.eGet("rate") as? EInt == 7)
        #expect(strings.eGet("rates") as? [EBigDecimal] == [try Self.decimal(Self.seventeenDigits), 2])
        let (_, ints) = try await Ledger.jsonAccount(Ledger.json(#""rates": [1, 2]"#), in: await Ledger.ledgerSet())
        #expect(ints.eGet("rates") as? [EInt] == [1, 2])
    }

    @Test("Coded objects decode decimal numbers by the same rule")
    func codableValues() throws {
        let account = try #require(Ledger.ledgerPackage().getClassifier("Account") as? EClass)
        let decoder = JSONDecoder()
        decoder.userInfo[.eClassKey] = account
        let text = try decoder.decode(DynamicEObject.self, from: Data(#"{"eClass": "Account", "rate": "2.5"}"#.utf8))
        #expect(text.eGet("rate") as? EDouble == 2.5)
        let exact = try decoder.decode(
            DynamicEObject.self, from: Data(#"{"eClass": "Account", "rate": "\#(Self.seventeenDigits)"}"#.utf8))
        #expect(exact.eGet("rate") as? EBigDecimal == (try Self.decimal(Self.seventeenDigits)))
        let number = try decoder.decode(DynamicEObject.self, from: Data(#"{"eClass": "Account", "rate": 0.5}"#.utf8))
        #expect(number.eGet("rate") as? EDouble == 0.5)
    }

    @Test("Written values read back as equal values, and exact decimal numbers digit for digit")
    func roundTrips() async throws {
        let text = Ledger.xmi(attributes: #"rate="0.1" rates="1.5 \#(Self.seventeenDigits)""#)
        let (resource, account) = try await Ledger.xmiAccount(text, in: await Ledger.ledgerSet())
        let written = try await XMISerializer().serialize(resource)
        #expect(written.contains(Self.seventeenDigits))
        let (_, reread) = try await Ledger.xmiAccount(written, in: await Ledger.ledgerSet())
        #expect(reread.eGet("rate") as? EDouble == account.eGet("rate") as? EDouble)
        #expect(reread.eGet("rates") as? [EBigDecimal] == account.eGet("rates") as? [EBigDecimal])
        let json = try await JSONSerializer().serialize(resource)
        let (_, fromJSON) = try await Ledger.jsonAccount(json, in: await Ledger.ledgerSet())
        #expect(fromJSON.eGet("rate") as? EDouble == 0.1)
        #expect(fromJSON.eGet("rates") as? [EBigDecimal] == account.eGet("rates") as? [EBigDecimal])
    }

    @Test("Faithful values conform to the decimal type")
    func faithfulValuesConform() async throws {
        let text = Ledger.xmi(attributes: #"rate="0.1" rates="1 2.5""#)
        let (resource, _) = try await Ledger.xmiAccount(text, in: await Ledger.ledgerSet())
        let diagnostics = ModelValidator(metamodels: [Ledger.ledgerPackage()]).validate(await resource.snapshot())
        #expect(diagnostics.isEmpty)
    }

    @Test("Empty lists read as the lists of every other attribute type read")
    func emptyLists() async throws {
        let (_, fromJSON) = try await Ledger.jsonAccount(Ledger.json(#""totals": [], "rates": []"#), in: await Ledger.ledgerSet())
        #expect(try #require(fromJSON.eGet("totals")) as? [String] == [])
        #expect(type(of: try #require(fromJSON.eGet("totals"))) == [String].self)
        #expect(type(of: try #require(fromJSON.eGet("rates"))) == [String].self)
        let (_, fromXMI) = try await Ledger.xmiAccount(Ledger.xmi(attributes: #"totals="" rates="""#), in: await Ledger.ledgerSet())
        #expect(type(of: try #require(fromXMI.eGet("totals"))) == [Int].self)
        #expect(type(of: try #require(fromXMI.eGet("rates"))) == [Int].self)
    }

    @Test("Default values stay decimal numbers and the factory keeps the literal")
    func literalsKeepTheirTypes() throws {
        let decimal = try #require(EcorePackage.dataType(.eBigDecimal))
        #expect(EFactory(ePackage: Ledger.ledgerPackage()).createFromString(decimal, "1.5") as? String == "1.5")
        let attribute = EAttribute(name: "rate", eType: decimal, defaultValueLiteral: "1.5")
        let object = DynamicEObject(eClass: EClass(name: "Holder", eStructuralFeatures: [attribute]))
        #expect(object.eGetWithDefault("rate") as? EBigDecimal == 1.5)
    }
}
