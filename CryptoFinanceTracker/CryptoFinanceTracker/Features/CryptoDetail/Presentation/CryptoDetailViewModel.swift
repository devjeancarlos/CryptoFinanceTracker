//
//  CryptoDetailViewModel.swift
//  CryptoFinanceTracker
//
//  Created by Jean Carlos Ramos Cruz on 3/12/26.
//

import Foundation
import Combine

///Strict contract to decouple the view from the concrete ViewModel implementation
@MainActor
public protocol CryptoDetailViewModelProtocol: ObservableObject {
    var state: ViewState<[PricePoint]> { get }
    var selectedRange: ChartTimeRange { get }
    var currency: String { get } //So that the UIformats the price correctly
    
    func loadChart(currency: String)
    func selectRange(_ range: ChartTimeRange)
    func cancelTask()
}

extension CryptoDetailViewModelProtocol {
    public func loadChart() {
        loadChart(currency: currency)
    }
}

@MainActor
public final class CryptoDetailViewModel: CryptoDetailViewModelProtocol {
    @Published public private(set) var state: ViewState<[PricePoint]> = .idle
    @Published public var selectedRange: ChartTimeRange = .sevenDays
    @Published public private(set) var currency: String = "usd"
    
    private let coinID: String
    private let fetchMarketChartUseCase: any FetchMarketChartUseCaseProtocol
    private var currentTask: Task<Void, Never>?
    
    public init(coinID: String, fetchMarketChartUseCase: any FetchMarketChartUseCaseProtocol) {
        self.coinID = coinID
        self.fetchMarketChartUseCase = fetchMarketChartUseCase
    }
    
    public func loadChart(currency: String = "usd") {
        self.currency = currency
        let targetRange = selectedRange
        
        let previousPoints: [PricePoint]? = switch state {
        case .success(let points): points
        case .loading(let previous): previous
        default: nil
        }
        
        cancelTask()
        state = .loading(previous: previousPoints)
        
        let useCase = fetchMarketChartUseCase
        let coinID = self.coinID
        
        currentTask = Task { [weak self] in
            let result = await Self.performFetch(using: useCase, coindID: coinID, currency: currency, days: targetRange)
            
            guard !Task.isCancelled, let self else { return }
            
            applyFetchResults(result)
        }
    }
    
    public func selectRange(_ range: ChartTimeRange) {
        guard selectedRange != range else { return }
        selectedRange = range
        loadChart(currency: self.currency)
    }
    
    public func cancelTask() {
        currentTask?.cancel()
        currentTask = nil
    }
    
    //MARK: Private helpers
    ///Static method to run await suspension without strongly retaining self
    private static func performFetch(using useCase: any FetchMarketChartUseCaseProtocol, coindID: String, currency: String, days: ChartTimeRange) async -> Result<[PricePoint], Error> {
        do {
            let chart = try await useCase.execute(coinID: coindID, currency: currency, days: days)
            try Task.checkCancellation()
            return .success(chart)
        } catch {
            return .failure(error)
        }
    }
    
    private func applyFetchResults(_ result: Result<[PricePoint], Error>) {
        switch result {
        case .success(let points):
            self.state = points.isEmpty ? .error("No historical data available for this period") : .success(points)
            
        case .failure(is CancellationError):
            //Silent cooperative cancellation when changing range or leaving the view
            return
        case .failure(let networkError as NetworkError):
            self.state = .error(networkError.errorDescription ?? "Error laoding the chart")
        case .failure(let error):
            self.state = .error("Unexpected error: \(error.localizedDescription)")
        }
    }
    
    //Doublesafeguard: one with the view's .onDisappear() and another here to cancel network requests in case a navigation bug occurs, or memory test
    deinit {
        currentTask?.cancel()
    }
}
