//
//  MarketChartDTO.swift
//  CryptoFinanceTracker
//
//  Created by Jean Carlos Ramos Cruz on 1/12/26.
//

import Foundation

///DTO to map CoinGecko's prices: [[timestap_ms, price]] array
nonisolated struct MarketChartDTO: Decodable, Sendable {
    let prices: [[Double]]
    
    func toDomain() -> [PricePoint] {
        prices.compactMap { entry in
            //Defensive validation: ensures that a timestap and price exist
            guard entry.count >= 2 else { return nil }
            let timestapInSeconds = entry[0] / 1000.0
            let price = entry[1]
            return PricePoint(date: Date(timeIntervalSince1970: timestapInSeconds), price: price)
        }
    }
}
