import Foundation
import Network

/// Loopback-only JSON control endpoint consumed by the Node engine.
/// GET  /status
/// POST /mode {"preference":"auto|native|linux"}
/// POST /exec {"command":"...","cwd":"...","env":{...},"timeout":30}
final class LinuxSandboxControlServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dsh.linux-sandbox.control")
    private var listener: NWListener?
    private weak var store: LinuxSandboxStore?

    init(store: LinuxSandboxStore) {
        self.store = store
    }

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: LinuxSandboxStore.controlPort)!
        )
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var next = buffer
            if let data { next.append(data) }
            if self.isCompleteHTTP(next) || isComplete || error != nil {
                self.handle(next, connection: connection)
            } else {
                self.receive(connection, buffer: next)
            }
        }
    }

    private func isCompleteHTTP(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8),
              let range = text.range(of: "\r\n\r\n") else { return false }
        let headers = String(text[..<range.lowerBound])
        var length = 0
        for line in headers.components(separatedBy: "\r\n") where line.lowercased().hasPrefix("content-length:") {
            length = Int(line.split(separator: ":", maxSplits: 1)[1].trimmingCharacters(in: .whitespaces)) ?? 0
        }
        let bodyBytes = text[range.upperBound...].utf8.count
        return bodyBytes >= length
    }

    private struct Request {
        let method: String
        let path: String
        let body: Data
    }

    private func parse(_ data: Data) -> Request? {
        guard let text = String(data: data, encoding: .utf8),
              let range = text.range(of: "\r\n\r\n") else { return nil }
        let headerLines = String(text[..<range.lowerBound]).components(separatedBy: "\r\n")
        guard let first = headerLines.first else { return nil }
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        var length = 0
        for line in headerLines.dropFirst() where line.lowercased().hasPrefix("content-length:") {
            length = Int(line.split(separator: ":", maxSplits: 1)[1].trimmingCharacters(in: .whitespaces)) ?? 0
        }
        let bodyText = String(text[range.upperBound...])
        let body = Data(bodyText.utf8.prefix(length))
        return Request(method: String(parts[0]), path: String(parts[1]), body: body)
    }

    private func handle(_ data: Data, connection: NWConnection) {
        guard let request = parse(data) else {
            respond(connection, status: 400, json: ["error": "bad request"])
            return
        }
        let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
        Task { @MainActor [weak self] in
            guard let self, let store = self.store else { return }
            var status = 200
            var payload: [String: Any]
            switch (request.method, request.path) {
            case ("GET", "/status"):
                payload = store.controlStatusJSON
            case ("POST", "/mode"):
                let raw = json["preference"] as? String ?? "auto"
                if let pref = LinuxSandboxStore.Preference(rawValue: raw) {
                    store.setPreference(pref)
                }
                payload = store.controlStatusJSON
            case ("POST", "/exec"):
                let command = json["command"] as? String ?? ""
                let cwd = json["cwd"] as? String ?? "/root"
                let env = json["env"] as? [String: String] ?? [:]
                let timeout = json["timeout"] as? Double ?? 30
                if store.phase.isReady {
                    let result = await store.exec(command: command, cwd: cwd, env: env, timeout: timeout)
                    payload = [
                        "stdout": result.stdout,
                        "stderr": result.stderr,
                        "exitCode": Int(result.exitCode),
                        "environment": "linux"
                    ]
                } else {
                    status = 503
                    payload = ["error": "Linux 沙箱尚未就绪：\(store.stateLabel)", "ready": false]
                }
            default:
                status = 404
                payload = ["error": "not found"]
            }
            self.respond(connection, status: status, json: payload)
        }
    }

    private func respond(_ connection: NWConnection, status: Int, json: [String: Any]) {
        let body = (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{}".utf8)
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var data = Data(head.utf8)
        data.append(body)
        connection.send(content: data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
