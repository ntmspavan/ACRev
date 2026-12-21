import Foundation
import ReviewOpsIPC

public enum ProviderError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case ssrfBlocked(String)
    case httpError(Int, String)
    case toctouMismatch(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let u): "Invalid provider URL: \(u)"
        case .ssrfBlocked(let msg): "Blocked potentially unsafe endpoint: \(msg)"
        case .httpError(let code, let msg): "Provider HTTP \(code): \(msg)"
        case .toctouMismatch(let msg): "Pre-publish safety check aborted publication: \(msg)"
        }
    }
}

/// Validates custom gateway / provider URLs against SSRF and plaintext transport hazards.
public enum EndpointValidator {
    public static func validate(_ urlString: String, allowLocalhostHTTP: Bool = true) throws -> URL {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            throw ProviderError.invalidURL(urlString)
        }
        let isLocal = (host == "localhost" || host == "127.0.0.1" || host == "::1")
        if host == "169.254.169.254" || host.hasPrefix("169.254.") {
            throw ProviderError.ssrfBlocked("Cloud metadata link-local addresses are always blocked.")
        }
        if scheme == "http" {
            if !(allowLocalhostHTTP && isLocal) {
                throw ProviderError.ssrfBlocked("Refusing plaintext HTTP for non-localhost host '\(host)'. Use HTTPS.")
            }
        } else if scheme != "https" {
            throw ProviderError.ssrfBlocked("Unsupported URL scheme '\(scheme)'.")
        }
        return url
    }
}

/// Parses PR/MR URLs across GitHub, GitLab, and self-hosted enterprise hosts.
public enum PRURLParser {
    public static func parse(_ rawURL: String, localRepoPath: String? = nil) -> PRReference {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let host = url.host?.lowercased() {
            let parts = url.pathComponents.filter { $0 != "/" }
            if host.contains("gitlab") || parts.contains("merge_requests") {
                if let mrIdx = parts.firstIndex(of: "merge_requests"), mrIdx + 1 < parts.count,
                    let num = Int(parts[mrIdx + 1])
                {
                    let repoParts = parts[0..<mrIdx].filter { $0 != "-" }
                    let repoName = repoParts.joined(separator: "/")
                    return PRReference(
                        url: trimmed,
                        provider: .gitlab,
                        host: host,
                        repoName: repoName.isEmpty ? "group/project" : repoName,
                        prNumber: num,
                        title: "MR !\(num) — \(repoName)",
                        localRepoPath: localRepoPath
                    )
                }
            }
            if parts.count >= 4, parts[2] == "pull", let num = Int(parts[3]) {
                let repoName = "\(parts[0])/\(parts[1])"
                return PRReference(
                    url: trimmed,
                    provider: .github,
                    host: host,
                    repoName: repoName,
                    prNumber: num,
                    title: "PR #\(num) — \(repoName)",
                    localRepoPath: localRepoPath
                )
            }
        }
        // Fallback for local PR identifiers
        let hash = abs(trimmed.hashValue % 9000) + 100
        return PRReference(
            url: trimmed,
            provider: .localGit,
            host: "local",
            repoName: localRepoPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "local/repo",
            prNumber: hash,
            title: "Local Review \(trimmed)",
            localRepoPath: localRepoPath
        )
    }
}

/// Checks connectivity against configured Git/LLM endpoints without forwarding Authorization across redirects.
public final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let oldHost = task.originalRequest?.url?.host,
            let newHost = request.url?.host,
            oldHost.lowercased() != newHost.lowercased()
        {
            var stripped = request
            stripped.setValue(nil, forHTTPHeaderField: "Authorization")
            completionHandler(stripped)
            return
        }
        completionHandler(request)
    }
}

public actor ProviderConnectivityClient {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6.0
        self.session = URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    public func testEndpoint(baseURL: String, bearerToken: String?) async -> (ok: Bool, message: String) {
        do {
            let url = try EndpointValidator.validate(baseURL)
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            if let bearerToken, !bearerToken.isEmpty {
                request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
            }
            let (_, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                return ((200..<500).contains(http.statusCode), "Reachable (HTTP \(http.statusCode))")
            }
            return (true, "Endpoint responded.")
        } catch {
            return (false, error.localizedDescription)
        }
    }
}

// MARK: - Live GitHub REST API Client

public actor GitHubAPIClient {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12.0
        self.session = URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }

    private func makeRequest(
        baseURL: String,
        path: String,
        token: String,
        accept: String = "application/vnd.github+json"
    ) throws -> URLRequest {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedBase = cleanBase.isEmpty ? "https://api.github.com" : cleanBase
        _ = try EndpointValidator.validate(normalizedBase, allowLocalhostHTTP: false)
        guard let url = URL(string: "\(normalizedBase)\(path)") else {
            throw ProviderError.invalidURL("\(normalizedBase)\(path)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("ReviewOPS/1.0", forHTTPHeaderField: "User-Agent")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func execute(request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ProviderError.httpError(0, "Non-HTTP response from GitHub.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data.prefix(240), encoding: .utf8) ?? ""
            throw ProviderError.httpError(http.statusCode, body.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: http.statusCode) : body)
        }
        return data
    }

    public func fetchCurrentUser(baseURL: String = "https://api.github.com", token: String) async throws -> GitHubUserProfile {
        let req = try makeRequest(baseURL: baseURL, path: "/user", token: token)
        let data = try await execute(request: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let login = json["login"] as? String else {
            throw ProviderError.httpError(500, "Unexpected /user payload from GitHub.")
        }
        return GitHubUserProfile(
            login: login,
            name: json["name"] as? String,
            htmlURL: json["html_url"] as? String ?? "https://github.com/\(login)",
            publicRepos: json["public_repos"] as? Int ?? 0,
            totalPrivateRepos: json["total_private_repos"] as? Int
        )
    }

    public func fetchUserRepos(baseURL: String = "https://api.github.com", token: String, perPage: Int = 100) async throws -> [GitHubRepoSummary] {
        let req = try makeRequest(
            baseURL: baseURL,
            path: "/user/repos?sort=pushed&direction=desc&per_page=\(perPage)&affiliation=owner,collaborator,organization_member",
            token: token
        )
        let data = try await execute(request: req)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        let iso = ISO8601DateFormatter()
        return arr.compactMap { item in
            guard let id = item["id"] as? Int,
                  let fullName = item["full_name"] as? String,
                  let name = item["name"] as? String else {
                return nil
            }
            let pushedStr = (item["pushed_at"] as? String) ?? (item["updated_at"] as? String)
            let pushedDate = pushedStr.flatMap { iso.date(from: $0) }
            return GitHubRepoSummary(
                id: id,
                fullName: fullName,
                name: name,
                isPrivate: item["private"] as? Bool ?? false,
                defaultBranch: item["default_branch"] as? String ?? "main",
                htmlURL: item["html_url"] as? String ?? "https://github.com/\(fullName)",
                openIssuesCount: item["open_issues_count"] as? Int ?? 0,
                language: item["language"] as? String,
                description: item["description"] as? String,
                pushedAt: pushedDate
            )
        }
    }

    public func fetchOpenPRs(baseURL: String = "https://api.github.com", ownerRepo: String, token: String) async throws -> [GitHubPullRequestSummary] {
        let req = try makeRequest(
            baseURL: baseURL,
            path: "/repos/\(ownerRepo)/pulls?state=open&per_page=100&sort=updated&direction=desc",
            token: token
        )
        let data = try await execute(request: req)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        let iso = ISO8601DateFormatter()
        return arr.compactMap { item in
            guard let id = item["id"] as? Int,
                  let number = item["number"] as? Int,
                  let title = item["title"] as? String else {
                return nil
            }
            let user = (item["user"] as? [String: Any])?["login"] as? String ?? "unknown"
            let head = item["head"] as? [String: Any]
            let base = item["base"] as? [String: Any]
            let headRepoID = (head?["repo"] as? [String: Any])?["id"] as? Int
            let baseRepoID = (base?["repo"] as? [String: Any])?["id"] as? Int
            let isFork = (headRepoID != nil && baseRepoID != nil && headRepoID != baseRepoID)
            let updatedDate = (item["updated_at"] as? String).flatMap { iso.date(from: $0) }
            return GitHubPullRequestSummary(
                id: id,
                number: number,
                title: title,
                userLogin: user,
                headRef: head?["ref"] as? String ?? "feature",
                headSHA: head?["sha"] as? String ?? "",
                baseRef: base?["ref"] as? String ?? "main",
                htmlURL: item["html_url"] as? String ?? "https://github.com/\(ownerRepo)/pull/\(number)",
                isDraft: item["draft"] as? Bool ?? false,
                isFork: isFork,
                updatedAt: updatedDate
            )
        }
    }

    public func fetchPRMetadata(baseURL: String = "https://api.github.com", ownerRepo: String, number: Int, token: String) async throws -> GitHubPullRequestSummary {
        let req = try makeRequest(baseURL: baseURL, path: "/repos/\(ownerRepo)/pulls/\(number)", token: token)
        let data = try await execute(request: req)
        guard let item = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = item["id"] as? Int,
              let title = item["title"] as? String else {
            throw ProviderError.httpError(500, "Unexpected PR payload from GitHub.")
        }
        let user = (item["user"] as? [String: Any])?["login"] as? String ?? "unknown"
        let head = item["head"] as? [String: Any]
        let base = item["base"] as? [String: Any]
        let headRepoID = (head?["repo"] as? [String: Any])?["id"] as? Int
        let baseRepoID = (base?["repo"] as? [String: Any])?["id"] as? Int
        return GitHubPullRequestSummary(
            id: id,
            number: number,
            title: title,
            userLogin: user,
            headRef: head?["ref"] as? String ?? "feature",
            headSHA: head?["sha"] as? String ?? "",
            baseRef: base?["ref"] as? String ?? "main",
            htmlURL: item["html_url"] as? String ?? "https://github.com/\(ownerRepo)/pull/\(number)",
            isDraft: item["draft"] as? Bool ?? false,
            isFork: (headRepoID != nil && baseRepoID != nil && headRepoID != baseRepoID)
        )
    }

    public func fetchPRDiff(baseURL: String = "https://api.github.com", ownerRepo: String, number: Int, token: String) async throws -> String {
        let req = try makeRequest(
            baseURL: baseURL,
            path: "/repos/\(ownerRepo)/pulls/\(number)",
            token: token,
            accept: "application/vnd.github.v3.diff"
        )
        let data = try await execute(request: req)
        return String(data: data, encoding: .utf8) ?? ""
    }

    public func fetchRepoRootPaths(baseURL: String = "https://api.github.com", ownerRepo: String, token: String) async throws -> [String] {
        let req = try makeRequest(baseURL: baseURL, path: "/repos/\(ownerRepo)/contents", token: token)
        let data = try await execute(request: req)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { $0["path"] as? String }
    }

    // MARK: - GitHub OAuth Device Flow (RFC 8628, Zero Client Secret Required)

    private static func formEncode(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = pairs.map { key, val in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = val.addingPercentEncoding(withAllowedCharacters: allowed) ?? val
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    public func startDeviceFlow(
        clientID: String,
        hostBaseURL: String = "https://github.com",
        scope: String = "repo read:user"
    ) async throws -> GitHubDeviceFlowStart {
        let cleanHost = hostBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedHost = cleanHost.isEmpty ? "https://github.com" : cleanHost
        _ = try EndpointValidator.validate(normalizedHost, allowLocalhostHTTP: false)
        guard let url = URL(string: "\(normalizedHost)/login/device/code") else {
            throw ProviderError.invalidURL("\(normalizedHost)/login/device/code")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("ReviewOPS/1.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = Self.formEncode([
            ("client_id", clientID.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("scope", scope),
        ])

        let data = try await execute(request: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError.httpError(500, "Invalid JSON response from GitHub Device Flow.")
        }
        if let err = json["error"] as? String {
            let desc = json["error_description"] as? String ?? err
            throw ProviderError.httpError(400, "GitHub Device Flow error (\(err)): \(desc). Make sure 'Enable Device Flow' is checked on your GitHub OAuth App.")
        }
        guard let deviceCode = json["device_code"] as? String,
              let userCode = json["user_code"] as? String,
              let verificationURI = json["verification_uri"] as? String else {
            throw ProviderError.httpError(500, "Incomplete Device Flow payload from GitHub.")
        }
        return GitHubDeviceFlowStart(
            deviceCode: deviceCode,
            userCode: userCode,
            verificationURI: verificationURI,
            expiresIn: json["expires_in"] as? Int ?? 900,
            interval: max(5, json["interval"] as? Int ?? 5)
        )
    }

    public enum DeviceTokenOutcome: Sendable {
        case pending
        case slowDown(interval: Int?)
        case authorized(accessToken: String)
        case expired(String)
        case denied(String)
        case error(String)
    }

    public func pollDeviceToken(
        clientID: String,
        deviceCode: String,
        hostBaseURL: String = "https://github.com"
    ) async throws -> DeviceTokenOutcome {
        let cleanHost = hostBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedHost = cleanHost.isEmpty ? "https://github.com" : cleanHost
        _ = try EndpointValidator.validate(normalizedHost, allowLocalhostHTTP: false)
        guard let url = URL(string: "\(normalizedHost)/login/oauth/access_token") else {
            throw ProviderError.invalidURL("\(normalizedHost)/login/oauth/access_token")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("ReviewOPS/1.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = Self.formEncode([
            ("client_id", clientID.trimmingCharacters(in: .whitespacesAndNewlines)),
            ("device_code", deviceCode),
            ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
        ])

        let data = try await execute(request: request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .error("Unexpected response while polling GitHub OAuth.")
        }
        if let accessToken = json["access_token"] as? String, !accessToken.isEmpty {
            return .authorized(accessToken: accessToken)
        }
        let err = json["error"] as? String ?? "unknown_error"
        let desc = json["error_description"] as? String ?? err
        switch err {
        case "authorization_pending":
            return .pending
        case "slow_down":
            return .slowDown(interval: json["interval"] as? Int)
        case "expired_token":
            return .expired("Device verification code expired. Start again to get a fresh code.")
        case "access_denied":
            return .denied("GitHub authorization was cancelled in the browser.")
        default:
            return .error("GitHub OAuth error (\(err)): \(desc)")
        }
    }
}
