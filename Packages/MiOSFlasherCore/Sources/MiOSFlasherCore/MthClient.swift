import Foundation

/// Theme service (MTH1) on TCP/UDP 16869: catalog listing, `.ntm` upload,
/// slot activation and slot deletion.
public final class MthClient {
    public static let magic: UInt32 = 0x3148_544D   // "MTH1"
    public static let maxSlots = 8
    public static let chunkBytes = 384
    public static let builtinSlot = 255
    public static let defaultPort = 16869
    /// Retry budgets mirrored from the Android implementation.
    public static let maxChunkCrcRetries = 5     // 分片校验重试
    public static let maxLinkAttempts = 6        // 链路波动断点续传
    public static let maxReconcileAttempts = 2   // 重新对齐上传会话
    public static let maxFullCrcAttempts = 2     // 整包 CRC 重试（整包重传）
    public static let maxCatalogAttempts = 3     // UDP 分页目录尝试次数

    public enum Op: UInt8 {
        case hello = 1
        case list = 2
        case begin = 16
        case data = 17
        case commit = 18
        case abort = 19
        case select = 32
        case delete = 33
        case fsStat = 48
        case fsList = 49
    }

    public struct SlotInfo: Identifiable {
        public let slot: Int
        public let used: Bool
        public let flags: Int
        public let size: Int
        public let crc32: UInt32
        public let slug: String
        public let title: String
        public var id: Int { slot }
        public var isBuiltin: Bool { slot == MthClient.builtinSlot }
    }

    public struct Catalog {
        public let activeSlot: Int
        public let activeState: Int
        public let seq: UInt32
        public let maxThemeBytes: Int
        public let slots: [SlotInfo]
    }

    public struct SelectResult {
        public let activeSlot: Int
        public let seq: UInt32
    }

    public typealias ProgressHandler = (_ offset: Int, _ total: Int, _ message: String) -> Void

    private var channel: RpcChannel
    private var reqSeq: UInt32

    /// Opens a fresh transport (UDP first, TCP fallback) when the link drops
    /// mid-upload, so `upload` can resume instead of failing the whole theme.
    public var channelFactory: (() throws -> RpcChannel)?

    public init(channel: RpcChannel) {
        self.channel = channel
        let seed = UInt32.random(in: 1000...50_000)
        self.reqSeq = seed
    }

    public var transportLabel: String { channel.label }

    public func close() { channel.close() }

    // MARK: - packets

    public func buildPacket(op: Op,
                            slot: Int,
                            reqId: UInt32,
                            offset: Int,
                            length: Int,
                            crc32: UInt32,
                            payload: [UInt8]) -> [UInt8] {
        var packet = LE.u32(Int(MthClient.magic))
        packet.append(1)                      // version
        packet.append(op.rawValue)
        packet.append(UInt8(slot & 0xFF))
        packet.append(0)                      // status (requests always 0)
        packet.append(contentsOf: LE.u32(Int(reqId)))
        packet.append(contentsOf: LE.u32(offset))
        packet.append(contentsOf: LE.u32(length))
        packet.append(contentsOf: LE.u32(Int(crc32)))
        packet.append(contentsOf: payload)
        return packet
    }

    private func nextReqId() -> UInt32 {
        reqSeq &+= 1
        return reqSeq
    }

    @discardableResult
    private func rpc(_ op: Op,
                     slot: Int,
                     offset: Int = 0,
                     length: Int = 0,
                     crc32: UInt32 = 0,
                     payload: [UInt8] = [],
                     timeout: TimeInterval? = nil) throws -> [UInt8] {
        let reqId = nextReqId()
        let packet = buildPacket(op: op, slot: slot, reqId: reqId, offset: offset, length: length, crc32: crc32, payload: payload)
        let effectiveTimeout = timeout ?? (MthHeader.isFlashOp(op.rawValue) ? 14.0 : 3.0)
        // 通道负责丢弃不匹配包并在截止时间内重试（UDP 5 次 / TCP 排空错位帧），
        // 与 Android 的 udpExchangeWithReqId 行为一致；这里不再整体重发，
        // 否则会在车机已处理请求时制造重复包并加剧流错位。
        let response = try channel.exchange(packet, timeout: effectiveTimeout, expectingOp: op.rawValue, reqId: reqId)
        return try validate(response, op: op, reqId: reqId)
    }

    private func validate(_ response: [UInt8], op: Op, reqId: UInt32) throws -> [UInt8] {
        guard response.count >= 24 else {
            throw NinebotError.transport("响应长度不足 (\(response.count) B)")
        }
        let magic = response.u32le(at: 0)
        let version = Int(response[4])
        let responseOp = Int(response[5])
        let status = Int(response[7])
        let responseReqId = response.u32le(at: 8)
        guard magic == MthClient.magic, version == 1, responseOp == (Int(op.rawValue) | 0x80), responseReqId == reqId else {
            throw NinebotError.transport(String(format: "响应包头校验不匹配 (magic=0x%08X, ver=%d, op=0x%02X, st=%d, req=%u/%u)",
                                                magic, version, responseOp, status, responseReqId, reqId))
        }
        if status != 0 {
            throw MthStatusError(status: status,
                                 responseSlot: Int(response[6]),
                                 responseOffset: Int(response.i32le(at: 12)))
        }
        return response
    }

    // MARK: - operations

    public struct Hello {
        public let maxThemeBytes: Int
        public let abiVersion: Int
    }

    /// `timeout` is the overall budget handed to the transport; the probe in
    /// `openSession` passes a short value so an unreachable UDP port falls
    /// back to TCP quickly.
    public func hello(timeout: TimeInterval? = nil) throws -> Hello {
        let response = try rpc(.hello, slot: 0, timeout: timeout)
        return Hello(maxThemeBytes: Int(response.u32le(at: 12)), abiVersion: Int(response.i32le(at: 16)))
    }

    public func catalog() throws -> Catalog {
        let helloInfo = try hello()
        let listResponse = try listResponse()
        guard listResponse.count >= 536, Int(listResponse.i32le(at: 16)) >= 512 else {
            throw NinebotError.transport("车机目录返回长度异常 (\(listResponse.count) B)")
        }
        let activeSlot = Int(listResponse[6])
        let activeState = Int(listResponse.i32le(at: 12)) & 0xFF
        let seq = listResponse.u32le(at: 20)
        var slots = [SlotInfo]()
        for index in 0..<MthClient.maxSlots {
            let base = index * 64 + 24
            let used = Int(listResponse[base]) != 0
            let flags = Int(listResponse[base + 1])
            let size = Int(listResponse.i32le(at: base + 4))
            let crc = listResponse.u32le(at: base + 8)
            let slug = MthClient.boundedCString(listResponse.slice((base + 12)..<(base + 32))) ?? ""
            let titleRaw = MthClient.boundedCString(listResponse.slice((base + 32)..<(base + 64)))
            let title = (titleRaw == nil || titleRaw!.isEmpty) ? "slot_\(index)" : titleRaw!
            slots.append(SlotInfo(slot: index, used: used, flags: flags, size: size, crc32: crc, slug: slug, title: title))
        }
        return Catalog(activeSlot: activeSlot, activeState: activeState, seq: seq, maxThemeBytes: helloInfo.maxThemeBytes, slots: slots)
    }

    /// UDP transports only carry 256-byte catalog pages, so mirror the Android
    /// paging/merge behaviour (3 attempts, then a TCP session fallback).
    private func listResponse() throws -> [UInt8] {
        if channel.label.hasPrefix("TCP") {
            return try rpc(.list, slot: 0)
        }
        var lastError: Error?
        for _ in 0..<MthClient.maxCatalogAttempts {
            do {
                return try pagedListResponse()
            } catch {
                lastError = error
            }
        }
        if let factory = channelFactory {
            let fallback = try factory()
            defer { fallback.close() }
            let packet = buildPacket(op: .list, slot: 0, reqId: nextReqId(), offset: 0, length: 0, crc32: 0, payload: [])
            let reqId = packet.u32le(at: 8)
            let response = try fallback.exchange(packet, timeout: 8.0, expectingOp: MthClient.Op.list.rawValue, reqId: reqId)
            return try validate(response, op: .list, reqId: reqId)
        }
        throw lastError ?? NinebotError.transport("读取车机目录失败")
    }

    private func pagedListResponse() throws -> [UInt8] {
        let page0 = try rpc(.list, slot: 0, offset: 0, length: 4)
        if page0.count >= 536, Int(page0.i32le(at: 16)) >= 512 {
            return page0
        }
        let page1 = try rpc(.list, slot: 0, offset: 4, length: 4)
        guard page0.count >= 280, page1.count >= 280,
              Int(page0.i32le(at: 16)) == 256, Int(page1.i32le(at: 16)) == 256,
              page0.u32le(at: 20) == page1.u32le(at: 20),
              page0[6] == page1[6],
              page0.i32le(at: 12) == page1.i32le(at: 12) else {
            throw NinebotError.transport("UDP 分页目录返回长度异常 (\(page0.count)/\(page1.count) B)")
        }
        var merged = [UInt8](repeating: 0, count: 536)
        for index in 0..<24 { merged[index] = page1[index] }
        let length512 = LE.u32(512)
        for index in 0..<4 { merged[16 + index] = length512[index] }
        merged.replaceSubrange(24..<280, with: page0[24..<280])
        merged.replaceSubrange(280..<536, with: page1[24..<280])
        return merged
    }

    /// Uploads a validated `.ntm` package; returns the slot the dashboard
    /// committed. Mirrors the Android BEGIN/DATA…/COMMIT sequence, including
    /// its resilience budget: per-chunk CRC retries, link-drop resume from the
    /// last acknowledged offset, session re-alignment, whole-package re-upload
    /// when the dashboard rejects the final CRC, and an indeterminate-commit
    /// error (instead of a blind ABORT) when the link dies during COMMIT.
    public func upload(_ package: NtmPackage,
                       data: [UInt8],
                       autoActivate: Bool,
                       progress: ProgressHandler? = nil) throws -> Int {
        let helloInfo = try hello()
        guard helloInfo.abiVersion == 1 else {
            throw NinebotError.transport("车机 NTM ABI 版本不兼容: \(helloInfo.abiVersion)")
        }
        if helloInfo.maxThemeBytes > 0 && package.totalBytes > helloInfo.maxThemeBytes {
            throw NinebotError.validation("主题大小 (\(package.totalBytes) B) 超过车机上限 (\(helloInfo.maxThemeBytes) B)")
        }

        var slot = -1
        var offset = 0
        var linkAttempts = 0
        var reconcileAttempts = 0
        var crcRetries = 0
        var fullCrcAttempts = 0

        func begin() throws -> Int {
            let response = try rpc(.begin,
                                   slot: autoActivate ? 1 : 0,
                                   offset: 0,
                                   length: package.totalBytes,
                                   crc32: package.fullCrc32,
                                   payload: package.slugBytes20)
            let assigned = Int(response[6])
            guard assigned >= 0 && assigned < MthClient.maxSlots else {
                throw NinebotError.transport("车机分配槽位异常: slot=\(assigned)")
            }
            return assigned
        }

        func reconnect(_ reason: String) throws {
            guard let factory = channelFactory else {
                throw NinebotError.transport(reason)
            }
            channel.close()
            channel = try factory()
            linkAttempts += 1
            progress?(offset, package.totalBytes, "链路波动，自动断点续传 (\(linkAttempts)/\(MthClient.maxLinkAttempts))...")
        }

        do {
            slot = try begin()
            progress?(0, package.totalBytes, "车机分配槽位 #\(slot)，开始上传...")

            while offset < package.totalBytes {
                let length = Swift.min(MthClient.chunkBytes, package.totalBytes - offset)
                let chunk = Array(data[offset..<(offset + length)])
                let chunkCrc = CRC32.checksum(chunk)
                do {
                    let response = try rpc(.data,
                                           slot: slot,
                                           offset: offset,
                                           length: length,
                                           crc32: chunkCrc,
                                           payload: chunk)
                    let responseSlot = Int(response[6])
                    guard responseSlot == slot else {
                        throw NinebotError.transport("车机数据应答槽位不一致 (期望 \(slot), 实际 \(responseSlot))")
                    }
                    let nextOffset = Int(response.i32le(at: 12))
                    guard nextOffset == offset + length else {
                        throw NinebotError.transport("分片确认偏移不一致 (\(nextOffset) != \(offset + length))")
                    }
                    offset = nextOffset
                    crcRetries = 0
                    progress?(offset, package.totalBytes, "已上传 \(offset)/\(package.totalBytes) B")
                } catch let status as MthStatusError where status.mthStatus == .crc {
                    crcRetries += 1
                    guard crcRetries <= MthClient.maxChunkCrcRetries else { throw status }
                    progress?(offset, package.totalBytes, "分片校验重试 (\(crcRetries)/\(MthClient.maxChunkCrcRetries))...")
                } catch let status as MthStatusError {
                    // 车机丢了上传会话（例如重连后槽位失效）：重新 BEGIN 并整包重来
                    guard reconcileAttempts < MthClient.maxReconcileAttempts else { throw status }
                    reconcileAttempts += 1
                    progress?(0, package.totalBytes, "重新对齐上传会话 (\(reconcileAttempts)/\(MthClient.maxReconcileAttempts))...")
                    slot = try begin()
                    offset = 0
                    crcRetries = 0
                } catch {
                    // 传输层异常：重连后从已确认偏移继续
                    guard linkAttempts < MthClient.maxLinkAttempts else { throw error }
                    try reconnect(error.localizedDescription)
                }
            }

            progress?(package.totalBytes, package.totalBytes, "写入 Flash 并执行整包 CRC32 校验...")
            let commitResponse: [UInt8]
            do {
                commitResponse = try rpc(.commit,
                                         slot: slot,
                                         offset: 0,
                                         length: 0,
                                         crc32: package.fullCrc32)
            } catch let status as MthStatusError where status.mthStatus == .crc {
                guard fullCrcAttempts < MthClient.maxFullCrcAttempts else { throw status }
                fullCrcAttempts += 1
                progress?(0, package.totalBytes, "整包 CRC 校验重试，重新上传 (\(fullCrcAttempts)/\(MthClient.maxFullCrcAttempts))...")
                return try upload(package, data: data, autoActivate: autoActivate, progress: progress)
            } catch let status as MthStatusError {
                throw status
            } catch {
                // 链路在 COMMIT 期间断开：槽位可能已写入 Flash，不能再发 ABORT
                throw MthIndeterminateCommitError(slot: slot)
            }

            let installed = Int(commitResponse.i32le(at: 12))
            let active = Int(commitResponse[6])
            guard installed == slot else {
                throw NinebotError.transport("车机提交槽位不一致 (期望=\(slot), installed=\(installed), active=\(active))")
            }
            if autoActivate && active != slot {
                throw NinebotError.transport("槽位已写入但未激活 (active=\(active))")
            }
            progress?(package.totalBytes, package.totalBytes, "槽位 #\(slot) 提交成功")
            return slot
        } catch {
            sendAbort(slot: Swift.max(0, slot))
            throw error
        }
    }

    public func select(slot: Int, expectedSeq: UInt32, expectedCrc: UInt32, enforceIdentity: Bool, timeout: TimeInterval? = nil) throws -> SelectResult {
        let response = try rpc(.select,
                               slot: slot,
                               offset: enforceIdentity ? Int(expectedSeq) : 0,
                               length: enforceIdentity ? 1 : 0,
                               crc32: enforceIdentity ? expectedCrc : 0,
                               timeout: timeout)
        return SelectResult(activeSlot: Int(response[6]), seq: response.u32le(at: 20))
    }

    public func delete(slot: Int, expectedSeq: UInt32, expectedCrc: UInt32, enforceIdentity: Bool) throws {
        _ = try rpc(.delete,
                    slot: slot,
                    offset: enforceIdentity ? Int(expectedSeq) : 0,
                    length: enforceIdentity ? 1 : 0,
                    crc32: enforceIdentity ? expectedCrc : 0)
    }

    public func sendAbort(slot: Int) {
        let packet = buildPacket(op: .abort, slot: slot, reqId: nextReqId(), offset: 0, length: 0, crc32: 0, payload: [])
        _ = try? channel.exchange(packet, timeout: 1.0)
    }

    private static func boundedCString(_ bytes: [UInt8]) -> String? {
        guard let end = bytes.firstIndex(of: 0) else { return nil }
        return String(decoding: bytes[0..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension MthClient {
    public struct Storage: Equatable {
        public let totalBytes, freeBytes, usedBytes, miosBytes, orphanBytes: Int
        public let blockSize, miosFiles, orphanFiles, reclaimedBytes, reclaimedFiles: Int
        public var hasOrphans: Bool { orphanBytes > 0 || orphanFiles > 0 }
    }

    public struct DataEntry: Identifiable {
        public let name: String
        public let size: Int
        public let isDirectory: Bool
        public let tag: UInt8
        public var id: String { name }
    }

    public func storageInfo() throws -> Storage {
        try storageRequest(clean: false)
    }

    /// Require a fresh matching snapshot on the same channel before sending
    /// the firmware's orphan collection request. Never delete by file name.
    public func cleanOrphans(expected: Storage) throws -> Storage {
        guard expected.hasOrphans, try storageInfo() == expected else {
            throw NinebotError.validation("存储信息已变化或没有残留，请重新查询")
        }
        return try storageRequest(clean: true)
    }

    private func storageRequest(clean: Bool) throws -> Storage {
        let r: [UInt8]
        do {
            r = try rpc(.fsStat, slot: clean ? 1 : 0, timeout: clean ? 14 : 4)
        } catch let error as MthStatusError where error.status == 1 {
            throw NinebotError.validation("仪表不支持容量查询，请确认已安装 MiOS 1.6.4 或兼容固件")
        }
        guard r.count >= 48, (24...(r.count - 24)).contains(Int(r.u32le(at: 16))) else {
            throw NinebotError.transport("仪表容量回包不完整")
        }
        func value(_ i: Int) -> Int { Int(r.u32le(at: i)) }
        let info = Storage(totalBytes: value(24), freeBytes: value(28), usedBytes: value(32),
                           miosBytes: value(36), orphanBytes: value(40),
                           blockSize: Int(r[44]) + 256 * Int(r[45]), miosFiles: Int(r[46]),
                           orphanFiles: Int(r[47]), reclaimedBytes: clean ? value(12) : 0,
                           reclaimedFiles: clean ? Int(r[6]) : 0)
        guard info.totalBytes > 0, info.freeBytes <= info.totalBytes,
              info.usedBytes <= info.totalBytes else {
            throw NinebotError.transport("仪表未返回有效容量")
        }
        return info
    }

    /// Components come only from directory responses. This is metadata only.
    public func dataDirectory(_ components: [String]) throws -> [DataEntry] {
        func valid(_ name: String) -> Bool {
            !name.isEmpty && name != "." && name != ".." && !name.contains("/")
                && !name.contains("\\") && !name.contains("\0") && name.utf8.count <= 64
        }
        let path = (["", "data"] + components).joined(separator: "/")
        guard components.allSatisfy(valid), path.utf8.count <= 255 else {
            throw NinebotError.validation("目录名无效或路径过长")
        }
        let payload = Array(path.utf8) + [UInt8(0)]
        var entries = [DataEntry]()
        var names = Set<String>()
        var offset = 0
        for _ in 0..<64 {
            let r = try rpc(.fsList, slot: 0, offset: offset, length: 4, payload: payload)
            let count = Int(r.u32le(at: 12))
            let length = Int(r.u32le(at: 16))
            guard count <= 4, length >= count * 72, length <= r.count - 24 else {
                throw NinebotError.transport("目录回包不完整")
            }
            for i in 0..<count {
                let base = 24 + i * 72
                let raw = r[(base + 8)..<(base + 72)].prefix { $0 != 0 }
                guard let name = String(bytes: raw, encoding: .utf8), valid(name) else { continue }
                guard names.insert(name).inserted else {
                    throw NinebotError.transport("目录分页重复，请重新读取")
                }
                entries.append(DataEntry(name: name, size: Int(r.u32le(at: base)),
                                         isDirectory: r[base + 4] != 0, tag: r[base + 5]))
            }
            if r[6] == 0 || count == 0 {
                return entries.sorted {
                    if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            }
            offset += count
        }
        throw NinebotError.transport("目录超过 64 页，无法完整显示")
    }
}
