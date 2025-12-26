import Foundation

public enum USBHubEvent: Sendable {
    case deviceAttached(USBDevice)
    case deviceDetached(UInt32)
}

public enum USBHubError: Error, Equatable {
    case notListening
    case connectionFailed
    case deviceNotFound
    case connectionRefused
}

public actor USBHub {
    public static let shared = USBHub()

    private var connection: USBMuxConnection?
    private var devices: [UInt32: USBDevice] = [:]
    private var tagCounter: UInt32 = 0
    private var isListening = false

    private init() {}

    public var connectedDevices: [USBDevice] {
        Array(devices.values)
    }

    public func startListening() -> AsyncThrowingStream<USBHubEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    try await self.listen(continuation: continuation)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private func listen(continuation: AsyncThrowingStream<USBHubEvent, Error>.Continuation) async throws {
        let conn = try USBMuxConnection.connect()
        self.connection = conn
        self.isListening = true

        let tag = nextTag()
        let listenPacket = USBMuxPacket.listen(tag: tag)
        try await conn.send(packet: listenPacket)

        // First response should be Result
        let result = try await conn.receive()
        if let number = result.payload["Number"] as? Int, number != 0 {
            throw USBMuxError.resultError(number)
        }

        // Now continuously read device events
        while isListening {
            let packet = try await conn.receive()

            guard let messageType = packet.payload["MessageType"] as? String else {
                continue
            }

            switch messageType {
            case "Attached":
                if let device = USBDevice(from: packet.payload) {
                    devices[device.id] = device
                    continuation.yield(.deviceAttached(device))
                }
            case "Detached":
                if let deviceID = packet.payload["DeviceID"] as? UInt32 ?? (packet.payload["DeviceID"] as? Int).map({ UInt32($0) }) {
                    devices.removeValue(forKey: deviceID)
                    continuation.yield(.deviceDetached(deviceID))
                }
            default:
                break
            }
        }

        continuation.finish()
    }

    public func stopListening() {
        isListening = false
        connection = nil
        devices.removeAll()
    }

    public func connect(to device: USBDevice, port: UInt16) async throws -> Int32 {
        try await connect(toDeviceID: device.id, port: port)
    }

    public func connect(toDeviceID deviceID: UInt32, port: UInt16) async throws -> Int32 {
        let conn = try USBMuxConnection.connect()

        let tag = nextTag()
        let connectPacket = USBMuxPacket.connect(deviceID: deviceID, port: port, tag: tag)
        try await conn.send(packet: connectPacket)

        let result = try await conn.receive()

        if let number = result.payload["Number"] as? Int {
            switch number {
            case 0:
                // Success - return the file descriptor for the caller to use
                return conn.detach()
            case 2:
                throw USBHubError.deviceNotFound
            case 3:
                throw USBHubError.connectionRefused
            default:
                throw USBMuxError.resultError(number)
            }
        }

        throw USBHubError.connectionFailed
    }

    private func nextTag() -> UInt32 {
        tagCounter += 1
        return tagCounter
    }
}
