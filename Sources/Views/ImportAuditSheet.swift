import SwiftUI

struct AuditBox: Identifiable {
    let audit: ImportAudit
    var id: String { "\(audit.verdict)-\(audit.sizeText)-\(audit.teamID ?? "")" }
}

/// 导入前的验签结果 + 版本号确认
struct ImportAuditSheet: View {
    let audit: ImportAudit
    let sourceURL: URL?
    @ObservedObject var registry: VersionRegistry
    var onError: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var versionID = "1.21.4"
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("验签结果") {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: audit.canInstall ? "checkmark.seal.fill" : "xmark.seal.fill")
                            .foregroundStyle(audit.canInstall ? .green : .red)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(audit.title).font(.headline)
                            Text(audit.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("架构", value: audit.arch ?? "未知")
                    LabeledContent("大小", value: audit.sizeText)
                    LabeledContent("文件 Team", value: audit.teamID ?? "无（未签名）")
                    LabeledContent("主 App Team", value: audit.appTeamID ?? "读不出")
                }

                if let advice = audit.advice {
                    Section("怎么才能导入") {
                        Text(advice).font(.footnote).foregroundStyle(.orange)
                        Text("重签命令示例（在 Mac 上）：codesign -f -s \"Apple Development: 你的名字\" -i com.mobilite.game GameRuntime.dylib")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                if audit.canInstall {
                    Section("版本号") {
                        TextField("例如 1.21.4", text: $versionID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("导入后会出现在版本列表里，标记「手动导入」。资源仍需要在版本页单独下载。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("导入版本")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if audit.canInstall {
                        Button(busy ? "导入中…" : "导入") { doImport() }
                            .disabled(busy || versionID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }

    private func doImport() {
        guard let sourceURL else { onError("选文件丢失，请重新选"); return }
        busy = true
        defer { busy = false }
        do {
            _ = try BinaryImport.install(from: sourceURL, versionID: versionID)
            try BinaryImport.register(versionID: versionID)
            registry.load()
            Log.shared.info("手动导入版本 \(versionID) 成功")
            dismiss()
        } catch {
            onError(error.localizedDescription)
            dismiss()
        }
    }
}
