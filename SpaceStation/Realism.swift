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

    /// The photo globe, turned so that a place on it (in degrees) faces the
    /// viewer. Its local Y axis is north, so spin it about that. `glowing`
    /// shows it in full daylight where there's no sun to light it.
    static func earth(centre: SIMD3<Float>, radius: Float, eye: SIMD3<Float>,
                      latitude: Float, longitude: Float, glowing: Bool = false) async -> Entity {
        let earth: Entity
        if let model = try? await Entity(named: "earth", in: .main) {
            earth = model
        } else {
            print("earth.usdz is missing from the app bundle")
            earth = ModelEntity(mesh: .generateSphere(radius: 1),
                                materials: [pbrMat(UIColor(red: 0.1, green: 0.3, blue: 0.8, alpha: 1), rough: 0.8)])
        }
        if glowing { shine(earth) }
        let view = simd_normalize(eye - centre)
        let turn = atan2(view.x, view.z), rise = asin(view.y)
        let globe = Entity()
        globe.addChild(earth)
        globe.scale = .init(repeating: radius)
        globe.position = centre
        globe.orientation = simd_quatf(angle: turn, axis: [0, 1, 0])
            * simd_quatf(angle: latitude * .pi / 180 - rise, axis: [1, 0, 0])
            * simd_quatf(angle: -longitude * .pi / 180, axis: [0, 1, 0])
        return globe
    }

    private static func shine(_ entity: Entity) {
        if let part = entity as? ModelEntity, var mesh = part.model {
            mesh.materials = mesh.materials.map { material in
                guard let paint = material as? PhysicallyBasedMaterial else { return material }
                var lit = UnlitMaterial(color: .white)
                lit.color = .init(tint: paint.baseColor.tint, texture: paint.baseColor.texture)
                return lit
            }
            part.model = mesh
        }
        for child in entity.children { shine(child) }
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

    /// A soft blue band that follows Earth's horizon as seen from where you stand.
    static func atmosphere(centre: SIMD3<Float>, radius: Float, eye: SIMD3<Float>) async -> Entity? {
        let toCenter = centre - eye
        let distance = simd_length(toCenter)
        let axis = toCenter / distance
        let side = simd_normalize(simd_cross(axis, [1, 0, 0]))
        let up = simd_cross(axis, side)

        let limb = asin(radius / distance)
        let inner: Float = -0.07   // radians over the planet
        let outer: Float = 0.05    // radians out into space
        let rows = 24
        let segments = 180
        // All of it hangs in front of the globe, so no part dips behind the edge
        let s = distance * sin(limb + inner)
        let reach = distance * cos(limb + inner) - sqrt(max(radius * radius - s * s, 0)) - 0.6

        var positions: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        for row in 0...rows {
            let u = Float(row) / Float(rows)
            let angle = limb + inner + (outer - inner) * u
            for i in 0...segments {
                let turn = Float(i) / Float(segments) * 2 * .pi
                let across = side * cos(turn) + up * sin(turn)
                let ray = axis * cos(angle) + across * sin(angle)
                positions.append(eye + ray * reach)
                uvs.append([u, 0.5])
            }
        }
        let stride = UInt32(segments + 1)
        for row in 0..<UInt32(rows) {
            for i in 0..<UInt32(segments) {
                let a = row * stride + i
                let b = a + stride
                indices += [a, b, a + 1, a + 1, b, b + 1]
            }
        }

        var descriptor = MeshDescriptor(name: "atmosphere")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)

        guard let image = glowImage(peak: -inner / (outer - inner)),
              let mesh = try? MeshResource.generate(from: [descriptor]),
              let texture = try? await TextureResource(image: image,
                                                       options: .init(semantic: .color))
        else { return nil }

        var material = UnlitMaterial()
        material.color = .init(texture: .init(texture))
        material.blending = .transparent(opacity: 1.0)
        material.faceCulling = .none
        return ModelEntity(mesh: mesh, materials: [material])
    }

    /// Gradient that is brightest at the horizon and fades out on both sides.
    private static func glowImage(peak: Float) -> CGImage? {
        let width = 256
        var pixels: [UInt8] = []
        for _ in 0..<4 {
            for x in 0..<width {
                let u = Float(x) / Float(width - 1)
                let t = u < peak ? u / peak : (1 - u) / (1 - peak)
                let alpha = t * t * 0.9
                // premultiplied colour
                pixels += [UInt8(90 * alpha), UInt8(170 * alpha),
                           UInt8(255 * alpha), UInt8(255 * alpha)]
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: 4, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)
    }

    /// A sphere of stars as one mesh: tiny squares facing the middle.
    static func stars(radius: Float, count: Int) -> Entity? {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for _ in 0..<count {
            let z = Float.random(in: -1...1), a = Float.random(in: 0...(2 * .pi))
            let r = (1 - z * z).squareRoot()
            let d = SIMD3<Float>(r * cos(a), z, r * sin(a))
            let side = simd_normalize(simd_cross(d, abs(d.y) < 0.9 ? [0, 1, 0] : [1, 0, 0]))
            let up = simd_cross(side, d)
            // Mostly faint, a few bright
            let size = radius * (0.0006 + 0.0016 * pow(Float.random(in: 0...1), 5))
            let base = UInt32(positions.count)
            positions += [d * radius - side * size, d * radius - up * size,
                          d * radius + side * size, d * radius + up * size]
            indices += [base, base + 1, base + 2, base, base + 2, base + 3]
        }
        var descriptor = MeshDescriptor(name: "stars")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        guard let mesh = try? MeshResource.generate(from: [descriptor]) else { return nil }
        var material = UnlitMaterial(color: .white)
        material.faceCulling = .none
        return ModelEntity(mesh: mesh, materials: [material])
    }

    /// Reflections of the station's own interior, for everything inside it.
    static func interiorLight() async -> Entity? {
        guard let picture = UIImage(named: "bake-env")?.cgImage,
              let environment = try? await EnvironmentResource(equirectangular: picture, withName: "interior")
        else { return nil }
        let light = Entity()
        light.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: 0.4))
        return light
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
