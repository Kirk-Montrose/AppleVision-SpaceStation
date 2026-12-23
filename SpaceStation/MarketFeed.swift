import Foundation

/// One bar of a candlestick chart.
struct Candle {
    var open: Float
    var high: Float
    var low: Float
    var close: Float
    var volume: Float
    var isUp: Bool { close >= open }

    init(open: Float, volume: Float = 0) {
        self.open = open
        high = open
        low = open
        close = open
        self.volume = volume
    }

    mutating func trade(at price: Float, volume: Float) {
        close = price
        high = max(high, price)
        low = min(low, price)
        self.volume += volume
    }
}

struct Stock {
    let symbol: String
    let name: String
    /// How far a single tick can move the price, as a fraction.
    let volatility: Float
    /// How big its moon is in the display, 0...1.
    let weight: Float
    let sessionOpen: Float
    var candles: [Candle]

    var price: Float { candles.last?.close ?? sessionOpen }
    var change: Float { (price - sessionOpen) / sessionOpen }
    var isUp: Bool { change >= 0 }
}

/// The numbers behind the stock display. They are SIMULATED: a random walk
/// from made-up starting prices, and the display says so.
///
/// To go live, stop calling `tick()` and call `trade(symbol:price:volume:)`
/// with real quotes, keep calling `closeCandles()` on your bar interval, and
/// set `isSimulated` to false.
@MainActor
final class MarketFeed {
    static let candleCount = 26

    var isSimulated = true
    private(set) var stocks: [Stock]

    init() {
        let list: [(String, String, Float, Float, Float)] = [
            ("NVDA", "NVIDIA", 180, 0.0030, 1.0),
            ("AAPL", "APPLE", 260, 0.0015, 0.95),
            ("MSFT", "MICROSOFT", 500, 0.0014, 0.9),
            ("GOOG", "ALPHABET", 290, 0.0018, 0.85),
            ("AMZN", "AMAZON", 230, 0.0019, 0.75),
            ("META", "META", 650, 0.0022, 0.6),
            ("TSLA", "TESLA", 430, 0.0040, 0.5),
            ("RKLB", "ROCKET LAB", 60, 0.0050, 0.3),
        ]
        stocks = list.map { symbol, name, start, volatility, weight in
            Stock(symbol: symbol, name: name, volatility: volatility, weight: weight,
                  sessionOpen: start, candles: [Candle(open: start)])
        }
        // Run the simulation forward so the chart opens full.
        for _ in 1..<Self.candleCount {
            for _ in 0..<8 { tick() }
            closeCandles()
        }
        for _ in 0..<4 { tick() }
    }

    /// One simulated trade in every stock.
    func tick() {
        for i in stocks.indices {
            let stock = stocks[i]
            // A slight pull back to the open keeps long sessions believable.
            let move = Float.random(in: -1...1) * stock.volatility - stock.change * 0.004
            trade(at: i, price: stock.price * (1 + move), volume: .random(in: 0.2...1))
        }
    }

    func trade(symbol: String, price: Float, volume: Float) {
        guard let i = stocks.firstIndex(where: { $0.symbol == symbol }) else { return }
        trade(at: i, price: price, volume: volume)
    }

    /// Starts a new bar for every stock, and drops the oldest.
    func closeCandles() {
        for i in stocks.indices {
            stocks[i].candles.append(Candle(open: stocks[i].price))
            if stocks[i].candles.count > Self.candleCount { stocks[i].candles.removeFirst() }
        }
    }

    private func trade(at i: Int, price: Float, volume: Float) {
        stocks[i].candles[stocks[i].candles.count - 1].trade(at: price, volume: volume)
    }
}
