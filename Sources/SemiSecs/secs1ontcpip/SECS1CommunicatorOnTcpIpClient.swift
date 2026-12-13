//
//  SECS1OnTcpIpClient.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/11/16.
//

import Foundation
import os
import Synchronization
import Network

/// SECS-I Communicator on TCP/IP Client.
///
/// - Note: This class is paired with ``SECS1CommunicatorOnTcpIpServer``.
public final class SECS1CommunicatorOnTcpIpClient: SECS1Communicator, Sendable {
    
    /// SECS-I Communicator on TCP/IP Client Config.
    ///
    /// - Note: Although declared as a `struct`, this type has **reference semantics**.
    public struct Config: SECS1CommunicatorConfig {
        
        private final class Inner: Sendable {
            fileprivate let deviceId = Atomic<UInt16>(10)
            fileprivate let isEquipment = Atomic<Bool>(false)
            fileprivate let isMaster = Atomic<Bool>(false)
            fileprivate let timeout = Mutex<SECSCommunicatorTimeoutConfig>(SECSCommunicatorTimeoutConfig())
            fileprivate let retry = Atomic<Int>(3)
            fileprivate let ipAddress = Mutex<String>("")
            fileprivate let port = Atomic<UInt16>(23000)
            fileprivate let reconnectDuration = Atomic<Duration>(.seconds(10.0))
        }
        
        private let inner = Inner()
        
        public init() {
            // Nothing
        }
        
        public var deviceId: UInt16 {
            get {
                return self.inner.deviceId.load(ordering: .acquiring)
            }
            set {
                guard newValue <= 0x7FFF else {
                    fatalError("Device-ID is 0...0x7FFF")
                }
                self.inner.deviceId.store(newValue, ordering: .releasing)
            }
        }
        
        public var isEquipment: Bool {
            get { self.inner.isEquipment.load(ordering: .acquiring) }
            set { self.inner.isEquipment.store(newValue, ordering: .releasing) }
        }
        
        public var isMaster: Bool {
            get { self.inner.isMaster.load(ordering: .acquiring) }
            set { self.inner.isMaster.store(newValue, ordering: .releasing) }
        }
        
        public var timeout: SECSCommunicatorTimeoutConfig {
            get { self.inner.timeout.withLock { $0 } }
            set { self.inner.timeout.withLock { $0 = newValue } }
        }
        
        public var retry: Int {
            get {
                return self.inner.retry.load(ordering: .acquiring)
            }
            set {
                guard newValue >= 0 else {
                    fatalError("retry is >=0")
                }
                self.inner.retry.store(newValue, ordering: .releasing)
            }
        }
        
        /// Connect IP Address
        public var ipAddress: String {
            get { self.inner.ipAddress.withLock { $0 } }
            set { self.inner.ipAddress.withLock { $0 = newValue } }
        }
        
        /// Connect Port Number
        public var port: UInt16 {
            get { self.inner.port.load(ordering: .acquiring) }
            set { self.inner.port.store(newValue, ordering: .releasing) }
        }
        
        /// Reconnect duration
        public var reconnectDuration: Duration {
            get {
                return self.inner.reconnectDuration.load(ordering: .acquiring)
            }
            set {
                guard newValue > .zero else {
                    fatalError("reconnectDuration set value >0.0")
                }
                self.inner.reconnectDuration.store(newValue, ordering: .releasing)
            }
        }
    }
    
    // MARK: - config
    
    private let _config = Mutex<Config>(Config())
    
    public var config: Config {
        get { self._config.withLock { $0 } }
        set { self._config.withLock { $0 = newValue } }
    }
    
    // MARK: - property
    
    private let startAndShutdown = StartAndShutdown()
    private let facade = SECS1Facade()
    private let (sendDataStream, sendDataContinuation) = AsyncStream.makeStream(of: Data.self)
    
    private let _nwConnection = Mutex<NWConnection?>(nil)
    
    private var nwConnection: NWConnection? {
        get {
            self._nwConnection.withLock { $0 }
        }
        set {
            self._nwConnection.withLock {
                $0 = newValue
                self.facade.yield(communicating: newValue != nil)
            }
        }
    }
    
    // MARD: -
    
    public init() {
        self.facade.config = { [weak self] in
            return self?.config ?? Config()
        }
        self.facade.sender = { [weak self] in
            guard let self = self else { return }
            self.sendDataContinuation.yield($0)
        }
        self.nwConnection = nil
    }
   
    deinit {
        self.shutdown()
    }
    
    // MARK: - SECS1MessageSendable
    
    public func send(message: SECS1Message) async throws -> SECS1Message? {
        return try await self.facade.send(message: message)
    }
    
    public func send(smlMessage: SMLMessage) async throws -> (any SECSMessage)? {
        return try await self.facade.send(smlMessage: smlMessage)
    }
    
    public func reply(primaryMessage: any SECSMessage, smlMessage: SMLMessage) async throws {
        try await self.facade.reply(primaryMessage: primaryMessage, smlMessage: smlMessage)
    }
    
    public var gem: GEM {
        get {
            self.facade.gem
        }
    }
    
    /// Whole SECS-I Message send
    public var didSendWholeSECS1Message: ((SECS1Message) -> Void)? {
        get { self.facade.didSendWholeSECS1Message }
        set { self.facade.didSendWholeSECS1Message = newValue }
    }
    
    // MARK: - SECSMessageReceivable
    
    public var didReceivePrimaryDataSECSMessage: ((any SECSMessage) -> Void)? {
        get { self.facade.didReceivePrimaryDataSECSMessage }
        set { self.facade.didReceivePrimaryDataSECSMessage = newValue }
    }
    
    // MARK: - SECS1MessageReceivable
    
    public var didReceiveWholeSECS1Message: ((SECS1Message) -> Void)? {
        get { self.facade.didReceiveWholeSECS1Message }
        set { self.facade.didReceiveWholeSECS1Message = newValue }
    }
    
    // MARK: - SECSCommunicatingDetectable
    
    public var didUpdateCommunicationState: ((Bool) -> Void)? {
        get { self.facade.didUpdateCommunicationState }
        set { self.facade.didUpdateCommunicationState = newValue }
    }
    
    public func untilCommunicating() async throws {
        try await self.facade.untilCommunicating()
    }
    
    public func untilNotCommunicating() async throws {
        try await self.facade.untilNotCommunicating()
    }
    
    public func untilCommunicating(timeout: Duration) async throws -> Bool {
        return try await self.facade.untilCommunicating(timeout: timeout)
    }
    
    public func untilNotCommunicating(timeout: Duration) async throws -> Bool {
        return try await self.facade.untilNotCommunicating(timeout: timeout)
    }
    
    // MARK: -
    
    public func start() throws {
        try self.start(queue: DispatchQueue(label: "defaultDispatchQueueLabel"))
    }
    
    /// Mark start, throws if already started or shutdown.
    ///
    /// - Parameters:
    ///   - queue: the DispatchQueue
    /// - Throws:
    ///   - `StartAndShutdownError.alreadyShutdowned`: if already shutdown.
    ///   - `StartAndShutdownError.alreadyStarted`: if already started.
    public func start(queue: DispatchQueue) throws {
        try self.startAndShutdown.start()
        try self.facade.start()
        
        queue.async { [weak self] in
            guard let self = self else { return }
            Task {
                for await data in sendDataStream {
                    guard let nwConnection = self.nwConnection else {
                        continue
                    }
                    nwConnection.send(content: data, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed({ error in
                        if let error = error {
                            Logger.nwConnection.error("\(error)")
                        }
                    }))
                }
            }
        }

        // Main task
        Task { [weak self] in
            guard let self = self else { return }

            let task = Task {
                while !Task.isCancelled {
                    Logger.communicator.notice("SECS1CommunicatorOnTcpIpClient connectionPerform start")
                    try await self.connectPerform(queue: queue)
                    
                    try Task.checkCancellation()
                    
                    Logger.communicator.notice("SECS1CommunicatorOnTcpIpClient sleep reconnect: \(self.config.reconnectDuration)")
                    try await Task.sleep(for: self.config.reconnectDuration)
                }
            }
            
            // await until shutdown called.
            try? await self.startAndShutdown.untilShutdown()
            task.cancel()
        }
    }
    
    public func shutdown() {
        guard self.startAndShutdown.shutdown() == false else {
            return
        }
        self.facade.shutdown()
        self.sendDataContinuation.finish()
    }
    
    private func connectPerform(queue: DispatchQueue) async throws {
        
        let ipAddress = self.config.ipAddress
        let port = self.config.port
        let nwIpAddress = NWEndpoint.Host(ipAddress)
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            fatalError("NWEndpoint.Port: \(port)")
        }
        
        // NWConnection
        let connection = NWConnection(host: nwIpAddress, port: nwPort, using: .tcp)
        
        defer {
            self.nwConnection = nil
            if connection.state != .cancelled {
                connection.cancel()
            }
        }
        
        do {
            try await connection.connect(queue: queue)
            
            self.nwConnection = connection
            
            for await result in connection.dataStream() {
                switch result {
                case .success(let data):
                    self.facade.yield(receiveBytes: data)
                case .failure(let error):
                    Logger.nwConnection.error("\(error)")
                }
            }
            
            Logger.nwConnection.debug("NWConnection.dataStream finished.")
        }
        catch let error as CancellationError {
            throw error
        }
        catch {
            Logger.nwConnection.error("\(error)")
        }
    }
}
