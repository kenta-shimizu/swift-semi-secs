//
//  SECS1CommunicatorOnTcpIpClientTests.swift
//  swift-semi-secs
//
//  Created by kenta-shimizu on 2026/11/23.
//

import Testing
import SemiSecs

struct SECS1CommunicatorOnTcpIpClientTests {
    
    private let port: UInt16 = 23001
    private let deviceId: UInt16 = 10
    
    private func createClient() -> SECS1CommunicatorOnTcpIpClient {
        let client = SECS1CommunicatorOnTcpIpClient()
        client.config.deviceId = self.deviceId
        client.config.isEquipment = false
        client.config.isMaster = false
        client.config.ipAddress = "127.0.0.1"
        client.config.port = self.port
        client.config.reconnectDuration = .seconds(5.0)
        
        return client
    }
    
    private func createServer() -> SECS1CommunicatorOnTcpIpServer {
        let server = SECS1CommunicatorOnTcpIpServer()
        server.config.deviceId = self.deviceId
        server.config.isEquipment = false
        server.config.isMaster = false
        server.config.port = self.port
        server.config.rebindDuration = .seconds(5.0)
        
        server.didReceivePrimaryDataSECSMessage = { message in
            Task {
                if message.wbit {
                    let stream = message.stream
                    let function = message.function &+ 1
                    do {
                        try await server.reply(primaryMessage: message, stream: stream, function: function, wbit: false, secs2Body: SECS2Body(list: []))
                    }
                    catch {
                        print(error)
                    }
                }
            }
        }
        
        return server
    }
    
    @Test func testSuccess() async throws {
        
        let server = self.createServer()
        let client = self.createClient()
        
        defer {
            client.shutdown()
            server.shutdown()
        }
        
        try server.start()
        try await Task.sleep(for: .seconds(0.5))
        try client.start()
        
        try await client.untilCommunicating()
        
        do {
            // single block
            let stream: UInt8 = 1
            let function: UInt8 = 1
            
            guard let response = try await client.send(stream: stream, function: function, wbit: true) else {
                Issue.record("error")
                return
            }
            
            #expect(response.stream == stream)
            #expect(response.function == function + 1)
            #expect(response.wbit == false)
            #expect(response.secs2Body?.type == .list)
        }
        do {
            // multi block
            let secs2Body = SECS2Body(list:[
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]),
                SECS2Body(uint8: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9])
            ])
            
            let stream: UInt8 = 2
            let function: UInt8 = 37
            
            guard let response = try await client.send(stream: stream, function: function, wbit: true, secs2Body: secs2Body) else {
                Issue.record("error")
                return
            }
            
            #expect(response.stream == stream)
            #expect(response.function == function + 1)
            #expect(response.wbit == false)
            #expect(response.secs2Body?.type == .list)
        }
        
        try await Task.sleep(for: .seconds(1.0))
        
    }

}
