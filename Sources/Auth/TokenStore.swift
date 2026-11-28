import Foundation

/// 登录态与令牌。
///
/// 注意：这里存的是 Documents 下的 JSON（方便调试、随版本共享），
/// **不是 Keychain**。要正式发布，应该把 refresh_token 挪进 Keychain，
/// 其余（uuid / name / 过期时间）留在文件里。README 里写了迁移点。
struct AuthSession: Codable {
    var uuid: String
    var name: String
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var xuid: String?
    var skinsURL: String?
    var capesURL: String?
    var savedAt: Date
    /// "microsoft" = 正版；"offline" = 离线账号（只有用户名 + 算出来的 UUID）
    var kind: String?

    var isExpired: Bool { Date() >= expiresAt.addingTimeInterval(-60) }
    var skinVariant: String { "classic" }

    var isOffline: Bool { (kind ?? "microsoft") == "offline" }
}

final class TokenStore {
    static let shared = TokenStore()

    private var fileURL: URL {
        VersionStorage.shared.root.appendingPathComponent("auth.json")
    }

    func load() -> AuthSession? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    func save(_ s: AuthSession) throws {
        try FileManager.default.createDirectory(at: VersionStorage.shared.root, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(s).write(to: fileURL, options: .atomic)
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
