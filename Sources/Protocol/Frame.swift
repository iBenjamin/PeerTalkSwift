import Foundation

public struct Frame: Sendable {
    public static let noTag: UInt32 = 0
    public static let endOfStreamType: UInt32 = 0

    static let headerSize = 16
    private static let protocolVersion: UInt32 = 1

    public let type: UInt32
    public let tag: UInt32
    public let payload: Data?

    public init(type: UInt32, tag: UInt32, payload: Data? = nil) {
        self.type = type
        self.tag = tag
        self.payload = payload
    }
}

struct FrameHeader {
    let version: UInt32
    let type: UInt32
    let tag: UInt32
    let payloadSize: UInt32

    init(type: UInt32, tag: UInt32, payloadSize: UInt32) {
        self.version = 1
        self.type = type
        self.tag = tag
        self.payloadSize = payloadSize
    }

    init?(data: Data) {
        guard data.count >= Frame.headerSize else { return nil }

        self.version = data.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self).littleEndian }
        self.type = data.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self).littleEndian }
        self.tag = data.withUnsafeBytes { $0.load(fromByteOffset: 8, as: UInt32.self).littleEndian }
        self.payloadSize = data.withUnsafeBytes { $0.load(fromByteOffset: 12, as: UInt32.self).littleEndian }
    }

    func encode() -> Data {
        var data = Data(capacity: Frame.headerSize)
        withUnsafeBytes(of: version.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: type.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: tag.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: payloadSize.littleEndian) { data.append(contentsOf: $0) }
        return data
    }
}
