import Foundation

/// 传给原生游戏的启动配置。游戏侧（MobiVM 编出来的那一份）用同一个 JSON 结构解码。
///
/// 这是启动器与游戏之间**唯一的接口**：启动器不碰 GL、不碰 tick，
/// 只把「你是谁、去哪读文件、窗口多大」交出去。
struct GameLaunchConfig: Codable {
    var versionID: String
    var javaMajor: Int
    var gameDir: String          // versions/<id>/（隔离目录）
    var savesDir: String
    var assetsDir: String?       // nil = 包内 assets
    var nativesDir: String
    var logsDir: String
    var username: String
    var uuid: String
    var accessToken: String
    var skinVariant: String
    var memoryMB: Int
    var renderWidth: Int
    var renderHeight: Int
    var locale: String
    var fullscreen: Bool
    var offline: Bool          // true = 离线账号（userType=legacy，accessToken 是占位）
    var maxFps: Int            // 10…260，260 = 无限制
    var renderDistance: Int    // 区块
    var vsync: Bool
}

/// 入口契约（MobiVM framework target 唯一形态）：
///   dlopen 时 librobovm-frameworksupport 的 module initializer 自己起 JVM
///   并预加载所有 @CustomClass 类；
///   壳只做 NSClassFromString("MobiLiteGame") → +startWithConfig:(NSString*) → NSNumber。
/// 不需要也不存在任何 `JLGameEntry` C 符号——那是早期 dylib 形态的假设。

/// 按版本加载原生二进制并调用入口。**刻意不标 @MainActor**：
/// 入口是阻塞调用，必须在后台线程跑；UI 状态由 AppModel 负责。
final class AOTRuntime {

    enum RuntimeError: LocalizedError {
        case missingBinary(String)
        case dlopenFailed(String)
        case notMobiVMFramework
        case entryClassMissing
        case entryMethodMissing
        case wrongArchitecture(String)
        case nonZeroExit(Int32)

        var errorDescription: String? {
            switch self {
            case let .missingBinary(p): return "找不到版本二进制：\(p)"
            case let .dlopenFailed(m): return "dlopen 失败：\(m)"
            case .notMobiVMFramework:
                return "这不是 MobiVM framework 产物：二进制里没有 rvmInstantiateFramework 导出"
            case .entryClassMissing:
                return "ObjC 类 MobiLiteGame 没注册上（Java 侧要用 @CustomClass，不是 @NativeClass）"
            case .entryMethodMissing:
                return "MobiLiteGame 上没有 +startWithConfig: 这个类方法"
            case let .wrongArchitecture(a): return "架构不符（\(a)），设备只能加载 arm64"
            case let .nonZeroExit(rc): return AOTRuntime.explain(rc)
            }
        }
    }

    private(set) var loadedVersionID: String?
    private var handle: UnsafeMutableRawPointer?

    var isRunning: Bool { handle != nil }

    /// 同步启动，阻塞直到游戏结束。调用方负责放到后台线程。
    func start(version: GameVersion,
               binaryURL: URL,
               storage: VersionStorage,
               session: AuthSession,
               memoryMB: Int,
               width: Int,
               height: Int,
               maxFps: Int = 260,
               renderDistance: Int = 4,
               vsync: Bool = false) throws {

        guard handle == nil else {
            throw RuntimeError.dlopenFailed("已有版本在运行，先结束再切换")
        }
        guard FileManager.default.fileExists(atPath: binaryURL.path) else {
            throw RuntimeError.missingBinary(binaryURL.path)
        }
        if let arch = ArchCheck.arch(of: binaryURL), arch != "arm64" {
            throw RuntimeError.wrongArchitecture(arch)
        }

        // RTLD_LOCAL：不同版本的桥接符号互不覆盖，避免版本之间串味
        guard let h = dlopen(binaryURL.path, RTLD_NOW | RTLD_LOCAL) else {
            throw RuntimeError.dlopenFailed(String(cString: dlerror()))
        }
        handle = h
        loadedVersionID = version.id

        var cfg = GameLaunchConfig(
            versionID: version.id,
            javaMajor: version.javaMajor,
            gameDir: storage.versionDir(version.id).path,
            savesDir: storage.savesDir(version.id).path,
            assetsDir: Self.resolveAssetsDir(version: version, storage: storage)?.path,
            nativesDir: storage.nativesDir(version.id).path,
            logsDir: storage.gameLogsDir(version.id).path,
            username: session.name,
            uuid: session.uuid,
            accessToken: session.accessToken,
            skinVariant: session.skinVariant,
            memoryMB: memoryMB,
            renderWidth: width,
            renderHeight: height,
            locale: Locale.preferredLanguages.first ?? "zh_CN",
            fullscreen: true,
            offline: session.isOffline,
            maxFps: maxFps,
            renderDistance: renderDistance,
            vsync: vsync
        )

        // 落一份打码的 config 便于排查（不动 token）
        var masked = cfg
        masked.accessToken = "***"
        if let data = try? JSONEncoder.pretty.encode(masked) {
            try? data.write(to: storage.sessionFile(version.id), options: .atomic)
        }

        let json = (try? JSONEncoder().encode(cfg)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        Log.shared.info("启动 \(version.id) · \(version.builtWith) · \(memoryMB)MB · \(width)x\(height) · 帧率上限 "
                + (maxFps >= 260 ? "无限制" : "\(maxFps)") + " · 渲染距离 \(renderDistance)")

        let rc: Int32
        // 1. 先确认这是 MobiVM framework 产物：librobovm-frameworksupport 导出的
        //    rvmInstantiateFramework / rvmInitializeFrameworkWithJVM 一定在。
        //    注意：这两个符号是 framework 自己用的，壳不直接调，只用来判形态。
        if dlsym(h, "rvmInstantiateFramework") == nil {
            dlclose(h)
            handle = nil
            loadedVersionID = nil
            throw RuntimeError.notMobiVMFramework
        }

        // 2. 找 ObjC 类。module initializer 已在 dlopen 时起好 JVM 并注册全部
        //    @CustomClass 类，所以这里应该立刻能拿到。
        let sel = NSSelectorFromString("startWithConfig:")
        guard let cls = NSClassFromString("MobiLiteGame") else {
            dlclose(h)
            handle = nil
            loadedVersionID = nil
            throw RuntimeError.entryClassMissing
        }
        let clsObj = cls as AnyObject
        guard clsObj.responds(to: sel) else {
            dlclose(h)
            handle = nil
            loadedVersionID = nil
            throw RuntimeError.entryMethodMissing
        }

        // 3. +startWithConfig: → 返回 NSNumber（0 = 正常退出）
        let result = clsObj.perform(sel, with: json as NSString)
        if let num = result?.takeUnretainedValue() as? NSNumber {
            rc = num.int32Value
        } else {
            // 返回 nil 视为「已经执行完、没有结果」，按 0 处理
            Log.shared.info("MobiLiteGame.startWithConfig 返回 nil，按 0 处理")
            rc = 0
        }
        Log.shared.info("MobiLiteGame.startWithConfig 返回 \(rc)：\(Self.explain(rc))")

        // 不管成败都把游戏侧日志地址写出来，省得用户去猜
        let gameLog = storage.gameLogsDir(version.id)
            .appendingPathComponent("game-\(version.id).log")
        if FileManager.default.fileExists(atPath: gameLog.path) {
            let attrs = try? FileManager.default.attributesOfItem(atPath: gameLog.path)
            let size = (attrs?[.size] as? Int) ?? 0
            Log.shared.info("游戏侧日志：\(gameLog.path)（\(size) B）")
        } else {
            Log.shared.info("游戏侧日志没生成：\(gameLog.path)")
        }

        dlclose(h)
        handle = nil
        loadedVersionID = nil
        if rc != 0 { throw RuntimeError.nonZeroExit(rc) }
    }

    /// 返回码语义（Java 侧 GameBootstrap / MobiLiteGame 里定义的）
    static func explain(_ rc: Int32) -> String {
        switch rc {
        case 0:  return "正常退出"
        case 1:  return "入口未走到运行阶段"
        case 2:  return "入口层抛出异常（JSON/配置解析失败）"
        case 3:  return "参数或目录不对（gameDir 不存在等）"
        case 4:  return "Main.main 抛出异常（真实游戏侧失败，看游戏日志栈）"
        case 6:  return "窄口径二进制：没有 net.minecraft.client.main.Main，链路通但进不了游戏"
        default: return "未知返回码"
        }
    }

    /// 供 UI 的「停止」按钮：目前 framework 形态没有进程内退出口，
    /// 游戏自己结束时 startWithConfig 才返回；这里只做占位，避免误以为能强杀。
    func requestShutdown() {
        Log.shared.info("停止请求：framework 形态没有进程内退出，等 Java 侧自己结束")
    }
}

// MARK: - 资源目录

extension AOTRuntime {
    /// 先看包内 assets（随 IPA 分发）；没有就用沙盒里下载的。
    /// 注意这里只找**数据**，运行时的二进制永远只从包内加载。
    static func resolveAssetsDir(version: GameVersion, storage: VersionStorage) -> URL? {
        let fm = FileManager.default
        let bundled = Bundle.main.bundleURL
            .appendingPathComponent("Frameworks/Versions/\(version.id)/assets", isDirectory: true)
        if fm.fileExists(atPath: bundled.appendingPathComponent("indexes").path) { return bundled }
        let sandbox = storage.assetsDir(version.id)
        if fm.fileExists(atPath: sandbox.appendingPathComponent("objects").path) { return sandbox }
        return nil
    }
}

// MARK: - 架构检查

enum ArchCheck {
    /// 读 Mach-O 头判断架构，避免把 x86_64 slice 塞到设备上直接崩
    static func arch(of url: URL) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        guard let head = try? fh.read(upToCount: 32), head.count >= 24 else { return nil }
        let magic = head.withUnsafeBytes { $0.load(as: UInt32.self) }
        guard magic == 0xfeedfacf || magic == 0xcffaedfe else { return "非 Mach-O 64" }
        let cputype = head.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self) }
        switch cputype {
        case 0x0100000C: return "arm64"
        case 0x01000007: return "x86_64"
        default: return "未知(\(cputype))"
        }
    }
}

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
}
