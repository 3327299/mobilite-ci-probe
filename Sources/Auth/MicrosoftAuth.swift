import Foundation
import CryptoKit

/// 微软正版登录（设备码流程，适合手机端：不给用户弹网页表单，只让他在
/// microsoft.com/link 输入一个短码）。
///
/// 完整链路：
///   devicecode → 轮询 token → Xbox Live 用户令牌 → XSTS 令牌
///   → Minecraft services login_with_xbox → entitlements 校验 → profile
///
/// 客户端 ID：**必须是「在 MSA 目录里存在」的应用**。
/// 老启动器常用的 `00000000402b5328` 现在会直接返回
/// `AADSTS700016: application not found in directory 9188040d-...`（消费者租户里查不到这个应用），
/// 所以现在默认不填，让用户在设置页填自己注册的 Azure 应用 ID。
///
/// 注册（免费，5 分钟）：
///   1. portal.azure.com → 应用注册 → 新注册，账户类型选「个人 Microsoft 账户可访问」
///   2. 认证 → 打开「允许公共客户端流（Allow public client flows）」
///   3. 复制「应用程序(客户端) ID」，粘到本 App 的设置页
@MainActor
final class MicrosoftAuth: ObservableObject {

    enum AuthError: LocalizedError {
        case http(String, Int, String)
        case device(String)
        case xbox(String)
        case noOwnership
        case profile(String)
        case cancelled
        case missingClientID
        case clientIDRejected(String)

        var errorDescription: String? {
            switch self {
            case let .http(step, code, body): return "\(step) HTTP \(code)：\(body.prefix(200))"
            case let .device(msg): return "设备码申请失败：\(msg)"
            case let .xbox(msg): return "Xbox 鉴权失败：\(msg)"
            case .noOwnership: return "该账号没有 Minecraft: Java Edition 的拥有权"
            case let .profile(msg): return "拉取档案失败：\(msg)"
            case .cancelled: return "已取消登录"
            case .missingClientID: return "没有配置微软应用 ID"
            case let .clientIDRejected(msg): return "应用 ID 被微软拒绝：" + msg
            }
        }
    }

    struct DeviceCode: Decodable {
        let device_code: String
        let user_code: String
        let verification_uri: String
        let expires_in: Int
        let interval: Int
        let message: String
    }

    struct TokenResponse: Decodable {
        let access_token: String?
        let refresh_token: String?
        let expires_in: Int?
        let error: String?
        let error_description: String?
    }

    @Published private(set) var session: AuthSession?
    @Published private(set) var isBusy = false
    @Published var userCode: String?
    @Published var verificationURL: String?
    @Published var lastError: String?

    static let clientIDKey = "mobilite.msClientID"

    /// 解析顺序：设置页填的 → Info.plist 的 MobiLiteMSClientID → 空
    var clientID: String {
        if let saved = UserDefaults.standard.string(forKey: Self.clientIDKey),
           !saved.trimmingCharacters(in: .whitespaces).isEmpty {
            return saved.trimmingCharacters(in: .whitespaces)
        }
        if let plist = Bundle.main.object(forInfoDictionaryKey: "MobiLiteMSClientID") as? String,
           !plist.trimmingCharacters(in: .whitespaces).isEmpty {
            return plist.trimmingCharacters(in: .whitespaces)
        }
        return ""
    }

    var hasClientID: Bool { !clientID.isEmpty }

    // MARK: - 离线账号（单机 / 局域网用，连不了正版服务器）

    /// 离线 UUID 按 Java 版老规矩算：MD5("OfflinePlayer:<名字>") 做成 v3 UUID。
    /// 和你朋友用同一个名字、同一个算法，联机时 UUID 才对得上。
    static func offlineUUID(_ name: String) -> String {
        let digest = Insecure.MD5.hash(data: Data("OfflinePlayer:\(name)".utf8))
        var b = Array(digest)
        b[6] = (b[6] & 0x0F) | 0x30      // version 3
        b[8] = (b[8] & 0x3F) | 0x80      // RFC 4122 variant
        func hex(_ i: Int) -> String { String(format: "%02x", b[i]) }
        let p1 = (0..<4).map(hex).joined()
        let p2 = (4..<6).map(hex).joined()
        let p3 = (6..<8).map(hex).joined()
        let p4 = (8..<10).map(hex).joined()
        let p5 = (10..<16).map(hex).joined()
        return "\(p1)-\(p2)-\(p3)-\(p4)-\(p5)"
    }

    func signInOffline(name rawName: String) throws {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (3...16).contains(name.count) else {
            throw AuthError.profile("离线用户名要 3–16 个字符")
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        guard name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw AuthError.profile("离线用户名只能用字母、数字、下划线")
        }
        let s = AuthSession(uuid: Self.offlineUUID(name),
                            name: name,
                            accessToken: "0",
                            refreshToken: nil,
                            expiresAt: .distantFuture,
                            xuid: nil,
                            skinsURL: nil,
                            capesURL: nil,
                            savedAt: Date(),
                            kind: "offline")
        try TokenStore.shared.save(s)
        session = s
        lastError = nil
        Log.shared.info("已用离线账号登录：\(name)（\(s.uuid)）")
    }

    private var pollTask: Task<Void, Never>?

    init() {
        session = TokenStore.shared.load()
        if let s = session {
            Log.shared.info("已载入登录态：\(s.name)（\(s.isExpired ? "过期" : "有效")）")
        }
    }

    var isLoggedIn: Bool { session != nil }

    // MARK: - 设备码登录

    func beginDeviceCodeLogin() {
        guard hasClientID else {
            lastError = AuthError.missingClientID.errorDescription
            Log.shared.error("未配置 client id，拒绝发起登录")
            return
        }
        pollTask?.cancel()
        lastError = nil
        isBusy = true
        pollTask = Task { [weak self] in
            guard let self else { return }
            do {
                let dc = try await self.requestDeviceCode()
                self.userCode = dc.user_code
                self.verificationURL = dc.verification_uri
                Log.shared.info("设备码：\(dc.user_code) → \(dc.verification_uri)")
                let session = try await self.pollForSession(dc)
                try TokenStore.shared.save(session)
                self.session = session
                Log.shared.info("登录成功：\(session.name)")
            } catch {
                self.lastError = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                Log.shared.error("登录失败：\(self.lastError ?? "")")
            }
            self.isBusy = false
            self.userCode = nil
        }
    }

    func cancelLogin() {
        pollTask?.cancel()
        pollTask = nil
        isBusy = false
        userCode = nil
        lastError = AuthError.cancelled.errorDescription
    }

    func signOut() {
        pollTask?.cancel()
        TokenStore.shared.clear()
        session = nil
        Log.shared.info("已退出登录")
    }

    // MARK: - 用 refresh_token 续期（游戏启动前调用）

    func validSessionOrRefresh() async throws -> AuthSession {
        guard let s = session else { throw AuthError.profile("未登录") }
        if s.isOffline { return s }          // 离线账号没有 token 可续
        if !s.isExpired { return s }
        guard let rt = s.refreshToken, !rt.isEmpty else {
            throw AuthError.profile("登录已过期，请重新用设备码登录")
        }
        Log.shared.info("access token 过期，尝试 refresh")
        let tok = try await requestToken(form: [
            "client_id": clientID,
            "grant_type": "refresh_token",
            "refresh_token": rt,
            "scope": "XboxLive.signin offline_access",
        ])
        guard let at = tok.access_token else {
            throw AuthError.device(tok.error_description ?? "refresh 失败")
        }
        var renewed = s
        renewed.accessToken = at
        if let newRT = tok.refresh_token { renewed.refreshToken = newRT }
        renewed.expiresAt = Date().addingTimeInterval(TimeInterval(tok.expires_in ?? 3600))
        renewed.savedAt = Date()
        try TokenStore.shared.save(renewed)
        session = renewed
        return renewed
    }

    // MARK: - 网络步骤

    private func requestDeviceCode() async throws -> DeviceCode {
        let form = ["client_id": clientID, "scope": "XboxLive.signin offline_access"]
        var req = URLRequest(url: URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.encode(form)
        let (data, resp) = try await URLSession.shared.data(for: req)
        // 把 AADSTS700016 单独识别出来，否则用户只能看到一坨原始 JSON
        if let body = String(data: data, encoding: .utf8), body.contains("AADSTS700016") {
            throw AuthError.clientIDRejected(clientID)
        }
        try Self.check(resp, data, "devicecode")
        return try JSONDecoder().decode(DeviceCode.self, from: data)
    }

    private func pollForSession(_ dc: DeviceCode) async throws -> AuthSession {
        let interval = max(2, dc.interval)
        let deadline = Date().addingTimeInterval(TimeInterval(dc.expires_in))
        while Date() < deadline {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
            let tok = try await requestToken(form: [
                "client_id": clientID,
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                "device_code": dc.device_code,
            ])
            if let at = tok.access_token {
                return try await fullChain(msAccessToken: at, refreshToken: tok.refresh_token)
            }
            if let e = tok.error, e == "authorization_declined" {
                throw AuthError.cancelled
            }
            // authorization_pending / slow_down 继续轮询
        }
        throw AuthError.device("设备码超时")
    }

    private func requestToken(form: [String: String]) async throws -> TokenResponse {
        var req = URLRequest(url: URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.encode(form)
        let (data, resp) = try await URLSession.shared.data(for: req)
        // 轮询期间 400 是正常的（authorization_pending），不抛
        if let http = resp as? HTTPURLResponse, http.statusCode >= 500 {
            throw AuthError.http("token", http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func fullChain(msAccessToken: String, refreshToken: String?) async throws -> AuthSession {
        // 1) Xbox Live
        let xbl = try await xboxAuthenticate(msAccessToken)
        // 2) XSTS
        let xsts = try await xstsAuthorize(xbl.token)
        // 3) Minecraft
        let mc = try await minecraftLogin(userToken: xsts.token, uhs: xsts.uhs)
        // 4) 拥有权
        try await checkEntitlements(mc.accessToken)
        // 5) 档案
        let profile = try await fetchProfile(mc.accessToken)

        return AuthSession(
            uuid: profile.id,
            name: profile.name,
            accessToken: mc.accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(mc.expiresIn)),
            xuid: xsts.xuid,
            skinsURL: profile.skins?.first?.url,
            capesURL: profile.capes?.first?.url,
            savedAt: Date()
        )
    }

    private func xboxAuthenticate(_ msToken: String) async throws -> (token: String, uhs: String) {
        let body: [String: Any] = [
            "Properties": ["RpsTicket": "d=\(msToken)", "SiteName": "user.auth.xboxlive.com"],
            "RelyingParty": "http://auth.xboxlive.com",
            "TokenType": "JWT",
        ]
        let (data, resp) = try await postJSON("https://user.auth.xboxlive.com/user/authenticate", body)
        try Self.check(resp, data, "xbox")
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = dict["Token"] as? String,
              let claims = dict["DisplayClaims"] as? [String: Any],
              let users = claims["xui"] as? [[String: Any]],
              let uhs = users.first?["uhs"] as? String else {
            throw AuthError.xbox("返回结构不符")
        }
        return (token, uhs)
    }

    private func xstsAuthorize(_ xblToken: String) async throws -> (token: String, uhs: String, xuid: String?) {
        let body: [String: Any] = [
            "Properties": ["SandboxId": "RETAIL", "UserTokens": [xblToken]],
            "RelyingParty": "rp://api.minecraftservices.com/",
            "TokenType": "JWT",
        ]
        let (data, resp) = try await postJSON("https://xsts.auth.xboxlive.com/xsts/authorize", body)
        if let http = resp as? HTTPURLResponse, http.statusCode == 401 {
            // 401 的 body 里有 XErr，不同数值对应完全不同的处理方式，别混成一句话
            var xerr: Int64 = 0
            if let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let n = dict["XErr"] as? Int64 {
                xerr = n
            }
            throw AuthError.xbox(Self.explainXErr(xerr))
        }
        try Self.check(resp, data, "xsts")
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = dict["Token"] as? String,
              let claims = dict["DisplayClaims"] as? [String: Any],
              let users = claims["xui"] as? [[String: Any]],
              let uhs = users.first?["uhs"] as? String else {
            throw AuthError.xbox("返回结构不符")
        }
        return (token, uhs, users.first?["xid"] as? String)
    }

    /// XSTS 的 XErr → 人话。这几个码在中文用户里出现频率最高。
    static func explainXErr(_ code: Int64) -> String {
        switch code {
        case 2148916233:
            return "这个微软账号还没有 Xbox 档案。先用它登录 xbox.com 建一个档案，再回来登录。"
        case 2148916235:
            return "账号所在国家/地区不提供 Xbox Live（换账号或改账号地区）。"
        case 2148916236, 2148916237:
            return "需要成人身份验证（韩国等地区的实名要求），这个只能在网页端处理。"
        case 2148916238:
            return "这是未成年账号，被 Microsoft 家庭安全拦住了。\n"
                + "解决：让家长在 account.microsoft.com/family 把这个账号加入家庭并批准「加入 Xbox」，"
                + "或在账号设置里把生日改成成年（改了通常要等生效）。"
        case 2148916227:
            return "这个账号被 Xbox Live 封禁了。"
        case 0:
            return "Xbox 鉴权返回 401，但没给错误码（多半是账号没有 Xbox 档案或地区不支持）。"
        default:
            return "Xbox 鉴权失败，XErr=\(code)。搜这个数字 + xbox 通常能查到具体原因。"
        }
    }

    private func minecraftLogin(userToken: String, uhs: String) async throws -> (accessToken: String, expiresIn: Int) {
        let body: [String: Any] = ["identityToken": "XBL3.0 x=\(uhs);\(userToken)"]
        let (data, resp) = try await postJSON("https://api.minecraftservices.com/authentication/login_with_xbox", body)
        try Self.check(resp, data, "minecraft login")
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let at = dict["access_token"] as? String else {
            throw AuthError.xbox("没有拿到 Minecraft access token")
        }
        return (at, (dict["expires_in"] as? Int) ?? 86400)
    }

    private func checkEntitlements(_ token: String) async throws {
        var req = URLRequest(url: URL(string: "https://api.minecraftservices.com/entitlements/mcstore")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data, "entitlements")
        guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = dict["items"] as? [[String: Any]] else {
            throw AuthError.noOwnership
        }
        // 只要有 product_minecraft 或 game_minecraft 任一即视为拥有
        let names = items.compactMap { $0["name"] as? String }
        if !names.contains(where: { $0.contains("minecraft") }) {
            throw AuthError.noOwnership
        }
    }

    private struct Profile: Decodable {
        struct Skin: Decodable { let url: String }
        let id: String
        let name: String
        let skins: [Skin]?
        let capes: [Skin]?
    }

    private func fetchProfile(_ token: String) async throws -> Profile {
        var req = URLRequest(url: URL(string: "https://api.minecraftservices.com/minecraft/profile")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode == 404 {
            throw AuthError.profile("账号没有 Java 版档案（未购买或未创建）")
        }
        try Self.check(resp, data, "profile")
        return try JSONDecoder().decode(Profile.self, from: data)
    }

    // MARK: - 工具

    private func postJSON(_ url: String, _ body: [String: Any]) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await URLSession.shared.data(for: req)
    }

    private static func encode(_ form: [String: String]) -> Data {
        form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8) ?? Data()
    }

    private static func check(_ resp: URLResponse, _ data: Data, _ step: String) throws {
        guard let http = resp as? HTTPURLResponse else { return }
        if http.statusCode >= 400 {
            throw AuthError.http(step, http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
    }
}
