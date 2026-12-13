//
//  SECS1Facade.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/11/15.
//

import Foundation
import os
import Foundation
import Synchronization

/// SECS1Facade
public final class SECS1Facade: SECSCommunicator, SECS1MessageSendable, SECSMessageReceivable, SECS1MessageReceivable, SECSCommunicatingDetectable, Sendable {
    
    // MARK: - config
    
    private let _config = Mutex<(@Sendable () -> any SECS1CommunicatorConfig)?>(nil)
    
    /// SECS1CommunicatorConfig getter closure
    public var config: (@Sendable () -> any SECS1CommunicatorConfig)? {
        get { self._config.withLock { $0 } }
        set { self._config.withLock { $0 = newValue } }
    }
    
    // MARK: - SECSMessageReceivable
    
    private let _didReceivePrimaryDataSECSMessage = MutexConsumerWrapper<any SECSMessage>()
    
    public var didReceivePrimaryDataSECSMessage: ((any SECSMessage) -> Void)? {
        get { self._didReceivePrimaryDataSECSMessage.consumer }
        set { self._didReceivePrimaryDataSECSMessage.consumer = newValue }
    }
    
    // MARK: - SECS1MessageReceivable
    
    private let _didReceiveWholeSECS1Message = MutexConsumerWrapper<SECS1Message>()
    
    public var didReceiveWholeSECS1Message: ((SECS1Message) -> Void)? {
        get { self._didReceiveWholeSECS1Message.consumer }
        set { self._didReceiveWholeSECS1Message.consumer = newValue }
    }
    
    // MARK: - let
    
    private let startAndShutdown = StartAndShutdown()
    private let messageBuilder = SECS1MessageBuilder()
    private let transactor = SECS1MessageTransactor()
    private let circuit = SECS1Circuit()
    private let _gem = GEM()
    private let communicatingNotifier = StateUpdateNotifier<Bool>(state: false)
    private let communicatingConsumer = MutexConsumerWrapper<Bool>()
    
    // MARK: -
    
    public init() {
        
        // MessageBuilder
        self.messageBuilder.deviceId = { [weak self] in
            return self?.config?().deviceId ?? 0
        }
        self.messageBuilder.isEquipment = { [weak self] in
            return self?.config?().isEquipment ?? false
        }
        
        // transactor
        self.transactor.timeoutT3 = { [weak self] in
            return self?.config?().timeout.t3 ?? SECSCommunicatorTimeoutConfig().t3
        }
        
        // circuit
        self.circuit.timeoutT1 = { [weak self] in
            return self?.config?().timeout.t1 ?? SECSCommunicatorTimeoutConfig().t1
        }
        self.circuit.timeoutT2 = { [weak self] in
            return self?.config?().timeout.t2 ?? SECSCommunicatorTimeoutConfig().t2
        }
        self.circuit.timeoutT4 = { [weak self] in
            return self?.config?().timeout.t4 ?? SECSCommunicatorTimeoutConfig().t4
        }
        self.circuit.retry = { [weak self] in
            return self?.config?().retry ?? 0
        }
        self.circuit.isMaster = { [weak self] in
            return self?.config?().isMaster ?? false
        }
        
        // GEM
        self._gem.communicatorSupplier = { [weak self] in
            return self
        }
        self._gem.deviceIdSupplier = { [weak self] in
            return self?.config?().deviceId ?? 0
        }
        self._gem.isEquipmentSupplier = { [weak self] in
            return self?.config?().isEquipment ?? false
        }
    }
    
    deinit {
        self.shutdown()
    }
    
    public func start() throws {
        try self.startAndShutdown.start()
        
        Task { [weak self] in
            guard let self = self else { return }
            for await message in self.transactor.willSendMessageStream() {
                self.circuit.yield(message: message)
            }
        }
        Task { [weak self] in
            guard let self = self else { return }
            for await message in self.transactor.didReceiveMessageStream() {
                self._didReceivePrimaryDataSECSMessage.accept(message)
            }
        }
        
        Task { [weak self] in
            guard let self = self else { return }
            for await message in self.circuit.didReceiveMessageStream() {
                self.transactor.yield(receiveMessage: message)
                self._didReceiveWholeSECS1Message.accept(message)
                Logger.receiveSECS1Message.notice("\(String(describing: message))")
            }
        }
        Task { [weak self] in
            guard let self = self else { return }
            for await block in self.circuit.didReceiveMessageBlockStream() {
                self.transactor.reset(block: block)
            }
        }
        Task { [weak self] in
            guard let self = self else { return }
            for await pair in self.circuit.didSendMessageAndErrorStream() {
                self.transactor.yield(sendedMessage: pair.sendedMessage, error: pair.error)
                if pair.error == nil {
                    self._didSendWholeSECS1Message.accept(pair.sendedMessage)
                    Logger.sendedSECS1Message.notice("\(String(describing: pair.sendedMessage))")
                }
            }
        }
        
        Task { [weak self] in
            guard let self = self else { return }
            for await state in self.communicatingNotifier.stateUpdateStream() {
                self.communicatingConsumer.accept(state)
                Logger.secs1Communicating.notice("communicating: \(state)")
            }
        }
        
        try self.circuit.start()
    }
    
    public func shutdown() {
        guard self.startAndShutdown.shutdown() == false else {
            return
        }
        self.communicatingNotifier.shutdown()
        self.transactor.shutdown()
        self.circuit.shutdown()
    }
    
    // MARK: - SECS1MessageSendable
    
    public func send(message: SECS1Message) async throws -> SECS1Message? {
        do {
            guard self.communicatingNotifier.lastState else {
                throw SECS1SendError.sendFailedByNotConnected(message: message)
            }
            
            return try await self.transactor.sendAndAwaitResponse(message: message)
        }
        catch {
            Logger.communicator.error("\(error)")
            throw error
        }
    }
    
    public func send(smlMessage: SMLMessage) async throws -> (any SECSMessage)? {
        do {
            let message = self.messageBuilder.buildPrimaryData(smlMessage: smlMessage)
            return try await self.send(message: message)
        }
        catch {
            Logger.communicator.error("\(error)")
            throw error
        }
    }
    
    public func reply(primaryMessage: any SECSMessage, smlMessage: SMLMessage) async throws {
        do {
            let response = self.messageBuilder.buildResponseData(primaryMessage: primaryMessage, smlMessage: smlMessage)
            guard self.communicatingNotifier.lastState else {
                throw SECS1SendError.sendFailedByNotConnected(message: response)
            }
            try await self.transactor.send(message: response)
        }
        catch {
            Logger.communicator.error("\(error)")
            throw error
        }
    }
    
    public var gem: GEM {
        get {
            return self._gem
        }
    }
    
    private let _didSendWholeSECS1Message = MutexConsumerWrapper<SECS1Message>()
    
    /// Whole SECS-I Message send
    public var didSendWholeSECS1Message: ((SECS1Message) -> Void)? {
        get { self._didSendWholeSECS1Message.consumer }
        set { self._didSendWholeSECS1Message.consumer = newValue }
    }
    
    // MARK: - SECSCommunicatingDetectable
    
    public var didUpdateCommunicationState: ((Bool) -> Void)? {
        get { self.communicatingConsumer.consumer }
        set { self.communicatingConsumer.consumer = newValue }
    }
    
    public func untilCommunicating() async throws {
        try await self.communicatingNotifier.until(true)
    }
    
    public func untilNotCommunicating() async throws {
        try await self.communicatingNotifier.untilNot(true)
    }
    
    public func untilCommunicating(timeout: Duration) async throws -> Bool {
        return try await self.communicatingNotifier.until(true, timeout: timeout)
    }
    
    public func untilNotCommunicating(timeout: Duration) async throws -> Bool {
        return try await self.communicatingNotifier.untilNot(true, timeout: timeout)
    }
    
    // MARK: -
    
    /// Yield Data
    ///
    /// - Parameters:
    ///   - receiveBytes: the Data
    public func yield(receiveBytes: Data) {
        self.circuit.yield(receiveBytes: receiveBytes)
    }
    
    /// Data Sender
    public var sender: (@Sendable (Data) -> Void)? {
        get { self.circuit.sender }
        set { self.circuit.sender = newValue }
    }
    
    /// Yield communicating state.
    ///
    /// - Parameters:
    ///   - communicating: true if communicating, otherwise false.
    public func yield(communicating: Bool) {
        self.communicatingNotifier.update(communicating)
    }
    
}
