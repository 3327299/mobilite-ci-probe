import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 版本列表

struct VersionsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var registry: VersionRegistry
    @ObservedObject var auth: MicrosoftAuth

    @State private var selectedID: String?
    @State private var offlineName: String = ""
    @State private var confirmWipe: GameVersion?
    @StateObject private var downloader = AssetsDownloader()
    @State private var includeSounds = false
    @State private var showImporter = false
    @State private var pendingAudit: ImportAudit?
    @State private var pendingURL: URL?
    @State private var importError: String?

    var body: some View {
        NavigationStack {
            List {
                launchSection
                loginSection
                statusSection
                versionsSection
                if let err = model.lastError {
                    Section {
                        Text(err).font(.footnote).foregroundStyle(.red)
                    }
                }
                Section("说明") {
                    Text("这里的每个版本都是构建阶段用 MobiVM + JvmDowngrader 提前编译好的原生二进制，随 IPA 一起分发。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("切版本 = 退出当前游戏，再启动另一个；同进程不热切换。存档与设置按版本隔离。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("MobiLite")
            .toolbar {
                if model.runtime.isRunning {
                    Button("退出游戏") { model.stopGame() }
                }
            }
            .confirmationDialog("清除 \(confirmWipe?.id ?? "") 的本地数据？",
                               isPresented: Binding(get: { confirmWipe != nil },
                                                    set: { if !$0 { confirmWipe = nil } })) {
                Button("删除存档与设置", role: .destructive) {
                    if let v = confirmWipe { model.wipe(v) }
                    confirmWipe = nil
                }
                Button("取消", role: .cancel) { confirmWipe = nil }
            } message: {
                Text("只删该版本的 saves / options.txt / 资源包，不影响其他版本。")
            }
        }
        .onAppear {
            registry.load()
            if selectedID == nil { selectedID = registry.versions.first?.id }
        }
    }

    // MARK: 启动

    private var selectedVersion: GameVersion? {
        guard let id = selectedID else { return registry.versions.first }
        return registry.versions.first { $0.id == id } ?? registry.versions.first
    }

    private var launchSection: some View {
        Section("启动") {
            if let v = selectedVersion {
                Button {
                    model.beginLaunch(v, registry: registry)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: model.runtime.isRunning ? "stop.fill" : "play.fill")
                        Text(model.runtime.isRunning ? "游戏运行中" : "启动游戏 · \(v.displayName)")
                            .font(.headline)
                        Spacer()
                        if model.isBusy { ProgressView() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isBusy || model.runtime.isRunning)

                // 资源：可以下（数据）。二进制：不能下（代码）。
                if downloader.running {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: downloader.progress)
                        Text(downloader.detail + " · " + sizeLine(downloader))
                            .font(.caption2).foregroundStyle(.secondary)
                        Button("取消下载", role: .destructive) { downloader.cancel() }
                            .buttonStyle(.bordered)
                    }
                } else {
                    Button {
                        try? VersionStorage.shared.prepare(v.id)
                        downloader.start(versionDir: VersionStorage.shared.versionDir(v.id),
                                         includeSounds: includeSounds)
                    } label: {
                        Label(includeSounds ? "下载资源（含声音 ≈ 406MB）" : "下载必要资源（贴图+语言 ≈ 104MB）",
                              systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isBusy)
                    Toggle("同时下载声音（+302MB）", isOn: $includeSounds)
                        .font(.footnote)
                }
                if let e = downloader.lastError {
                    Text(e).font(.footnote).foregroundStyle(.red)
                }

                if let rep = model.preflight {
                    ForEach(rep.items) { item in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: item.ok ? "checkmark.circle.fill"
                                                     : (item.fatal ? "xmark.octagon.fill" : "exclamationmark.triangle.fill"))
                                .foregroundStyle(item.ok ? .green : (item.fatal ? .red : .orange))
                                .font(.footnote)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.footnote)
                                Text(item.detail).font(.caption2).foregroundStyle(.secondary)
                                if let fix = item.fix, !item.ok {
                                    Text(fix).font(.caption2).foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                }
            } else {
                Text("还没有任何内置版本。先在 macOS/CI 上跑 AOT，把二进制放进 Frameworks/Versions。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func sizeLine(_ d: AssetsDownloader) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: d.bytesDone) + " / " + f.string(fromByteCount: d.bytesTotal)
    }

    // MARK: 登录

    @ViewBuilder
    private var loginSection: some View {
        Section("账号") {
            if let s = auth.session {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.name).font(.headline)
                        if s.isOffline {
                            Text("离线账号 · 只能单机/局域网（UUID \(s.uuid.prefix(8))…）")
                                .font(.caption).foregroundStyle(.orange)
                        } else {
                            Text(s.isExpired ? "access token 已过期（启动前会自动 refresh）" : "已登录 · 正版校验通过")
                                .font(.caption)
                                .foregroundStyle(s.isExpired ? .orange : .green)
                        }
                    }
                    Spacer()
                    Button("退出") { auth.signOut() }.buttonStyle(.bordered)
                }
            } else if auth.isBusy {
                VStack(alignment: .leading, spacing: 8) {
                    Text("在浏览器打开下面的地址，输入这串码：").font(.footnote)
                    Text(auth.verificationURL ?? "https://microsoft.com/link")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(auth.userCode ?? "……")
                        .font(.system(.title2, design: .monospaced)).bold()
                    HStack {
                        Button("复制代码") {
                            UIPasteboard.general.string = auth.userCode
                        }.buttonStyle(.bordered)
                        Button("取消", role: .destructive) { auth.cancelLogin() }
                            .buttonStyle(.bordered)
                    }
                }
            } else {
                Button {
                    auth.beginDeviceCodeLogin()
                } label: {
                    Label("用微软账号登录（正版）", systemImage: "person.badge.key")
                }
                if !auth.hasClientID {
                    Text("还没配置客户端 ID —— 先去「设置 → 微软登录」填一个，否则点登录只会收到 AADSTS700016。")
                        .font(.caption).foregroundStyle(.orange)
                }

                Divider().padding(.vertical, 2)

                HStack(spacing: 8) {
                    TextField("离线用户名（3–16 位）", text: $offlineName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("离线登录") {
                        do {
                            try auth.signInOffline(name: offlineName)
                        } catch {
                            auth.lastError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                        }
                    }
                    .buttonStyle(.bordered)
                }
                Text("离线模式不需要微软账号：UUID 由用户名算出来，能玩单机、局域网；连不进正版服务器（服务器会校验会话）。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let e = auth.lastError, !auth.isBusy {
                Text(e).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    // MARK: 状态

    private var statusSection: some View {
        Section("状态") {
            HStack {
                Text(model.statusText)
                Spacer()
                if model.isBusy { ProgressView() }
            }
            if let r = model.runningVersionID {
                Text("运行中：\(r)").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 版本

    private var versionsSection: some View {
        Section("已内置版本（\(registry.versions.count)）") {
            if registry.versions.isEmpty {
                Text(registry.status).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(registry.versions) { v in
                VersionRow(
                    version: v,
                    launchable: registry.isLaunchable(v),
                    running: model.runningVersionID == v.id,
                    busy: model.isBusy,
                    sizeText: model.bytesText(v),
                    onLaunch: { model.beginLaunch(v, registry: registry) }
                )
                .contentShape(Rectangle())
                .onTapGesture { selectedID = v.id }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { confirmWipe = v } label: {
                        Label("清除数据", systemImage: "trash")
                    }
                }
            }

            Button {
                showImporter = true
            } label: {
                Label("导入版本二进制（.dylib，需同证书签名）", systemImage: "square.and.arrow.down")
            }
            Text("只能导入用同一张证书签过名的二进制；没签名或别的 Team 的，iOS 会拒绝加载。导入后立即出现在列表里（二进制放在沙盒，不动 App 包）。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.data, .item],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let a = BinaryImport.audit(url)
                pendingURL = url
                pendingAudit = a
            case .failure(let error):
                importError = "选文件失败：\(error.localizedDescription)"
            }
        }
        .sheet(item: Binding(get: { pendingAudit.map(AuditBox.init) },
                             set: { if $0 == nil { pendingAudit = nil; pendingURL = nil } })) { box in
            ImportAuditSheet(audit: box.audit,
                             sourceURL: pendingURL,
                             registry: registry) { error in
                if let error { importError = error }
            }
        }
        .alert("导入失败", isPresented: Binding(get: { importError != nil },
                                                set: { if !$0 { importError = nil } })) {
            Button("好", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
    }
}

struct VersionRow: View {
    let version: GameVersion
    let launchable: Bool
    let running: Bool
    let busy: Bool
    let sizeText: String
    let onLaunch: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(version.displayName).font(.headline)
                    Text(version.label)
                        .font(.caption2)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.15))
                        .foregroundStyle(.orange)
                        .clipShape(Capsule())
                    if running {
                        Text("运行中").font(.caption2).foregroundStyle(.green)
                    }
                }
                Text(version.builtWith).font(.caption).foregroundStyle(.secondary)
                Text("本地数据 \(sizeText)" + (launchable ? "" : " · 二进制缺失"))
                    .font(.caption2)
                    .foregroundStyle(launchable ? Color.secondary : Color.red)
            }
            Spacer()
            Button(running ? "运行中" : "启动") { onLaunch() }
                .buttonStyle(.borderedProminent)
                .disabled(!launchable || busy || running)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 设置

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var auth: MicrosoftAuth

    @State private var clientIDDraft: String = UserDefaults.standard.string(forKey: MicrosoftAuth.clientIDKey) ?? ""
    @State private var savedHint: String?

    private var filesSharing: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool) ?? false
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("性能") {
                    Slider(value: $model.memoryMB, in: 512...4096, step: 256)
                    Text("分配堆：\(Int(model.memoryMB)) MB（已保存）").font(.footnote)
                    Text("AOT 版本不跑解释器，堆给太大会更容易被 jetsam 杀掉，2GB 起步就够。")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section {
                    Slider(value: $model.maxFps, in: 10...260, step: 10)
                    HStack {
                        Text("帧率上限")
                        Spacer()
                        Text(model.fpsLabel).bold()
                            .foregroundStyle(Int(model.maxFps) >= 260 ? .green : .primary)
                    }
                    Text("260 = 无限制：启动器把该版本 options.txt 的 maxFps 写满、vsync 关掉。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("这是解除软件锁帧，不承诺具体帧数——实际能跑多少由 GPU、分辨率、渲染距离和散热决定，AOT 只是去掉了字节码解释这一层开销。")
                        .font(.footnote).foregroundStyle(.secondary)

                    Toggle("垂直同步", isOn: $model.vsync)
                    Text("iOS 的合成节奏由系统决定，这里关掉主要是让游戏侧别自己再等一次 vblank。")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text("帧率")
                }

                Section {
                    Slider(value: $model.renderDistance, in: 2...32, step: 1)
                    Text("渲染距离：\(Int(model.renderDistance)) 区块").font(.footnote)
                    Text("帧率、内存、发热的最大单一变量。想要满帧先降这里，再加帧率上限。")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text("渲染")
                }

                Section("文件 App") {
                    Label(filesSharing ? "已开启：我的 iPhone/MobiLite 可见" : "未开启：Info.plist 没有 UIFileSharingEnabled",
                          systemImage: filesSharing ? "checkmark.circle" : "xmark.circle")
                        .foregroundStyle(filesSharing ? .green : .red)
                    Text("版本目录：Documents/MobiLite/versions/<版本号>/")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                Section {
                    TextField("Azure 应用的客户端 ID", text: $clientIDDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.footnote, design: .monospaced))
                    HStack {
                        Button("保存") {
                            let v = clientIDDraft.trimmingCharacters(in: .whitespaces)
                            UserDefaults.standard.set(v, forKey: MicrosoftAuth.clientIDKey)
                            savedHint = v.isEmpty ? "已清空" : "已保存，回版本页重新登录"
                        }
                        .buttonStyle(.borderedProminent)
                        Spacer()
                        if let h = savedHint { Text(h).font(.caption).foregroundStyle(.green) }
                    }
                    Text("当前生效：\(auth.hasClientID ? auth.clientID : "（未配置）")")
                        .font(.caption2).foregroundStyle(auth.hasClientID ? Color.secondary : Color.red)
                } header: {
                    Text("微软登录")
                } footer: {
                    Text("老启动器那个 00000000402b5328 已经会被微软拒（AADSTS700016）。自己注册一个：portal.azure.com → 应用注册 → 认证里打开「允许公共客户端流」→ 复制应用 ID 填上面。")
                }

                Section("账号") {
                    if let s = auth.session {
                        Text("\(s.name) · \(s.uuid)").font(.footnote)
                        Text("token 过期时间：\(s.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("未登录").font(.footnote)
                    }
                }

                Section("关于这套架构") {
                    Text("启动器壳只负责：登录、正版校验、版本选择、隔离目录、启动参数。")
                        .font(.footnote)
                    Text("游戏本体是构建期 AOT 产物，运行期没有 JVM、没有 JIT。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
        }
    }
}

// MARK: - 诊断

struct DiagnosticsView: View {
    @ObservedObject var model: AppModel
    @State private var report: Diagnostics.Report?
    @State private var shareURL: URL?
    @State private var running = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        running = true
                        let r = Diagnostics.collect(model: model, registry: model.registry, auth: model.auth)
                        report = r
                        running = false
                        Log.shared.info("诊断完成：\(r.items.filter { !$0.ok }.count) 项异常")
                    } label: {
                        HStack {
                            Image(systemName: "stethoscope")
                            Text("运行诊断（不启动游戏）").font(.headline)
                            Spacer()
                            if running { ProgressView() }
                        }
                    }
                    .buttonStyle(.borderedProminent)

                    if let r = report, let url = r.fileURL {
                        Button {
                            shareURL = url
                        } label: { Label("导出诊断报告（txt）", systemImage: "square.and.arrow.up") }
                    }
                }

                if let r = report {
                    Section("结果") {
                        ForEach(r.items) { it in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: it.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .foregroundStyle(it.ok ? .green : .red)
                                    .font(.footnote)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(it.title).font(.footnote)
                                    Text(it.detail).font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section("说明") {
                    Text("诊断只读：不启动游戏、不改任何文件，只看包内版本、二进制架构与导出符号、资源、账号、日志。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("导出的 txt 在 Documents/MobiLite/diagnostics/，可以微信/AirDrop 直接发出来。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("诊断")
            .sheet(item: Binding(get: { shareURL.map(URLBox.init) }, set: { if $0 == nil { shareURL = nil } })) { box in
                ShareSheet(url: box.url)
            }
        }
    }
}

// MARK: - 日志

struct URLBox: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct LogView: View {
    @ObservedObject var log: Log
    @ObservedObject var model: AppModel
    @State private var shareURL: URL?

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(log.lines.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(.caption, design: .monospaced))
                }
            }
            .navigationTitle("日志")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            if let url = try? Diagnostics.exportLog() { shareURL = url }
                        } label: { Label("导出日志", systemImage: "square.and.arrow.up") }
                        Button {
                            let r = Diagnostics.collect(model: model, registry: model.registry, auth: model.auth)
                            if let url = r.fileURL { shareURL = url }
                        } label: { Label("导出诊断报告", systemImage: "stethoscope") }
                        Button("清空") { log.clear() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: Binding(get: { shareURL.map(URLBox.init) }, set: { if $0 == nil { shareURL = nil } })) { box in
                ShareSheet(url: box.url)
            }
        }
    }
}
