import Foundation

public enum RPCProtocol {
    public static let version = "1.0"
    public static let jsonrpcVersion = "2.0"
    public static let maxLineBytes = 16 * 1024 * 1024  // 16 MB frame cap

    public enum Method {
        public static let serviceStatus = "service.status"
        public static let servicePause = "service.pause"
        public static let serviceResume = "service.resume"
        public static let serviceStop = "service.stop"
        public static let engineResetStats = "engine.resetStats"
        public static let engineFactoryReset = "engine.factoryReset"
        public static let jobsSubmitBatch = "jobs.submitBatch"
        public static let jobsList = "jobs.list"
        public static let jobsGet = "jobs.get"
        public static let jobsRetryAgent = "jobs.retryAgent"
        public static let jobsRerun = "jobs.rerun"
        public static let jobsDelete = "jobs.delete"
        public static let jobsCancel = "jobs.cancel"
        public static let jobsEvents = "jobs.events"
        public static let reviewsDetail = "reviews.detail"
        public static let reviewsPublish = "reviews.publish"
        public static let reviewsUpdateFindingStatus = "reviews.updateFindingStatus"
        public static let reposList = "repos.list"
        public static let reposAdd = "repos.add"
        public static let reposSync = "repos.sync"
        public static let reposIntelligence = "repos.intelligence"
        public static let reposPruneWorktrees = "repos.pruneWorktrees"
        public static let integrationsList = "integrations.list"
        public static let integrationsUpsert = "integrations.upsert"
        public static let integrationsRemove = "integrations.remove"
        public static let integrationsTest = "integrations.test"
        public static let integrationsDiscover = "integrations.discover"
        public static let runtimeTest = "integrations.runtimeTest"
        public static let publicGitHubTest = "integrations.publicGitHubTest"
        public static let enterpriseSSOTest = "integrations.enterpriseSSOTest"
        public static let reviewersList = "reviewers.list"
        public static let skillsList = "skills.list"
        public static let skillsCatalog = "skills.catalog"
        public static let skillsUpsert = "skills.upsert"
        public static let skillsDelete = "skills.delete"
        public static let reposGenerateContext = "repos.generateContext"
        public static let reposWriteContextFile = "repos.writeContextFile"
        public static let ollamaModels = "ollama.models"
        public static let settingsGet = "settings.get"
        public static let settingsUpdate = "settings.update"
        public static let doctorRun = "doctor.run"
        public static let telemetryTest = "telemetry.test"
        public static let githubConnect = "github.connect"
        public static let githubRepos = "github.repos"
        public static let githubPulls = "github.pulls"
        public static let githubDeviceStart = "github.deviceStart"
        public static let githubDevicePoll = "github.devicePoll"
        public static let githubConnectGHCLI = "github.connectGHCLI"
    }
}

public struct RPCRequest: Codable, Sendable {
    public var jsonrpc: String
    public var id: String
    public var protocolVersion: String
    public var method: String
    public var paramsJSON: Data?
    public var authToken: String?

    public init(
        id: String = UUID().uuidString,
        method: String,
        paramsJSON: Data? = nil,
        authToken: String? = nil
    ) {
        self.jsonrpc = RPCProtocol.jsonrpcVersion
        self.id = id
        self.protocolVersion = RPCProtocol.version
        self.method = method
        self.paramsJSON = paramsJSON
        self.authToken = authToken
    }
}

public struct RPCErrorPayload: Codable, Sendable, Error {
    public var code: Int
    public var message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}

public struct RPCResponse: Codable, Sendable {
    public var jsonrpc: String
    public var id: String
    public var protocolVersion: String
    public var resultJSON: Data?
    public var error: RPCErrorPayload?

    public init(id: String, resultJSON: Data? = nil, error: RPCErrorPayload? = nil) {
        self.jsonrpc = RPCProtocol.jsonrpcVersion
        self.id = id
        self.protocolVersion = RPCProtocol.version
        self.resultJSON = resultJSON
        self.error = error
    }
}

public enum RPCCodec {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        try makeEncoder().encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try makeDecoder().decode(type, from: data)
    }
}

public struct EmptyParams: Codable, Sendable {
    public init() {}
}

public struct IDParam: Codable, Sendable {
    public var id: String
    public init(id: String) { self.id = id }
}

public struct RetryAgentParam: Codable, Sendable {
    public var jobID: String
    public var agentRunID: String
    public init(jobID: String, agentRunID: String) {
        self.jobID = jobID
        self.agentRunID = agentRunID
    }
}

public struct UpdateFindingStatusParam: Codable, Sendable {
    public var findingID: String
    public var status: FindingStatus
    public init(findingID: String, status: FindingStatus) {
        self.findingID = findingID
        self.status = status
    }
}

public struct EventsSinceParam: Codable, Sendable {
    public var sinceSeq: Int64
    public init(sinceSeq: Int64) { self.sinceSeq = sinceSeq }
}

public struct AddRepoParam: Codable, Sendable {
    public var pathOrURL: String
    public var name: String?
    public var provider: ProviderKind
    public init(pathOrURL: String, name: String? = nil, provider: ProviderKind = .localGit) {
        self.pathOrURL = pathOrURL
        self.name = name
        self.provider = provider
    }
}

public struct DiscoverToolsParam: Codable, Sendable {
    public var tools: [String]
    public var manualOverrides: [String: String]
    public init(tools: [String], manualOverrides: [String: String] = [:]) {
        self.tools = tools
        self.manualOverrides = manualOverrides
    }
}

public struct RuntimeTestParam: Codable, Sendable {
    public var agentKind: AgentKind
    public var gatewayID: String?
    public init(agentKind: AgentKind, gatewayID: String? = nil) {
        self.agentKind = agentKind
        self.gatewayID = gatewayID
    }
    public var key: String { gatewayID.map { "gateway:\($0)" } ?? agentKind.rawValue }
}

public struct UpsertIntegrationParam: Codable, Sendable {
    public var integration: IntegrationConfig
    public var readSecret: String?
    public var publishSecret: String?
    public init(integration: IntegrationConfig, readSecret: String? = nil, publishSecret: String? = nil) {
        self.integration = integration
        self.readSecret = readSecret
        self.publishSecret = publishSecret
    }
}

public struct BoolResult: Codable, Sendable {
    public var ok: Bool
    public var message: String
    public init(ok: Bool, message: String = "") {
        self.ok = ok
        self.message = message
    }
}

public struct GitHubConnectParam: Codable, Sendable {
    public var token: String
    public var baseURL: String
    public var instanceName: String

    public init(
        token: String,
        baseURL: String = "https://api.github.com",
        instanceName: String = "Personal GitHub"
    ) {
        self.token = token
        self.baseURL = baseURL
        self.instanceName = instanceName
    }
}

public struct GitHubPRListParam: Codable, Sendable {
    public var ownerRepo: String
    public var baseURL: String

    public init(ownerRepo: String, baseURL: String = "https://api.github.com") {
        self.ownerRepo = ownerRepo
        self.baseURL = baseURL
    }
}

public struct GitHubDeviceStartParam: Codable, Sendable {
    public var clientID: String
    public var hostBaseURL: String
    public var scope: String

    public init(
        clientID: String,
        hostBaseURL: String = "https://github.com",
        scope: String = "repo read:user"
    ) {
        self.clientID = clientID
        self.hostBaseURL = hostBaseURL
        self.scope = scope
    }
}

public struct GitHubDevicePollParam: Codable, Sendable {
    public var clientID: String
    public var deviceCode: String
    public var hostBaseURL: String
    public var apiBaseURL: String
    public var instanceName: String

    public init(
        clientID: String,
        deviceCode: String,
        hostBaseURL: String = "https://github.com",
        apiBaseURL: String = "https://api.github.com",
        instanceName: String = "Personal GitHub"
    ) {
        self.clientID = clientID
        self.deviceCode = deviceCode
        self.hostBaseURL = hostBaseURL
        self.apiBaseURL = apiBaseURL
        self.instanceName = instanceName
    }
}

public struct GenerateRepoContextParam: Codable, Sendable {
    public var repoID: String
    public var repoName: String

    public init(repoID: String, repoName: String) {
        self.repoID = repoID
        self.repoName = repoName
    }
}

public struct WriteRepoContextFileParam: Codable, Sendable {
    public var directoryPath: String
    public var relativeFilePath: String // e.g. "AGENTS.md" or ".acrev/SKILL.md"
    public var content: String
    public var overwriteIfExists: Bool

    public init(
        directoryPath: String,
        relativeFilePath: String,
        content: String,
        overwriteIfExists: Bool = false
    ) {
        self.directoryPath = directoryPath
        self.relativeFilePath = relativeFilePath
        self.content = content
        self.overwriteIfExists = overwriteIfExists
    }
}
