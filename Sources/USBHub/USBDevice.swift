import Foundation

public struct USBDevice: Sendable, Identifiable, Hashable {
    public let id: UInt32
    public let serialNumber: String
    public let productID: UInt32
    public let connectionType: String

    public var properties: [String: Any] {
        [
            "DeviceID": id,
            "SerialNumber": serialNumber,
            "ProductID": productID,
            "ConnectionType": connectionType
        ]
    }

    init?(from dictionary: [String: Any]) {
        guard let deviceID = dictionary["DeviceID"] as? UInt32 ?? (dictionary["DeviceID"] as? Int).map({ UInt32($0) }),
              let properties = dictionary["Properties"] as? [String: Any],
              let serialNumber = properties["SerialNumber"] as? String else {
            return nil
        }

        self.id = deviceID
        self.serialNumber = serialNumber
        self.productID = (properties["ProductID"] as? UInt32) ?? (properties["ProductID"] as? Int).map { UInt32($0) } ?? 0
        self.connectionType = (properties["ConnectionType"] as? String) ?? "USB"
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public static func == (lhs: USBDevice, rhs: USBDevice) -> Bool {
        lhs.id == rhs.id
    }
}
