//
// LoadSessionCancellationTests.swift
// ECoreTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import Testing

@testable import ECore

/// A gate that holds the reading of a document until a test opens it.
private actor ReadGate {
    /// Whether a read has arrived at the gate.
    private var hasArrived = false

    /// Whether the gate is open.
    private var isOpen = false

    /// The tasks that wait for a read to arrive.
    private var arrivalWaiters: [CheckedContinuation<Void, Never>] = []

    /// The reads that wait for the gate to open.
    private var openingWaiters: [CheckedContinuation<Void, Never>] = []

    /// Records that a read has arrived and waits until the gate is open.
    func pass() async {
        hasArrived = true
        for waiter in arrivalWaiters { waiter.resume() }
        arrivalWaiters.removeAll()
        guard !isOpen else { return }
        await withCheckedContinuation { openingWaiters.append($0) }
    }

    /// Waits until a read has arrived at the gate.
    func waitForArrival() async {
        guard !hasArrived else { return }
        await withCheckedContinuation { arrivalWaiters.append($0) }
    }

    /// Opens the gate and lets every waiting read continue.
    func open() {
        isOpen = true
        for waiter in openingWaiters { waiter.resume() }
        openingWaiters.removeAll()
    }
}

/// Verifies that a task that waits for the load session of a resource set can be cancelled.
@Suite("Load session cancellation")
struct LoadSessionCancellationTests {
    /// The scheme of the documents that the tests serve.
    static let scheme = "gated"

    /// The document whose reading the gate holds.
    static let heldURI = "\(scheme):/held.ecore"

    /// The text of a document with one package.
    ///
    /// - Parameter name: The name of the package.
    /// - Returns: The document.
    static func document(_ name: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="\(name)" nsURI="http://example.org/gated/\(name)" nsPrefix="\(name)">
          <eClassifiers xsi:type="ecore:EClass" name="Item"/>
        </ecore:EPackage>
        """
    }

    /// A resource set whose documents of the test scheme are served from memory, the held
    /// document only once the gate opens.
    ///
    /// - Parameter gate: The gate that holds the reading of the held document.
    /// - Returns: The resource set.
    fileprivate static func resourceSet(gate: ReadGate) async -> ResourceSet {
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            ClosureURIHandler(
                canHandle: { URL(string: $0)?.scheme == scheme },
                read: { uri in
                    if uri == heldURI { await gate.pass() }
                    let name = URL(string: uri)?.deletingPathExtension().lastPathComponent ?? ""
                    return Data(document(name).utf8)
                })
        ])
        return resourceSet
    }

    /// The number of times that a test yields to other tasks before it stops waiting for
    /// them to wait for the load session.
    static let maximumYields = 1_000_000

    /// Waits until a number of tasks wait for the load session of a resource set.
    ///
    /// - Parameters:
    ///   - count: The number of waiting tasks.
    ///   - resourceSet: The resource set.
    ///   - sourceLocation: The location at which a failure is recorded.
    /// - Throws: An error, recorded as an issue, if fewer tasks wait after
    ///   ``maximumYields`` yields.
    static func waitForWaiters(
        _ count: Int, in resourceSet: ResourceSet, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        for _ in 0..<maximumYields {
            if await resourceSet.ecoreLoadSessionWaiterCount >= count { return }
            await Task.yield()
        }
        let waiting = await resourceSet.ecoreLoadSessionWaiterCount
        try #require(
            waiting >= count, "\(waiting) of \(count) tasks wait for the load session after \(maximumYields) yields",
            sourceLocation: sourceLocation)
    }

    @Test("A cancelled task that waits for the load session stops at once")
    func cancelledWaiterStops() async throws {
        let gate = ReadGate()
        let resourceSet = await Self.resourceSet(gate: gate)
        let holder = Task { try await resourceSet.loadEcoreResource(uri: Self.heldURI) }
        await gate.waitForArrival()
        let waiter = Task { try await resourceSet.loadEcoreResource(uri: "\(Self.scheme):/waiting.ecore") }
        try await Self.waitForWaiters(1, in: resourceSet)

        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        #expect(await resourceSet.ecoreLoadSessionWaiterCount == 0)
        #expect(await resourceSet.loadedResource(at: "\(Self.scheme):/waiting.ecore") == nil)

        await gate.open()
        let held = try await holder.value
        #expect(held.uri == Self.heldURI)
        let later = try await resourceSet.loadEcoreResource(uri: "\(Self.scheme):/later.ecore")
        #expect(await later.getRootObjects().first is EPackage)
    }

    @Test("The task behind a cancelled one takes the load session in its turn")
    func nextWaiterProceeds() async throws {
        let gate = ReadGate()
        let resourceSet = await Self.resourceSet(gate: gate)
        let holder = Task { try await resourceSet.loadEcoreResource(uri: Self.heldURI) }
        await gate.waitForArrival()
        let first = Task { try await resourceSet.loadEcoreResource(uri: "\(Self.scheme):/first.ecore") }
        try await Self.waitForWaiters(1, in: resourceSet)
        let second = Task { try await resourceSet.loadEcoreResource(uri: "\(Self.scheme):/second.ecore") }
        try await Self.waitForWaiters(2, in: resourceSet)

        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(await resourceSet.ecoreLoadSessionWaiterCount == 1)

        await gate.open()
        _ = try await holder.value
        let loaded = try await second.value
        #expect(await loaded.getRootObjects().first is EPackage)
        #expect(await resourceSet.ecoreLoadSessionWaiterCount == 0)
    }

    @Test("A task that is cancelled before it waits for the load session does not wait")
    func alreadyCancelledTaskDoesNotWait() async throws {
        let gate = ReadGate()
        let resourceSet = await Self.resourceSet(gate: gate)
        let holder = Task { try await resourceSet.loadEcoreResource(uri: Self.heldURI) }
        await gate.waitForArrival()
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await resourceSet.loadEcoreResource(uri: "\(Self.scheme):/cancelled.ecore")
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(await resourceSet.ecoreLoadSessionWaiterCount == 0)

        await gate.open()
        _ = try await holder.value
    }
}
