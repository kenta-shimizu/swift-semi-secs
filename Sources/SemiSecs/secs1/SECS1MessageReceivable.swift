//
//  SECS1MessageReceivable.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/11/15.
//

/// Receivable SECS-I Message.
public protocol SECS1MessageReceivable: AnyObject {
    
    /// Whole SECS-I Message receive.
    var didReceiveWholeSECS1Message: ((SECS1Message) -> Void)? { get set }
    
}
