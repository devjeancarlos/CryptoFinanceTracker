//
//  HTTPClientTests.swift
//  CryptoFinanceTrackerTests
//
//  Created by Jean Carlos Ramos Cruz on 9/12/26.
//

import Foundation
import os
import Testing
@testable import CryptoFinanceTracker

@Suite("HTTPClient Resilience & Decoding Tests", .serialized)

struct HTTPClientTests {
    
    //MARK: Test Doubles
    private struct StubEdnpoint: Endpoint {
        var baseURL: String { "https://api.example.com/v1" }
        var path: String { "/test" }
        var method: HTTPMethod { .get }
        var queryItems: [URLQueryItem]? { nil }
        var headers: [String : String]? { nil }
    }
    
    private struct StubResponse: Decodable, Sendable, Equatable {
        let coinName: String
        let currentPrice: Double
    }
    
    private func makeSUT(maxRetries: Int = 2) -> HTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        
        return HTTPClient(session: session, maxRetries: maxRetries, baseRetryDelay: .milliseconds(10))
    }
    
    private func makeHTTPResponse(statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://api.example.com/v1/test")!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
    }
    
    //MARK: Tests
    @Test("Decodes valid snake_case JSON on first attempt")
    func decodesValidSnakeCaseResponse() async throws {
        let sut = makeSUT()
        let attemptCounter = OSAllocatedUnfairLock(initialState: 0)
        
        MockURLProtocol.setHandler { _ in
            attemptCounter.withLock { $0 += 1 }
            let json = #"{"coin_name": "Bitcoin", "current_price": 65000.5}"#.data(using: .utf8)!
            return (makeHTTPResponse(statusCode: 200), json)
        }
        
        let result = try await sut.request(endpoint: StubEdnpoint(), responseModel: StubResponse.self)
        
        #expect(result == StubResponse(coinName: "Bitcoin", currentPrice: 65000.5))
        #expect(attemptCounter.withLock { $0 } == 1)
    }
    
    @Test("Retries automatically on HTTP 429 and recovers when server responds 200")
    func retriesOnRateLimitAndSucceeds() async throws {
        let sut = makeSUT()
        let attemptCounter = OSAllocatedUnfairLock(initialState: 0)
        
        MockURLProtocol.setHandler { _ in
            let attempt = attemptCounter.withLock { count -> Int in
                count += 1
                return count
            }
            
            //The first 2 attempts fail with HTTP 429; the third succeeds
            if attempt <= 2 {
                return (makeHTTPResponse(statusCode: 429), Data())
            } else {
                let json = #"{"coin_name": "Ethereum", "current_price": 3200.0}"#.data(using: .utf8)!
                return (makeHTTPResponse(statusCode: 200), json)
            }
        }
        let result = try await sut.request(endpoint: StubEdnpoint(), responseModel: StubResponse.self)
        
        #expect(result == StubResponse(coinName: "Ethereum", currentPrice: 3200.0))
        #expect(attemptCounter.withLock { $0 } == 3)
    }
    
    @Test("Throws rateLimitExceeded after exhausting maxRetries")
    func throwsRateLimitExceededWhenRetriesExhausted() async {
        let sut = makeSUT()
        let attemptCounter = OSAllocatedUnfairLock(initialState: 0)
        
        MockURLProtocol.setHandler { _ in
            attemptCounter.withLock { $0 += 1 }
            return (makeHTTPResponse(statusCode: 429), Data())
        }
        
        await #expect(throws: NetworkError.rateLimitExceeded) {
            _ = try await sut.request(endpoint: StubEdnpoint(), responseModel: StubResponse.self)
        }
        
        // 1 initial attempt + 2 retries = 3 total executions
        #expect(attemptCounter.withLock{ $0 } == 3)
    }
    
    @Test("Does not retry on deterministic noInternetConnection error")
    func doesNotRetryOnNoInternetConnection() async throws {
        let sut = makeSUT()
        let attemptCounter = OSAllocatedUnfairLock(initialState: 0)
        
        MockURLProtocol.setHandler{ _ in
            attemptCounter.withLock { $0 += 1 }
            throw URLError(.notConnectedToInternet)
        }
        
        await #expect(throws: NetworkError.noInternetConnection) {
            _ = try await sut.request(endpoint: StubEdnpoint(), responseModel: StubResponse.self)
        }
        
        //It should fial inmediately on the first attempt without spending retries
        #expect(attemptCounter.withLock{ $0 } == 1)
    }
}
