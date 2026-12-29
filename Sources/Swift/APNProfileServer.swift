//
//  APNProfileServer.swift
//  RoamBuddy（漫游助手）—— 仅监听 127.0.0.1 的零依赖本地回环 HTTP 服务（用于拉起 Safari 安装 .mobileconfig）
//

import Darwin
import Foundation
import UIKit

enum CSProfileServerError: LocalizedError {
    case socketCreateFailed(Int32)
    case bindFailed(Int32)
    case listenFailed(Int32)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .socketCreateFailed(let code):
            return "无法创建本机回环服务（errno \(code)）。可使用下方「导出 .mobileconfig」手动安装。"
        case .bindFailed(let code):
            return "无法绑定 127.0.0.1 临时端口（errno \(code)）。可使用下方「导出 .mobileconfig」手动安装。"
        case .listenFailed(let code):
            return "无法监听本地回环端口（errno \(code)）。可使用下方「导出 .mobileconfig」手动安装。"
        case .invalidURL:
            return "无法构造本地描述文件下载地址。"
        }
    }
}

final class CSLocalProfileHTTPServer {
    static let shared = CSLocalProfileHTTPServer()

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var generation: UInt64 = 0
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private let queue = DispatchQueue(label: "com.talltze.roambuddy.apn-server", qos: .userInitiated)

    private init() {}

    /// 启动仅绑定 127.0.0.1 的临时回环 HTTP 服务，返回可供 Safari 直接打开的 .mobileconfig URL。
    /// 服务在 30 秒后自动释放，支持 Safari 的 HEAD 探测、并发连接与刷新重试。
    func serveProfile(_ profile: CSGeneratedAPNProfile) throws -> URL {
        stop()

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw CSProfileServerError.socketCreateFailed(errno)
        }

        var yes: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0 // 由系统分配空闲临时端口
        addr.sin_addr = in_addr(s_addr: UInt32(0x7f000001).bigEndian)

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw CSProfileServerError.bindFailed(err)
        }

        guard Darwin.listen(fd, 8) == 0 else {
            let err = errno
            Darwin.close(fd)
            throw CSProfileServerError.listenFailed(err)
        }

        var boundAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &addrLen)
            }
        }
        let port = UInt16(bigEndian: boundAddr.sin_port)
        let token = String(UUID().uuidString.prefix(8))
        let expectedPath = "/\(token)/\(profile.filename)"
        guard let url = URL(string: "http://127.0.0.1:\(port)\(expectedPath)") else {
            Darwin.close(fd)
            throw CSProfileServerError.invalidURL
        }

        let currentGen: UInt64
        lock.lock()
        generation &+= 1
        currentGen = generation
        listenFD = fd
        lock.unlock()

        beginBackgroundKeepAlive(expectedGeneration: currentGen)

        queue.async { [weak self] in
            self?.serveLoop(
                fd: fd,
                generation: currentGen,
                expectedPath: expectedPath,
                profile: profile,
                lifetimeSeconds: 30
            )
        }

        return url
    }

    func stop() {
        lock.lock()
        generation &+= 1
        let fd = listenFD
        listenFD = -1
        lock.unlock()

        if fd >= 0 {
            Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
        endBackgroundKeepAlive()
    }

    private func beginBackgroundKeepAlive(expectedGeneration: UInt64) {
        let startTask = {
            if self.backgroundTask != .invalid {
                UIApplication.shared.endBackgroundTask(self.backgroundTask)
                self.backgroundTask = .invalid
            }
            self.backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "RoamBuddyAPNProfileServer") { [weak self] in
                self?.stopIfGenerationMatches(expectedGeneration)
            }
        }
        if Thread.isMainThread {
            startTask()
        } else {
            DispatchQueue.main.sync(execute: startTask)
        }
    }

    private func endBackgroundKeepAlive() {
        let endTask = {
            if self.backgroundTask != .invalid {
                UIApplication.shared.endBackgroundTask(self.backgroundTask)
                self.backgroundTask = .invalid
            }
        }
        if Thread.isMainThread {
            endTask()
        } else {
            DispatchQueue.main.async(execute: endTask)
        }
    }

    private func stopIfGenerationMatches(_ expectedGeneration: UInt64) {
        lock.lock()
        let matches = (generation == expectedGeneration)
        let fd = matches ? listenFD : -1
        if matches { listenFD = -1 }
        lock.unlock()

        if matches {
            if fd >= 0 {
                Darwin.shutdown(fd, SHUT_RDWR)
                Darwin.close(fd)
            }
            endBackgroundKeepAlive()
        }
    }

    private func isActive(generation expected: UInt64) -> Bool {
        lock.lock()
        let ok = (generation == expected && listenFD >= 0)
        lock.unlock()
        return ok
    }

    private func serveLoop(
        fd: Int32,
        generation expectedGen: UInt64,
        expectedPath: String,
        profile: CSGeneratedAPNProfile,
        lifetimeSeconds: TimeInterval
    ) {
        let deadline = Date().addingTimeInterval(lifetimeSeconds)
        var servedCount = 0

        while Date() < deadline && isActive(generation: expectedGen) && servedCount < 16 {
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = Darwin.poll(&pfd, 1, 250)
            if ready <= 0 { continue }
            if (pfd.revents & Int16(POLLIN)) == 0 { break }

            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.accept(fd, sockPtr, &clientLen)
                }
            }
            if clientFD < 0 { continue }

            servedCount += 1
            handleClient(clientFD: clientFD, expectedPath: expectedPath, profile: profile)
        }

        stopIfGenerationMatches(expectedGen)
    }

    private func handleClient(clientFD: Int32, expectedPath: String, profile: CSGeneratedAPNProfile) {
        defer { Darwin.close(clientFD) }

        var yes: Int32 = 1
        _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var buffer = [UInt8](repeating: 0, count: 4096)
        let bytesRead = Darwin.recv(clientFD, &buffer, buffer.count, 0)
        guard bytesRead > 0 else { return }

        let requestText = String(decoding: buffer[0..<bytesRead], as: UTF8.self)
        let firstLine = requestText.split(separator: "\r\n", maxSplits: 1).first
            ?? requestText.split(separator: "\n", maxSplits: 1).first
            ?? ""
        let parts = firstLine.split(separator: " ")
        let method = parts.first.map(String.init) ?? "GET"
        let rawPath = parts.count >= 2 ? String(parts[1]) : "/"
        let cleanPath = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawPath

        let isProfileRequest = (cleanPath == expectedPath) || cleanPath.hasSuffix(".mobileconfig")
        if isProfileRequest && (method == "GET" || method == "HEAD") {
            let header =
                "HTTP/1.1 200 OK\r\n" +
                "Content-Type: application/x-apple-aspen-config; charset=utf-8\r\n" +
                "Content-Disposition: attachment; filename=\"\(profile.filename)\"\r\n" +
                "Content-Length: \(profile.data.count)\r\n" +
                "Cache-Control: no-store, no-cache\r\n" +
                "Connection: close\r\n\r\n"
            sendAll(clientFD, Data(header.utf8))
            if method == "GET" {
                sendAll(clientFD, profile.data)
            }
        } else {
            let notFound =
                "HTTP/1.1 404 Not Found\r\n" +
                "Content-Length: 0\r\n" +
                "Connection: close\r\n\r\n"
            sendAll(clientFD, Data(notFound.utf8))
        }
    }

    private func sendAll(_ fd: Int32, _ data: Data) {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let n = Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}
