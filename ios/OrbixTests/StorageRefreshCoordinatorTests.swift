import XCTest
@testable import Orbix

@MainActor
final class StorageRefreshCoordinatorTests: XCTestCase {
    private func state(_ bytes: Int64) throws -> ServerState {
        let data = try JSONSerialization.data(withJSONObject: [
            "alltime_dl": 0, "alltime_ul": 0, "total_wasted_session": 0,
            "dht_nodes": 0, "free_space_on_disk": bytes
        ])
        return try JSONDecoder().decode(ServerState.self, from: data)
    }

    func testFileDeletionImmediatelySamplesThenRechecksActualValues() async throws {
        let server = UUID()
        var calls = 0
        var values: [Int64] = []
        let worker = StorageRefreshCoordinator(delays: [0, 0, 0, 0], fetch: {
            calls += 1
            return try self.state(Int64(calls) * 1024)
        }, generation: { server }, onUpdate: { values.append($0.state.freeSpaceOnDisk) })
        worker.schedule(deleteFiles: true)
        await worker.waitForPendingRefresh()
        XCTAssertEqual(calls, 4)
        XCTAssertEqual(values, [1024, 2048, 3072, 4096])
    }

    func testRecordOnlyRemovalRefreshesOnceWithoutAssumingFreedSpace() async throws {
        let server = UUID()
        var values: [Int64] = []
        let worker = StorageRefreshCoordinator(delays: [0, 0, 0], fetch: {
            try self.state(1024)
        }, generation: { server }, onUpdate: { values.append($0.state.freeSpaceOnDisk) })
        worker.schedule(deleteFiles: false)
        await worker.waitForPendingRefresh()
        XCTAssertEqual(values, [1024])
    }

    func testSwitchingServersDiscardsTheOldSample() async throws {
        var server = UUID()
        var values: [Int64] = []
        let worker = StorageRefreshCoordinator(delays: [0, 0], fetch: {
            server = UUID()
            return try self.state(2048)
        }, generation: { server }, onUpdate: { values.append($0.state.freeSpaceOnDisk) })
        worker.schedule(deleteFiles: true)
        await worker.waitForPendingRefresh()
        XCTAssertTrue(values.isEmpty)
    }

    func testFailedReadNeverInventsAFreeSpaceValue() async {
        let server = UUID()
        var values: [Int64] = []
        let worker = StorageRefreshCoordinator(delays: [0, 0], fetch: {
            throw URLError(.timedOut)
        }, generation: { server }, onUpdate: { values.append($0.state.freeSpaceOnDisk) })
        worker.schedule(deleteFiles: true)
        await worker.waitForPendingRefresh()
        XCTAssertTrue(values.isEmpty)
    }
}
