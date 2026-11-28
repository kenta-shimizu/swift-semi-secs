//
//  StartAndShutdown.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/10/10.
//

import Foundation
import Synchronization

public enum StartAndShutdownError: Error, CustomStringConvertible, CustomDebugStringConvertible {
    
    case alreadyStarted
    case alreadyShutdown
    
    public var description: String {
        let type = String(describing: type(of: self))
        
        switch self {
        case .alreadyStarted:
            return "\(type).alreadyStarted"
            
        case .alreadyShutdown:
            return "\(type).alreadyShutdown"
        }
    }
    
    public var debugDescription: String {
        return self.description;
    }
}

/// StartAndShutdonw marking.
///
/// - Note: Although declared as a `struct`, this type has **reference semantics**.
internal struct StartAndShutdown: Sendable {
    
    private enum StartAndShutdownState {
        case standby
        case running
        case shutdown
    }
    
    private final class Inner: Sendable {
        
        fileprivate let stateNotifier: Mutex<StateUpdateNotifier<StartAndShutdownState>>
        
        fileprivate init() {
            self.stateNotifier = Mutex<StateUpdateNotifier<StartAndShutdownState>>(StateUpdateNotifier<StartAndShutdownState>(state: .standby))
        }
    }
    
    private let inner = Inner()
    
    internal init() {
        // Nothing
    }
    
    /// Mark running, throws if already started or shutdown.
    ///
    /// - Throws:
    ///   - `StartAndShutdownError.alreadyShutdowned`: if already shutdown.
    ///   - `StartAndShutdownError.alreadyStarted`:  if already started.
    internal func start() throws {
        try self.inner.stateNotifier.withLock {
            switch $0.lastState {
            case .standby:
                $0.update(.running)
            case .running:
                throw StartAndShutdownError.alreadyStarted
            case .shutdown:
                throw StartAndShutdownError.alreadyShutdown
            }
        }
    }
    
    /// Mark shutdown, returns true if already shutdown, otherwise false.
    ///
    /// - Returns: true if already shutdown, otherwise false.
    @discardableResult
    internal func shutdown() -> Bool {
        self.inner.stateNotifier.withLock {
            switch $0.lastState {
            case .standby, .running:
                $0.update(.shutdown)
                $0.shutdown()
                return false
            case .shutdown:
                return true
            }
        }
    }
    
    /// isRunning
    internal var isRunning: Bool {
        self.inner.stateNotifier.withLock {
            return $0.lastState == .running
        }
    }
    
    /// Await until shutdown.
    ///
    /// - Throws:
    ///   - `CancellationError`: if already shutdown.
    internal func untilShutdown() async throws {
        let notifier = self.inner.stateNotifier.withLock { $0 }
        try await notifier.until(.shutdown)
    }
    
}
