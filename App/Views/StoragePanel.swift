import SwiftUI
import MiOSFlasherCore

struct StoragePanel: View {
    @EnvironmentObject private var model: AppModel
    @State private var pending: MthClient.Storage?

    private var busy: Bool { model.themeBusy || model.flashing || model.wifiBusy }

    private func bytes(_ n: Int) -> String {
        if n < 1024 { return "\(n) B" }
        if n < 1048576 { return String(format: "%.1f KiB", Double(n) / 1024) }
        return String(format: "%.2f MiB", Double(n) / 1048576)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("仪表存储 · /data").font(.subheadline.bold()).foregroundColor(Palette.text)
                Spacer()
                Button("查询容量") { model.manageStorage(.query) }.disabled(busy)
            }
            if let s = model.storage {
                ProgressView(value: Double(s.usedBytes), total: Double(s.totalBytes))
                    .tint(s.freeBytes < 1126400 ? Palette.amber : Palette.blue)
                KeyValueRow(key: "已用 / 总计", value: "\(bytes(s.usedBytes)) / \(bytes(s.totalBytes))")
                KeyValueRow(key: "可用", value: "\(bytes(s.freeBytes)) · \(s.freeBytes) B")
                KeyValueRow(key: "MiOS", value: "\(bytes(s.miosBytes)) · \(s.miosFiles) 个文件")
                KeyValueRow(key: "可清理", value: "\(bytes(s.orphanBytes)) · \(s.orphanFiles) 个文件")
                if s.freeBytes < 1126400 {
                    Text("剩余空间较少，上传大主题前请先核对占用。").foregroundColor(Palette.amber)
                }
                HStack {
                    Button("浏览目录") { model.manageStorage(.browse([])) }
                    Spacer()
                    Button("清理 MiOS 残留", role: .destructive) { pending = s }
                        .disabled(!s.hasOrphans)
                }
                .disabled(busy)
            }
            Text(model.storageNote).foregroundColor(Palette.muted).fixedSize(horizontal: false, vertical: true)
            if let entries = model.storageEntries {
                directory(entries)
            }
        }
        .font(.footnote)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.blue.opacity(0.06)))
        .alert("清理 MiOS 残留？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { snapshot in
            Button("取消", role: .cancel) {}
            Button("确认清理", role: .destructive) { model.manageStorage(.clean(snapshot)) }
        } message: { snapshot in
            Text("预计 \(snapshot.orphanFiles) 个文件，\(bytes(snapshot.orphanBytes))。停车并停止上传后再操作。由仪表清理未引用的旧主题和临时文件，不可撤销。")
        }
    }

    private func directory(_ entries: [MthClient.DataEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text((["", "data"] + model.storagePath).joined(separator: "/"))
                .font(.footnote.monospaced()).foregroundColor(Palette.text)
            HStack {
                Button("上一级") { model.manageStorage(.browse(Array(model.storagePath.dropLast()))) }
                    .disabled(model.storagePath.isEmpty || busy)
                Spacer()
                Button("重新读取") { model.manageStorage(.browse(model.storagePath)) }.disabled(busy)
                Button("收起") { model.storageEntries = nil }.disabled(busy)
            }
            if entries.isEmpty { Text("目录为空").foregroundColor(Palette.muted) }
            ForEach(entries) { entry in
                if entry.isDirectory {
                    Button {
                        model.manageStorage(.browse(model.storagePath + [entry.name]))
                    } label: {
                        Label(entry.name, systemImage: "folder").frame(maxWidth: .infinity, alignment: .leading)
                    }.disabled(busy)
                } else {
                    HStack {
                        Text(entry.name).foregroundColor(Palette.text)
                        Spacer()
                        Text(bytes(entry.size)).foregroundColor(Palette.muted)
                    }
                }
            }
        }
    }
}
