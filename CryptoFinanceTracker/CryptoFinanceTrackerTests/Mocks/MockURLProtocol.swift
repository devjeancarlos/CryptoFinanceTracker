//
//  MockURLProtocol.swift
//  CryptoFinanceTrackerTests
//
//  Created by Jean Carlos Ramos Cruz on 9/12/26.
//

import Foundation
import os
///Intercepts URLSession requests for deterministic init tests without network access
///Protects its static state with OSAllocateduUnfairLock to comply with swift 6  Strict Concurrency
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias RequestHandler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    
    private static let handlerLock = OSAllocatedUnfairLock<RequestHandler?>(initialState: nil)
    
    static func setHandler(_ handler: RequestHandler?) {
        handlerLock.withLock {
            $0 = handler
        }
    }
    
    override class func canInit(with request: URLRequest) -> Bool {
        true
    }
    
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }
    
    override func startLoading() {
        guard let handler = Self.handlerLock.withLock({ $0 }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        
        do {
            let (response, data) = try handler(self.request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {
        
    }
}
