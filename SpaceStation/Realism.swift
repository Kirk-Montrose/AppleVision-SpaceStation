import RealityKit
import UIKit
import Metal
import simd

/// Textures and lighting made in code, so there are no extra files to manage.
@MainActor
enum Realism {
    // Nonisolated and async, so the pixel work runs off the main thread and
    // opening a space doesn't stutter.
    private static nonisolated func image(width: Int, height: Int,
                                          _ colour: @Sendable (Int, Int) -> SIMD3<Float>) async -> CGImage? {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let c = simd_clamp(colour(x, y), .zero, .one)
                let i = (y * width + x) * 4
                pixels[i] = UInt8(c.x * 255)
                pixels[i + 1] = UInt8(c.y * 255)
                pixels[i + 2] = UInt8(c.z * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    private static func texture(_ picture: CGImage?, _ kind: TextureResource.Semantic) async -> TextureResource? {
        guard let picture else { return nil }
        return try? await TextureResource(image: picture, options: .init(semantic: kind))
    }

    /// A texture that repeats instead of stretching at the edges.
    static func tiled(_ resource: TextureResource) -> MaterialParameters.Texture {
        let d = MTLSamplerDescriptor()
        d.sAddressMode = .repeat
        d.tAddressMode = .repeat
        d.minFilter = .linear
        d.magFilter = .linear
        d.mipFilter = .linear
        d.maxAnisotropy = 8
        return .init(resource, sampler: .init(d))
    }

    /// The baked Earth picture from the asset catalog, or plain blue.
    static func earthMaterial() async -> PhysicallyBasedMaterial {
        var material = pbrMat(UIColor(red: 0.1, green: 0.3, blue: 0.8, alpha: 1), rough: 0.8)
        if let texture = try? await TextureResource(named: "earth") {
            material.baseColor = .init(texture: .init(texture))
        }
        return material
    }

    /// Woven cloth bumps for the gloves.
    static func weaveNormal() async -> TextureResource? {
        let picture = await image(width: 256, height: 256) { x, y in
            let u = Float(x) / 256 * 2 * .pi * 24, v = Float(y) / 256 * 2 * .pi * 24
            let over = (x * 24 / 256 + y * 24 / 256) % 2 == 0
            let nx: Float = over ? 0.3 * cos(u) : 0.08 * cos(u)
            let ny: Float = over ? 0.08 * cos(v) : 0.3 * cos(v)
            let n = simd_normalize(SIMD3<Float>(nx, ny, 1))
            return n * 0.5 + SIMD3<Float>(repeating: 0.5)
        }
        return await texture(picture, .normal)
    }

    // MARK: - Panel texture helpers (nonisolated pure functions)

    /// Distance in pixels to the nearest seam; every other row is offset.
    private static nonisolated func seam(_ x: Int, _ y: Int, plate: Int) -> Int {
        let shifted = (x + (y / plate % 2) * plate / 2) % plate
        let row = y % plate
        return min(shifted, plate - shifted, row, plate - row)
    }

    private static nonisolated func rivet(_ x: Int, _ y: Int, plate: Int) -> Bool {
        let dx = x % 32 - 16, dy = y % plate - 10
        return dx * dx + dy * dy < 9
    }

    private static nonisolated func shade(_ x: Int, _ y: Int, size: Int, plate: Int) -> Float {
        let column = (x + (y / plate % 2) * plate / 2) % size / plate
        let tone = 0.8 + Float((column * 7 + (y / plate) * 13) % 5) * 0.05
        let grime = Float((x * 37 + y * 91 + x * y % 53) % 17) / 17 * 0.06
        return seam(x, y, plate: plate) < 2 ? 0.35 : tone - grime
    }

    /// Adds hull plating, seams and rivets to the metal surfaces under `entity`.
    static func addPanels(to entity: Entity) async {
        let size = 512, plate = 128
        let colour = await image(width: size, height: size) { x, y in
            SIMD3<Float>(repeating: rivet(x, y, plate: plate) ? 0.6 : shade(x, y, size: size, plate: plate))
        }
        let bumps = await image(width: size, height: size) { x, y in
            func height(_ x: Int, _ y: Int) -> Float {
                let a = (x + size) % size
                let b = (y + size) % size
                let rivetH: Float = rivet(a, b, plate: plate) ? 1.0 : 0.0
                let seamH: Float = min(Float(seam(a, b, plate: plate)), 3) / 3
                return rivetH + seamH
            }
            let dx: Float = height(x - 1, y) - height(x + 1, y)
            let dy: Float = height(x, y + 1) - height(x, y - 1)
            let n = simd_normalize(SIMD3<Float>(dx, dy, 1.6))
            return n * 0.5 + SIMD3<Float>(repeating: 0.5)
        }
        guard let paint = await texture(colour, .color),
              let normal = await texture(bumps, .normal) else { return }

        func visit(_ e: Entity) {
            if var model = e.components[ModelComponent.self] {
                model.materials = model.materials.map { material in
                    // Only the hull-like metals (metallic 0.7 to 0.8)
                    guard var m = material as? PhysicallyBasedMaterial,
                          m.metallic.scale > 0.69, m.metallic.scale < 0.81 else { return material }
                    m.baseColor = .init(tint: m.baseColor.tint, texture: tiled(paint))
                    m.normal = .init(texture: tiled(normal))
                    m.textureCoordinateTransform = .init(scale: [2, 2])
                    return m
                }
                e.components.set(model)
            }
            for child in e.children { visit(child) }
        }
        visit(entity)
    }

    /// Light from space: black sky, a hard sun and blue bounce from Earth.
    static func spaceLight() async -> Entity? {
        let width = 512, height = 256
        let sun = simd_normalize(SIMD3<Float>(-0.5, 0.75, 0.4))
        let picture = await image(width: width, height: height) { x, y in
            let lon = (Float(x) / Float(width) - 0.5) * 2 * Float.pi
            let lat = (0.5 - Float(y) / Float(height)) * Float.pi
            let d = SIMD3<Float>(cos(lat) * sin(lon), sin(lat), -cos(lat) * cos(lon))
            var c = SIMD3<Float>(0.025, 0.028, 0.04)
            if d.y < 0 {
                let bounce: Float = min(-d.y * 2.5, 1)
                c += SIMD3<Float>(0.16, 0.32, 0.55) * bounce
            }
            let sunDot: Float = max(simd_dot(d, sun), 0)
            let sunBloom: Float = pow(sunDot, 60)
            c += SIMD3<Float>(1, 0.95, 0.85) * sunBloom
            return c
        }
        guard let picture,
              let environment = try? await EnvironmentResource(equirectangular: picture, withName: "space")
        else { return nil }
        let light = Entity()
        light.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 0.5))
        return light
    }
}
