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
    func loadChart(currency: String)
    func selectRange(_ range: ChartTimeRange)
    func cancelTask()
}

extension CryptoDetailViewModelProtocol {
    public func loadChart() {
        loadChart(currency: "usd")
    }
}

@MainActor
public final class CryptoDetailViewModel: CryptoDetailViewModelProtocol {
    @Published public private(set) var state: ViewState<[PricePoint]> = .idle
    @Published public var selectedRange: ChartTimeRange = .sevenDays
    
    private let coinID: String
    private let fetchMarketChartUseCase: any FetchMarketChartUseCaseProtocol
    private var currentTask: Task<Void, Never>?
    
    public init(coinID: String, fetchMarketChartUseCase: any FetchMarketChartUseCaseProtocol) {
        self.coinID = coinID
        self.fetchMarketChartUseCase = fetchMarketChartUseCase
    }
    
    public func loadChart(currency: String = "usd") {
        cancelTask()
        state = .loading()
        let targetRange = selectedRange
        
        currentTask = Task { [weak self] in
            guard let self else { return }
            
            do {
                let chart = try await fetchMarketChartUseCase.execute(coinID: coinID, currency: currency, days: targetRange)
                
                try Task.checkCancellation()
                
                if chart.isEmpty {
                    self.state = .error("No historical data available for this period")
                } else {
                    self.state = .success(chart)
                }
            } catch is CancellationError {
                //Silent cooperative cancellation when changing range or leaving the view
                return
            } catch let networkError as NetworkError {
                guard !Task.isCancelled else { return }
                self.state = .error(networkError.errorDescription ?? "Error laoding the chart")
            } catch {
                guard !Task.isCancelled else { return }
                self.state = .error("Unexpected error: \(error.localizedDescription)")
            }
        }
    }
    
    public func selectRange(_ range: ChartTimeRange) {
        guard selectedRange != range else { return }
        selectedRange = range
        loadChart()
    }
    
    public func cancelTask() {
        currentTask?.cancel()
        currentTask = nil
    }
}
