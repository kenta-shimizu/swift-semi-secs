//
//  SECS1CommunicatorOnTcpIpServer.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/11/27.
//

import Foundation
import os
import Synchronization
import Network

/// SECS-I Communicator on TCP/IP Server
///
/// - Note: This class is paired with ``SECS1CommunicatorOnTcpIpClient``.
public final class SECS1CommunicatorOnTcpIpServer: SECS1Communicator, Sendable {
    
    /// SECS-I Communicator on TCP/IP Server Config.
    ///
    /// - Note: Although declared as a `struct`, this type has **reference semantics**.
    public struct Config: SECS1CommunicatorConfig {
        
        private final class Inner: Sendable {
            fileprivate let deviceId = Atomic<UInt16>(10)
            fileprivate let isEquipment = Atomic<Bool>(false)
            fileprivate let isMaster = Atomic<Bool>(false)
            fileprivate let timeout = Mutex<SECSCommunicatorTimeoutConfig>(SECSCommunicatorTimeoutConfig())
            fileprivate let retry = Atomic<Int>(3)
            fileprivate let port = Atomic<UInt16>(23000)
            fileprivate let rebindDuration = Atomic<Duration>(.seconds(10.0))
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
        
        /// Bind Port Number
        public var port: UInt16 {
            get { self.inner.port.load(ordering: .acquiring) }
            set { self.inner.port.store(newValue, ordering: .releasing) }
        }
        
        /// Rebind duration
        public var rebindDuration: Duration {
            get {
                return self.inner.rebindDuration.load(ordering: .acquiring)
            }
            set {
                guard newValue > .zero else {
                    fatalError("rebindDuration set value >0.0")
                }
                self.inner.rebindDuration.store(newValue, ordering: .releasing)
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
    private let nwConnections = Mutex<[NWConnection]>([])
    
    // MARD: -
    
    public init() {
        self.facade.config = { [weak self] in
            return self?.config ?? Config()
        }
        self.facade.sender = { [weak self] in
            guard let self = self else { return }
            self.sendDataContinuation.yield($0)
        }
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
                    self.nwConnections.withLock { connections in
                        for connection in connections {
                            connection.send(content: data, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed({ error in
                                if let error = error {
                                    Logger.nwConnection.error("\(error)")
                                }
                            }))
                        }
                    }
                }
            }
        }
        
        // Main task
        Task { [weak self] in
            guard let self = self else { return }

            let task = Task {
                while !Task.isCancelled {
                    Logger.communicator.notice("SECS1CommunicatorOnTcpIpServer bindPerform start)")
                    try await self.bindPerform(queue: queue)
                    
                    try Task.checkCancellation()
                    
                    Logger.communicator.notice("SECS1CommunicatorOnTcpIpServer sleep rebind: \(self.config.rebindDuration)")
                    try await Task.sleep(for: self.config.rebindDuration)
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
    
    private func bindPerform(queue: DispatchQueue) async throws {
        guard let port = NWEndpoint.Port(rawValue: self.config.port) else {
            fatalError("NWEndpoint.Port: \(self.config.port)")
        }
        
        do {
            let listener = try NWListenerStreamWrapper(using: .tcp, on: port)
            
            defer {
                listener.cancel()
                self.nwConnections.withLock {
                    $0 = []
                    self.facade.yield(communicating: false)
                }
                
                Logger.nwConnection.debug("NWListener.connectionAndQueueStream finished.")
            }
            
            try listener.start(queue: queue)
            
            for await result in listener.connectionAndQueueStream() {
                switch result {
                case .success(let pair):
                    Task.detached {
                        await self.performAccept(connection: pair.connection, queue: pair.queue)
                    }
                case .failure(let error):
                    throw error
                }
            }
        }
        catch let error as CancellationError {
            throw error
        }
        catch {
            Logger.nwConnection.error("\(error)")
        }
    }
    
    private func performAccept(connection: NWConnection, queue: DispatchQueue) async {
        do {
            defer {
                self.nwConnections.withLock {
                    $0.removeAll { $0 === connection }
                    self.facade.yield(communicating: $0.isEmpty == false)
                }
            }
            
            // start NWConnection
            try await connection.connect(queue: queue)
            
            self.nwConnections.withLock {
                $0.append(connection)
                self.facade.yield(communicating: true)
            }
            
            for await result in  connection.dataStream() {
                switch result {
                case .success(let data):
                    self.facade.yield(receiveBytes: data)
                case .failure(let error):
                    Logger.nwConnection.error("\(error)")
                }
            }
            
            Logger.nwConnection.debug("NWConnection.dataStream finished")
        }
        catch _ as CancellationError {
            // ignore
        }
        catch {
            Logger.nwConnection.error("\(error)")
        }
    }
    
}
