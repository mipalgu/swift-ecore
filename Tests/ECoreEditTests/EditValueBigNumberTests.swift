//
// EditValueBigNumberTests.swift
// ECoreEditTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Testing

@testable import ECoreEdit

/// Verifies that arbitrary precision integers are recorded as the integers they equal.
@Suite("Edit values of big integers")
struct EditValueBigNumberTests {
    @Test("A big integer within the range of Int is recorded as that Int")
    func smallBigInteger() {
        #expect(EditValue(BigInt(42)) == .int(42))
        #expect(EditValue(BigInt(-7)) == .int(-7))
    }

    @Test("A big integer beyond the range of Int is not recorded")
    func largeBigInteger() {
        #expect(EditValue(BigInt(1) << 64) == nil)
    }
}
