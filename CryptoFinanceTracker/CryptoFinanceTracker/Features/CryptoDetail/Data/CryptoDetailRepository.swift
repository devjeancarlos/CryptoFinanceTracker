//
//  CryptoDetailRepository.swift
//  CryptoFinanceTracker
//
//  Created by Jean Carlos Ramos Cruz on 1/12/26.
//

import Foundation
///Concrete implementation of the historical repository
public struct CryptoDetailRepository: CryptoDetailRepositoryProtocol {
    private let httpClient: any HTTPClientProtocol
    
    public init(httpClient: any HTTPClientProtocol) {
        self.httpClient = httpClient
    }
    
    public func fetchMarketChart(coinID: String, currency: String, days: ChartTimeRange) async throws -> [PricePoint] {
        let endpoint = CoinGeckoDetailEndpoint.fetchMarketChart(coinID: coinID, currency: currency, days: days.rawValue)
        
        let dto = try await httpClient.request(endpoint: endpoint, responseModel: MarketChartDTO.self)
        
        return dto.toDomain()
    }
}
