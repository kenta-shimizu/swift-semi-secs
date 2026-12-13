//
//  GEM.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/08/10.
//

import Foundation
import Synchronization

/// GEMSendError.
public enum GEMSendError: SECSSendError {
    
    case sendFailedByCommunicatorShutdowned
    
    public var description: String {
        let type = String(describing: type(of: self))
        
        switch self {
        case .sendFailedByCommunicatorShutdowned:
            return "\(type).sendFailedByCommunicatorShutdowned"
        }
    }
    
    public var debugDescription: String {
        return self.description;
    }
}

/// GEM
public final class GEM: Sendable {
    
    internal init() {
        // Nothing
    }
    
    private let _communicatorSupplier = Mutex<(@Sendable () -> (any SECSMessageSendable)?)?>(nil)
    
    internal var communicatorSupplier: (@Sendable () -> (any SECSMessageSendable)?)? {
        get { self._communicatorSupplier.withLock { $0 } }
        set { self._communicatorSupplier.withLock { $0 = newValue } }
    }
    
    internal var communicator: (any SECSMessageSendable)? {
        get { self.communicatorSupplier?() }
    }
    
    internal func communicatorOrThrowing() throws -> any SECSMessageSendable {
        guard let communicator = self.communicator else {
            throw GEMSendError.sendFailedByCommunicatorShutdowned
        }
        return communicator
    }

    private let _deviceId = Mutex<(@Sendable () -> UInt16)?>(nil)
    
    internal var deviceIdSupplier: (@Sendable () -> UInt16)? {
        get { self._deviceId.withLock { $0 } }
        set { self._deviceId.withLock { $0 = newValue } }
    }
    
    /// Device-ID
    public var deviceId: UInt16 {
        get { self.deviceIdSupplier!() }
    }
    
    private let _isEquipmentSupplier = Mutex<(@Sendable () -> Bool)?>(nil)
    
    internal var isEquipmentSupplier: (@Sendable () -> Bool)? {
        get { self._isEquipmentSupplier.withLock { $0 } }
        set { self._isEquipmentSupplier.withLock { $0 = newValue } }
    }
    
    /// true if communicator is equipment, otherwise false.
    public var isEquipment: Bool {
        get { self.isEquipmentSupplier!() }
    }
    
    /// GEMError
    public enum GEMError: Error {
        
        /// Not Data Message
        case notDataMessage(responseMesage: any SECSMessage)
        
        /// Unrecognized Device ID
        case unrecognizedDeviceID(responseMesage: any SECSMessage)
        
        /// Unmatch Stream Function
        case unmatchStreamFunction(responseMesage: any SECSMessage)
        
        /// Illegal Data
        case illegalData(responseMesage: any SECSMessage)
        
        /// Unknown
        case unknown
        
    }
    
    /// Check GEMError, throw if unmatch
    ///
    /// - Parameters:
    ///   - responseMessage: The response message
    ///   - stream: The expect stream number
    ///   - function: The expect function number
    /// - Throws:
    ///   - `GEMError`: if unexpected response.
    public func checkGEMError(responseMessage: SECSMessage, stream: UInt8, function: UInt8) throws {
        
        guard responseMessage.isDataMessage else {
            throw GEMError.notDataMessage(responseMesage: responseMessage)
        }
        
        // check Device-ID.
        let deviceIds = self.deviceId.toBytes()
        guard (responseMessage.header10Bytes[0] & 0x7F) == deviceIds[0] &&
                responseMessage.header10Bytes[1] == deviceIds[1] else {
            throw GEMError.unrecognizedDeviceID(responseMesage: responseMessage)
        }
        
        // check Stream Function.
        guard responseMessage.stream == stream,
              responseMessage.function == function else {
            throw GEMError.unmatchStreamFunction(responseMesage: responseMessage)
        }
        
    }
    
}
