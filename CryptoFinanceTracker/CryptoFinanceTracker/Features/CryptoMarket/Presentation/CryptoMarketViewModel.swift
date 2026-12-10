//
//  CryptoMarketViewModel.swift
//  CryptoFinanceTracker
//
//  Created by Jean Carlos Ramos Cruz on 18/11/26.
//

import Foundation
import Combine

@MainActor
public protocol CryptoMarketViewModelProtocol: ObservableObject {
    var state: ViewState<[Coin]> { get }
    var showOnlyFavorites: Bool { get set }
    var displayCoins: [Coin] { get }
    
    func loadMarkets(currency: String, perPage: Int)
    func cancelTask()
    func toggleFavorite(for coinID: String)
    func refreshMarkets(currency: String, perPage: Int) async
}

extension CryptoMarketViewModelProtocol {
    public func loadMarkets() {
        loadMarkets(currency: "usd", perPage: 20)
    }
}

@MainActor
public final class CryptoMarketViewModel: CryptoMarketViewModelProtocol {
    //UI based 100% on the state of the generic machine
    @Published public private(set) var state: ViewState<[Coin]> = .idle
    @Published public var showOnlyFavorites: Bool = false
    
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
        
        switch state {
        case .loading(previous: .some(var currentCoins)):
            guard let index = currentCoins.firstIndex(where: { $0.id == coinID }) else { return }
            
            let originalIsFavorite = currentCoins[index].isFavorite
            currentCoins[index] = toggledCoin(currentCoins[index], isFavorite: !originalIsFavorite)
            
            state = .loading(previous: currentCoins)
            
            persistFavoriteToggle(coinID: coinID, originalIsFavorite: originalIsFavorite)
            
        case .success(var currentCoins):
            guard let index = currentCoins.firstIndex(where: { $0.id == coinID }) else { return }
            
            let originalIsFavorite = currentCoins[index].isFavorite
            currentCoins[index] = toggledCoin(currentCoins[index], isFavorite: !originalIsFavorite)
            
            state = .success(currentCoins)
            
            persistFavoriteToggle(coinID: coinID, originalIsFavorite: originalIsFavorite)
            
        default:
            break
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
            self.state = coins.isEmpty ? .error("No data available") : .success(coins)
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
            coins[index] = toggledCoin(coin, isFavorite: originValue)
            
            state = .loading(previous: coins)
        case .success(var coins):
            guard let index = coins.firstIndex(where: { $0.id == coinID }) else {
                return
            }
            
            let coin = coins[index]
            coins[index] = toggledCoin(coin, isFavorite: originValue)
            
            state = .success(coins)
        default:
            break
        }
    }
    
    private func persistFavoriteToggle(coinID: String, originalIsFavorite: Bool) {
        let useCase = toggleFavoriteUseCase
        Task{ [weak self] in
            do {
                try await useCase.execute(coinID: coinID)
            } catch {
                guard let self else { return }
                self.revertFavoriteState(for: coinID, to: originalIsFavorite)
            }
        }
    }
    
    private func toggledCoin(_ coin: Coin, isFavorite: Bool) -> Coin {
        Coin(
            id: coin.id,
            symbol: coin.symbol,
            name: coin.name,
            currentPrice: coin.currentPrice,
            priceChangePercentage24h: coin.priceChangePercentage24h,
            imageURL: coin.imageURL,
            isFavorite: isFavorite
        )
    }
    
    //Doublesafeguard: one with the view's .onDisappear() and another here to cancel network requests in case a navigation bug occurs, or memory test
    deinit {
        currentTask?.cancel()
    }
}
