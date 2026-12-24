import SwiftUI
import UIKit
import MiOSFlasherCore

// MARK: - Shared chrome

struct CardContainer<Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Palette.text)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(Palette.muted)
                }
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Palette.stroke, lineWidth: 1))
    }
}

struct KeyValueRow: View {
    let key: String
    let value: String
    var valueColor: Color = Palette.text
    var copyable: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(key)
                .font(.system(size: 12))
                .foregroundColor(Palette.muted)
                .frame(width: 74, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(valueColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            if copyable {
                Button {
                    UIPasteboard.general.string = value
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundColor(Palette.blue)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct Pill: View {
    let text: String
    var color: Color = Palette.blue

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(color)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.15)))
            .overlay(Capsule().stroke(color.opacity(0.4), lineWidth: 0.8))
    }
}

struct ActionButton: View {
    let title: String
    var icon: String? = nil
    var color: Color = Palette.blue
    var filled: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon = icon {
                    Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundColor(filled ? Color.black.opacity(0.85) : color)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(filled ? color : color.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(color.opacity(filled ? 0 : 0.45), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

// MARK: - App 沙盒本机文件列表（免选择器导入）

struct LocalFileList: View {
    @EnvironmentObject private var model: AppModel
    let ext: String
    let asTheme: Bool

    private var files: [LocalFile] {
        model.localFiles.filter { $0.ext == ext }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("本机文件 (.\(ext))")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Palette.amber)
                Spacer()
                Button {
                    model.refreshLocalFiles()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 10))
                        Text("刷新").font(.system(size: 10))
                    }
                    .foregroundColor(Palette.blue)
                }
                .buttonStyle(.plain)
            }

            if files.isEmpty {
                Text("暂无。把 .\(ext) 存到「文件 → 我的 iPhone → MIOS Flasher」后点「刷新」，可直接点列表导入，不走系统选择器。")
                    .font(.system(size: 10))
                    .foregroundColor(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(files) { file in
                    Button {
                        model.importLocalFile(file, asTheme: asTheme)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc")
                                .font(.system(size: 10))
                                .foregroundColor(Palette.muted)
                            Text(file.name)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(Palette.text)
                                .lineLimit(1)
                            Spacer()
                            Text("\(file.size) B")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(Palette.muted)
                        }
                        .padding(.vertical, 5)
                        .padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.black.opacity(0.28)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Root

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showFirmwarePicker = false
    @State private var showThemePicker = false
    @State private var activeModal: ConfirmModalData?

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    HeaderCard()
                    ConnectionCard(activeModal: $activeModal)
                    WifiCard()
                    OtaCard(showFirmwarePicker: $showFirmwarePicker, activeModal: $activeModal)
                    ThemeCard(showThemePicker: $showThemePicker, activeModal: $activeModal)
                    LogCard()
                    Text("协议移植自 miosflasher_v1.6.5.apk (com.mios.flasher) · 仅用于自车仪表固件/主题维护")
                        .font(.system(size: 10))
                        .foregroundColor(Palette.muted)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }

            ConfirmModalHost(modal: $activeModal)
                .allowsHitTesting(activeModal != nil)
                .zIndex(100)
        }
        .preferredColorScheme(.dark)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                    to: nil, from: nil, for: nil)
                }
            }
        }
        .onAppear {
            model.refreshLocalFiles()
            model.refreshLocalWifiStatus(autoProbe: false)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                model.refreshLocalWifiStatus(autoProbe: true)
            }
        }
        .alert("导入结果",
               isPresented: Binding(get: { model.notice != nil },
                                    set: { if !$0 { model.notice = nil } })) {
            Button("好") { model.notice = nil }
        } message: {
            Text(model.notice ?? "")
        }
        .onOpenURL { url in
            switch url.pathExtension.lowercased() {
            case "ntm": model.pickThemeFile(url: url)
            case "bin": model.pickFirmwareFile(url: url)
            default: model.log("[ERR] 不支持的文件类型: \(url.lastPathComponent)")
            }
        }
    }
}

// MARK: - Header

struct HeaderCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.system(size: 24))
                    .foregroundColor(Palette.blue)
                VStack(alignment: .leading, spacing: 1) {
                    Text("MIOS Flasher · iOS")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundColor(Palette.text)
                    Text("九号 TFT 2.5.15「米系」固件 / 主题刷写器")
                        .font(.system(size: 11))
                        .foregroundColor(Palette.muted)
                }
                Spacer()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Pill(text: "v1.6.5 iOS", color: Palette.blue)
                    Pill(text: model.buildLabel, color: Palette.muted)
                    Pill(text: model.bluetoothReady ? "蓝牙已就绪" : "蓝牙未就绪",
                         color: model.bluetoothReady ? Palette.green : Palette.amber)
                    if model.authenticated {
                        Pill(text: "已认证", color: Palette.green)
                    }
                    if let rtt = model.wifiState.rttMs {
                        Pill(text: "Wi-Fi 已通 · \(rtt) ms", color: Palette.green)
                    }
                    if model.flashing {
                        Pill(text: "刷机进行中", color: Palette.amber)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(LinearGradient(colors: [Color(red: 0.10, green: 0.16, blue: 0.28), Palette.card],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Palette.stroke, lineWidth: 1))
    }
}

// MARK: - Card 1: BLE

struct ConnectionCard: View {
    @EnvironmentObject private var model: AppModel
    @Binding var activeModal: ConfirmModalData?

    private var filtered: [DiscoveredDevice] {
        model.showAllDevices ? model.devices : model.devices.filter { $0.looksLikeNinebot }
    }

    var body: some View {
        CardContainer(title: "① 连接车机 (BLE + Encryption2)", subtitle: "先连接蓝牙，用于读取 SN、版本与车机 Wi-Fi 参数") {
            HStack(spacing: 8) {
                ActionButton(title: model.scanning ? "停止扫描" : "扫描车辆",
                             icon: model.scanning ? "stop.circle" : "dot.radiowaves.left.and.right",
                             filled: true) {
                    model.toggleScan()
                }
                ActionButton(title: model.showAllDevices ? "仅显示九号" : "显示全部",
                             icon: "line.3.horizontal.decrease.circle") {
                    model.showAllDevices.toggle()
                }
            }

            HStack(spacing: 6) {
                Circle().fill(model.statusColor).frame(width: 7, height: 7)
                Text(model.statusText)
                    .font(.system(size: 12))
                    .foregroundColor(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !filtered.isEmpty {
                VStack(spacing: 6) {
                    ForEach(filtered.prefix(14)) { device in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(device.name.isEmpty ? "(无名称)" : device.name)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundColor(Palette.text)
                                Text(device.modelName ?? "未识别车型")
                                    .font(.system(size: 10))
                                    .foregroundColor(Palette.muted)
                            }
                            Spacer()
                            Text("\(device.rssi) dBm")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(device.rssi > -70 ? Palette.green : Palette.muted)
                            Button {
                                model.connect(device)
                            } label: {
                                Text("连接")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(Palette.blue)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Palette.blue.opacity(0.15)))
                            }
                            .buttonStyle(.plain)
                            .disabled(model.busy)
                        }
                        .padding(.vertical, 4)
                        Divider().background(Palette.stroke)
                    }
                }
            } else if model.scanning {
                Text("搜索中... 请确认仪表已上电并在手机蓝牙范围内")
                    .font(.system(size: 11))
                    .foregroundColor(Palette.muted)
            }

            if let identity = model.identity {
                Divider().background(Palette.stroke)
                KeyValueRow(key: "车辆 SN", value: identity.serial, copyable: true)
                KeyValueRow(key: "车型", value: identity.modelName ?? "未知")
                KeyValueRow(key: "车辆密钥", value: identity.savedKeyOnVehicle ? "已保存 (可自动登录)" : "未保存 (需临时配对)",
                            valueColor: identity.savedKeyOnVehicle ? Palette.green : Palette.amber)
            }

            Divider().background(Palette.stroke)
            KeyValueRow(key: "本机密钥",
                        value: model.savedKeyCount == 0 ? "钥匙串中暂无车辆密钥" : "钥匙串已保存 \(model.savedKeyCount) 把车辆密钥",
                        valueColor: model.savedKeyCount == 0 ? Palette.muted : Palette.green)

            HStack(spacing: 8) {
                ActionButton(title: model.busy && model.identity != nil ? "配对中..." : "临时配对",
                             icon: "hand.tap", color: Palette.amber, filled: true,
                             disabled: model.identity == nil || model.busy) { model.pair() }
                ActionButton(title: "断开", icon: "xmark.circle", color: Palette.muted,
                             disabled: model.identity == nil && !model.busy) { model.disconnect() }
            }

            ActionButton(title: "清除本机配对密钥", icon: "trash", color: Palette.red,
                         disabled: model.savedKeyCount == 0) {
                let count = model.savedKeyCount
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    activeModal = ConfirmModalData(
                        icon: "lock.slash.fill",
                        accentColor: Palette.red,
                        title: "清除本机配对密钥？",
                        message: "清除后本机将无法自动登录车辆，下次连接需重新「临时配对」并按车把键确认。",
                        details: [
                            ConfirmModalDetail(key: "已保存", value: "\(count) 把车辆密钥", valueColor: Palette.amber)
                        ],
                        confirmTitle: "清除 \(count) 把密钥"
                    ) {
                        model.clearSavedKeys()
                    }
                }
            }

            Text(model.identity == nil
                 ? "「临时配对」需先扫描并连接车辆：握手读到车辆 SN 后才可用（配对要用到车辆返回的 authParameter）。"
                 : "配对需在 60 秒内按一下车把按键确认；成功后密钥写入本机钥匙串，下次连接自动登录。")
                .font(.system(size: 10))
                .foregroundColor(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)

            if model.authenticated {
                Divider().background(Palette.stroke)
                if let tft = model.tftVersionRaw {
                    KeyValueRow(key: "TFT 版本", value: "\(NinebotVersion.format(tft)) (0x\(AppModel.hex4(tft)))")
                }
                if let dis = model.disVersionRaw {
                    KeyValueRow(key: "DIS 版本", value: NinebotVersion.format(dis))
                }
                let banner = model.versionBanner
                Text(banner.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(banner.color)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(banner.color.opacity(0.12)))
            }
        }
    }
}

// MARK: - Card 2: Wi-Fi

struct WifiCard: View {
    @EnvironmentObject private var model: AppModel

    private var sameSubnetNow: Bool {
        guard let ip = model.localWifiIP, !model.tftIP.isEmpty else { return false }
        return NetworkInfo.sameSubnet(ip, model.tftIP.trimmingCharacters(in: .whitespaces))
    }

    var body: some View {
        CardContainer(title: "② 车机 Wi-Fi 通道 (TCP 16868 / 16869)",
                      subtitle: "连上车机热点后会显示绿色就绪横幅，可随时点「延迟连通测试」测 RTT") {
            ActionButton(title: model.wifiBusy && !model.wifiJoining ? "读取中..." : "通过蓝牙读取车机 Wi-Fi 参数",
                         icon: "wifi", filled: true, disabled: !model.authenticated || model.wifiBusy || model.flashing) {
                model.readWifiInfo()
            }

            if let info = model.wifiInfo {
                KeyValueRow(key: "车机 SSID", value: info.ssid.isEmpty ? "(空)" : info.ssid, copyable: true)
                KeyValueRow(key: "Wi-Fi 密码", value: info.password.isEmpty ? "(空)" : info.password, copyable: true)
                KeyValueRow(key: "IP / 端口", value: "\(info.ip):\(info.otaPort)", copyable: true)

                if model.wifiJoining {
                    ActionButton(title: "正在加入热点…（点击取消等待）", icon: "xmark.circle.fill",
                                 color: Palette.amber, filled: true) {
                        model.cancelJoinHotspot()
                    }
                } else {
                    ActionButton(title: model.wifiState.isConnected ? "已连入热点（重新加入）" : "加入热点",
                                 icon: "wifi.router.fill", color: Palette.green, filled: true,
                                 disabled: model.wifiBusy || model.flashing) {
                        model.joinHotspot()
                    }
                }
            }

            // 本机 Wi-Fi IP 实时指示行
            HStack(spacing: 6) {
                Circle()
                    .fill(sameSubnetNow ? Palette.green : (model.localWifiIP != nil ? Palette.amber : Palette.muted))
                    .frame(width: 7, height: 7)
                Text("本机 Wi-Fi IP:")
                    .font(.system(size: 11))
                    .foregroundColor(Palette.muted)
                Text(model.localWifiIP ?? "未连接 Wi-Fi")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(sameSubnetNow ? Palette.green : Palette.text)
                if sameSubnetNow {
                    Pill(text: "同网段", color: Palette.green)
                }
                Spacer()
                Button {
                    model.refreshLocalWifiStatus(autoProbe: false)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundColor(Palette.blue)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.28)))

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("目标 IP")
                        .font(.system(size: 10))
                        .foregroundColor(Palette.muted)
                    TextField("192.168.1.1", text: $model.tftIP)
                        .onChange(of: model.tftIP) { _ in model.handleTftIPChanged() }
                        .font(.system(size: 12, design: .monospaced))
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35)))
                        .foregroundColor(Palette.text)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("端口")
                        .font(.system(size: 10))
                        .foregroundColor(Palette.muted)
                    TextField("16868", text: $model.tftPort)
                        .font(.system(size: 12, design: .monospaced))
                        .keyboardType(.numberPad)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.35)))
                        .foregroundColor(Palette.text)
                        .frame(width: 84)
                }
            }

            // 突出的延迟连通测试按钮（3次 RTT 采样 + 16869 主题端口检测）
            ActionButton(
                title: model.latencyTesting ? "正在测速与连通检测 (3 次采样)..." : "延迟连通测试 (Ping / RTT)",
                icon: model.latencyTesting ? "hourglass" : "speedometer",
                color: Palette.blue,
                filled: true,
                disabled: model.latencyTesting || model.flashing || model.tftIP.trimmingCharacters(in: .whitespaces).isEmpty
            ) {
                model.runLatencyTest(samples: 3)
            }

            HStack(spacing: 8) {
                ActionButton(title: "打开 Wi-Fi 设置", icon: "wifi", color: Palette.blue,
                             disabled: false) { model.openWifiSettings() }
                ActionButton(title: "复制密码", icon: "key.fill", color: Palette.muted,
                             disabled: model.wifiInfo == nil) {
                    if let info = model.wifiInfo { UIPasteboard.general.string = info.password }
                }
            }

            HStack(spacing: 8) {
                ActionButton(title: "复制 SSID", icon: "doc.on.doc", color: Palette.muted,
                             disabled: model.wifiInfo == nil) {
                    if let info = model.wifiInfo { UIPasteboard.general.string = info.ssid }
                }
                ActionButton(title: "权限设置", icon: "gearshape", color: Palette.muted,
                             disabled: false) { model.openAppSettings() }
            }

            // 正向/加载/失败状态横幅
            wifiStatusBanner

            // 延迟测试结果详细卡片
            if let report = model.latencyReport {
                latencyReportCard(report)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("操作步骤").font(.system(size: 11, weight: .semibold)).foregroundColor(Palette.amber)
                Text("1. 上电仪表，等待热点出现（约 20 秒）")
                Text("2. 点「通过蓝牙读取车机 Wi-Fi 参数」拿到 SSID / 密码")
                Text("3. 点「加入热点」或在系统「无线局域网」手动连接后切回本 App（切回会自动探测连通性）")
                Text("4. 点「延迟连通测试」确认丢包 0%、绿色已就绪后再开始刷固件或传主题")
            }
            .font(.system(size: 10))
            .foregroundColor(Palette.muted)
        }
    }

    @ViewBuilder
    private var wifiStatusBanner: some View {
        switch model.wifiState {
        case .connected(let host, let port, let localIP, let rttMs, _):
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(Palette.green)
                    Text("Wi-Fi 通道已连通，可直接刷机")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(Palette.green)
                    Spacer()
                    Pill(text: "\(rttMs) ms", color: Palette.green)
                }
                Text("车机 \(host):\(port)" + (localIP.map { " · 本机 \($0)" } ?? ""))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Palette.text.opacity(0.9))
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.green.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.green.opacity(0.45), lineWidth: 1))

        case .busy(let message):
            HStack(alignment: .center, spacing: 8) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: Palette.blue))
                    .scaleEffect(0.85)
                Text(message)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.blue.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.blue.opacity(0.35), lineWidth: 1))

        case .failed(let message):
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13))
                    .foregroundColor(Palette.red)
                    .padding(.top, 1)
                Text(message)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Palette.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Palette.red.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.red.opacity(0.4), lineWidth: 1))

        case .idle:
            Text(model.wifiStatus)
                .font(.system(size: 11))
                .foregroundColor(Palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func latencyReportCard(_ report: LatencyTestReport) -> some View {
        let accent: Color = report.isConnected ? Palette.green : Palette.red
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("延迟连通测试结果")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Palette.text)
                Spacer()
                Pill(text: "\(report.succeeded)/\(report.attempts) 成功 · \(report.qualityLabel)", color: accent)
            }
            HStack(spacing: 8) {
                metricCell(label: "平均延迟", value: report.avgMs.map { "\($0) ms" } ?? "超时", color: accent)
                metricCell(label: "最小 / 最大",
                           value: (report.minMs != nil && report.maxMs != nil) ? "\(report.minMs!)/\(report.maxMs!) ms" : "-",
                           color: Palette.text)
                metricCell(label: "主题 16869",
                           value: report.themePortReachable ? "可达" : "未响应",
                           color: report.themePortReachable ? Palette.green : Palette.muted)
            }
            if !report.rttSamplesMs.isEmpty {
                let seq = report.rttSamplesMs.enumerated().map { "#\($0.offset + 1): \($0.element)ms" }.joined(separator: "  ")
                Text("逐次采样: \(seq)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(Palette.muted)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.32)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(accent.opacity(0.35), lineWidth: 1))
    }

    private func metricCell(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundColor(Palette.muted)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.04)))
    }
}

// MARK: - Card 3: OTA

struct OtaCard: View {
    @EnvironmentObject private var model: AppModel
    @Binding var showFirmwarePicker: Bool
    @Binding var activeModal: ConfirmModalData?

    private var choiceTitle: String {
        switch model.firmwareChoice {
        case .mios: return AppModel.miosAsset.resourceName
        case .stock: return AppModel.stockAsset.resourceName
        case .custom: return model.importedFirmwareName ?? "未选择文件"
        }
    }

    var body: some View {
        CardContainer(title: "③ 刷写 TFT 固件 (Wi-Fi OTA)",
                      subtitle: "D2X5 包校验 + IAP BEGIN/WRITE/CRC/RESET，128 B 分块，支持断点续传") {
            VStack(spacing: 6) {
                ForEach(model.availableFirmwareChoices) { choice in
                    Button {
                        model.firmwareChoice = choice
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: model.firmwareChoice == choice ? "largecircle.fill.circle" : "circle")
                                .font(.system(size: 13))
                                .foregroundColor(Palette.blue)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(choice.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(Palette.text)
                                Text(sizeHint(choice))
                                    .font(.system(size: 10))
                                    .foregroundColor(Palette.muted)
                            }
                            Spacer()
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 9)
                            .fill(model.firmwareChoice == choice ? Palette.blue.opacity(0.12) : Color.clear))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                ActionButton(title: "导入本地固件", icon: "folder") {
                    model.log("正在打开系统文件选择器…")
                    showFirmwarePicker = true
                }
                ActionButton(title: "校验固件包", icon: "checkmark.shield") { model.inspectFirmware() }
            }

            LocalFileList(ext: "bin", asTheme: false)

            KeyValueRow(key: "当前包", value: choiceTitle)
            if model.flashStage.hasPrefix("校验通过") || model.flashStage.contains("刷机指令已完成") || model.flashStage.contains("刷机指令完成") {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                    Text(model.flashStage)
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(Palette.green)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.green.opacity(0.14)))
            } else if model.flashStage.contains("失败") {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                    Text(model.flashStage)
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(Palette.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.red.opacity(0.14)))
            } else if !model.flashing {
                Text(model.flashStage)
                    .font(.system(size: 11))
                    .foregroundColor(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // 独立高频刷写遥测面板：只订阅 model.flashLive，刷机全程不触发页面其他卡片重绘
            FlashTelemetryPanel(live: model.flashLive, isFlashing: model.flashing)

            HStack(spacing: 8) {
                ActionButton(title: model.flashing ? "刷机中..." : "开始刷机",
                             icon: "arrow.down.circle", color: Palette.green, filled: true,
                             disabled: model.flashing || model.tftIP.isEmpty) {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        activeModal = ConfirmModalData(
                            icon: "exclamationmark.triangle.fill",
                            accentColor: Palette.red,
                            title: "确认刷入 TFT 固件？",
                            message: "即将通过 Wi-Fi OTA 写入仪表固件，完成后仪表将自动重启。",
                            details: [
                                ConfirmModalDetail(key: "方案", value: model.firmwareChoice.title),
                                ConfirmModalDetail(key: "固件包", value: choiceTitle, valueColor: Palette.blue),
                                ConfirmModalDetail(key: "目标地址", value: "\(model.tftIP):\(model.tftPort)")
                            ],
                            warning: "刷写期间请保持仪表持续供电，切勿断电、锁车或远离车机热点。",
                            confirmTitle: "开始刷机"
                        ) {
                            model.startFlash()
                        }
                    }
                }
                ActionButton(title: "取消", icon: "stop.circle", color: Palette.red,
                             disabled: !model.flashing) { model.cancelFlash() }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("注意").font(.system(size: 11, weight: .semibold)).foregroundColor(Palette.red)
                Text("· 仅 TFT 版本 2.5.15 (0x025F) 可刷；版本不符请先用官方 App 升级")
                Text("· 刷写中保持仪表供电，切勿断电或远离热点")
                Text("· 完成后仪表自动重启并校验 A/B 分区（30–60 秒）")
                Text("· 回滚请选择「原厂 2.5.15 回滚包」，流程完全一致")
                Text("· 本版支持 mios-tft v1.6.5：全屏主题管理列表页、修复 TCS 切 X1/X2 误显、消除大主题切换 status=4 与加速 CRC32 校验")
            }
            .font(.system(size: 10))
            .foregroundColor(Palette.muted)
        }
        // 改用 UIKit 选择器（asCopy: true）：SwiftUI 的 .fileImporter 在本工程里出现
        // 「点文件没反应」，回调不回来；UIKit 走 delegate，且系统直接把文件拷进沙盒。
        .sheet(isPresented: $showFirmwarePicker) {
            DocumentPicker(
                onPick: { url in
                    showFirmwarePicker = false
                    model.pickFirmwareFile(url: url)
                },
                onCancel: {
                    showFirmwarePicker = false
                    model.log("已取消选择固件")
                }
            )
        }
    }

    private func sizeHint(_ choice: FirmwareChoice) -> String {
        switch choice {
        case .mios:
            return AppModel.hasBundledMios
                ? "\(AppModel.miosAsset.expectedSize) B · 内置资源，启动时校验 SHA-256"
                : "未内置 · 请选择本地 mios-tft.bin"
        case .stock:
            return AppModel.hasBundledStock
                ? "\(AppModel.stockAsset.expectedSize) B · FullAB 回滚包"
                : "未内置 · 请选择本地原厂回滚包"
        case .custom: return "从「文件」App 选择 mios-tft.bin 类 D2X5 包"
        }
    }
}

// MARK: - Isolated live OTA telemetry panel (zero parent-view re-render)

struct FlashTelemetryPanel: View {
    @ObservedObject var live: FlashLiveState
    let isFlashing: Bool

    private var t: FlashTelemetry { live.telemetry }

    private var accentColor: Color {
        switch t.phase {
        case .failed: return Palette.red
        case .verifying, .rebooting: return Palette.amber
        case .completed, .transferring: return Palette.green
        default: return Palette.blue
        }
    }

    var body: some View {
        if isFlashing || t.hasActivity {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    if isFlashing {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: accentColor))
                            .scaleEffect(0.8)
                    } else if t.phase == .completed {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundColor(Palette.green)
                    } else if t.phase == .failed {
                        Image(systemName: "xmark.octagon.fill")
                            .foregroundColor(Palette.red)
                    }
                    Pill(text: t.phase.shortLabel, color: accentColor)
                    Spacer()
                    Text(String(format: "%.1f%%", min(100.0, max(0.0, t.fraction * 100.0))))
                        .font(.system(size: 20, weight: .heavy, design: .monospaced))
                        .foregroundColor(accentColor)
                }

                ProgressView(value: min(1.0, max(0.0, t.fraction)))
                    .progressViewStyle(LinearProgressViewStyle(tint: accentColor))

                // 2 x 3 实时数字参数网格
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        telemetryBox(
                            title: "已写入 / 总大小",
                            value: t.totalBytes > 0 ? "\(formatMB(t.sentBytes)) / \(formatMB(t.totalBytes))" : "-",
                            sub: t.totalBytes > 0 ? "\(t.sentBytes) / \(t.totalBytes) B" : "等待校验"
                        )
                        telemetryBox(
                            title: "数据包 (128 B)",
                            value: t.totalPackets > 0 ? "\(t.packetIndex) / \(t.totalPackets)" : "-",
                            sub: "batch=\(t.batchAck) · 重传 \(t.retryCount)"
                        )
                    }
                    HStack(spacing: 6) {
                        telemetryBox(
                            title: "实时速率",
                            value: t.bytesPerSecond > 0 ? String(format: "%.1f KB/s", t.bytesPerSecond / 1024.0) : "-",
                            sub: t.targetEndpoint.isEmpty ? "TCP OTA" : t.targetEndpoint
                        )
                        telemetryBox(
                            title: "已耗时 / 预计剩余",
                            value: "\(formatSec(t.elapsedSeconds)) / \(t.remainingSeconds.map(formatSec) ?? "-")",
                            sub: isFlashing ? "已开启防息屏保护" : "传输结束"
                        )
                    }
                }

                Text(t.stageText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(Palette.text.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.36)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(accentColor.opacity(0.4), lineWidth: 1))
        }
    }

    private func telemetryBox(title: String, value: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5))
                .foregroundColor(Palette.muted)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(sub)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundColor(Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.04)))
    }

    private func formatMB(_ bytes: Int) -> String {
        if bytes < 1_048_576 {
            return String(format: "%.1f KB", Double(bytes) / 1024.0)
        }
        return String(format: "%.2f MB", Double(bytes) / 1_048_576.0)
    }

    private func formatSec(_ sec: TimeInterval) -> String {
        let clamped = max(0, sec)
        if clamped < 60 {
            return String(format: "%.1fs", clamped)
        }
        let m = Int(clamped) / 60
        let s = Int(clamped) % 60
        return String(format: "%dm%02ds", m, s)
    }
}

// MARK: - Card 4: Themes

struct ThemeCard: View {
    @EnvironmentObject private var model: AppModel
    @Binding var showThemePicker: Bool
    @Binding var activeModal: ConfirmModalData?

    var body: some View {
        CardContainer(title: "④ 主题管理 (MTH1 / NTM1)",
                      subtitle: "TCP 或 UDP 16869，8 槽位，单包上限 1 MB") {
            HStack(spacing: 8) {
                ActionButton(title: model.themeBusy ? "通信中..." : "刷新目录",
                             icon: "arrow.clockwise", filled: true, disabled: model.themeBusy) {
                    model.refreshCatalog()
                }
                ActionButton(title: "导入 .ntm", icon: "square.and.arrow.down") {
                    model.log("正在打开系统文件选择器…")
                    showThemePicker = true
                }
            }

            StoragePanel()

            LocalFileList(ext: "ntm", asTheme: true)

            if let catalog = model.catalog {
                HStack(spacing: 6) {
                    Pill(text: catalog.activeSlot == MthClient.builtinSlot ? "激活: 内置" : "激活: #\(catalog.activeSlot)",
                         color: Palette.green)
                    Pill(text: "seq \(catalog.seq)", color: Palette.blue)
                    Pill(text: "上限 \(catalog.maxThemeBytes / 1024) KB", color: Palette.muted)
                }
                VStack(spacing: 6) {
                    ForEach(catalog.slots) { slot in
                        HStack(spacing: 8) {
                            Text("#\(slot.slot == MthClient.builtinSlot ? "内置" : String(slot.slot))")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(Palette.muted)
                                .frame(width: 42, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(slot.used ? slot.title : "(空槽位)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(slot.used ? Palette.text : Palette.muted)
                                Text(slot.used ? "\(slot.slug) · \(slot.size) B" : "未写入")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(Palette.muted)
                            }
                            Spacer()
                            if slot.used && slot.slot != MthClient.builtinSlot {
                                Button {
                                    model.selectSlot(slot.slot)
                                } label: {
                                    Text(catalog.activeSlot == slot.slot ? "已激活" : "切换")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(catalog.activeSlot == slot.slot ? Palette.green : Palette.blue)
                                }
                                .buttonStyle(.plain)
                                .disabled(model.themeBusy)
                                Button {
                                    let isActive = catalog.activeSlot == slot.slot
                                    var details: [ConfirmModalDetail] = [
                                        ConfirmModalDetail(key: "主题名称", value: slot.title),
                                        ConfirmModalDetail(key: "标识大小", value: "\(slot.slug) · \(formatSlotSize(slot.size))", valueColor: Palette.muted)
                                    ]
                                    if isActive {
                                        details.append(ConfirmModalDetail(key: "当前状态", value: "正在使用（删除后将切回内置主题）", valueColor: Palette.amber))
                                    }
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                        activeModal = ConfirmModalData(
                                            icon: "trash.fill",
                                            accentColor: Palette.red,
                                            title: "删除槽位 #\(slot.slot) 的主题？",
                                            message: "删除后该主题将从仪表移除，如需使用需重新上传。",
                                            details: details,
                                            confirmTitle: "确认删除"
                                        ) {
                                            model.deleteSlot(slot.slot)
                                        }
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundColor(Palette.red)
                                }
                                .buttonStyle(.plain)
                                .disabled(model.themeBusy)
                            }
                        }
                        .padding(.vertical, 3)
                        Divider().background(Palette.stroke)
                    }
                }
            } else {
                Text("尚未读取目录。请先在卡片 ② 建立 Wi-Fi 通道。")
                    .font(.system(size: 11))
                    .foregroundColor(Palette.muted)
            }

            VStack(spacing: 8) {
                ForEach(AppModel.availableBuiltinThemes) { theme in
                    ActionButton(title: "上传内置 \(theme.title)", icon: "paintpalette",
                                 color: themeColor(theme),
                                 filled: true, disabled: model.themeBusy) {
                        model.uploadTheme(builtinTheme: theme)
                    }
                }
                if AppModel.availableBuiltinThemes.isEmpty {
                    ActionButton(title: "内置主题未提供", icon: "paintpalette", color: Palette.muted,
                                 filled: true, disabled: true) {}
                }
                ActionButton(title: model.importedThemeName == nil ? "上传本地主题 (未选择)" : "上传本地主题: \(model.importedThemeName!)",
                             icon: "square.and.arrow.up", disabled: model.themeBusy || model.importedThemeData == nil) {
                    model.uploadTheme()
                }
            }

            Text("· v1.6.5 已内置 小米澎湃 OS·光域（置顶）/ EVA / BMW iDrive 8 / KTM 四套独立主题菜单升级版；旧槽位不会自动覆盖，请先切回内置或删除旧槽位")
                .font(.system(size: 10))
                .foregroundColor(Palette.muted)
                .frame(maxWidth: .infinity, alignment: .leading)

            ThemeProgressPanel(live: model.themeLive,
                               fallbackStage: model.themeStage,
                               isUploading: model.themeBusy)
        }
        .sheet(isPresented: $showThemePicker) {
            DocumentPicker(
                onPick: { url in
                    showThemePicker = false
                    model.pickThemeFile(url: url)
                },
                onCancel: {
                    showThemePicker = false
                    model.log("已取消选择主题")
                }
            )
        }
    }

    private func formatSlotSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        return String(format: "%.1f KB", Double(bytes) / 1024.0)
    }

    private func themeColor(_ theme: BuiltinTheme) -> Color {
        switch theme {
        case .xiaomi: return Palette.amber
        case .eva: return Palette.red
        case .bmw: return Palette.blue
        case .ktm: return Palette.green
        }
    }
}

// MARK: - Isolated theme upload progress panel

struct ThemeProgressPanel: View {
    @ObservedObject var live: ThemeLiveState
    let fallbackStage: String
    let isUploading: Bool

    var body: some View {
        let displayStage = (isUploading && live.progress > 0) ? live.stage : fallbackStage
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if isUploading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: Palette.amber))
                        .scaleEffect(0.75)
                }
                Text(displayStage)
                    .font(.system(size: 11))
                    .foregroundColor(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if live.progress > 0 {
                    Text("\(Int((min(1.0, max(0.0, live.progress)) * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(Palette.amber)
                }
            }
            if live.progress > 0 {
                ProgressView(value: min(1.0, max(0.0, live.progress)))
                    .progressViewStyle(LinearProgressViewStyle(tint: Palette.amber))
            }
        }
    }
}

// MARK: - Card 5: log

struct LogCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        CardContainer(title: "⑤ 运行日志", subtitle: "共 \(model.logs.count) 条") {
            ScrollViewReader { proxy in
                HStack(spacing: 8) {
                    ActionButton(title: "复制全部", icon: "doc.on.doc", color: Palette.muted) {
                        UIPasteboard.general.string = model.logs.joined(separator: "\n")
                    }
                    ActionButton(title: "最新底部", icon: "arrow.down.to.line", color: Palette.blue,
                                 disabled: model.logs.isEmpty) {
                        if let last = model.logs.indices.last {
                            proxy.scrollTo(last, anchor: .bottom)
                        }
                    }
                    ActionButton(title: "清空", icon: "trash", color: Palette.muted) { model.clearLog() }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.logs.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(item.element.contains("[ERR]") ? Palette.red : Palette.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(item.offset)
                        }
                    }
                }
                .frame(height: 180)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.black.opacity(0.35)))
            }
        }
    }
}
