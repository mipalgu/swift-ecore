//
// BigNumberAttributeTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import ECore

/// Verifies that arbitrary precision attribute values are read and written digit for digit.
@Suite("Big number attributes")
struct BigNumberAttributeTests {
    /// The namespace URI of the ledger metamodel.
    static let ledgerURI = "http://www.example.org/ledger"

    /// The namespace prefix of the ledger metamodel.
    static let ledgerPrefix = "ledger"

    /// Two to the power of 128, which a decimal number cannot hold exactly.
    static let twoTo128 = "340282366920938463463374607431768211456"

    /// One more than two to the power of 128.
    static let twoTo128PlusOne = "340282366920938463463374607431768211457"

    /// An integer with forty-five digits.
    static let fortyFiveDigits = "-123456789012345678901234567890123456789012345"

    /// A decimal number with thirty-eight significant digits.
    static let longDecimal = "-1234567890123456789.0123456789012345678"

    /// A decimal number with nineteen digits after the point.
    static let longFraction = "0.1234567890123456789"

    /// The default value of the limit of an account.
    static let limitLiteral = "123456789012345678901234567890"

    /// A metamodel whose accounts hold arbitrary precision integers and decimal numbers.
    static func ledgerPackage() -> EPackage {
        let integer = EcorePackage.dataType(.eBigInteger) ?? EDataType(name: EcoreDataType.eBigInteger.rawValue)
        let decimal = EcorePackage.dataType(.eBigDecimal) ?? EDataType(name: EcoreDataType.eBigDecimal.rawValue)
        let account = EClass(
            name: "Account",
            eStructuralFeatures: [
                EAttribute(name: "total", eType: integer),
                EAttribute(name: "totals", eType: integer, upperBound: -1),
                EAttribute(name: "rate", eType: decimal),
                EAttribute(name: "rates", eType: decimal, upperBound: -1),
                EAttribute(name: "limit", eType: integer, defaultValueLiteral: limitLiteral),
            ])
        return EPackage(name: "ledger", nsURI: ledgerURI, nsPrefix: ledgerPrefix, eClassifiers: [account])
    }

    /// A resource set with the ledger metamodel registered.
    static func ledgerSet() async -> ResourceSet {
        let set = ResourceSet()
        let package = ledgerPackage()
        await set.registerMetamodel(package, uri: package.nsURI)
        return set
    }

    /// An XMI document of one account.
    ///
    /// - Parameters:
    ///   - attributes: The XML attributes of the account, as written.
    ///   - children: The child elements of the account, as written.
    /// - Returns: The text of the document.
    static func xmi(attributes: String, children: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <\(ledgerPrefix):Account xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" \
        xmlns:\(ledgerPrefix)="\(ledgerURI)" \(attributes)>\(children)</\(ledgerPrefix):Account>
        """
    }

    /// A JSON document of one account.
    ///
    /// - Parameter members: The members of the account other than its class, as written.
    /// - Returns: The text of the document.
    static func json(_ members: String) -> String {
        #"{"eClass": "\#(ledgerURI)#//Account", \#(members)}"#
    }

    /// Reads the account of an XMI document.
    static func xmiAccount(_ text: String, in set: ResourceSet) async throws -> (Resource, DynamicEObject) {
        let resource = try await XMIParser(resourceSet: set).parse(text, uri: "memory:/ledger.xmi")
        let root = try #require(await resource.getRootObjects().first as? DynamicEObject)
        return (resource, root)
    }

    /// Reads the account of a JSON document.
    static func jsonAccount(_ text: String, in set: ResourceSet) async throws -> (Resource, DynamicEObject) {
        let resource = try await JSONParser(resourceSet: set).parse(Data(text.utf8), uri: "memory:/ledger.json")
        let root = try #require(await resource.getRootObjects().first as? DynamicEObject)
        return (resource, root)
    }

    /// The integer that a text denotes.
    static func integer(_ text: String) throws -> BigInt {
        try #require(BigInt(text, radix: 10))
    }

    /// The decimal number that a text denotes.
    static func decimal(_ text: String) throws -> Decimal {
        try #require(Decimal(string: text))
    }

    // MARK: - XMI

    @Test("XMI attributes read as exactly the integers and decimal numbers written")
    func xmiAttributes() async throws {
        let set = await Self.ledgerSet()
        let text = Self.xmi(
            attributes: #"total="\#(Self.twoTo128PlusOne)" totals="\#(Self.twoTo128) -7 \#(Self.fortyFiveDigits)" "#
                + #"rate="\#(Self.longDecimal)" rates="\#(Self.longFraction) 2.5""#)
        let (_, account) = try await Self.xmiAccount(text, in: set)
        #expect(account.eGet("total") as? EBigInteger == (try Self.integer(Self.twoTo128PlusOne)))
        #expect(
            account.eGet("totals") as? [EBigInteger]
                == [try Self.integer(Self.twoTo128), -7, try Self.integer(Self.fortyFiveDigits)])
        #expect((account.eGet("rate") as? EBigDecimal)?.description == Self.longDecimal)
        #expect(account.eGet("rates") as? [EBigDecimal] == [try Self.decimal(Self.longFraction), try Self.decimal("2.5")])
    }

    @Test("XMI child elements read as exactly the integers and decimal numbers written")
    func xmiChildElements() async throws {
        let set = await Self.ledgerSet()
        let text = Self.xmi(
            attributes: "",
            children: "<totals>\(Self.twoTo128PlusOne)</totals><totals>5</totals>"
                + "<rates>\(Self.longDecimal)</rates>")
        let (_, account) = try await Self.xmiAccount(text, in: set)
        #expect(account.eGet("totals") as? [EBigInteger] == [try Self.integer(Self.twoTo128PlusOne), 5])
        #expect(account.eGet("rates") as? [EBigDecimal] == [try Self.decimal(Self.longDecimal)])
    }

    @Test("Values inside the range of Int read as Int")
    func smallValues() async throws {
        let set = await Self.ledgerSet()
        let (_, account) = try await Self.xmiAccount(Self.xmi(attributes: #"total="42" rate="5""#), in: set)
        let total = try #require(account.eGet("total"))
        let rate = try #require(account.eGet("rate"))
        #expect(total as? EInt == 42)
        #expect(areEqual(total, BigInt(42)))
        #expect("\(total)" == "42")
        #expect(rate as? EInt == 5)
        #expect(areEqual(rate, 5 as EInt))
    }

    @Test("Texts that are not numbers of the declared type stay texts and are reported")
    func malformedTexts() async throws {
        let set = await Self.ledgerSet()
        let text = Self.xmi(attributes: #"total="-+5" rate="\#(Self.twoTo128)0" totals="1 x""#)
        let (resource, account) = try await Self.xmiAccount(text, in: set)
        #expect(account.eGet("total") as? String == "-+5")
        #expect(account.eGet("rate") as? String == Self.twoTo128 + "0")
        #expect(account.eGet("totals") as? [String] == ["1", "x"])
        let diagnostics = ModelValidator(metamodels: [Self.ledgerPackage()]).validate(await resource.snapshot())
        let reported = diagnostics.filter { $0.code == .invalidValue }.map { "\($0.feature ?? "")=\($0.arguments[1])" }
        #expect(Set(reported) == ["total=-+5", "rate=\(Self.twoTo128)0", "totals=1", "totals=x"])
    }

    @Test("Well-formed values conform to their declared types")
    func wellFormedValuesConform() async throws {
        let set = await Self.ledgerSet()
        let text = Self.xmi(
            attributes: #"total="\#(Self.twoTo128PlusOne)" totals="1 2" rate="\#(Self.longDecimal)" rates="0.5""#)
        let (resource, _) = try await Self.xmiAccount(text, in: set)
        let diagnostics = ModelValidator(metamodels: [Self.ledgerPackage()]).validate(await resource.snapshot())
        #expect(diagnostics.isEmpty)
    }

    @Test("XMI documents write their big numbers back digit for digit")
    func xmiRoundTrip() async throws {
        let set = await Self.ledgerSet()
        let text = Self.xmi(
            attributes: #"total="\#(Self.twoTo128PlusOne)" totals="\#(Self.twoTo128) \#(Self.fortyFiveDigits)" "#
                + #"rate="\#(Self.longDecimal)" rates="\#(Self.longFraction)""#)
        let (resource, account) = try await Self.xmiAccount(text, in: set)
        let written = try await XMISerializer().serialize(resource)
        for digits in [Self.twoTo128PlusOne, Self.twoTo128, Self.fortyFiveDigits, Self.longDecimal, Self.longFraction] {
            #expect(written.contains(digits))
        }
        let (_, reread) = try await Self.xmiAccount(written, in: await Self.ledgerSet())
        for feature in ["total", "totals", "rate", "rates"] {
            #expect(areEqualOptional(reread.eGet(feature), account.eGet(feature)))
        }
    }

    @Test("XMI to JSON to XMI keeps every digit")
    func xmiThroughJSON() async throws {
        let set = await Self.ledgerSet()
        let text = Self.xmi(
            attributes: #"total="\#(Self.twoTo128PlusOne)" totals="\#(Self.twoTo128) \#(Self.twoTo128PlusOne) 3" "#
                + #"rate="\#(Self.longDecimal)" rates="\#(Self.longFraction) -2.5""#)
        let (resource, account) = try await Self.xmiAccount(text, in: set)
        let json = try await JSONSerializer().serialize(resource)
        #expect(json.contains(Self.twoTo128PlusOne))
        #expect(!json.contains("\"\(Self.twoTo128PlusOne)\""))
        let (jsonResource, fromJSON) = try await Self.jsonAccount(json, in: await Self.ledgerSet())
        let xmi = try await XMISerializer().serialize(jsonResource)
        let (_, reread) = try await Self.xmiAccount(xmi, in: await Self.ledgerSet())
        for feature in ["total", "totals", "rate", "rates"] {
            #expect(areEqualOptional(fromJSON.eGet(feature), account.eGet(feature)))
            #expect(areEqualOptional(reread.eGet(feature), account.eGet(feature)))
        }
    }

    // MARK: - JSON

    @Test("JSON numbers read as exactly the integers and decimal numbers written")
    func jsonNumbers() async throws {
        let set = await Self.ledgerSet()
        let text = Self.json(
            #""total": \#(Self.twoTo128), "totals": [\#(Self.twoTo128PlusOne), \#(Self.fortyFiveDigits), 18446744073709551615, 7], "#
                + #""rate": \#(Self.longDecimal), "rates": [\#(Self.longFraction), 1E+3]"#)
        let (_, account) = try await Self.jsonAccount(text, in: set)
        #expect(account.eGet("total") as? EBigInteger == (try Self.integer(Self.twoTo128)))
        #expect(
            account.eGet("totals") as? [EBigInteger]
                == [
                    try Self.integer(Self.twoTo128PlusOne), try Self.integer(Self.fortyFiveDigits),
                    try Self.integer("18446744073709551615"), 7,
                ])
        #expect((account.eGet("rate") as? EBigDecimal)?.description == Self.longDecimal)
        #expect(account.eGet("rates") as? [EBigDecimal] == [try Self.decimal(Self.longFraction), 1000])
    }

    @Test("JSON strings read as exactly the integers and decimal numbers they hold")
    func jsonStrings() async throws {
        let set = await Self.ledgerSet()
        let text = Self.json(#""total": "\#(Self.fortyFiveDigits)", "rate": "12.5", "rates": ["\#(Self.longDecimal)"]"#)
        let (_, account) = try await Self.jsonAccount(text, in: set)
        #expect(account.eGet("total") as? EBigInteger == (try Self.integer(Self.fortyFiveDigits)))
        #expect(account.eGet("rate") as? EDouble == 12.5)
        #expect(account.eGet("rates") as? [EBigDecimal] == [try Self.decimal(Self.longDecimal)])
    }

    @Test("JSON text that a decimal number cannot hold stays text")
    func jsonUnrepresentableDecimal() async throws {
        let set = await Self.ledgerSet()
        let (_, account) = try await Self.jsonAccount(Self.json(#""rate": \#(Self.twoTo128)"#), in: set)
        #expect(account.eGet("rate") as? String == Self.twoTo128)
    }

    @Test("JSON documents write big integers as numbers and read them back")
    func jsonRoundTrip() async throws {
        let set = await Self.ledgerSet()
        let text = Self.json(#""total": "\#(Self.twoTo128)", "rate": "\#(Self.longDecimal)""#)
        let (resource, _) = try await Self.jsonAccount(text, in: set)
        let written = try await JSONSerializer().serialize(resource)
        #expect(written.contains(Self.twoTo128))
        #expect(!written.contains("\"\(Self.twoTo128)\""))
        #expect(written.contains(Self.longDecimal))
        #expect(!written.contains("\"\(Self.longDecimal)\""))
        let (_, reread) = try await Self.jsonAccount(written, in: await Self.ledgerSet())
        #expect(reread.eGet("total") as? EBigInteger == (try Self.integer(Self.twoTo128)))
        #expect((reread.eGet("rate") as? EBigDecimal)?.description == Self.longDecimal)
    }

    @Test("A JSON document with long numbers outside attributes reads")
    func jsonLongNumbersElsewhere() async throws {
        let text = #"{"eClass": "\#(Self.ledgerURI)#//Account", "note": \#(Self.fortyFiveDigits), "other": [\#(Self.twoTo128)]}"#
        let (_, account) = try await Self.jsonAccount(text, in: await Self.ledgerSet())
        #expect(account.eGet("total") == nil)
    }

    @Test("Numbers that need their texts are found outside strings only")
    func longNumberScan() {
        let threshold = JSONNumbers.longNumberDigits
        let long = String(repeating: "7", count: threshold)
        // A numeral that a Double holds faithfully, cut to fewer digits than the threshold.
        let faithful = "0.30000000000000004"
        let short = String(faithful.prefix(Swift.min(threshold - 1, faithful.filter(\.isNumber).count) + 1))
        #expect(short.filter(\.isNumber).count < threshold)
        #expect(OrderedJSON.mayNeedExactNumbers(Data("[\(long)]".utf8)))
        #expect(OrderedJSON.mayNeedExactNumbers(Data("[0.\(long)]".utf8)))
        #expect(OrderedJSON.mayNeedExactNumbers(Data("[-0]".utf8)))
        #expect(OrderedJSON.mayNeedExactNumbers(Data("[0.10000000000000001]".utf8)))
        #expect(!OrderedJSON.mayNeedExactNumbers(Data("[\(short), 123456789012345, \"\(long)\"]".utf8)))
        #expect(!OrderedJSON.mayNeedExactNumbers(Data("[\"\\\"\(long)\"]".utf8)))
    }

    // MARK: - Defaults, Factory and Coding

    @Test("Default values read as exactly the number of their literal")
    func defaultValues() throws {
        let package = Self.ledgerPackage()
        let account = try #require(package.getClassifier("Account") as? EClass)
        let limit = try #require(account.getStructuralFeature(name: "limit"))
        #expect(EcoreDefaultValue.value(for: limit) as? EBigInteger == (try Self.integer(Self.limitLiteral)))
        let integer = try #require(EcorePackage.dataType(.eBigInteger))
        let decimal = try #require(EcorePackage.dataType(.eBigDecimal))
        #expect(!EcoreDefaultValue.isConvertible("-+5", to: integer))
        #expect(!EcoreDefaultValue.isConvertible("5+123456789012345678", to: integer))
        #expect(EcoreDefaultValue.isConvertible(Self.longDecimal, to: decimal))
        #expect(!EcoreDefaultValue.isConvertible(Self.twoTo128, to: decimal))
        #expect(!EcoreDefaultValue.isConvertible("12abc", to: decimal))
    }

    @Test("The factory converts big integer literals exactly and keeps decimal literals")
    func factoryConversion() throws {
        let factory = EFactory(ePackage: Self.ledgerPackage())
        let integer = try #require(EcorePackage.dataType(.eBigInteger))
        let decimal = try #require(EcorePackage.dataType(.eBigDecimal))
        #expect(factory.createFromString(integer, Self.fortyFiveDigits) as? EBigInteger == (try Self.integer(Self.fortyFiveDigits)))
        #expect(factory.createFromString(integer, "5+123456789012345678") == nil)
        #expect(factory.createFromString(decimal, Self.longDecimal) as? String == Self.longDecimal)
        #expect(factory.createFromString(decimal, Self.twoTo128) as? String == Self.twoTo128)
        let value = try Self.integer(Self.twoTo128)
        #expect(factory.convertToString(integer, value) == Self.twoTo128)
    }

    @Test("Coded objects decode big numbers exactly")
    func codableObjects() throws {
        let package = Self.ledgerPackage()
        let account = try #require(package.getClassifier("Account") as? EClass)
        let text = #"{"eClass": "Account", "total": "\#(Self.twoTo128PlusOne)", "rate": "\#(Self.longDecimal)"}"#
        let decoder = JSONDecoder()
        decoder.userInfo[.eClassKey] = account
        let object = try decoder.decode(DynamicEObject.self, from: Data(text.utf8))
        #expect(object.eGet("total") as? EBigInteger == (try Self.integer(Self.twoTo128PlusOne)))
        #expect((object.eGet("rate") as? EBigDecimal)?.description == Self.longDecimal)
        let numbers = try decoder.decode(DynamicEObject.self, from: Data(#"{"eClass": "Account", "total": 42, "rate": 7}"#.utf8))
        #expect(numbers.eGet("total") as? EInt == 42)
        #expect(numbers.eGet("rate") as? EInt == 7)
        #expect(throws: DecodingError.self) {
            try decoder.decode(DynamicEObject.self, from: Data(#"{"eClass": "Account", "total": "-+5"}"#.utf8))
        }
        let encoded = try JSONEncoder().encode(object)
        let reread = try decoder.decode(DynamicEObject.self, from: encoded)
        #expect(reread.eGet("total") as? EBigInteger == (try Self.integer(Self.twoTo128PlusOne)))
        #expect((reread.eGet("rate") as? EBigDecimal)?.description == Self.longDecimal)
    }

    @Test("An emptied list of big integers stays a list of big integers")
    func emptiedList() {
        #expect(ValueList.make([], like: [BigInt(1)]) is [EBigInteger])
        #expect(ValueList.make([], like: [Decimal(1)]) is [EBigDecimal])
    }
}
