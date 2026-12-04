//
// BigIntegerReadingTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Verifies that documents give an arbitrary precision integer attribute value within the
/// range of `Int` as that `Int`, as expressions compute with it.
@Suite("Big integer reading")
struct BigIntegerReadingTests {
    /// The ledger fixtures of the big number tests.
    typealias Ledger = BigNumberAttributeTests

    @Test("XMI attributes within the range of Int read as Int, and beyond it as big integers")
    func xmiAttributes() async throws {
        let set = await Ledger.ledgerSet()
        let text = Ledger.xmi(attributes: #"total="-42" totals="1 \#(Int.max)""#)
        let (_, account) = try await Ledger.xmiAccount(text, in: set)
        #expect(account.eGet("total") as? EInt == -42)
        #expect(account.eGet("totals") as? [EInt] == [1, Int.max])

        let beyondInt = BigInt(Int.max) + 1
        let beyond = Ledger.xmi(attributes: #"total="\#(beyondInt)" totals="1 \#(beyondInt)""#)
        let (_, large) = try await Ledger.xmiAccount(beyond, in: await Ledger.ledgerSet())
        #expect(large.eGet("total") as? EBigInteger == BigInt(Int.max) + 1)
        #expect(large.eGet("totals") as? [EBigInteger] == [1, BigInt(Int.max) + 1])
    }

    @Test("XMI child elements within the range of Int read as Int")
    func xmiChildren() async throws {
        let set = await Ledger.ledgerSet()
        let text = Ledger.xmi(attributes: "", children: "<total>7</total><totals>2</totals><totals>3</totals>")
        let (_, account) = try await Ledger.xmiAccount(text, in: set)
        #expect(account.eGet("total") as? EInt == 7)
        #expect(account.eGet("totals") as? [EInt] == [2, 3])
    }

    @Test("JSON numbers and strings within the range of Int read as Int")
    func jsonValues() async throws {
        let set = await Ledger.ledgerSet()
        let text = Ledger.json(#""total": "42", "totals": [1, "2"]"#)
        let (_, account) = try await Ledger.jsonAccount(text, in: set)
        #expect(account.eGet("total") as? EInt == 42)
        #expect(account.eGet("totals") as? [EInt] == [1, 2])

        let (_, single) = try await Ledger.jsonAccount(Ledger.json(#""total": -7"#), in: await Ledger.ledgerSet())
        #expect(single.eGet("total") as? EInt == -7)
    }

    @Test("Coded objects decode big integers within the range of Int as Int")
    func codableValues() throws {
        let account = try #require(Ledger.ledgerPackage().getClassifier("Account") as? EClass)
        let decoder = JSONDecoder()
        decoder.userInfo[.eClassKey] = account
        let numbers = try decoder.decode(DynamicEObject.self, from: Data(#"{"eClass": "Account", "total": 42}"#.utf8))
        #expect(numbers.eGet("total") as? EInt == 42)
        let text = try decoder.decode(DynamicEObject.self, from: Data(#"{"eClass": "Account", "total": "-5"}"#.utf8))
        #expect(text.eGet("total") as? EInt == -5)
    }

    @Test("Integers read as Int conform, write back unchanged and equal their big integers")
    func intValuesBehaveAsInts() async throws {
        let set = await Ledger.ledgerSet()
        let (resource, account) = try await Ledger.xmiAccount(Ledger.xmi(attributes: #"total="42" totals="1 2""#), in: set)
        let diagnostics = ModelValidator(metamodels: [Ledger.ledgerPackage()]).validate(await resource.snapshot())
        #expect(diagnostics.isEmpty)
        let written = try await XMISerializer().serialize(resource)
        #expect(written.contains(#"total="42""#))
        #expect(areEqual(try #require(account.eGet("total")), BigInt(42)))
        let json = try await JSONSerializer().serialize(resource)
        let (_, reread) = try await Ledger.jsonAccount(json, in: await Ledger.ledgerSet())
        #expect(reread.eGet("total") as? EInt == 42)
    }

    @Test("Default values and the factory give big integers")
    func literalsStayBigIntegers() throws {
        let integer = try #require(EcorePackage.dataType(.eBigInteger))
        #expect(EFactory(ePackage: Ledger.ledgerPackage()).createFromString(integer, "42") as? EBigInteger == 42)
        let attribute = EAttribute(name: "small", eType: integer, defaultValueLiteral: "42")
        let object = DynamicEObject(eClass: EClass(name: "Holder", eStructuralFeatures: [attribute]))
        #expect(object.eGetWithDefault("small") as? EBigInteger == 42)
    }
}
