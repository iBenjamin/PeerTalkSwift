import Testing
import Foundation
@testable import PeerTalkSwift

// MARK: - Frame Tests

@Suite("Frame Tests")
struct FrameTests {
    @Test func headerEncoding() {
        let header = FrameHeader(type: 1, tag: 42, payloadSize: 100)
        let encoded = header.encode()

        #expect(encoded.count == 16)

        let decoded = FrameHeader(data: encoded)
        #expect(decoded != nil)
        #expect(decoded?.version == 1)
        #expect(decoded?.type == 1)
        #expect(decoded?.tag == 42)
        #expect(decoded?.payloadSize == 100)
    }

    @Test func headerDecodingWithInsufficientData() {
        let shortData = Data([0x01, 0x02, 0x03]) // Only 3 bytes
        let decoded = FrameHeader(data: shortData)
        #expect(decoded == nil)
    }

    @Test func headerDecodingWithEmptyData() {
        let decoded = FrameHeader(data: Data())
        #expect(decoded == nil)
    }

    @Test func headerEncodingLittleEndian() {
        let header = FrameHeader(type: 0x01020304, tag: 0x05060708, payloadSize: 0x090A0B0C)
        let encoded = header.encode()

        // Verify little-endian byte order
        #expect(encoded[4] == 0x04) // type LSB
        #expect(encoded[5] == 0x03)
        #expect(encoded[6] == 0x02)
        #expect(encoded[7] == 0x01) // type MSB
    }

    @Test func frameCreation() {
        let payload = "Hello, PeerTalk!".data(using: .utf8)!
        let frame = Frame(type: 100, tag: 1, payload: payload)

        #expect(frame.type == 100)
        #expect(frame.tag == 1)
        #expect(frame.payload == payload)
    }

    @Test func frameWithNilPayload() {
        let frame = Frame(type: 1, tag: 2, payload: nil)

        #expect(frame.type == 1)
        #expect(frame.tag == 2)
        #expect(frame.payload == nil)
    }

    @Test func frameWithEmptyPayload() {
        let frame = Frame(type: 1, tag: 2, payload: Data())

        #expect(frame.payload?.isEmpty == true)
    }

    @Test func frameConstants() {
        #expect(Frame.noTag == 0)
        #expect(Frame.endOfStreamType == 0)
        #expect(Frame.headerSize == 16)
    }
}

// MARK: - USBMux Packet Tests

@Suite("USBMux Packet Tests")
struct USBMuxPacketTests {
    @Test func listenPacketCreation() {
        let packet = USBMuxPacket.listen(tag: 1)

        #expect(packet.header.tag == 1)
        #expect(packet.header.protocolType == 1) // plist
        #expect(packet.header.messageType == 3) // listen
        #expect(packet.payload["MessageType"] as? String == "Listen")
        #expect(packet.payload["ProgName"] as? String == "PeerTalkSwift")
        #expect(packet.payload["ClientVersionString"] as? String == "PeerTalkSwift")
    }

    @Test func connectPacketCreation() {
        let packet = USBMuxPacket.connect(deviceID: 123, port: 2345, tag: 2)

        #expect(packet.header.tag == 2)
        #expect(packet.header.messageType == 2) // connect
        #expect(packet.payload["MessageType"] as? String == "Connect")
        #expect(packet.payload["DeviceID"] as? UInt32 == 123)
    }

    @Test func connectPacketPortByteOrder() {
        let port: UInt16 = 0x1234
        let packet = USBMuxPacket.connect(deviceID: 1, port: port, tag: 1)

        // Port should be stored in network byte order (big endian)
        let storedPort = packet.payload["PortNumber"] as? Int
        #expect(storedPort == Int(port.bigEndian))
    }

    @Test func packetHeaderEncoding() {
        let header = USBMuxPacketHeader(
            length: 100,
            protocolType: .plist,
            messageType: .listen,
            tag: 42
        )
        let encoded = header.encode()

        #expect(encoded.count == 16)

        let decoded = USBMuxPacketHeader(data: encoded)
        #expect(decoded != nil)
        #expect(decoded?.length == 100)
        #expect(decoded?.protocolType == 1)
        #expect(decoded?.messageType == 3)
        #expect(decoded?.tag == 42)
    }

    @Test func packetHeaderDecodingWithInsufficientData() {
        let shortData = Data(repeating: 0, count: 10)
        let decoded = USBMuxPacketHeader(data: shortData)
        #expect(decoded == nil)
    }

    @Test func packetEncodeDecode() {
        let original = USBMuxPacket.listen(tag: 99)
        let encoded = original.encode()

        // Split into header and payload
        let headerData = encoded.prefix(USBMuxPacketHeader.size)
        let payloadData = encoded.dropFirst(USBMuxPacketHeader.size)

        let decoded = USBMuxPacket.decode(headerData: Data(headerData), payloadData: Data(payloadData))
        #expect(decoded != nil)
        #expect(decoded?.header.tag == 99)
        #expect(decoded?.payload["MessageType"] as? String == "Listen")
    }

    @Test func packetDecodeWithInvalidPlist() {
        let headerData = Data(repeating: 0, count: 16)
        let invalidPayload = Data([0xFF, 0xFE, 0x00]) // Not valid plist

        let decoded = USBMuxPacket.decode(headerData: headerData, payloadData: invalidPayload)
        #expect(decoded == nil)
    }

    @Test func messageTypeRawValues() {
        #expect(USBMuxMessageType.result.rawValue == 1)
        #expect(USBMuxMessageType.connect.rawValue == 2)
        #expect(USBMuxMessageType.listen.rawValue == 3)
        #expect(USBMuxMessageType.deviceAdd.rawValue == 4)
        #expect(USBMuxMessageType.deviceRemove.rawValue == 5)
    }

    @Test func protocolTypeRawValues() {
        #expect(USBMuxProtocolType.binary.rawValue == 0)
        #expect(USBMuxProtocolType.plist.rawValue == 1)
    }
}

// MARK: - USB Device Tests

@Suite("USB Device Tests")
struct USBDeviceTests {
    @Test func deviceParsing() {
        let dict: [String: Any] = [
            "DeviceID": 123,
            "Properties": [
                "SerialNumber": "ABCD1234",
                "ProductID": 12345,
                "ConnectionType": "USB"
            ]
        ]

        let device = USBDevice(from: dict)
        #expect(device != nil)
        #expect(device?.id == 123)
        #expect(device?.serialNumber == "ABCD1234")
        #expect(device?.productID == 12345)
        #expect(device?.connectionType == "USB")
    }

    @Test func deviceParsingWithIntDeviceID() {
        let dict: [String: Any] = [
            "DeviceID": Int(456),
            "Properties": [
                "SerialNumber": "XYZ789",
                "ProductID": Int(54321),
                "ConnectionType": "USB"
            ]
        ]

        let device = USBDevice(from: dict)
        #expect(device != nil)
        #expect(device?.id == 456)
        #expect(device?.productID == 54321)
    }

    @Test func deviceParsingWithDefaultConnectionType() {
        let dict: [String: Any] = [
            "DeviceID": 1,
            "Properties": [
                "SerialNumber": "TEST123"
                // No ConnectionType
            ]
        ]

        let device = USBDevice(from: dict)
        #expect(device != nil)
        #expect(device?.connectionType == "USB") // Default value
    }

    @Test func deviceParsingWithDefaultProductID() {
        let dict: [String: Any] = [
            "DeviceID": 1,
            "Properties": [
                "SerialNumber": "TEST123"
                // No ProductID
            ]
        ]

        let device = USBDevice(from: dict)
        #expect(device != nil)
        #expect(device?.productID == 0) // Default value
    }

    @Test func deviceParsingMissingDeviceID() {
        let dict: [String: Any] = [
            "Properties": [
                "SerialNumber": "TEST123"
            ]
        ]

        let device = USBDevice(from: dict)
        #expect(device == nil)
    }

    @Test func deviceParsingMissingProperties() {
        let dict: [String: Any] = [
            "DeviceID": 123
        ]

        let device = USBDevice(from: dict)
        #expect(device == nil)
    }

    @Test func deviceParsingMissingSerialNumber() {
        let dict: [String: Any] = [
            "DeviceID": 123,
            "Properties": [
                "ProductID": 12345
                // No SerialNumber
            ]
        ]

        let device = USBDevice(from: dict)
        #expect(device == nil)
    }

    @Test func invalidDevice() {
        let dict: [String: Any] = ["invalid": "data"]
        let device = USBDevice(from: dict)
        #expect(device == nil)
    }

    @Test func deviceEquality() {
        let dict1: [String: Any] = [
            "DeviceID": 100,
            "Properties": ["SerialNumber": "AAA"]
        ]
        let dict2: [String: Any] = [
            "DeviceID": 100,
            "Properties": ["SerialNumber": "BBB"] // Different serial, same ID
        ]
        let dict3: [String: Any] = [
            "DeviceID": 200,
            "Properties": ["SerialNumber": "AAA"]
        ]

        let device1 = USBDevice(from: dict1)!
        let device2 = USBDevice(from: dict2)!
        let device3 = USBDevice(from: dict3)!

        // Equality is based on ID only
        #expect(device1 == device2)
        #expect(device1 != device3)
    }

    @Test func deviceHashable() {
        let dict1: [String: Any] = [
            "DeviceID": 100,
            "Properties": ["SerialNumber": "AAA"]
        ]
        let dict2: [String: Any] = [
            "DeviceID": 100,
            "Properties": ["SerialNumber": "BBB"]
        ]

        let device1 = USBDevice(from: dict1)!
        let device2 = USBDevice(from: dict2)!

        // Same ID should have same hash
        #expect(device1.hashValue == device2.hashValue)

        // Can be used in Set
        var set = Set<USBDevice>()
        set.insert(device1)
        set.insert(device2)
        #expect(set.count == 1)
    }

    @Test func deviceIdentifiable() {
        let dict: [String: Any] = [
            "DeviceID": 42,
            "Properties": ["SerialNumber": "TEST"]
        ]

        let device = USBDevice(from: dict)!
        #expect(device.id == 42)
    }
}

// MARK: - Channel Tests

@Suite("Channel Tests")
struct ChannelTests {
    @Test func channelInitialState() {
        let channel = Channel()
        #expect(channel.isConnected == false)
        #expect(channel.delegate == nil)
        #expect(channel.userInfo == nil)
    }

    @Test func channelUserInfo() {
        let channel = Channel()
        channel.userInfo = "test data"
        #expect(channel.userInfo as? String == "test data")
    }

    @Test func sendWithoutConnection() async {
        let channel = Channel()

        do {
            try await channel.send(type: 1, payload: nil)
            #expect(Bool(false), "Should have thrown")
        } catch let error as ChannelError {
            #expect(error == .notConnected)
        } catch {
            #expect(Bool(false), "Wrong error type")
        }
    }

    @Test func sendWithNewTagWithoutConnection() async {
        let channel = Channel()

        do {
            _ = try await channel.sendWithNewTag(type: 1, payload: nil)
            #expect(Bool(false), "Should have thrown")
        } catch let error as ChannelError {
            #expect(error == .notConnected)
        } catch {
            #expect(Bool(false), "Wrong error type")
        }
    }

    @Test func closeWithoutConnection() {
        let channel = Channel()
        // Should not crash
        channel.close()
        #expect(channel.isConnected == false)
    }

    @Test func cancelWithoutConnection() {
        let channel = Channel()
        // Should not crash
        channel.cancel()
        #expect(channel.isConnected == false)
    }
}

// MARK: - Channel Server Tests

@Suite("Channel Server Tests")
struct ChannelServerTests {
    @Test func serverInitialState() {
        let server = ChannelServer()
        #expect(server.isListening == false)
        #expect(server.port == 0)
        #expect(server.delegate == nil)
    }

    @Test func stopWithoutListening() {
        let server = ChannelServer()
        // Should not crash
        server.stop()
        #expect(server.isListening == false)
    }
}

// MARK: - Error Tests

@Suite("Error Tests")
struct ErrorTests {
    @Test func channelErrorEquality() {
        #expect(ChannelError.notConnected == ChannelError.notConnected)
        #expect(ChannelError.alreadyConnected == ChannelError.alreadyConnected)
        #expect(ChannelError.connectionFailed == ChannelError.connectionFailed)
        #expect(ChannelError.notConnected != ChannelError.alreadyConnected)
    }

    @Test func channelServerErrorEquality() {
        #expect(ChannelServerError.socketCreationFailed == ChannelServerError.socketCreationFailed)
        #expect(ChannelServerError.bindFailed(1) == ChannelServerError.bindFailed(1))
        #expect(ChannelServerError.bindFailed(1) != ChannelServerError.bindFailed(2))
        #expect(ChannelServerError.listenFailed(1) == ChannelServerError.listenFailed(1))
    }

    @Test func usbHubErrorEquality() {
        #expect(USBHubError.notListening == USBHubError.notListening)
        #expect(USBHubError.connectionFailed == USBHubError.connectionFailed)
        #expect(USBHubError.deviceNotFound == USBHubError.deviceNotFound)
        #expect(USBHubError.connectionRefused == USBHubError.connectionRefused)
    }

    @Test func frameProtocolErrorEquality() {
        #expect(FrameProtocolError.readFailed == FrameProtocolError.readFailed)
        #expect(FrameProtocolError.writeFailed == FrameProtocolError.writeFailed)
        #expect(FrameProtocolError.invalidFrame == FrameProtocolError.invalidFrame)
        #expect(FrameProtocolError.connectionClosed == FrameProtocolError.connectionClosed)
    }
}

// MARK: - USBHub Event Tests

@Suite("USBHub Event Tests")
struct USBHubEventTests {
    @Test func deviceAttachedEvent() {
        let dict: [String: Any] = [
            "DeviceID": 1,
            "Properties": ["SerialNumber": "TEST"]
        ]
        let device = USBDevice(from: dict)!
        let event = USBHubEvent.deviceAttached(device)

        if case .deviceAttached(let d) = event {
            #expect(d.id == 1)
        } else {
            #expect(Bool(false), "Wrong event type")
        }
    }

    @Test func deviceDetachedEvent() {
        let event = USBHubEvent.deviceDetached(42)

        if case .deviceDetached(let id) = event {
            #expect(id == 42)
        } else {
            #expect(Bool(false), "Wrong event type")
        }
    }
}
