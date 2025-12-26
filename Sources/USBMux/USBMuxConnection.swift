import Foundation

enum USBMuxError: Error {
    case socketCreationFailed
    case connectionFailed(Int32)
    case readFailed
    case writeFailed
    case invalidPacket
    case connectionRefused
    case badDevice
    case resultError(Int)
}

final class USBMuxConnection: @unchecked Sendable {
    private static let socketPath = "/var/run/usbmuxd"

    private let fileDescriptor: Int32
    private var dispatchIO: DispatchIO?
    private let queue: DispatchQueue
    private var detached = false

    private init(fileDescriptor: Int32, queue: DispatchQueue) {
        self.fileDescriptor = fileDescriptor
        self.queue = queue
        self.dispatchIO = DispatchIO(
            type: .stream,
            fileDescriptor: fileDescriptor,
            queue: queue,
            cleanupHandler: { _ in }
        )
        self.dispatchIO?.setLimit(lowWater: 1)
    }

    deinit {
        dispatchIO?.close()
        if !detached {
            Darwin.close(fileDescriptor)
        }
    }

    static func connect(queue: DispatchQueue = .global()) throws -> USBMuxConnection {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw USBMuxError.socketCreationFailed
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            socketPath.withCString { cstr in
                _ = strcpy(UnsafeMutableRawPointer(ptr).assumingMemoryBound(to: CChar.self), cstr)
            }
        }

        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                Darwin.connect(fd, sockaddrPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }

        if connectResult < 0 {
            Darwin.close(fd)
            throw USBMuxError.connectionFailed(errno)
        }

        return USBMuxConnection(fileDescriptor: fd, queue: queue)
    }

    func send(packet: USBMuxPacket) async throws {
        guard let io = dispatchIO else { throw USBMuxError.writeFailed }
        let data = packet.encode()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let dispatchData = data.withUnsafeBytes { DispatchData(bytes: $0) }
            io.write(offset: 0, data: dispatchData, queue: queue) { done, _, error in
                if done {
                    if error != 0 {
                        continuation.resume(throwing: USBMuxError.writeFailed)
                    } else {
                        continuation.resume()
                    }
                }
            }
        }
    }

    func receive() async throws -> USBMuxPacket {
        let headerData = try await read(exactly: USBMuxPacketHeader.size)
        guard let header = USBMuxPacketHeader(data: headerData) else {
            throw USBMuxError.invalidPacket
        }

        let payloadSize = Int(header.length) - USBMuxPacketHeader.size
        guard payloadSize > 0 else {
            throw USBMuxError.invalidPacket
        }

        let payloadData = try await read(exactly: payloadSize)
        guard let packet = USBMuxPacket.decode(headerData: headerData, payloadData: payloadData) else {
            throw USBMuxError.invalidPacket
        }

        return packet
    }

    private func read(exactly size: Int) async throws -> Data {
        guard let io = dispatchIO else { throw USBMuxError.readFailed }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            var accumulated = Data()
            accumulated.reserveCapacity(size)

            let remaining = size - accumulated.count
            io.read(offset: 0, length: remaining, queue: queue) { done, data, error in
                if let data = data, !data.isEmpty {
                    accumulated.append(contentsOf: data)
                }

                if error != 0 {
                    continuation.resume(throwing: USBMuxError.readFailed)
                    return
                }

                if accumulated.count >= size {
                    continuation.resume(returning: accumulated)
                } else if done {
                    continuation.resume(throwing: USBMuxError.readFailed)
                }
            }
        }
    }

    func rawFileDescriptor() -> Int32 {
        fileDescriptor
    }

    func detach() -> Int32 {
        detached = true
        dispatchIO?.close(flags: .stop)
        dispatchIO = nil
        return fileDescriptor
    }
}
