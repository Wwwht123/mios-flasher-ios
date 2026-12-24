import XCTest
@testable import MiOSFlasherCore

private final class StorageChannel: RpcChannel {
    let label = "UDP fixture"
    var sent = [[UInt8]]()
    var status: UInt8 = 0
    var corrupt = false
    var orphanBytes = 640
    var moreForever = false
    func close() {}
    func exchange(_ packet: [UInt8], timeout: TimeInterval) throws -> [UInt8] {
        sent.append(packet)
        var r = Array(packet.prefix(24))
        r[5] |= 128
        r[7] = status
        if status != 0 { return r }
        if packet[5] == 48 {
            let clean = packet[6] == 1
            r[6] = clean ? 2 : 3
            r.replaceSubrange(12..<16, with: LE.u32(clean ? orphanBytes : 0))
            r[16] = 24
            for n in [12000000, 4500000, 7500000, 2300000, clean ? 0 : orphanBytes] {
                r.append(contentsOf: LE.u32(n))
            }
            r.append(contentsOf: [0, 16, 8, clean ? 0 : 2])
        } else if packet[5] == 49 {
            let first = packet.u32le(at: 12) == 0
            r[6] = first || moreForever ? 1 : 0
            r.replaceSubrange(12..<16, with: LE.u32(1))
            r[16] = 72
            r.append(contentsOf: LE.u32(3500))
            r.append(contentsOf: [first ? 1 : 0, 3, 0, 0])
            r.append(contentsOf: (first || moreForever ? "原厂" : "file.cfg").utf8)
            r += [UInt8](repeating: 0, count: 96 - r.count)
        }
        if corrupt { r.removeLast() }
        return r
    }
}

final class StorageTests: XCTestCase {
    func testStatsAndConfirmedCleanup() throws {
        let ch = StorageChannel()
        let client = MthClient(channel: ch)
        let s = try client.storageInfo()
        XCTAssertEqual(ch.sent.map { $0[6] }, [0])
        XCTAssertEqual(s.totalBytes, 12000000)
        XCTAssertEqual(s.freeBytes, 4500000)
        XCTAssertEqual(s.usedBytes, 7500000)
        XCTAssertEqual(s.miosBytes, 2300000)
        XCTAssertEqual(s.blockSize, 4096)
        XCTAssertEqual(s.orphanFiles, 2)
        XCTAssertEqual(s.reclaimedFiles, 0)
        let cleaned = try client.cleanOrphans(expected: s)
        XCTAssertEqual(ch.sent.map { $0[6] }, [0, 0, 1])
        XCTAssertTrue(ch.sent.allSatisfy { $0[5] == 48 && $0.count == 24 })
        XCTAssertEqual(cleaned.reclaimedFiles, 2)
        XCTAssertEqual(cleaned.reclaimedBytes, 640)
        XCTAssertThrowsError(try client.cleanOrphans(expected: cleaned))
    }

    func testChangedSnapshotAndOldFirmware() throws {
        let ch = StorageChannel()
        let client = MthClient(channel: ch)
        let s = try client.storageInfo()
        ch.orphanBytes += 1
        XCTAssertThrowsError(try client.cleanOrphans(expected: s))
        ch.status = 1
        XCTAssertThrowsError(try client.storageInfo())
        XCTAssertTrue(ch.sent.allSatisfy { $0[6] == 0 })
    }

    func testReadOnlyPagination() throws {
        let ch = StorageChannel()
        let client = MthClient(channel: ch)
        let items = try client.dataDirectory(["res"])
        XCTAssertEqual(items.map { $0.name }, ["原厂", "file.cfg"])
        XCTAssertTrue(items[0].isDirectory)
        XCTAssertEqual(items[1].size, 3500)
        XCTAssertEqual(ch.sent.map { $0.u32le(at: 12) }, [0, 1])
        XCTAssertTrue(ch.sent.allSatisfy {
            $0[5] == 49 && $0[6] == 0 && $0.u32le(at: 16) == 4 &&
            Array($0.dropFirst(24)) == Array("/data/res\0".utf8)
        })
        XCTAssertThrowsError(try client.dataDirectory([".."]))
        XCTAssertThrowsError(try client.dataDirectory(["a/b"]))
        XCTAssertEqual(ch.sent.count, 2)
    }

    func testTruncatedResponsesAndRepeatedPage() {
        let ch = StorageChannel()
        let client = MthClient(channel: ch)
        ch.corrupt = true
        XCTAssertThrowsError(try client.storageInfo())
        XCTAssertThrowsError(try client.dataDirectory([]))
        ch.corrupt = false
        ch.moreForever = true
        XCTAssertThrowsError(try client.dataDirectory([]))
    }
}
