import SwiftUI
import Foundation

// ---- 探针 A：RoboVM AOT 产物能不能被 dlopen 并执行 Java 代码 ----
enum ProbeA {
    static func run(_ log: @escaping (String) -> Void) {
        // AOT 产物放在 App 的 Frameworks/ 下，名字固定成 ProbeRuntime.dylib
        guard let bin = Bundle.main.url(forResource: "ProbeRuntime", withExtension: "dylib",
                                        subdirectory: "Frameworks") else {
            log("A: 包里没有 Frameworks/ProbeRuntime.dylib（先跑 aot/build.sh）")
            return
        }
        guard let h = dlopen(bin.path, RTLD_NOW | RTLD_LOCAL) else {
            log("A: dlopen 失败 → \(String(cString: dlerror()))")
            return
        }
        defer { dlclose(h) }

        if let sym = dlsym(h, "JLGameEntry") {
            typealias Fn = @convention(c) (UnsafePointer<CChar>?) -> Int32
            let rc = "{\"versionID\":\"probe\"}".withCString { unsafeBitCast(sym, to: Fn.self)($0) }
            log("A: JLGameEntry 返回 \(rc) → \(rc == 0 ? "通了" : "Java 代码跑了但报错")")
            return
        }
        // 契约 B：MobiVM framework 形态，ObjC 类 +startWithConfig:
        if let cls = NSClassFromString("ProbeMain") {
            let sel = NSSelectorFromString("startWithConfig:")
            let obj = cls as AnyObject
            if obj.responds(to: sel) {
                let r = obj.perform(sel, with: "{\"versionID\":\"probe\"}" as NSString)
                let rc = (r?.takeUnretainedValue() as? NSNumber)?.int32Value ?? -1
                log("A: ProbeMain.startWithConfig 返回 \(rc) → \(rc == 0 ? "通了" : "跑了但报错")")
                return
            }
        }
        log("A: 既没有 JLGameEntry，也找不到 ObjC 类 ProbeMain")
    }
}

// ---- 探针 B：EGL + GLES 能不能真画出画面 ----
enum ProbeB {
    static func run(_ log: @escaping (String) -> Void) {
        let w = UIScreen.main.bounds.width
        let h = UIScreen.main.bounds.height
        let ok = MobiGLFWStart(Double(w), Double(h), Double(UIScreen.main.scale))
        log("B: startup → \(ok == 1 ? "EGL 上下文就绪" : "失败（看控制台 [MobiGLFW] 日志）")")
        guard ok == 1 else { return }
        log("B: VENDOR  = \(String(cString: MobiGLFWGLInfo(0x1F00)))")
        log("B: RENDERER= \(String(cString: MobiGLFWGLInfo(0x1F01)))")
        log("B: VERSION = \(String(cString: MobiGLFWGLInfo(0x1F02)))")
        let painted = MobiGLFWPaint(0.9, 0.2, 0.2)
        log("B: glClear+swap → \(painted == 0 ? "已提交，屏幕应变红" : "glClear 拿不到函数指针")")
    }
}

/// 结果也落一份到 Documents/probe-result.txt：
/// 设备上截屏麻烦，跑完直接从「文件」App 里把这个 txt 发出来就行。
enum Reporter {
    static var url: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("probe-result.txt")
    }
    static func append(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let text = "[\(stamp)] \(line)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(text.data(using: .utf8)!); try? h.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

struct ProbeView: View {
    @State private var lines: [String] = []

    private func emit(_ s: String) {
        lines.append(s)
        Reporter.append(s)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("MobiLite 探针").font(.title2).bold()
            HStack(spacing: 12) {
                Button("跑 A（AOT）") { emit("--- A ---"); ProbeA.run(emit) }
                    .buttonStyle(.borderedProminent)
                Button("跑 B（GL）") { emit("--- B ---"); ProbeB.run(emit) }
                    .buttonStyle(.bordered)
            }
            Text("结果同时写到 文件/MobiProbe? 的 Documents/probe-result.txt")
                .font(.caption2).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(lines, id: \.self) { Text($0).font(.system(.footnote, design: .monospaced)) }
                }
            }
            Spacer()
        }
        .padding()
    }
}

@main
struct MobiProbeApp: App {
    var body: some Scene { WindowGroup { ProbeView() } }
}
