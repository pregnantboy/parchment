import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A Unix domain socket carrying newline-delimited JSON, used between the MCP helper and the app.
/// Blocking calls: run them off the main thread.
public final class BridgeSocket: @unchecked Sendable {
    public enum Failure: Error, Equatable {
        case pathTooLong
        case system(String, Int32)
        case closed
    }

    public let descriptor: Int32
    private var buffer = Data()

    public init(descriptor: Int32) {
        self.descriptor = descriptor
        #if canImport(Darwin)
        // A write to a closed connection returns an error instead of killing the process.
        var one: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
    }

    deinit {
        close(descriptor)
    }

    /// Connects to a listening socket at `path`.
    public static func connect(to path: String) throws -> BridgeSocket {
        let descriptor = socket(AF_UNIX, Int32(socketStream), 0)
        guard descriptor >= 0 else { throw Failure.system("socket", errno) }
        var address = try makeAddress(path)
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Foundation.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            close(descriptor)
            throw Failure.system("connect", code)
        }
        return BridgeSocket(descriptor: descriptor)
    }

    /// Creates a socket listening at `path`, replacing a stale socket file left there.
    public static func listen(at path: String) throws -> BridgeSocket {
        unlink(path)
        let descriptor = socket(AF_UNIX, Int32(socketStream), 0)
        guard descriptor >= 0 else { throw Failure.system("socket", errno) }
        var address = try makeAddress(path)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            close(descriptor)
            throw Failure.system("bind", code)
        }
        // Only this user may connect.
        chmod(path, 0o600)
        guard Foundation.listen(descriptor, 8) == 0 else {
            let code = errno
            close(descriptor)
            throw Failure.system("listen", code)
        }
        return BridgeSocket(descriptor: descriptor)
    }

    /// Waits for the next connection on a listening socket.
    public func accept() throws -> BridgeSocket {
        let client = Foundation.accept(descriptor, nil, nil)
        guard client >= 0 else { throw Failure.system("accept", errno) }
        return BridgeSocket(descriptor: client)
    }

    public func write(_ data: Data) throws {
        var offset = 0
        while offset < data.count {
            let written = data.withUnsafeBytes { bytes in
                send(descriptor, bytes.baseAddress!.advanced(by: offset), data.count - offset, Int32(sendFlags))
            }
            guard written > 0 else {
                if written < 0, errno == EINTR { continue }
                throw Failure.system("send", errno)
            }
            offset += written
        }
    }

    /// The next line, without its newline, or `nil` once the other side has closed.
    public func readLine() throws -> Data? {
        while true {
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                return Data(line)
            }
            var chunk = [UInt8](repeating: 0, count: 64 * 1024)
            let count = recv(descriptor, &chunk, chunk.count, 0)
            if count == 0 {
                return nil
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw Failure.system("recv", errno)
            }
            buffer.append(contentsOf: chunk[0..<count])
        }
    }

    public func shutdownBoth() {
        shutdown(descriptor, Int32(shutdownBothValue))
    }

    private static func makeAddress(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { throw Failure.pathTooLong }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in bytes.enumerated() {
                raw[index] = byte
            }
            raw[bytes.count] = 0
        }
        #if canImport(Darwin)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif
        return address
    }
}

#if canImport(Darwin)
private let socketStream = SOCK_STREAM
private let sendFlags = 0
private let shutdownBothValue = SHUT_RDWR
#else
private let socketStream = Int(SOCK_STREAM.rawValue)
private let sendFlags = Int(MSG_NOSIGNAL)
private let shutdownBothValue = Int(SHUT_RDWR)
#endif
