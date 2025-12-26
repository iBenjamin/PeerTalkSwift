import Foundation

enum USBMuxProtocolType: UInt32 {
    case binary = 0
    case plist = 1
}

enum USBMuxMessageType: UInt32 {
    case result = 1
    case connect = 2
    case listen = 3
    case deviceAdd = 4
    case deviceRemove = 5
    // 8 is listed in some docs but we only care about plist protocol
}

struct USBMuxPacketHeader {
    static let size = 16

    let length: UInt32
    let protocolType: UInt32
    let messageType: UInt32
    let tag: UInt32

    init(length: UInt32, protocolType: USBMuxProtocolType, messageType: USBMuxMessageType, tag: UInt32) {
        self.length = length
        self.protocolType = protocolType.rawValue
        self.messageType = messageType.rawValue
        self.tag = tag
    }

    init?(data: Data) {
        guard data.count >= Self.size else { return nil }
        self.length = data.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self).littleEndian }
        self.protocolType = data.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self).littleEndian }
        self.messageType = data.withUnsafeBytes { $0.load(fromByteOffset: 8, as: UInt32.self).littleEndian }
        self.tag = data.withUnsafeBytes { $0.load(fromByteOffset: 12, as: UInt32.self).littleEndian }
    }

    func encode() -> Data {
        var data = Data(capacity: Self.size)
        withUnsafeBytes(of: length.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: protocolType.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: messageType.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: tag.littleEndian) { data.append(contentsOf: $0) }
        return data
    }
}

struct USBMuxPacket {
    let header: USBMuxPacketHeader
    let payload: [String: Any]

    init(messageType: USBMuxMessageType, tag: UInt32, payload: [String: Any]) {
        let payloadData = try! PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
        let totalLength = UInt32(USBMuxPacketHeader.size + payloadData.count)
        self.header = USBMuxPacketHeader(length: totalLength, protocolType: .plist, messageType: messageType, tag: tag)
        self.payload = payload
    }

    init(header: USBMuxPacketHeader, payload: [String: Any]) {
        self.header = header
        self.payload = payload
    }

    func encode() -> Data {
        var data = header.encode()
        let payloadData = try! PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
        data.append(payloadData)
        return data
    }

    static func decode(headerData: Data, payloadData: Data) -> USBMuxPacket? {
        guard let header = USBMuxPacketHeader(data: headerData) else { return nil }
        guard let plist = try? PropertyListSerialization.propertyList(from: payloadData, format: nil) as? [String: Any] else {
            return nil
        }
        return USBMuxPacket(header: header, payload: plist)
    }
}

// MARK: - Message Factories

extension USBMuxPacket {
    static func listen(tag: UInt32) -> USBMuxPacket {
        USBMuxPacket(
            messageType: .listen,
            tag: tag,
            payload: [
                "MessageType": "Listen",
                "ClientVersionString": "PeerTalkSwift",
                "ProgName": "PeerTalkSwift"
            ]
        )
    }

    static func connect(deviceID: UInt32, port: UInt16, tag: UInt32) -> USBMuxPacket {
        // Port must be in network byte order (big endian)
        let networkPort = port.bigEndian
        return USBMuxPacket(
            messageType: .connect,
            tag: tag,
            payload: [
                "MessageType": "Connect",
                "DeviceID": deviceID,
                "PortNumber": Int(networkPort),
                "ClientVersionString": "PeerTalkSwift",
                "ProgName": "PeerTalkSwift"
            ]
        )
    }
}
