//
//  Logger+Extension.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/07/15.
//

import Foundation
import os

extension Logger {
    
    private static let subsystem = "com.shimizukenta.swift-semi-secs"
    
    internal static let nwConnection = Logger(subsystem: subsystem, category: "NWConnection")
    
    internal static let communicator = Logger(subsystem: subsystem, category: "communicator")
    
    internal static let hsmsConnectionState = Logger(subsystem: subsystem, category: "HSMSConnectionState")
    internal static let receiveHSMSMessage = Logger(subsystem: subsystem, category: "receiveHSMSMessage")
    internal static let sendedHSMSMessage = Logger(subsystem: subsystem, category: "sendedHSMSMessage")
    
    internal static let secs1Communicating = Logger(subsystem: subsystem, category: "SECS1Communicating")
    internal static let receiveSECS1Message = Logger(subsystem: subsystem, category: "receiveSECS1Message")
    internal static let sendedSECS1Message = Logger(subsystem: subsystem, category: "sendedSECS2Message")
    internal static let secs1SendBytes = Logger(subsystem: subsystem, category: "secs1SendBytes")
    internal static let secs1ReceiveBytes = Logger(subsystem: subsystem, category: "secs1ReceiveBytes")
    
}
