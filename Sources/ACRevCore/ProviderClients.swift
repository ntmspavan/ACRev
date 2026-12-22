import Foundation
import ACRevIPC

public enum ProviderError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case ssrfBlocked(String)
    case httpError(Int, String)
    case toctouMismatch(String)
    case reviewFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let u): "Invalid provider URL: \(u)"
        case .ssrfBlocked(let msg): "Blocked potentially unsafe endpoint: \(msg)"
        case .httpError(let code, let msg): "Provider HTTP \(code): \(msg)"
        case .toctouMismatch(let msg): "Pre-publish safety check aborted publication: \(msg)"
        case .reviewFailed(let msg): msg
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

    public func testIntegration(_ config: IntegrationConfig, token: String?) async -> RuntimeCheckResult {
        let clean = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if config.provider == .localGit {
            let git = EnvironmentDiscovery.discoverSingle(tool: "git")
            return RuntimeCheckResult(ok: git.found && git.compatible, message: git.compatible ? "Git executable passed its version check. Repository access is checked during a local review." : "Git could not run. Install Git and retry.")
        }
        do {
            let baseURL = try EndpointValidator.validate(clean)
            guard let components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false), components.user == nil, components.password == nil, components.query == nil else {
                return RuntimeCheckResult(ok: false, message: "Enter an API base URL without credentials or query parameters.")
            }
            let local = ["localhost", "127.0.0.1", "::1"].contains(baseURL.host?.lowercased() ?? "")
            if config.provider == .ollama && !local { return RuntimeCheckResult(ok: false, message: "Ollama local integration requires a loopback endpoint. Use a custom gateway for remote models.") }
            if config.provider != .ollama && !(local && [.customGateway, .litellm].contains(config.provider)) && (token ?? "").isEmpty {
                return RuntimeCheckResult(ok: false, message: "Credentials missing. Configure the integration before testing authentication.")
            }
            let endpoint: String
            switch config.provider {
            case .github, .gitlab: endpoint = clean + "/user"
            case .jira: endpoint = clean + "/rest/api/3/myself"
            case .linear: endpoint = clean
            case .ollama: endpoint = (clean.hasSuffix("/v1") ? String(clean.dropLast(3)) : clean) + "/api/tags"
            case .openai, .anthropic, .gemini, .litellm, .customGateway: endpoint = (clean.hasSuffix("/chat/completions") ? String(clean.dropLast("/chat/completions".count)) : clean) + "/models"
            case .localGit: endpoint = clean
            }
            var request = URLRequest(url: try EndpointValidator.validate(endpoint))
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let token, !token.isEmpty {
                switch config.provider {
                case .anthropic:
                    request.setValue(token, forHTTPHeaderField: "x-api-key")
                    request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                case .gemini: request.setValue(token, forHTTPHeaderField: "x-goog-api-key")
                case .linear: request.setValue(token, forHTTPHeaderField: "Authorization")
                default: request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                }
            }
            if config.provider == .linear {
                request.httpMethod = "POST"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONSerialization.data(withJSONObject: ["query": "query { viewer { id } }"])
            }
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return RuntimeCheckResult(ok: false, message: "No HTTP response from integration.") }
            guard (200..<300).contains(http.statusCode) else {
                let sso = config.provider == .github && http.value(forHTTPHeaderField: "X-GitHub-SSO") != nil
                return RuntimeCheckResult(ok: false, message: sso ? "GitHub requires organization SSO authorization. Authorize the credential with your identity provider and retest." : "Integration test failed (HTTP \(http.statusCode)). Check credentials, endpoint and access permissions.")
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return RuntimeCheckResult(ok: false, message: "Endpoint returned an unexpected response instead of provider JSON.") }
            let valid: Bool
            switch config.provider {
            case .github: valid = json["login"] is String
            case .gitlab: valid = json["username"] is String
            case .jira: valid = json["accountId"] is String || json["name"] is String
            case .linear: valid = (json["data"] as? [String: Any])?["viewer"] is [String: Any] && json["errors"] == nil
            case .ollama, .gemini: valid = json["models"] is [[String: Any]]
            case .anthropic, .openai: valid = json["data"] is [[String: Any]]
            case .litellm, .customGateway: valid = (json["data"] is [[String: Any]]) || (json["models"] is [[String: Any]])
            case .localGit: valid = false
            }
            return RuntimeCheckResult(ok: valid, message: valid ? (config.provider.category == .modelGateway ? "Model discovery request succeeded. Run Test Review to verify actual inference." : "Authenticated provider request succeeded.") : "Provider returned HTTP success but an unexpected response format.")
        } catch {
            return RuntimeCheckResult(ok: false, message: "Could not verify integration endpoint. Check URL, network connectivity and TLS.")
        }
    }

    public func testPublicGitHub() async -> RuntimeCheckResult {
        do {
            let (data, response) = try await session.data(from: URL(string: "https://api.github.com/rate_limit")!)
            let valid = (response as? HTTPURLResponse)?.statusCode == 200 && (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["resources"] != nil
            return RuntimeCheckResult(ok: valid, message: valid ? "Public GitHub API reachable without credentials. Private repositories require authentication." : "Public GitHub API test failed or is rate limited.")
        } catch { return RuntimeCheckResult(ok: false, message: "Public GitHub API could not be reached.") }
    }

    public func testOIDCIssuer(_ issuer: String) async -> RuntimeCheckResult {
        do {
            let clean = issuer.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let base = try EndpointValidator.validate(clean, allowLocalhostHTTP: false)
            guard base.user == nil, base.password == nil, base.query == nil, base.fragment == nil else { return RuntimeCheckResult(ok: false, message: "Enter only the HTTPS issuer URL.") }
            let url = try EndpointValidator.validate(clean + "/.well-known/openid-configuration", allowLocalhostHTTP: false)
            let (data, response) = try await session.data(from: url)
            let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let valid = (response as? HTTPURLResponse)?.statusCode == 200 && doc?["issuer"] as? String == clean && doc?["authorization_endpoint"] is String && doc?["jwks_uri"] is String
            return RuntimeCheckResult(ok: valid, message: valid ? "OIDC discovery verified. Git provider authorization uses the organization’s browser SSO flow." : "OIDC issuer metadata did not match. Verify the Okta or identity-provider issuer URL.")
        } catch { return RuntimeCheckResult(ok: false, message: "Could not reach the HTTPS OIDC issuer. Check the configured URL and network.") }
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
        request.setValue("ACRev/1.0", forHTTPHeaderField: "User-Agent")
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
        var summary = GitHubPullRequestSummary(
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
        summary.description = (item["body"] as? String).map { String($0.prefix(4_000)) }
        return summary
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
        request.setValue("ACRev/1.0", forHTTPHeaderField: "User-Agent")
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
        request.setValue("ACRev/1.0", forHTTPHeaderField: "User-Agent")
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

    public struct ReviewCommentInput: Sendable {
        public var path: String
        public var line: Int
        public var body: String

        public init(path: String, line: Int, body: String) {
            self.path = path
            self.line = line
            self.body = body
        }
    }

    /// Posts human-approved inline PR review comments directly to GitHub via the Pull Request Reviews API.
    public func postPRReviewComments(
        baseURL: String = "https://api.github.com",
        ownerRepo: String,
        number: Int,
        commitSHA: String,
        comments: [ReviewCommentInput],
        body: String = "",
        token: String
    ) async throws -> String? {
        guard !token.isEmpty else {
            throw ProviderError.httpError(401, "No GitHub token connected. Connect GitHub in Integrations with PR write access (repo scope) to post comments.")
        }
        guard !comments.isEmpty else {
            throw ProviderError.reviewFailed("No line-level comments selected to post.")
        }
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedBase = cleanBase.isEmpty ? "https://api.github.com" : cleanBase
        _ = try EndpointValidator.validate(normalizedBase, allowLocalhostHTTP: false)
        guard let url = URL(string: "\(normalizedBase)/repos/\(ownerRepo)/pulls/\(number)/reviews") else {
            throw ProviderError.invalidURL("\(normalizedBase)/repos/\(ownerRepo)/pulls/\(number)/reviews")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("ACRev/1.1", forHTTPHeaderField: "User-Agent")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        var payload: [String: Any] = [
            "commit_id": commitSHA,
            "event": "COMMENT",
            "comments": comments.map { comment in
                [
                    "path": comment.path,
                    "line": comment.line,
                    "side": "RIGHT",
                    "body": comment.body,
                ]
            },
        ]
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBody.isEmpty {
            payload["body"] = trimmedBody
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        let data = try await execute(request: request)
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["html_url"] as? String
    }

    /// Posts a human-approved inline MR note to GitLab (`POST /projects/:id/merge_requests/:mr/notes`).
    public func postGitLabMRNote(
        baseURL: String = "https://gitlab.com/api/v4",
        projectPath: String,
        mrIID: Int,
        body: String,
        token: String
    ) async throws -> String? {
        guard !token.isEmpty else {
            throw ProviderError.httpError(401, "No GitLab token connected. Connect GitLab in Integrations to post comments directly to MR !\(mrIID).")
        }
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedBase = cleanBase.isEmpty ? "https://gitlab.com/api/v4" : cleanBase
        _ = try EndpointValidator.validate(normalizedBase, allowLocalhostHTTP: false)
        let encodedProject = projectPath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? projectPath
        guard let url = URL(string: "\(normalizedBase)/projects/\(encodedProject)/merge_requests/\(mrIID)/notes") else {
            throw ProviderError.invalidURL("\(normalizedBase)/projects/\(encodedProject)/merge_requests/\(mrIID)/notes")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["body": body])
        let data = try await execute(request: request)
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["web_url"] as? String
    }
}
