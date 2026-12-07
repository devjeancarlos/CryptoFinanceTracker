//
//  CryptoMarketView.swift
//  CryptoFinanceTracker
//
//  Created by Jean Carlos Ramos Cruz on 24/11/26.
//

import SwiftUI

struct CryptoMarketView: View {
    ///I use @ObservedObject because the instance is assembled from the Composition root
    @ObservedObject var viewModel: CryptoMarketViewModel
    let marketDetailViewModel: (String) -> CryptoDetailViewModel
    
    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .idle:
                    Color.clear
                case .loading(let previousCoins):
                    if let previousCoins, !previousCoins.isEmpty {
                        marketListContent
                            .overlay(alignment: .top) {
                                ProgressView()
                                    .padding(8)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .padding(.top, 8)
                            }
                    } else {
                        ProgressView("Fetching real-time prices...")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    
                case .success:
                    marketListContent
                case .error(let message):
                    ContentUnavailableView {
                        Label("Connection error", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Retry") {
                            viewModel.loadMarkets()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Crypto Market")
            .navigationDestination(for: Coin.self) { coin in
                CryptoDetailView(coin: coin, viewModel: marketDetailViewModel(coin.id))
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Picker("Filter", selection: $viewModel.showOnlyFavorites) {
                        Text("All").tag(false)
                        Text("Favorites").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }
            }
            .onAppear {
                if case .idle = self.viewModel.state {
                    viewModel.loadMarkets()
                }
            }
            .onDisappear {
                //preventive cancellation when leaving the screen to free up resources
                viewModel.cancelTask()
            }
        }
    }
    
    @ViewBuilder
    private var marketListContent: some View {
        let coins = viewModel.displayCoins
        
        if coins.isEmpty && viewModel.showOnlyFavorites {
            ContentUnavailableView("Without favorites, there are no coins to show.",
            systemImage: "star.slash",
            description: Text("Taph the start on any cryptoconcurreny to save it here and view it offline"))
        } else {
            List(coins) { coin in
                NavigationLink(value: coin) {
                    CoinRowView(coin: coin) {
                        viewModel.toggleFavorite(for: coin.id)
                    }
                }
            }
            .listStyle(.plain)
            .refreshable {
                await viewModel.refreshMarkets()
            }
        }
    }
}
