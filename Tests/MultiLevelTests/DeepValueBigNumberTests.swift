//
// DeepValueBigNumberTests.swift
// MultiLevelTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import BigInt
import EMFBase
import Foundation
import Testing

@testable import MultiLevel

/// Verifies that arbitrary precision numbers have the deep values of the numbers they equal.
@Suite("Deep values of big numbers")
struct DeepValueBigNumberTests {
    @Test("Big numbers within the range of Int are integers")
    func integers() throws {
        #expect(LevelPairView.deepValues(of: BigInt(42)) == [.integer(42)])
        #expect(LevelPairView.deepValues(of: Decimal(7)) == [.integer(7)])
        #expect(LevelPairView.deepValues(of: [BigInt(1), BigInt(2)]) == [.integer(1), .integer(2)])
    }

    @Test("Other big numbers are the real numbers nearest to them")
    func reals() throws {
        #expect(LevelPairView.deepValues(of: Decimal(sign: .plus, exponent: -1, significand: 25)) == [.real(2.5)])
        #expect(LevelPairView.deepValues(of: BigInt(1) << 70) == [.real(0x1p70)])
    }
}
