//
//  SECS1MessageSendable.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/11/15.
//

/// Send SECS-I Message
public protocol SECS1MessageSendable: SECSMessageSendable {
    
    /// Send SECS-I Message and await response SECS-I Message.
    ///
    /// - Parameters:
    ///   - message: The SECS-I Message
    /// - Returns: Response SECS-I Message
    /// - Throws:
    ///   - `SECS1SendError`: If send failed.
    ///   - `SECS1WaitReplyError`: If receive response failed.
    @discardableResult
    func send(message: SECS1Message) async throws -> SECS1Message?
    
}
