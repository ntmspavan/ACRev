import Darwin
import Foundation
import Security

public enum IPCError: Error, LocalizedError, Sendable {
    case socketPathTooLong(Int)
    case directoryInsecure(String)
    case connectFailed(String)
    case bindFailed(String)
    case ioFailed(String)
    case unauthorizedPeer(String)
    case protocolMismatch(expected: String, got: String)
    case remote(code: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .socketPathTooLong(let len):
            "Unix domain socket path exceeds Darwin's 103-byte limit (\(len) bytes)."
        case .directoryInsecure(let msg):
            "IPC socket directory failed security check: \(msg)"
        case .connectFailed(let msg):
            "Failed to connect to ReviewOps engine socket: \(msg)"
        case .bindFailed(let msg):
            "Failed to bind ReviewOps engine socket: \(msg)"
        case .ioFailed(let msg):
            "IPC I/O error: \(msg)"
        case .unauthorizedPeer(let msg):
            "Rejected unauthorized IPC peer: \(msg)"
        case .protocolMismatch(let expected, let got):
            "Protocol version mismatch (expected \(expected), got \(got))."
        case .remote(let code, let message):
            "Engine error (\(code)): \(message)"
        }
    }
}

// Darwin peer credential constants
private let solLocal: Int32 = 0
private let localPeerTokenOpt: Int32 = 0x006

public enum PeerAuthenticator {
    /// Verifies that the connected Unix domain socket peer belongs to the same UID.
    /// When `expectedTeamID` is provided (Release builds), also checks the peer's
    /// audit token against a strict code-signing Designated Requirement.
    public static func verifyPeer(fd: Int32, expectedTeamID: String? = nil) throws {
        var peerUID: uid_t = 0
        var peerGID: gid_t = 0
        if getpeereid(fd, &peerUID, &peerGID) != 0 {
            throw IPCError.unauthorizedPeer("getpeereid failed: \(String(cString: strerror(errno)))")
        }
        guard peerUID == geteuid() else {
            throw IPCError.unauthorizedPeer("Peer UID \(peerUID) does not match engine UID \(geteuid())")
        }

        if let teamID = expectedTeamID, !teamID.isEmpty {
            var token = audit_token_t()
            var tokenLen = socklen_t(MemoryLayout<audit_token_t>.size)
            let res = withUnsafeMutablePointer(to: &token) { ptr in
                getsockopt(fd, solLocal, localPeerTokenOpt, ptr, &tokenLen)
            }
            guard res == 0 else {
                throw IPCError.unauthorizedPeer("LOCAL_PEERTOKEN lookup failed.")
            }
            let tokenData = Data(bytes: &token, count: Int(tokenLen))
            let attrs: [CFString: Any] = [kSecGuestAttributeAudit: tokenData]
            var guestCode: SecCode?
            guard SecCodeCopyGuestWithAttributes(nil, attrs as CFDictionary, [], &guestCode) == errSecSuccess,
                let code = guestCode
            else {
                throw IPCError.unauthorizedPeer("Unable to resolve peer code identity from audit token.")
            }
            let reqString = "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
            var requirement: SecRequirement?
            guard SecRequirementCreateWithString(reqString as CFString, [], &requirement) == errSecSuccess,
                let req = requirement
            else {
                throw IPCError.unauthorizedPeer("Unable to compile peer Designated Requirement.")
            }
            guard SecCodeCheckValidity(code, SecCSFlags(rawValue: 0), req) == errSecSuccess else {
                throw IPCError.unauthorizedPeer("Peer signature did not satisfy Team ID \(teamID).")
            }
        }
    }

    public static func ensureSecureDirectory(at path: String) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) {
            try fm.createDirectory(
                atPath: path,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        var st = stat()
        guard lstat(path, &st) == 0 else {
            throw IPCError.directoryInsecure("lstat failed on \(path)")
        }
        guard (st.st_mode & S_IFMT) == S_IFDIR else {
            throw IPCError.directoryInsecure("\(path) is not a regular directory (symlink refused)")
        }
        guard st.st_uid == geteuid() else {
            throw IPCError.directoryInsecure("\(path) is not owned by current user")
        }
        if (st.st_mode & 0o077) != 0 {
            _ = chmod(path, 0o700)
        }
    }

    public static func buildSockAddr(path: String) throws -> sockaddr_un {
        let bytes = Array(path.utf8)
        guard bytes.count <= 103 else {
            throw IPCError.socketPathTooLong(bytes.count)
        }
        var addr = sockaddr_un()
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in bytes.enumerated() {
                raw[index] = byte
            }
        }
        return addr
    }
}

public final class UnixDomainSocketServer: @unchecked Sendable {
    public typealias Handler = @Sendable (RPCRequest) async -> RPCResponse

    public let socketPath: String
    public let expectedTeamID: String?
    public let requiredDevToken: String?
    private let handler: Handler
    private var listenFD: Int32 = -1
    private var acceptQueue = DispatchQueue(label: "com.reviewops.ipc.accept", qos: .userInitiated)
    private var clientQueue = DispatchQueue(label: "com.reviewops.ipc.clients", attributes: .concurrent)
    private let stateLock = NSLock()
    private var stopped = false

    public init(
        socketPath: String,
        expectedTeamID: String? = nil,
        requiredDevToken: String? = nil,
        handler: @escaping Handler
    ) {
        self.socketPath = socketPath
        self.expectedTeamID = expectedTeamID
        self.requiredDevToken = requiredDevToken
        self.handler = handler
    }

    public func start() throws {
        let parentDir = (socketPath as NSString).deletingLastPathComponent
        try PeerAuthenticator.ensureSecureDirectory(at: parentDir)
        var addr = try PeerAuthenticator.buildSockAddr(path: socketPath)

        _ = unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw IPCError.bindFailed("socket() failed: \(String(cString: strerror(errno)))")
        }

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindRes == 0 else {
            close(fd)
            throw IPCError.bindFailed("bind(\(socketPath)) failed: \(String(cString: strerror(errno)))")
        }

        _ = chmod(socketPath, 0o600)

        guard listen(fd, 64) == 0 else {
            close(fd)
            throw IPCError.bindFailed("listen() failed: \(String(cString: strerror(errno)))")
        }

        stateLock.withLock {
            self.listenFD = fd
            self.stopped = false
        }

        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    public func stop() {
        let fdToClose: Int32 = stateLock.withLock {
            stopped = true
            let fd = listenFD
            listenFD = -1
            return fd
        }
        if fdToClose >= 0 {
            _ = shutdown(fdToClose, SHUT_RDWR)
            close(fdToClose)
        }
        _ = unlink(socketPath)
    }

    private func acceptLoop() {
        while true {
            let (fd, isStopped) = stateLock.withLock { (listenFD, stopped) }
            if isStopped || fd < 0 { break }

            let clientFD = accept(fd, nil, nil)
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }

            clientQueue.async { [weak self] in
                self?.handleClient(fd: clientFD)
            }
        }
    }

    private func handleClient(fd: Int32) {
        defer { close(fd) }

        // Prevent SIGPIPE on abrupt disconnect
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        do {
            try PeerAuthenticator.verifyPeer(fd: fd, expectedTeamID: expectedTeamID)
        } catch {
            let resp = RPCResponse(
                id: "auth",
                error: RPCErrorPayload(code: -32001, message: error.localizedDescription)
            )
            try? writeFrame(resp, to: fd)
            return
        }

        guard let requestData = readLine(from: fd, maxBytes: RPCProtocol.maxLineBytes) else {
            return
        }

        let request: RPCRequest
        do {
            request = try RPCCodec.decode(RPCRequest.self, from: requestData)
        } catch {
            let resp = RPCResponse(
                id: "parse",
                error: RPCErrorPayload(code: -32700, message: "Invalid JSON-RPC request: \(error.localizedDescription)")
            )
            try? writeFrame(resp, to: fd)
            return
        }

        guard request.protocolVersion == RPCProtocol.version else {
            let resp = RPCResponse(
                id: request.id,
                error: RPCErrorPayload(
                    code: -32002,
                    message: "Protocol version mismatch: expected \(RPCProtocol.version), got \(request.protocolVersion)"
                )
            )
            try? writeFrame(resp, to: fd)
            return
        }

        if let requiredToken = requiredDevToken, !requiredToken.isEmpty, request.authToken != requiredToken {
            let resp = RPCResponse(
                id: request.id,
                error: RPCErrorPayload(code: -32003, message: "Missing or invalid dev IPC session token.")
            )
            try? writeFrame(resp, to: fd)
            return
        }

        let semaphore = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var response: RPCResponse? }
        let box = Box()
        let handler = self.handler
        Task {
            box.response = await handler(request)
            semaphore.signal()
        }
        semaphore.wait()
        if let response = box.response {
            try? writeFrame(response, to: fd)
        }
    }

    private func writeFrame<T: Encodable>(_ value: T, to fd: Int32) throws {
        var data = try RPCCodec.encode(value)
        data.append(0x0A)
        try writeAll(data, to: fd)
    }
}

public final class UnixDomainSocketClient: Sendable {
    public let socketPath: String
    public let devToken: String?

    public init(socketPath: String, devToken: String? = nil) {
        self.socketPath = socketPath
        self.devToken = devToken
    }

    public func call<Params: Encodable & Sendable, Result: Decodable & Sendable>(
        method: String,
        params: Params,
        as resultType: Result.Type = Result.self
    ) async throws -> Result {
        let paramsData = try RPCCodec.encode(params)
        let request = RPCRequest(method: method, paramsJSON: paramsData, authToken: devToken)
        let response = try await Task.detached(priority: .userInitiated) {
            try self.sendSync(request: request)
        }.value

        if let err = response.error {
            throw IPCError.remote(code: err.code, message: err.message)
        }
        guard let resultJSON = response.resultJSON else {
            throw IPCError.ioFailed("Engine returned empty result for \(method)")
        }
        return try RPCCodec.decode(resultType, from: resultJSON)
    }

    public func sendSync(request: RPCRequest) throws -> RPCResponse {
        var addr = try PeerAuthenticator.buildSockAddr(path: socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw IPCError.connectFailed("socket() failed: \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }

        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        let connectRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectRes == 0 else {
            throw IPCError.connectFailed(String(cString: strerror(errno)))
        }

        var payload = try RPCCodec.encode(request)
        payload.append(0x0A)
        try writeAll(payload, to: fd)

        guard let lineData = readLine(from: fd, maxBytes: RPCProtocol.maxLineBytes) else {
            throw IPCError.ioFailed("Connection closed before response.")
        }
        return try RPCCodec.decode(RPCResponse.self, from: lineData)
    }
}

private func writeAll(_ data: Data, to fd: Int32) throws {
    try data.withUnsafeBytes { raw in
        guard let base = raw.baseAddress else { return }
        var sent = 0
        while sent < data.count {
            let n = write(fd, base.advanced(by: sent), data.count - sent)
            if n < 0 {
                if errno == EINTR { continue }
                throw IPCError.ioFailed("write() failed: \(String(cString: strerror(errno)))")
            }
            sent += n
        }
    }
}

private func readLine(from fd: Int32, maxBytes: Int) -> Data? {
    var result = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    while result.count < maxBytes {
        let n = read(fd, &buffer, buffer.count)
        if n == 0 {
            return result.isEmpty ? nil : result
        }
        if n < 0 {
            if errno == EINTR { continue }
            return nil
        }
        if let newlineIndex = buffer[0..<n].firstIndex(of: 0x0A) {
            result.append(contentsOf: buffer[0..<newlineIndex])
            return result
        }
        result.append(contentsOf: buffer[0..<n])
    }
    return result
}
