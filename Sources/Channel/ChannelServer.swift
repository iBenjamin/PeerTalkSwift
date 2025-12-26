import Foundation

public protocol ChannelServerDelegate: AnyObject, Sendable {
    func server(_ server: ChannelServer, didAcceptChannel channel: Channel)
}

public enum ChannelServerError: Error, Equatable {
    case socketCreationFailed
    case bindFailed(Int32)
    case listenFailed(Int32)
}

public final class ChannelServer: @unchecked Sendable {
    public weak var delegate: ChannelServerDelegate?
    public private(set) var isListening: Bool = false
    public private(set) var port: UInt16 = 0

    private var serverFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private let queue: DispatchQueue

    public init(queue: DispatchQueue = .global()) {
        self.queue = queue
    }

    deinit {
        stop()
    }

    public func listen(onPort port: UInt16, address: String = "127.0.0.1") throws {
        guard !isListening else { return }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw ChannelServerError.socketCreationFailed
        }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        inet_pton(AF_INET, address, &addr.sin_addr)

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                Darwin.bind(fd, sockaddrPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if bindResult < 0 {
            Darwin.close(fd)
            throw ChannelServerError.bindFailed(errno)
        }

        if Darwin.listen(fd, 10) < 0 {
            Darwin.close(fd)
            throw ChannelServerError.listenFailed(errno)
        }

        // Get actual port if 0 was passed
        var actualAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &actualAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                getsockname(fd, sockaddrPtr, &addrLen)
            }
        }

        self.serverFD = fd
        self.port = UInt16(bigEndian: actualAddr.sin_port)
        self.isListening = true

        // Set non-blocking
        let flags = fcntl(fd, F_GETFL)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        // Create dispatch source for accepting connections
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptConnection()
        }
        source.setCancelHandler { [weak self] in
            guard let self = self else { return }
            if self.serverFD >= 0 {
                Darwin.close(self.serverFD)
                self.serverFD = -1
            }
            self.isListening = false
        }
        source.resume()
        self.acceptSource = source
    }

    public func stop() {
        acceptSource?.cancel()
        acceptSource = nil
    }

    private func acceptConnection() {
        var clientAddr = sockaddr_in()
        var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)

        let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                Darwin.accept(serverFD, sockaddrPtr, &addrLen)
            }
        }

        guard clientFD >= 0 else { return }

        let channel = Channel(queue: queue)
        channel.attach(toFileDescriptor: clientFD)
        delegate?.server(self, didAcceptChannel: channel)
    }
}
