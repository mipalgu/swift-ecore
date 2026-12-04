//
// DateSpecialValueTests.swift
// EMFBaseTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

/// Verifies that dates whose time is not finite or is beyond the years that the text form
/// holds are written without trapping.
@Suite("Ecore date special values")
struct DateSpecialValueTests {
    /// The text that each writer gives for a date.
    static func texts(_ interval: Double) -> [String] {
        let date = Date(timeIntervalSinceReferenceDate: interval)
        return [
            EcoreDateCoding.emfString(from: date), EcoreDateCoding.fractionalString(from: date),
            EcoreDateCoding.internetString(from: date),
        ]
    }

    @Test("A date after the last writable year is written as the last writable instant",
          arguments: [Double.infinity, .greatestFiniteMagnitude, 1e300, 9.3e18, 1e17])
    func late(interval: Double) {
        #expect(Self.texts(interval) == [
            "999999999-12-31T23:59:59.999+0000", "999999999-12-31T23:59:59.999000Z", "999999999-12-31T23:59:59Z",
        ])
    }

    @Test("A date before the first writable year is written as the first writable instant",
          arguments: [-Double.infinity, -.greatestFiniteMagnitude, -1e300, -9.3e18, -1e17])
    func early(interval: Double) {
        #expect(Self.texts(interval) == [
            "-999999999-01-01T00:00:00.000+0000", "-999999999-01-01T00:00:00.000000Z", "-999999999-01-01T00:00:00Z",
        ])
    }

    @Test("A date whose time is not a number value is written as the reference date")
    func notANumber() {
        #expect(Self.texts(.nan) == ["2001-01-01T00:00:00.000+0000", "2001-01-01T00:00:00.000000Z", "2001-01-01T00:00:00Z"])
    }

    @Test("A date of the last writable year reads back")
    func lastYear() throws {
        let text = "999999999-06-15T12:00:00.000+0000"
        let date = try #require(EcoreDateCoding.emfDate(from: text))
        #expect(EcoreDateCoding.emfString(from: date) == text)
    }
}
