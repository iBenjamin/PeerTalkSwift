import Foundation

public enum FrameProtocolError: Error, Equatable {
    case readFailed
    case writeFailed
    case invalidFrame
    case connectionClosed
}

public final class FrameProtocol: @unchecked Sendable {
    private let dispatchIO: DispatchIO
    private let queue: DispatchQueue
    private var tagCounter: UInt32 = 0
    private let lock = NSLock()

    public init(fileDescriptor: Int32, queue: DispatchQueue = .global()) {
        self.queue = queue
        self.dispatchIO = DispatchIO(
            type: .stream,
            fileDescriptor: fileDescriptor,
            queue: queue,
            cleanupHandler: { fd in
                Darwin.close(fd)
            }
        )
        self.dispatchIO.setLimit(lowWater: 1)
    }

    deinit {
        dispatchIO.close()
    }

    public func newTag() -> UInt32 {
        lock.lock()
        defer { lock.unlock() }
        tagCounter += 1
        return tagCounter
    }

    public func send(frame: Frame) async throws {
        let header = FrameHeader(
            type: frame.type,
            tag: frame.tag,
            payloadSize: UInt32(frame.payload?.count ?? 0)
        )

        var data = header.encode()
        if let payload = frame.payload {
            data.append(payload)
        }

        try await write(data: data)
    }

    public func receiveFrame() async throws -> Frame {
        let headerData = try await read(exactly: Frame.headerSize)
        guard let header = FrameHeader(data: headerData) else {
            throw FrameProtocolError.invalidFrame
        }

        if header.type == Frame.endOfStreamType {
            throw FrameProtocolError.connectionClosed
        }

        var payload: Data?
        if header.payloadSize > 0 {
            payload = try await read(exactly: Int(header.payloadSize))
        }

        return Frame(type: header.type, tag: header.tag, payload: payload)
    }

    public func receiveFrames() -> AsyncThrowingStream<Frame, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    while true {
                        let frame = try await self.receiveFrame()
                        continuation.yield(frame)
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private func write(data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let dispatchData = data.withUnsafeBytes { DispatchData(bytes: $0) }
            dispatchIO.write(offset: 0, data: dispatchData, queue: queue) { done, _, error in
                if done {
                    if error != 0 {
                        continuation.resume(throwing: FrameProtocolError.writeFailed)
                    } else {
                        continuation.resume()
                    }
                }
            }
        }
    }

    private func read(exactly size: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            var accumulated = Data()
            accumulated.reserveCapacity(size)

            func readChunk() {
                let remaining = size - accumulated.count
                self.dispatchIO.read(offset: 0, length: remaining, queue: self.queue) { done, data, error in
                    if let data = data, !data.isEmpty {
                        accumulated.append(contentsOf: data)
                    }

                    if error != 0 && error != POSIXErrorCode.ECANCELED.rawValue {
                        continuation.resume(throwing: FrameProtocolError.readFailed)
                        return
                    }

                    if accumulated.count >= size {
                        continuation.resume(returning: accumulated)
                    } else if done && accumulated.count < size {
                        continuation.resume(throwing: FrameProtocolError.connectionClosed)
                    }
                }
            }

            readChunk()
        }
    }

    public func close() {
        dispatchIO.close()
    }
}
