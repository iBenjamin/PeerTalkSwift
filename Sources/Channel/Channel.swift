import Foundation

public protocol ChannelDelegate: AnyObject, Sendable {
    func channel(_ channel: Channel, didReceiveFrame frame: Frame)
    func channel(_ channel: Channel, didEndWithError error: Error?)
}

public enum ChannelError: Error, Equatable {
    case notConnected
    case alreadyConnected
    case connectionFailed
}

public final class Channel: @unchecked Sendable {
    public weak var delegate: ChannelDelegate?
    public private(set) var isConnected: Bool = false
    public var userInfo: Any?

    private var frameProtocol: FrameProtocol?
    private let queue: DispatchQueue
    private var readTask: Task<Void, Never>?

    public init(queue: DispatchQueue = .global()) {
        self.queue = queue
    }

    deinit {
        close()
    }

    public func connect(toDevice device: USBDevice, port: UInt16) async throws {
        try await connect(toDeviceID: device.id, port: port)
    }

    public func connect(toDeviceID deviceID: UInt32, port: UInt16) async throws {
        guard !isConnected else {
            throw ChannelError.alreadyConnected
        }

        let fd = try await USBHub.shared.connect(toDeviceID: deviceID, port: port)
        let proto = FrameProtocol(fileDescriptor: fd, queue: queue)
        self.frameProtocol = proto
        self.isConnected = true

        startReading()
    }

    public func attach(toFileDescriptor fd: Int32) {
        let proto = FrameProtocol(fileDescriptor: fd, queue: queue)
        self.frameProtocol = proto
        self.isConnected = true
        startReading()
    }

    public func send(type: UInt32, tag: UInt32 = Frame.noTag, payload: Data? = nil) async throws {
        guard let proto = frameProtocol, isConnected else {
            throw ChannelError.notConnected
        }

        let frame = Frame(type: type, tag: tag, payload: payload)
        try await proto.send(frame: frame)
    }

    public func sendWithNewTag(type: UInt32, payload: Data? = nil) async throws -> UInt32 {
        guard let proto = frameProtocol, isConnected else {
            throw ChannelError.notConnected
        }

        let tag = proto.newTag()
        let frame = Frame(type: type, tag: tag, payload: payload)
        try await proto.send(frame: frame)
        return tag
    }

    public func close() {
        readTask?.cancel()
        readTask = nil
        frameProtocol?.close()
        frameProtocol = nil
        isConnected = false
    }

    public func cancel() {
        guard let proto = frameProtocol, isConnected else { return }

        Task {
            // Send end-of-stream frame before closing
            let eosFrame = Frame(type: Frame.endOfStreamType, tag: Frame.noTag)
            try? await proto.send(frame: eosFrame)
            close()
        }
    }

    private func startReading() {
        guard let proto = frameProtocol else { return }

        readTask = Task { [weak self] in
            do {
                for try await frame in proto.receiveFrames() {
                    guard let self = self else { break }
                    self.delegate?.channel(self, didReceiveFrame: frame)
                }
                self?.handleEnd(error: nil)
            } catch {
                self?.handleEnd(error: error)
            }
        }
    }

    private func handleEnd(error: Error?) {
        isConnected = false
        delegate?.channel(self, didEndWithError: error)
    }
}
