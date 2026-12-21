import Foundation
import ReviewOpsIPC

/// Pure-Swift OpenTelemetry OTLP/HTTP JSON exporter for BOTH Traces (`/v1/traces`) and Logs (`/v1/logs`).
/// Off by default. Uses a strict attribute allowlist so diffs, prompts, local paths,
/// and credentials are NEVER exported.
public actor OTLPExporter {
    // OTLP timestamps use Unix time. Measure elapsed time separately with a monotonic clock.
    public struct SpanClock: Sendable {
        public let startNanos = UInt64(Date().timeIntervalSince1970 * 1_000_000_000)
        private let tick = DispatchTime.now().uptimeNanoseconds

        public init() {}
        public var elapsedNanos: UInt64 { DispatchTime.now().uptimeNanoseconds - tick }
    }

    // Callers control the source string. Keep arbitrary labels out of both signals.
    public static func sourceCategory(_ source: String?) -> String {
        let value = source?.lowercased() ?? "desktop"
        switch value {
        case "desktop", "cli", "mcp", "deeplink", "hook", "rex", "orca", "t3",
             "cursor", "zed", "vscode", "antigravity", "codex", "claude", "gemini", "opencode":
            return value
        default: return "other"
        }
    }

    public struct SpanRecord: Sendable {
        public let name: String
        public let startNanos: UInt64
        public let endNanos: UInt64
        public let statusOK: Bool
        public let attributes: [String: String]

        public init(name: String, startNanos: UInt64, endNanos: UInt64, statusOK: Bool, attributes: [String: String]) {
            self.name = name
            self.startNanos = startNanos
            self.endNanos = endNanos
            self.statusOK = statusOK
            self.attributes = attributes
        }
    }

    public struct LogRecord: Sendable {
        public let timeUnixNano: UInt64
        public let severityText: String
        public let severityNumber: Int // OTLP: 9=INFO, 13=WARN, 17=ERROR
        public let body: String
        public let attributes: [String: String]

        public init(
            timeUnixNano: UInt64 = UInt64(Date().timeIntervalSince1970 * 1_000_000_000),
            severityText: String = "INFO",
            severityNumber: Int = 9,
            body: String,
            attributes: [String: String] = [:]
        ) {
            self.timeUnixNano = timeUnixNano
            self.severityText = severityText
            self.severityNumber = severityNumber
            self.body = body
            self.attributes = attributes
        }
    }

    private static let allowedAttributeKeys: Set<String> = [
        "reviewops.execution_mode",
        "reviewops.job_status",
        "reviewops.gate_status",
        "reviewops.agent_role",
        "reviewops.agent_kind",
        "reviewops.findings_count",
        "reviewops.duration_ms",
        "reviewops.attempt",
        "reviewops.trigger_source",
        "reviewops.input_tokens",
        "reviewops.output_tokens",
        "reviewops.worktree_isolated",
    ]

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func buildPayloadJSON(spans: [SpanRecord], config: TelemetryConfig) throws -> Data {
        let otlpSpans: [[String: Any]] = spans.map { span in
            let filteredAttrs = sanitizeAttributes(span.attributes, redact: config.redactSensitiveAttributes)
            let attrList: [[String: Any]] = filteredAttrs.sorted(by: { $0.key < $1.key }).map { k, v in
                ["key": k, "value": ["stringValue": v]]
            }
            return [
                "traceId": randomHex(bytes: 16),
                "spanId": randomHex(bytes: 8),
                "name": OutboundSanitizer.redactSecrets(span.name),
                "kind": 1,
                "startTimeUnixNano": String(span.startNanos),
                "endTimeUnixNano": String(span.endNanos),
                "attributes": attrList,
                "status": ["code": span.statusOK ? 1 : 2],
            ]
        }

        let root: [String: Any] = [
            "resourceSpans": [
                [
                    "resource": [
                        "attributes": [
                            ["key": "service.name", "value": ["stringValue": config.serviceName]]
                        ]
                    ],
                    "scopeSpans": [
                        [
                            "scope": ["name": "com.reviewops.engine", "version": "1.0.1"],
                            "spans": otlpSpans,
                        ]
                    ],
                ]
            ]
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    public func buildLogsPayloadJSON(logs: [LogRecord], config: TelemetryConfig) throws -> Data {
        let otlpLogs: [[String: Any]] = logs.map { log in
            let filteredAttrs = sanitizeAttributes(log.attributes, redact: config.redactSensitiveAttributes)
            let attrList: [[String: Any]] = filteredAttrs.sorted(by: { $0.key < $1.key }).map { k, v in
                ["key": k, "value": ["stringValue": v]]
            }
            return [
                "timeUnixNano": String(log.timeUnixNano),
                "severityNumber": log.severityNumber,
                "severityText": log.severityText,
                "body": ["stringValue": OutboundSanitizer.redactSecrets(log.body)],
                "attributes": attrList,
            ]
        }

        let root: [String: Any] = [
            "resourceLogs": [
                [
                    "resource": [
                        "attributes": [
                            ["key": "service.name", "value": ["stringValue": config.serviceName]]
                        ]
                    ],
                    "scopeLogs": [
                        [
                            "scope": ["name": "com.reviewops.engine", "version": "1.0.1"],
                            "logRecords": otlpLogs,
                        ]
                    ],
                ]
            ]
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }

    private func deriveLogsEndpoint(from tracesEndpoint: String) -> URL? {
        let trimmed = tracesEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("/v1/traces") {
            return URL(string: String(trimmed.dropLast("/v1/traces".count)) + "/v1/logs")
        }
        let clean = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(clean)/v1/logs")
    }

    @discardableResult
    public func export(spans: [SpanRecord], config: TelemetryConfig, authHeader: String? = nil) async -> Bool {
        guard config.enabled, !spans.isEmpty, let url = URL(string: config.endpointURL) else {
            return false
        }
        guard let body = try? buildPayloadJSON(spans: spans, config: config) else {
            return false
        }
        return await postJSON(body: body, to: url, authHeader: authHeader)
    }

    @discardableResult
    public func exportLogs(logs: [LogRecord], config: TelemetryConfig, authHeader: String? = nil) async -> Bool {
        guard config.enabled, !logs.isEmpty, let url = deriveLogsEndpoint(from: config.endpointURL) else {
            return false
        }
        guard let body = try? buildLogsPayloadJSON(logs: logs, config: config) else {
            return false
        }
        return await postJSON(body: body, to: url, authHeader: authHeader)
    }

    private func postJSON(body: Data, to url: URL, authHeader: String?) async -> Bool {
        var request = URLRequest(url: url, timeoutInterval: 5.0)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let authHeader, !authHeader.isEmpty {
            request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body
        do {
            let (_, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse {
                return (200..<300).contains(http.statusCode)
            }
            return false
        } catch {
            return false
        }
    }

    public func sanitizeAttributes(_ attributes: [String: String], redact: Bool) -> [String: String] {
        var safe: [String: String] = [:]
        for (k, v) in attributes {
            if redact && !Self.allowedAttributeKeys.contains(k) {
                continue
            }
            safe[k] = OutboundSanitizer.redactSecrets(v)
        }
        return safe
    }

    private func randomHex(bytes: Int) -> String {
        (0..<bytes).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }
}
