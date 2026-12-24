import Foundation
import NetworkExtension
import UIKit

/// 一键加入车机 Wi-Fi 热点，并**实测**是否真的连上。
///
/// iOS 没有公开 API 能直接切换 Wi-Fi，唯一的公开途径是 `NEHotspotConfigurationManager`，
/// 它要求**最终安装包的签名**里带 `com.apple.developer.networking.HotspotConfiguration`
/// entitlement。本 App 的包由使用者自行重签，entitlement 未必存在，所以做了兜底。
///
/// 两个坑：
/// 1. `apply` 返回「已在这个网络上」(错误码 13) **不等于手机真的连上了**——iOS 只要在
///    已知网络列表里见过这个 SSID 就会直接返回 13，什么都不做。13 之后必须实测，
///    不通就删掉旧配置重新申请，强制真正加入。
/// 2. `apply` 成功返回时 iOS 往往**还没完成关联 + DHCP**，立刻探测必报 ENETUNREACH。
///    所以先轮询 en0 是否真的拿到车机网段的地址（真连上才有 IP），再测 TCP 端口。
enum HotspotJoiner {

    struct Outcome {
        let joined: Bool
        let message: String
        let localIP: String?
        let rttMs: Int?

        init(joined: Bool, message: String, localIP: String? = nil, rttMs: Int? = nil) {
            self.joined = joined
            self.message = message
            self.localIP = localIP
            self.rttMs = rttMs
        }
    }

    enum ProbeResult {
        case reachable(Int)
        case unreachable(String)
    }

    private enum LinkResult {
        case connected(String, localIP: String, rttMs: Int)
        case noWifi(String)
        case portUnreachable(String, localIP: String)
        case cancelled(String)

        var outcome: Outcome {
            switch self {
            case .connected(let message, let localIP, let rttMs):
                return Outcome(joined: true, message: message, localIP: localIP, rttMs: rttMs)
            case .portUnreachable(let message, let localIP):
                return Outcome(joined: false, message: message, localIP: localIP, rttMs: nil)
            case .noWifi(let message), .cancelled(let message):
                return Outcome(joined: false, message: message, localIP: nil, rttMs: nil)
            }
        }
    }

    /// 保证 completion 只触发一次的线程安全包装，防止并行探测与系统回调重复结算。
    private final class OnceGate {
        private let lock = NSLock()
        private var fired = false

        var isFired: Bool {
            lock.lock()
            defer { lock.unlock() }
            return fired
        }

        func tryFire() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if fired { return false }
            fired = true
            return true
        }
    }

    /// 每轮 join 附带一条进度回调（主线程），方便用户看到“正在等待 DHCP”之类的状态。
    static var onProgress: ((String) -> Void)?

    /// joined == true 表示手机确实在车机热点上（TCP 实测可达）。
    /// 回调保证在主线程。
    /// 注意：NEHotspotConfigurationManager 底层走系统 XPC，必须在后台队列调用，避免阻塞主线程导致页面滑不动。
    static func join(ssid: String, password: String, host: String, port: Int,
                     isCancelled: @escaping () -> Bool = { false },
                     completion: @escaping (Outcome) -> Void) {
        let name = ssid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            DispatchQueue.main.async {
                completion(Outcome(joined: false, message: "还没有车机 SSID，请先点「通过蓝牙读取车机 Wi-Fi 参数」"))
            }
            return
        }

        let gate = OnceGate()
        let finish: (Outcome) -> Void = { outcome in
            guard gate.tryFire() else { return }
            DispatchQueue.main.async { completion(outcome) }
        }

        DispatchQueue.main.async {
            onProgress?("已向系统申请加入 \(name)（若弹窗请点「加入」）")
        }

        // 总超时看门狗（32 秒）：防止某些 iOS 版本下 NEHotspotConfigurationManager 永不回调导致界面一直卡在忙碌态。
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 32) {
            guard !isCancelled() else { return }
            let ip = NetworkInfo.wifiIPv4Address()
            finish(Outcome(
                joined: false,
                message: "加入热点响应超时（当前本机 Wi-Fi IP: \(ip ?? "无")）。若状态栏已连上车机 Wi-Fi，请直接点「延迟连通测试」。",
                localIP: ip
            ))
        }

        // 并行快捷探测：iOS 17/18 上用户点「加入」后 Wi-Fi 往往已连上，但系统 apply 回调可能延迟 10-20 秒。
        // 3 秒后若 en0 已拿到车机同网段 IP 且 TCP 可达，直接宣告连接成功，不再干等系统回调。
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 3.0) {
            let parallelDeadline = Date().addingTimeInterval(24)
            while Date() < parallelDeadline && !isCancelled() && !gate.isFired {
                if let addr = NetworkInfo.wifiIPv4Address(), NetworkInfo.sameSubnet(addr, host) {
                    let started = Date()
                    let channel = NWChannel(host: host.trimmingCharacters(in: .whitespaces), port: UInt16(clamping: port))
                    do {
                        try channel.open(timeout: 2.5)
                        let rtt = max(1, Int((Date().timeIntervalSince(started) * 1000.0).rounded()))
                        channel.close()
                        finish(Outcome(
                            joined: true,
                            message: "已连接车机热点 \(name)（本机 \(addr)），\(host):\(port) 延迟 \(rtt) ms",
                            localIP: addr,
                            rttMs: rtt
                        ))
                        return
                    } catch {
                        channel.close()
                    }
                }
                Thread.sleep(forTimeInterval: 1.0)
            }
        }

        apply(ssid: name, password: password) { error in
            if isCancelled() {
                finish(Outcome(joined: false, message: "已取消加入热点"))
                return
            }
            guard let error = error else {
                DispatchQueue.main.async {
                    onProgress?("系统已接受加入请求，正在等待 Wi-Fi 关联与地址分配...")
                }
                waitForWifiLink(ssid: name, host: host, port: port, deadline: Date().addingTimeInterval(25), isCancelled: isCancelled) { result in
                    finish(result.outcome)
                }
                return
            }

            if isAlreadyAssociated(error) {
                DispatchQueue.main.async {
                    onProgress?("系统提示已记录该热点，正在确认 Wi-Fi 地址和 OTA 端口...")
                }
                waitForWifiLink(ssid: name, host: host, port: port, deadline: Date().addingTimeInterval(6), isCancelled: isCancelled) { result in
                    switch result {
                    case .connected, .portUnreachable, .cancelled:
                        finish(result.outcome)
                    case .noWifi:
                        DispatchQueue.main.async {
                            onProgress?("Wi-Fi 尚无车机网段地址，删除旧记录后重新申请...")
                        }
                        reapply(ssid: name, password: password, host: host, port: port,
                                isCancelled: isCancelled, completion: finish)
                    }
                }
                return
            }

            DispatchQueue.main.async {
                fallback(ssid: name, password: password, reason: describe(error), completion: finish)
            }
        }
    }

    /// 删掉系统里记住的旧配置后重新申请，强制 iOS 真正去连接这个热点（后台队列调用避免 XPC 阻塞主线程）。
    private static func reapply(ssid: String, password: String, host: String, port: Int,
                                isCancelled: @escaping () -> Bool,
                                completion: @escaping (Outcome) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
            apply(ssid: ssid, password: password) { error in
                if isCancelled() {
                    completion(Outcome(joined: false, message: "已取消加入热点"))
                    return
                }
                guard let error = error else {
                    DispatchQueue.main.async {
                        onProgress?("已重新申请加入，正在等待 Wi-Fi 关联与地址分配...")
                    }
                    waitForWifiLink(ssid: ssid, host: host, port: port,
                                    deadline: Date().addingTimeInterval(25),
                                    isCancelled: isCancelled) { result in
                        completion(result.outcome)
                    }
                    return
                }
                if isAlreadyAssociated(error) {
                    completion(Outcome(joined: false,
                                       message: "系统仍认为已在 \(ssid) 上，但 Wi-Fi 没起来。请到「设置 → 无线局域网」手动连接该 SSID。"))
                    return
                }
                DispatchQueue.main.async {
                    fallback(ssid: ssid, password: password, reason: describe(error), completion: completion)
                }
            }
        }
    }

    /// 轮询：Wi-Fi 接口是否真的拿到地址（关联 + DHCP 完成的标志），再用 BSD Socket 实测 TCP。
    private static func waitForWifiLink(ssid: String, host: String, port: Int, deadline: Date,
                                        isCancelled: @escaping () -> Bool,
                                        completion: @escaping (LinkResult) -> Void) {
        let waitSeconds = Int(deadline.timeIntervalSinceNow.rounded(.up))
        DispatchQueue.global(qos: .userInitiated).async {
            var attempt = 0
            while Date() < deadline {
                if isCancelled() {
                    DispatchQueue.main.async { completion(.cancelled("已取消等待热点连接")) }
                    return
                }
                attempt += 1
                let wifiAddr = NetworkInfo.wifiIPv4Address()
                let sameSubnet = wifiAddr.map { NetworkInfo.sameSubnet($0, host) } ?? false
                if let addr = wifiAddr, sameSubnet {
                    DispatchQueue.main.async {
                        onProgress?("Wi-Fi 已关联，手机地址 \(addr)，正在实测 \(host):\(port)...")
                    }
                    probe(host: host, port: port, timeout: 4.0) { result in
                        switch result {
                        case .reachable(let rtt):
                            completion(.connected("已连接车机热点 \(ssid)（本机 \(addr)），\(host):\(port) 延迟 \(rtt) ms", localIP: addr, rttMs: rtt))
                        case .unreachable(let reason):
                            completion(.portUnreachable(
                                "Wi-Fi 已连接（\(addr)），但 TCP \(host):\(port) 不可达：\(reason)。无需重新加入热点；若显示端口拒绝，说明车机 OTA 服务未监听，请重新上电仪表。",
                                localIP: addr))
                        }
                    }
                    return
                }
                if attempt % 4 == 0 {
                    let elapsedSec = attempt / 2
                    let detail = wifiAddr.map { "当前 Wi-Fi 地址 \($0)，与车机 \(host) 不同网段" } ?? "Wi-Fi 还没有地址（未关联或 DHCP 未完成）"
                    DispatchQueue.main.async {
                        onProgress?("等待中（\(elapsedSec) 秒）：\(detail)")
                    }
                }
                Thread.sleep(forTimeInterval: 0.5)
            }
            let wifiAddr = NetworkInfo.wifiIPv4Address()
            let detail = wifiAddr.map { "当前 Wi-Fi 地址是 \($0)，与车机 \(host) 不在同一网段" } ?? "Wi-Fi 始终没有地址"
            DispatchQueue.main.async {
                completion(.noWifi(
                    "等待 \(waitSeconds) 秒后仍未连上 \(ssid)：\(detail)。请到「设置 → 无线局域网」手动选择该 SSID（密码已可复制），并确认「设置 → 本 App → 本地网络」已允许。"))
            }
        }
    }

    private static func apply(ssid: String, password: String, completion: @escaping (Error?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let config = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
            // joinOnce = false：把热点记进系统已知网络，切到后台也不掉线，刷机期间更稳。
            config.joinOnce = false
            NEHotspotConfigurationManager.shared.apply(config, completionHandler: completion)
        }
    }

    /// 与可用参考 IPA 相同：普通 BSD Socket 建立一次 TCP 连接，不绑定 Wi-Fi 接口。
    private static func probe(host: String, port: Int, timeout: TimeInterval,
                              completion: @escaping (ProbeResult) -> Void) {
        let trimmedHost = host.trimmingCharacters(in: .whitespaces)
        guard !trimmedHost.isEmpty, port > 0, port <= 65535 else {
            completion(.unreachable("车机地址无效"))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let started = Date()
            let channel = NWChannel(host: trimmedHost, port: UInt16(port))
            do {
                try channel.open(timeout: timeout)
                channel.close()
                let rtt = Int(Date().timeIntervalSince(started) * 1000)
                DispatchQueue.main.async {
                    onProgress?("BSD TCP 连接成功，耗时 \(rtt) ms")
                    completion(.reachable(rtt))
                }
            } catch {
                channel.close()
                DispatchQueue.main.async { completion(.unreachable(error.localizedDescription)) }
            }
        }
    }

    // NEHotspotConfigurationErrorDomain 的错误码（避免直接引用枚举 case，兼容各 SDK 版本）。
    private static func isAlreadyAssociated(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == NEHotspotConfigurationErrorDomain && ns.code == 13
    }

    private static func describe(_ error: Error) -> String {
        let ns = error as NSError
        guard ns.domain == NEHotspotConfigurationErrorDomain else { return ns.localizedDescription }
        switch ns.code {
        case 0: return "配置无效"
        case 1: return "SSID 不合法"
        case 2: return "WPA 密码不合法"
        case 3: return "WEP 密码不合法"
        case 7: return "你在系统弹窗里点了「取消」"
        case 8: return "系统内部错误，多半是安装包签名里没有 HotspotConfiguration 权限"
        case 9: return "上一个加入请求还没完成"
        case 10: return "系统配置冲突"
        case 12: return "设备不支持保持连接"
        case 14: return "App 不在前台"
        default: return ns.localizedDescription
        }
    }

    private static func fallback(ssid: String, password: String, reason: String,
                                 completion: @escaping (Outcome) -> Void) {
        if !password.isEmpty {
            UIPasteboard.general.string = password
        }
        openWifiSettings()
        let tail = password.isEmpty ? "该热点无密码，直接选中即可。" : "密码已复制到剪贴板，粘贴即可。"
        completion(Outcome(joined: false,
                           message: "系统没能自动加入（\(reason)）。已尝试打开「设置 → 无线局域网」，请选中 \(ssid)，\(tail)"))
    }

    static func openWifiSettings() {
        // App-Prefs 是私有 scheme，能直达无线局域网页；打不开时退回 App 自己的设置页。
        guard let prefs = URL(string: "App-Prefs:root=WIFI") else { return }
        UIApplication.shared.open(prefs, options: [:]) { success in
            if !success { openAppSettings() }
        }
    }

    /// 打开本 App 的系统设置页（「本地网络」权限开关在这里）。
    static func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}
