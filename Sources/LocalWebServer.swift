import Foundation
import Network

/// 极简本地 HTTP 服务：只在 127.0.0.1 的固定端口上提供 App 包内的静态文件（index.html）。
/// 用固定端口，是为了让页面来源（http://127.0.0.1:47653）在每次启动时都一致，
/// 这样 WKWebView 的 localStorage 存档才能跨启动保留。
/// 不以 file:// 加载页面：iOS 上 file:// 来源的 localStorage 可能在进程重启后丢失。
final class LocalWebServer {

    static let defaultPort: UInt16 = 47653

    private let port: UInt16
    private let root: URL
    private let queue = DispatchQueue(label: "silenanchang.localweb")
    private var listener: NWListener?
    private var didFinishStart = false
    private var startCompletion: ((Bool) -> Void)?

    init(port: UInt16 = LocalWebServer.defaultPort) {
        self.port = port
        self.root = Bundle.main.resourceURL ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }

    /// 启动监听；completion 在主线程回调一次，true 表示已就绪。
    func start(completion: @escaping (Bool) -> Void) {
        startCompletion = completion
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            finishStart(false)
            return
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: nwPort)

        do {
            let listener = try NWListener(using: params)
            self.listener = listener
            listener.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    NSLog("[LocalWebServer] listening on 127.0.0.1:\(self.port)")
                    self.finishStart(true)
                case .failed(let error):
                    NSLog("[LocalWebServer] failed: %@", String(describing: error))
                    self.finishStart(false)
                case .waiting(let error):
                    NSLog("[LocalWebServer] waiting: %@", String(describing: error))
                    self.finishStart(false)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.start(queue: queue)
        } catch {
            NSLog("[LocalWebServer] create failed: %@", String(describing: error))
            finishStart(false)
        }
    }

    private func finishStart(_ ok: Bool) {
        guard !didFinishStart else { return }
        didFinishStart = true
        let callback = startCompletion
        startCompletion = nil
        DispatchQueue.main.async {
            callback?(ok)
        }
    }

    // MARK: - Connection handling

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection: connection, buffer: Data())
    }

    private func receive(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self = self else {
                connection.cancel()
                return
            }
            var buffer = buffer
            if let data = data {
                buffer.append(data)
            }
            if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(decoding: buffer.subdata(in: 0..<headerEnd.lowerBound), as: UTF8.self)
                self.respond(connection: connection, header: header)
            } else if isComplete || error != nil || buffer.count > 2 * 1024 * 1024 {
                connection.cancel()
            } else {
                self.receive(connection: connection, buffer: buffer)
            }
        }
    }

    private func respond(connection: NWConnection, header: String) {
        let lines = header.components(separatedBy: "\r\n")
        let requestLine = lines.first ?? ""
        let tokens = requestLine.components(separatedBy: " ")
        let target = tokens.count >= 2 ? tokens[1] : "/"
        let rawPath = target.components(separatedBy: "?").first ?? "/"
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        let relative = (decoded == "/" || decoded.isEmpty) ? "index.html" : String(decoded.drop(while: { $0 == "/" }))

        let rootPath = root.standardizedFileURL.path
        let fileURL = root.appendingPathComponent(relative).standardizedFileURL

        if fileURL.path.hasPrefix(rootPath + "/"), let body = try? Data(contentsOf: fileURL) {
            send(connection: connection, status: "200 OK", contentType: mimeType(for: fileURL.pathExtension), body: body)
        } else {
            send(connection: connection, status: "404 Not Found", contentType: "text/plain; charset=utf-8", body: Data("Not Found".utf8))
        }
    }

    private func send(connection: NWConnection, status: String, contentType: String, body: Data) {
        var head = "HTTP/1.1 \(status)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func mimeType(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "html", "htm":
            return "text/html; charset=utf-8"
        case "js", "mjs":
            return "text/javascript; charset=utf-8"
        case "css":
            return "text/css; charset=utf-8"
        case "json":
            return "application/json; charset=utf-8"
        case "png":
            return "image/png"
        case "jpg", "jpeg":
            return "image/jpeg"
        case "webp":
            return "image/webp"
        case "svg":
            return "image/svg+xml"
        case "ico":
            return "image/x-icon"
        case "woff2":
            return "font/woff2"
        case "woff":
            return "font/woff"
        default:
            return "application/octet-stream"
        }
    }
}
