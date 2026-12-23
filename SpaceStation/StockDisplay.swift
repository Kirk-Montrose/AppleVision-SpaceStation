import Foundation
import RealityKit
import UIKit

/// The market core: a projector pedestal throwing a live, curved candlestick
/// chart, with every stock orbiting it as a moon, plus a ticker ring that
/// circles the hub ceiling. The hologram turns to face you.
/// Shoot a moon to chart that stock; shoot the chart to skip to the next.
@MainActor
final class StockDisplay {
    /// Add this to the station. Its children are in station space.
    let root = Entity()

    /// Where the pedestal stands: the free bay in front of the portholes.
    static let base = SIMD3<Float>(-3.2, 0, -1.1)

    private struct Bar {
        let body: ModelEntity
        let wick: ModelEntity
        let volume: ModelEntity
        var isUp = true
        // Eased values, in metres above the chart floor.
        var bottom: Float = 0, top: Float = 0, low: Float = 0, high: Float = 0, vol: Float = 0
    }
    private struct Moon {
        let holder: Entity
        let ball: ModelEntity
        let halo: ModelEntity
        let radius: Float
    }
    private struct TickerItem {
        let change: GlyphLine
        let arrow: ModelEntity
    }

    private let feed = MarketFeed()
    private var selected = 0

    // Chart shape: candles stand on an arc that wraps towards the viewer.
    private let count = MarketFeed.candleCount
    private let arcRadius: Float = 0.78
    private let arcHalfAngle: Float = 0.95
    private let chartFloor: Float = 1.2
    private let chartHeight: Float = 0.5
    private let volumeHeight: Float = 0.12

    private let pedestal = Entity()
    private let hologram = Entity()
    private let chart = Entity()
    private let tickerRing = Entity()
    private var bars: [Bar] = []
    private var trend: [ModelEntity] = []
    private var moons: [Moon] = []
    private var tickers: [TickerItem] = []
    private var gyros: [(Entity, Float)] = []
    private let scan = Entity()
    private let priceMarker = Entity()
    private let symbolLine = GlyphLine(size: 0.15)
    private let nameLine = GlyphLine(size: 0.04)
    private let priceLine = GlyphLine(size: 0.085)
    private let changeLine = GlyphLine(size: 0.055)
    private let arrow = ModelEntity(mesh: .generateCone(height: 0.05, radius: 0.028))

    private let up = glowMat(UIColor(red: 0.2, green: 1, blue: 0.62, alpha: 1))
    private let down = glowMat(UIColor(red: 1, green: 0.27, blue: 0.38, alpha: 1))
    private let upGlass = glassMat(UIColor(red: 0.2, green: 1, blue: 0.62, alpha: 1), 0.32)
    private let downGlass = glassMat(UIColor(red: 1, green: 0.27, blue: 0.38, alpha: 1), 0.32)
    private let upMoon = moonMat(UIColor(red: 0.1, green: 0.9, blue: 0.5, alpha: 1))
    private let downMoon = moonMat(UIColor(red: 1, green: 0.2, blue: 0.3, alpha: 1))
    private let cyan = glowMat(UIColor(red: 0.45, green: 0.92, blue: 1, alpha: 1))
    private let white = glowMat(UIColor(red: 0.92, green: 0.98, blue: 1, alpha: 1))

    private var time: Float = 0
    private var tickClock: Float = 0
    private var candleClock: Float = 0
    private var tickerClock: Float = 0
    private var dwell: Float = 0
    private var reveal: Float = 0        // 0 folded into the emitter, 1 fully risen
    private var slide: Float = 0         // 1 just after a new candle, easing to 0
    private var lowPrice: Float = 0
    private var highPrice: Float = 1

    private let tickEvery: Float = 0.3
    private let candleEvery: Float = 2.4
    private let showEachFor: Float = 16

    init() {
        root.name = "StockDisplay"
        pedestal.position = Self.base
        root.addChild(pedestal)
        pedestal.addChild(hologram)
        hologram.addChild(chart)
        buildPedestal()
        buildProjection()
        buildChart()
        buildReadout()
        buildMoons()
        buildTickerRing()

        // One big target for taps, which the rig turns into shots.
        let reach = ShapeResource.generateBox(size: [1.5, 1.35, 1.3]).offsetBy(translation: [0, 1.55, 0])
        pedestal.components.set(CollisionComponent(shapes: [reach]))
        pedestal.components.set(InputTargetComponent())

        select(0)
        refreshTickers()
    }

    // MARK: - Talking to the rig

    /// True if a shot at this station-space point hit the hologram.
    func hit(at point: SIMD3<Float>) -> Bool {
        let nearest = moons.indices.min {
            simd_distance(moonPosition($0), point) < simd_distance(moonPosition($1), point)
        }
        if let nearest, simd_distance(moonPosition(nearest), point) < moons[nearest].radius + 0.07 {
            select(nearest)
            return true
        }
        let centre = Self.base + [0, chartFloor + 0.4, 0]
        guard simd_distance(point, centre) < 0.5 else { return false }
        select((selected + 1) % feed.stocks.count)
        return true
    }

    /// `viewer` is the head in station space.
    func update(dt: Float, viewer: SIMD3<Float>) {
        time += dt
        runFeed(dt: dt)

        dwell += dt
        if dwell > showEachFor { select((selected + 1) % feed.stocks.count) }
        reveal = min(1, reveal + dt / 1.3)
        slide = max(0, slide - dt / 0.35)

        turn(toward: viewer, dt: dt)
        animateProjection(dt: dt)
        animateChart(dt: dt)
        animateMoons(dt: dt)
        tickerRing.orientation *= simd_quatf(angle: dt * 0.07, axis: [0, 1, 0])
    }

    // MARK: - Data

    private func runFeed(dt: Float) {
        tickClock += dt
        candleClock += dt
        tickerClock += dt
        if tickClock > tickEvery {
            tickClock = 0
            if feed.isSimulated { feed.tick() }
            refreshReadout()
        }
        if candleClock > candleEvery {
            candleClock = 0
            feed.closeCandles()
            // The oldest bar leaves on the left and comes back as the newest.
            var recycled = bars.removeFirst()
            if let last = bars.last {
                recycled.bottom = last.top
                recycled.top = last.top
                recycled.low = last.top
                recycled.high = last.top
                recycled.vol = 0
            }
            bars.append(recycled)
            slide = 1
        }
        if tickerClock > 1.5 {
            tickerClock = 0
            refreshTickers()
        }
    }

    private func select(_ index: Int) {
        selected = index
        dwell = 0
        reveal = 0
        let range = priceRange()
        lowPrice = range.low
        highPrice = range.high
        let stock = feed.stocks[index]
        symbolLine.set(stock.symbol, white)
        nameLine.set(stock.name + (feed.isSimulated ? "  /  SIMULATED" : "  /  LIVE"), cyan)
        for (i, moon) in moons.enumerated() { moon.halo.isEnabled = i == index }
        refreshReadout()
    }

    private func priceRange() -> (low: Float, high: Float) {
        let candles = feed.stocks[selected].candles
        let low = candles.map(\.low).min() ?? 0
        let high = candles.map(\.high).max() ?? 1
        let pad = max((high - low) * 0.06, high * 0.0005)
        return (low - pad, high + pad)
    }

    private func refreshReadout() {
        let stock = feed.stocks[selected]
        let colour = stock.isUp ? up : down
        priceLine.set(String(format: "$%.2f", stock.price), white)
        changeLine.set(String(format: "%+.2f%%", stock.change * 100), colour)
        arrow.model?.materials = [colour]
        point(arrow, up: stock.isUp)
        arrow.position.x = changeLine.root.position.x - changeLine.width / 2 - 0.05
        for (i, moon) in moons.enumerated() {
            moon.ball.model?.materials = [feed.stocks[i].isUp ? upMoon : downMoon]
        }
    }

    private func refreshTickers() {
        for (i, item) in tickers.enumerated() {
            let stock = feed.stocks[i]
            let colour = stock.isUp ? up : down
            item.change.set(String(format: "%+.2f%%", stock.change * 100), colour)
            item.arrow.model?.materials = [colour]
            point(item.arrow, up: stock.isUp)
        }
    }

    private func point(_ cone: Entity, up: Bool) {
        cone.orientation = simd_quatf(angle: up ? 0 : .pi, axis: [0, 0, 1])
    }

    // MARK: - Animation

    private func turn(toward viewer: SIMD3<Float>, dt: Float) {
        let away = viewer - Self.base
        guard simd_length(SIMD2(away.x, away.z)) > 0.3 else { return }
        let wanted = simd_quatf(angle: atan2(away.x, away.z), axis: [0, 1, 0])
        hologram.orientation = simd_slerp(hologram.orientation, wanted, 1 - exp(-dt * 2.5))
    }

    private func animateProjection(dt: Float) {
        for (ring, speed) in gyros {
            ring.orientation *= simd_quatf(angle: speed * dt, axis: [0, 0, 1])
        }
        // A scan ring climbs the beam, widening and fading as it goes.
        let t = (time * 0.35).truncatingRemainder(dividingBy: 1)
        scan.position.y = 0.95 + t * 0.95
        scan.scale = .init(repeating: 0.45 + t * 0.55)
        scan.components.set(OpacityComponent(opacity: 0.55 * sin(t * .pi)))
    }

    /// Where a bar stands on the arc; 0 is the oldest, count - 1 the newest.
    private func arcPoint(_ index: Float, _ y: Float) -> SIMD3<Float> {
        let angle = arcAngle(index)
        return [sin(angle) * arcRadius, y, arcRadius * 0.62 - cos(angle) * arcRadius]
    }

    private func arcAngle(_ index: Float) -> Float {
        (index / Float(count - 1) * 2 - 1) * arcHalfAngle
    }

    private func animateChart(dt: Float) {
        let candles = feed.stocks[selected].candles
        let range = priceRange()
        let ease = 1 - exp(-dt * 9)
        lowPrice += (range.low - lowPrice) * ease
        highPrice += (range.high - highPrice) * ease
        let span = max(highPrice - lowPrice, 0.0001)
        func height(_ price: Float) -> Float { (price - lowPrice) / span * chartHeight }
        let busiest = max(candles.map(\.volume).max() ?? 1, 0.001)

        var tops: [SIMD3<Float>] = []
        var average: Float = candles[0].close
        for i in bars.indices {
            let candle = candles[i]
            var bar = bars[i]
            bar.bottom += (height(min(candle.open, candle.close)) - bar.bottom) * ease
            bar.top += (height(max(candle.open, candle.close)) - bar.top) * ease
            bar.low += (height(candle.low) - bar.low) * ease
            bar.high += (height(candle.high) - bar.high) * ease
            bar.vol += (candle.volume / busiest * volumeHeight - bar.vol) * ease
            if bar.isUp != candle.isUp {
                bar.isUp = candle.isUp
                bar.body.model?.materials = [candle.isUp ? up : down]
                bar.wick.model?.materials = [candle.isUp ? up : down]
                bar.volume.model?.materials = [candle.isUp ? upGlass : downGlass]
            }
            bars[i] = bar

            // Bars rise one after another when a stock is picked.
            let progress = min(max(reveal * 2 - Float(i) / Float(count), 0), 1)
            let rise = progress * progress * (3 - 2 * progress)
            let index = Float(i) + slide
            let floor = arcPoint(index, chartFloor)
            let facing = simd_quatf(angle: -arcAngle(index), axis: [0, 1, 0])
            let shown = rise > 0.01 && index <= Float(count) - 0.5
            place(bar.body, floor, facing, from: bar.bottom * rise, to: bar.top * rise,
                  thinnest: 0.006, width: 0.034, shown: shown)
            place(bar.wick, floor, facing, from: bar.low * rise, to: bar.high * rise,
                  thinnest: 0.004, width: 0.005, shown: shown)
            place(bar.volume, floor - [0, volumeHeight + 0.03, 0], facing, from: 0, to: bar.vol * rise,
                  thinnest: 0.003, width: 0.034, shown: shown)

            average += (candle.close - average) * 0.3
            tops.append(arcPoint(min(index, Float(count - 1)), chartFloor + height(average) * rise)
                        + facing.act([0, 0, 0.045]))
        }
        // The glowing trend line, floating just in front of the candles.
        for (i, segment) in trend.enumerated() {
            let line = tops[i + 1] - tops[i]
            let length = simd_length(line)
            segment.isEnabled = length > 0.001 && reveal > 0.3
            guard length > 0.001 else { continue }
            segment.position = (tops[i] + tops[i + 1]) / 2
            segment.orientation = simd_quatf(from: [0, 0, 1], to: line / length)
            segment.scale = [1, 1, length * 1.04]
        }
        let latest = height(feed.stocks[selected].price)
        let wanted = arcPoint(Float(count - 1) + 0.9, chartFloor + latest)
        priceMarker.position += (wanted - priceMarker.position) * ease
        priceMarker.scale = .init(repeating: 1 + 0.25 * sin(time * 6))
    }

    private func place(_ box: ModelEntity, _ floor: SIMD3<Float>, _ facing: simd_quatf,
                       from low: Float, to high: Float, thinnest: Float, width: Float, shown: Bool) {
        box.isEnabled = shown
        let tall = max(high - low, thinnest)
        box.position = floor + [0, (low + high) / 2, 0]
        box.orientation = facing
        box.scale = [width, tall, width]
    }

    private func moonPosition(_ i: Int) -> SIMD3<Float> {
        moons[i].holder.position(relativeTo: root)
    }

    private func animateMoons(dt: Float) {
        for (i, moon) in moons.enumerated() {
            let angle = time * 0.22 + Float(i) / Float(moons.count) * 2 * .pi
            moon.holder.position = [sin(angle) * 0.56, 0.99 + 0.018 * sin(time * 1.4 + Float(i)),
                                    cos(angle) * 0.56]
            moon.halo.orientation *= simd_quatf(angle: dt * 1.8, axis: simd_normalize([1, 0.4, 0]))
            let size: Float = i == selected ? 1.3 + 0.08 * sin(time * 4) : 1
            moon.holder.scale += (SIMD3(repeating: size) - moon.holder.scale) * min(1, dt * 6)
        }
    }

    // MARK: - Geometry

    private func buildPedestal() {
        let dark = pbrMat(UIColor(white: 0.12, alpha: 1), rough: 0.35, metal: 0.85)
        let hull = pbrMat(UIColor(white: 0.55, alpha: 1), rough: 0.4, metal: 0.75)
        let brass = pbrMat(UIColor(red: 0.72, green: 0.57, blue: 0.28, alpha: 1), rough: 0.3, metal: 0.85)

        pedestal.addChild(cylEnt(0.08, 0.5, dark, at: [0, 0.04, 0]))
        pedestal.addChild(cylEnt(0.05, 0.42, hull, at: [0, 0.105, 0]))
        pedestal.addChild(cylEnt(0.6, 0.17, dark, at: [0, 0.42, 0]))
        pedestal.addChild(cylEnt(0.09, 0.36, hull, at: [0, 0.76, 0]))
        pedestal.addChild(cylEnt(0.03, 0.29, dark, at: [0, 0.815, 0]))
        pedestal.addChild(cylEnt(0.012, 0.22, cyan, at: [0, 0.835, 0]))
        for (radius, y, tube, material) in [
            (Float(0.5), Float(0.08), Float(0.009), cyan as RealityKit.Material),
            (0.36, 0.805, 0.014, brass), (0.36, 0.72, 0.006, cyan), (0.18, 0.3, 0.006, cyan),
            (0.18, 0.54, 0.006, cyan), (0.25, 0.835, 0.006, cyan),
        ] {
            let ring = flatRing(radius, tube, material)
            ring.position.y = y
            pedestal.addChild(ring)
        }
        // Six fins that hold the projector up.
        for i in 0..<6 {
            let angle = Float(i) * .pi / 3
            let out = SIMD3<Float>(sin(angle), 0, cos(angle))
            pedestal.addChild(boxEnt([0.035, 0.56, 0.12], hull, at: out * 0.21 + [0, 0.42, 0], rotY: angle))
            pedestal.addChild(boxEnt([0.01, 0.42, 0.01], cyan, at: out * 0.275 + [0, 0.42, 0], rotY: angle))
        }
        let light = Entity()
        light.components.set(PointLightComponent(color: UIColor(red: 0.35, green: 0.9, blue: 1, alpha: 1),
                                                 intensity: 600, attenuationRadius: 3))
        light.position = [0, 1.3, 0.2]
        pedestal.addChild(light)
    }

    private func buildProjection() {
        // Nested beams: brighter in the middle, so it reads as light.
        for (top, strength) in [(Float(0.7), Float(0.05)), (0.5, 0.05), (0.3, 0.06)] {
            let beam = ModelEntity(mesh: ribbonMesh(lowRadius: top * 0.3, highRadius: top, low: 0.84, high: 1.12),
                                   materials: [glassMat(UIColor(red: 0.3, green: 0.85, blue: 1, alpha: 1), strength)])
            pedestal.addChild(beam)
        }
        // Tilted rings tumbling around the beam.
        for (radius, tilt, speed) in [(Float(0.4), Float(0.28), Float(0.5)), (0.45, -0.22, -0.35)] {
            let mount = Entity()
            mount.position.y = 0.97
            mount.orientation = simd_quatf(angle: .pi / 2 + tilt, axis: [1, 0, 0])
            let ring = Entity()
            ring.addChild(torusEnt(radius, 0.0035, cyan))
            for k in 0..<3 {
                let a = Float(k) * 2 * .pi / 3
                ring.addChild(boxEnt([0.05, 0.016, 0.012], white,
                                     at: [cos(a) * radius, sin(a) * radius, 0], rotZ: a + .pi / 2))
            }
            mount.addChild(ring)
            pedestal.addChild(mount)
            gyros.append((ring, speed))
        }
        // The path the moons follow, and the climbing scan ring.
        let orbit = flatRing(0.56, 0.002, cyan)
        orbit.position.y = 0.99
        orbit.components.set(OpacityComponent(opacity: 0.5))
        pedestal.addChild(orbit)
        scan.addChild(flatRing(0.62, 0.004, cyan))
        pedestal.addChild(scan)
    }

    private func buildChart() {
        let cube = MeshResource.generateBox(size: 1)
        for _ in 0..<count {
            let bar = Bar(body: ModelEntity(mesh: cube, materials: [up]),
                          wick: ModelEntity(mesh: cube, materials: [up]),
                          volume: ModelEntity(mesh: cube, materials: [upGlass]))
            for piece in [bar.body, bar.wick, bar.volume] { chart.addChild(piece) }
            bars.append(bar)
        }
        let link = MeshResource.generateBox(size: [0.007, 0.007, 1])
        for _ in 1..<count {
            let segment = ModelEntity(mesh: link, materials: [white])
            chart.addChild(segment)
            trend.append(segment)
        }

        // A curved pane behind the candles, with price lines etched on it.
        let edge = arcHalfAngle + 0.08
        let paneRadius = arcRadius + 0.05
        let offset = SIMD3<Float>(0, 0, arcRadius * 0.62)
        func arc(_ low: Float, _ high: Float, _ material: RealityKit.Material) {
            let mesh = ribbonMesh(lowRadius: paneRadius, highRadius: paneRadius, low: low, high: high,
                                  from: .pi - edge, to: .pi + edge)
            let band = ModelEntity(mesh: mesh, materials: [material])
            band.position = offset
            chart.addChild(band)
        }
        arc(chartFloor - 0.02, chartFloor + chartHeight + 0.02,
            glassMat(UIColor(red: 0.1, green: 0.45, blue: 0.7, alpha: 1), 0.14))
        for i in 0...4 {
            let y = chartFloor + chartHeight * Float(i) / 4
            arc(y - 0.0012, y + 0.0012, glassMat(UIColor(red: 0.45, green: 0.92, blue: 1, alpha: 1), 0.5))
        }
        arc(chartFloor - 0.026, chartFloor - 0.018, cyan)
        arc(chartFloor + chartHeight + 0.018, chartFloor + chartHeight + 0.026, cyan)

        // Bright pip that rides at the current price.
        priceMarker.addChild(ModelEntity(mesh: .generateSphere(radius: 0.014), materials: [white]))
        priceMarker.addChild(ModelEntity(mesh: .generateSphere(radius: 0.028),
                                         materials: [glassMat(UIColor(red: 0.45, green: 0.92, blue: 1, alpha: 1), 0.35)]))
        priceMarker.position = arcPoint(Float(count - 1) + 0.9, chartFloor)
        chart.addChild(priceMarker)
    }

    private func buildReadout() {
        let z: Float = -0.12
        symbolLine.root.position = [-0.27, 2.0, z]
        nameLine.root.position = [0, 1.86, z]
        priceLine.root.position = [0.27, 2.04, z]
        changeLine.root.position = [0.29, 1.95, z]
        arrow.position = [0, 1.955, z]
        for piece in [symbolLine.root, nameLine.root, priceLine.root, changeLine.root, arrow] {
            hologram.addChild(piece)
        }
    }

    private func buildMoons() {
        let halo = torusMesh(majorRadius: 1, minorRadius: 0.07)
        for stock in feed.stocks {
            let radius = 0.024 + 0.026 * stock.weight
            let holder = Entity()
            let ball = ModelEntity(mesh: .generateSphere(radius: radius), materials: [upMoon])
            let ring = ModelEntity(mesh: halo, materials: [white])
            ring.scale = .init(repeating: radius * 1.6)
            holder.addChild(ball)
            holder.addChild(ring)
            pedestal.addChild(holder)
            moons.append(Moon(holder: holder, ball: ball, halo: ring, radius: radius))
        }
    }

    /// Symbols and moves gliding around the hub, just under the ceiling.
    private func buildTickerRing() {
        let radius: Float = 2.5
        tickerRing.position = InteriorBuilder.hub + [0, 2.86, 0]
        root.addChild(tickerRing)
        for y: Float in [-0.13, 0.13] {
            let rail = flatRing(radius + 0.03, 0.006, cyan)
            rail.position.y = y
            tickerRing.addChild(rail)
        }
        tickerRing.addChild(ModelEntity(
            mesh: ribbonMesh(lowRadius: radius + 0.03, highRadius: radius + 0.03, low: -0.13, high: 0.13),
            materials: [glassMat(UIColor(red: 0.05, green: 0.3, blue: 0.5, alpha: 1), 0.3)]))
        for (i, stock) in feed.stocks.enumerated() {
            let angle = Float(i) / Float(feed.stocks.count) * 2 * .pi
            let sign = Entity()
            sign.position = [sin(angle) * radius, 0, cos(angle) * radius]
            sign.orientation = simd_quatf(angle: angle + .pi, axis: [0, 1, 0])   // reads from inside
            let symbol = GlyphLine(size: 0.15)
            symbol.set(stock.symbol, white)
            symbol.root.position.x = -0.4
            let change = GlyphLine(size: 0.11)
            change.root.position.x = 0.38
            let cone = ModelEntity(mesh: .generateCone(height: 0.09, radius: 0.045), materials: [up])
            cone.position = [-0.06, 0, 0.01]
            for piece in [symbol.root, change.root, cone] { sign.addChild(piece) }
            tickerRing.addChild(sign)
            tickers.append(TickerItem(change: change, arrow: cone))
        }
    }

    private func flatRing(_ radius: Float, _ tube: Float, _ material: RealityKit.Material) -> ModelEntity {
        let ring = torusEnt(radius, tube, material)
        ring.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        return ring
    }
}

/// Full-strength colour: skips tone mapping, which would dull the hologram.
private func glowMat(_ color: UIColor) -> UnlitMaterial {
    var m = UnlitMaterial(applyPostProcessToneMap: false)
    m.color = .init(tint: color)
    return m
}

/// A glowing ball that still shades like one.
private func moonMat(_ color: UIColor) -> PhysicallyBasedMaterial {
    var m = pbrMat(color, rough: 0.25, metal: 0.1)
    m.emissiveColor = .init(color: color)
    m.emissiveIntensity = 0.45
    return m
}

/// See-through light, visible from both sides.
private func glassMat(_ color: UIColor, _ opacity: Float) -> UnlitMaterial {
    var m = glowMat(color)
    m.blending = .transparent(opacity: .init(floatLiteral: opacity))
    m.faceCulling = .none
    return m
}

/// A band standing around the Y axis: a full tube, a flared beam, or an arc.
/// Angle 0 is +Z, turning towards +X.
private func ribbonMesh(lowRadius: Float, highRadius: Float, low: Float, high: Float,
                        from start: Float = 0, to end: Float = 2 * .pi) -> MeshResource {
    let segments = 48
    var positions: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var indices: [UInt32] = []
    for i in 0...segments {
        let angle = start + (end - start) * Float(i) / Float(segments)
        let out = SIMD3<Float>(sin(angle), 0, cos(angle))
        positions += [out * lowRadius + [0, low, 0], out * highRadius + [0, high, 0]]
        normals += [out, out]
        if i < segments {
            let a = UInt32(i * 2)
            indices += [a, a + 2, a + 1, a + 1, a + 2, a + 3]
        }
    }
    var desc = MeshDescriptor(name: "ribbon")
    desc.positions = MeshBuffers.Positions(positions)
    desc.normals = MeshBuffers.Normals(normals)
    desc.primitives = .triangles(indices)
    return (try? MeshResource.generate(from: [desc])) ?? .generateSphere(radius: 0.001)
}

/// A line of 3D text that can change every frame. Each character's mesh is
/// built once and shared, because generating text is slow.
@MainActor
private final class GlyphLine {
    let root = Entity()
    private(set) var width: Float = 0

    private static var meshes: [String: MeshResource] = [:]
    private let size: Float
    private var slots: [ModelEntity] = []

    init(size: Float) { self.size = size }

    /// Centres the text on `root`.
    func set(_ text: String, _ material: RealityKit.Material) {
        let advance = size * 0.62
        width = Float(text.count) * advance
        while slots.count < text.count {
            let slot = ModelEntity()
            root.addChild(slot)
            slots.append(slot)
        }
        for slot in slots.dropFirst(text.count) { slot.isEnabled = false }
        for (i, character) in text.enumerated() {
            let slot = slots[i]
            slot.isEnabled = character != " "
            guard character != " " else { continue }
            slot.model = ModelComponent(mesh: mesh(for: character), materials: [material])
            slot.position = [Float(i) * advance - width / 2, -size * 0.36, 0]
        }
    }

    private func mesh(for character: Character) -> MeshResource {
        let key = "\(character)\(size)"
        if let mesh = Self.meshes[key] { return mesh }
        let mesh = MeshResource.generateText(
            String(character), extrusionDepth: size * 0.12,
            font: .monospacedSystemFont(ofSize: CGFloat(size), weight: .bold))
        Self.meshes[key] = mesh
        return mesh
    }
}
