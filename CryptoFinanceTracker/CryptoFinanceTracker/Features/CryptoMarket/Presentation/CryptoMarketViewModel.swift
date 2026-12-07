//
//  CryptoMarketViewModel.swift
//  CryptoFinanceTracker
//
//  Created by Jean Carlos Ramos Cruz on 18/11/26.
//

import Foundation
import Combine

@MainActor
public final class CryptoMarketViewModel: ObservableObject {
    //UI based 100% on the state of the generic machine
    @Published private(set) var state: ViewState<[Coin]> = .idle
    @Published var showOnlyFavorites: Bool = false
    
    private let fetchUseCase: any FetchCryptoMarketsUseCaseProtocol
    private let toggleFavoriteUseCase: any ToggleFavoriteCoinUseCaseProtocol
    private var currentTask: Task<Void, Never>?
    
    public init(fetchUseCase: any FetchCryptoMarketsUseCaseProtocol, toggleFavoriteUseCase: any ToggleFavoriteCoinUseCaseProtocol) {
        self.fetchUseCase = fetchUseCase
        self.toggleFavoriteUseCase = toggleFavoriteUseCase
    }
    
    ///List filtered dynamically according to the UI selector without triggering network requests.
    public var displayCoins: [Coin] {
        let coins: [Coin] = switch state {
        case .success(let coins): coins
        case .loading(let previous): previous ?? []
        default: []
        }
        
        return showOnlyFavorites ? coins.filter(\.isFavorite) : coins
    }
    
    ///Programatic load (initial or retry): activates the .loading state while preserving previous data
    public func loadMarkets(currency: String = "usd", perPage: Int = 20) {
        let previousCoins: [Coin]? = switch state {
        case .success(let coins): coins
        case .loading(let previous): previous
        default: nil
        }
        cancelTask()
        state = .loading(previous: previousCoins)
        
        //I capture the use case before the Task so as not to retain self during the await
        let useCase = fetchUseCase
        
        currentTask = Task { [weak self] in
            let result = await Self.performFetch(using: useCase, currency: currency, perPage: perPage)
            guard !Task.isCancelled, let self else { return }
            self.applyFetchResults(result)
        }
    }
    
    public func cancelTask() {
        currentTask?.cancel()
        currentTask = nil
    }
    
    ///Optimistic UI udpate + asynchronous persistence in SwiftData
    public func toggleFavorite(for coinID: String) {
        guard case .success(var currentCoins) = state, let index = currentCoins.firstIndex(where: { $0.id == coinID }) else {
            return
        }
        
        let targetCoin = currentCoins[index]
        let originalIsFavorite = targetCoin.isFavorite
        
        //Inmediate optimistic mutation for an instant UI response
        currentCoins[index] = Coin(
            id: targetCoin.id,
            symbol: targetCoin.symbol,
            name: targetCoin.name,
            currentPrice: targetCoin.currentPrice,
            priceChangePercentage24h: targetCoin.priceChangePercentage24h,
            imageURL: targetCoin.imageURL,
            isFavorite: !targetCoin.isFavorite
        )
        state = .success(currentCoins)
        
        //Disk persistance via background @ModelActor
        let useCase = self.toggleFavoriteUseCase
        Task { [weak self] in
            do {
                try await useCase.execute(coinID: coinID)
            } catch {
                //Rollback in case of a SwiftData write failure
                guard let self else { return }
                self.revertFavoriteState(for: coinID, to: originalIsFavorite)
            }
        }
    }
    
    ///Structured reload for .refresheable: avoids the double spinner by delegating visual feedback to SwiftUI
    public func refreshMarkets(currency: String = "usd", perPage: Int = 20) async {
        cancelTask()
        
        let result = await Self.performFetch(using: fetchUseCase, currency: currency, perPage: perPage)
        
        guard !Task.isCancelled else  { return }
        applyFetchResults(result)
    }
    
    //MARK: Private helpers
    ///Static method to run the await suspension without strongly retaining self
    private static func performFetch(using useCase: any FetchCryptoMarketsUseCaseProtocol, currency: String, perPage: Int) async -> Result<[Coin], Error> {
        do {
            let coins = try await useCase.execute(currency: currency, perPage: perPage)
            try Task.checkCancellation()
            
            return .success(coins)
        } catch {
            return .failure(error)
        }
    }
    
    private func applyFetchResults(_ result: Result<[Coin], Error>) {
        switch result {
        case .success(let coins):
            if coins.isEmpty {
                self.state = .error("No data available")
            } else {
                self.state = .success(coins)
            }
        case .failure(is CancellationError):
            //Silent abort: the task was intentionally cancelled
            return
        case .failure(let networkError as NetworkError):
            self.state = .error(networkError.errorDescription ?? "Network error detected")
        case .failure(let error):
            self.state = .error("An unexpected error ocurred: \(error.localizedDescription)")
        }
    }
    
    private func revertFavoriteState(for coinID: String, to originValue: Bool) {
        switch state {
        case .loading(previous: .some(var coins)):
            guard let index = coins.firstIndex(where: { $0.id == coinID }) else {
                return
            }
            let coin = coins[index]
            coins[index] = Coin(id: coin.id, symbol: coin.symbol, name: coin.name, currentPrice: coin.currentPrice, priceChangePercentage24h: coin.priceChangePercentage24h, imageURL: coin.imageURL, isFavorite: originValue)
            
            state = .loading(previous: coins)
        case .success(var coins):
            guard let index = coins.firstIndex(where: { $0.id == coinID }) else {
                return
            }
            let coin = coins[index]
            coins[index] = Coin(id: coin.id, symbol: coin.symbol, name: coin.name, currentPrice: coin.currentPrice, priceChangePercentage24h: coin.priceChangePercentage24h, imageURL: coin.imageURL, isFavorite: originValue)
            
            state = .success(coins)
        default:
            break
        }
    }
}
