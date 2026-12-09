//
//  CryptoDetailView.swift
//  CryptoFinanceTracker
//
//  Created by Jean Carlos Ramos Cruz on 3/12/26.
//

import SwiftUI
import Charts

///Fully decoupled view: depends solely on the CryptoDetailViewModelProtocol abstraction
@MainActor
struct CryptoDetailView<ViewModel: CryptoDetailViewModelProtocol>: View {
    let coin: Coin
    @StateObject private var viewModel: ViewModel
    
    init(coin: Coin, viewModel: ViewModel) {
        self.coin = coin
        _viewModel = StateObject(wrappedValue: viewModel)
    }
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerSection
                rangeSelector
                chartSection
            }
            .padding()
        }
        .navigationTitle(coin.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if case .idle = viewModel.state {
                viewModel.loadChart()
            }
        }
        .onDisappear {
            viewModel.cancelTask()
        }
    }
    
    // MARK: - Subviews
    
    private var headerSection: some View {
        HStack(spacing: 12) {
            AsyncImage(url: coin.imageURL) { phase in
                if case .success(let image) = phase {
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "bitcoinsign.circle.fill")
                        .resizable()
                        .frame(width: 44, height: 44)
                        .foregroundStyle(.secondary)
                }
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(coin.symbol)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                
                Text(coin.currentPrice, format: .currency(code: viewModel.currency.uppercased()))
                    .font(.title)
                    .fontWeight(.bold)
                    .monospacedDigit()
            }
            
            Spacer()
        }
    }
    
    private var rangeSelector: some View {
        Picker("Time range", selection: Binding(
            get: { viewModel.selectedRange },
            set: { viewModel.selectRange($0) }
        )) {
            ForEach(ChartTimeRange.allCases) { range in
                Text(range.title).tag(range)
            }
        }
        .pickerStyle(.segmented)
    }
    
    @ViewBuilder
    private var chartSection: some View {
        switch viewModel.state {
        case .idle:
            Color.clear
                .frame(height: 260)
        case .loading(let previousPoints):
            //If I've previous data, I show the chart with a floating spinner
            if let previousPoints, !previousPoints.isEmpty {
                performanceChart(points: previousPoints)
                    .overlay(alignment: .top) {
                        ProgressView()
                            .padding(8)
                            .background(.ultraThinMaterial, in: Circle())
                            .padding(.top, 8)
                    }
            } else {
                ProgressView("Loading history...")
                    .frame(maxWidth: .infinity)
                    .frame(height: 260)
            }
        case .success(let points):
            performanceChart(points: points)
            
        case .error(let message):
            ContentUnavailableView {
                Label("Chart unavailable", systemImage: "chart.xyaxis.line")
            } description: {
                Text(message)
            } actions: {
                Button("Retry") {
                    viewModel.loadChart()
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(height: 260)
        }
    }
    
    private func performanceChart(points: [PricePoint]) -> some View {
        let isPositiveTrend = (points.last?.price ?? 0) >= (points.first?.price ?? 0)
        let trendColor: Color = isPositiveTrend ? .green : .red
        
        return VStack(alignment: .leading, spacing: 12) {
            Chart(points) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Price", point.price)
                )
                .foregroundStyle(trendColor)
                .interpolationMethod(.catmullRom)
                
                AreaMark(
                    x: .value("Date", point.date),
                    y: .value("Price", point.price)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [trendColor.opacity(0.25), trendColor.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.catmullRom)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxis {
                AxisMarks(position: .trailing) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let price = value.as(Double.self) {
                            Text(price, format: .currency(code: viewModel.currency.uppercased()).precision(.fractionLength(0...2)))
                                .font(.caption2)
                        }
                    }
                }
            }
            .frame(height: 260)
        }
    }
}
