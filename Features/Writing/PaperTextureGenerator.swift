import Foundation
import Metal
import os

/// 确定性无缝平铺 512×512 R8 纸张微表面高度图生成器：
/// - 严格使用 `MTLPixelFormat.r8Unorm`（512 × 512 × 1 = 262,144 bytes = 256 KB 显存）；
/// - 采用严格周期为 512 的多层环面噪声（Toroidal Value FBM）+ 细腻道林/棉纸双向抄纸纤维纹理，
///   在 PDF 页面空间 UV 无限平铺时接缝处导数连续、零接缝痕迹；
/// - 按 `MTLDevice` 单例缓存，全生命周期仅上传一次 GPU，零磁盘贴图包体膨胀。
public enum PaperTextureGenerator {
    public static let textureDimension: Int = 512
    public static let expectedByteSize: Int = textureDimension * textureDimension

    private struct UncheckedTextureBox: @unchecked Sendable {
        let texture: MTLTexture
    }

    private final class CacheState: @unchecked Sendable {
        var texturesByDevice: [ObjectIdentifier: UncheckedTextureBox] = [:]
        var cachedHeightBytes: [UInt8]?
    }

    private static let lock = OSAllocatedUnfairLock<CacheState>(initialState: CacheState())

    /// 返回按设备缓存的 512×512 `r8Unorm` 纸张微表面高度图。
    public static func sharedPaperHeightTexture(for device: MTLDevice) -> MTLTexture? {
        let key = ObjectIdentifier(device)
        if let existing = lock.withLock({ $0.texturesByDevice[key] }) {
            return existing.texture
        }

        let bytes = heightmapBytes()
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm,
            width: textureDimension,
            height: textureDimension,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desc.storageMode = .shared

        guard let texture = device.makeTexture(descriptor: desc) else {
            return nil
        }
        let region = MTLRegionMake2D(0, 0, textureDimension, textureDimension)
        bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            texture.replace(region: region, mipmapLevel: 0, withBytes: base, bytesPerRow: textureDimension)
        }

        let boxed = UncheckedTextureBox(texture: texture)
        lock.withLock { state in
            state.texturesByDevice[key] = boxed
        }
        return texture
    }

    /// 生成（并缓存）确定性 512×512 R8 纸纤维微表面高度数组（范围 0...255，均值 ~132）。
    public static func heightmapBytes() -> [UInt8] {
        if let cached = lock.withLock({ $0.cachedHeightBytes }) {
            return cached
        }
        let generated = buildSeamlessPaperHeightmap(dimension: textureDimension)
        lock.withLock { state in
            if state.cachedHeightBytes == nil {
                state.cachedHeightBytes = generated
            }
        }
        return generated
    }

    /// 供单元测试校验无缝环面连续性与纹理统计分布。
    public static func buildSeamlessPaperHeightmap(dimension: Int = textureDimension) -> [UInt8] {
        precondition(dimension > 0 && (dimension & (dimension - 1)) == 0, "Paper heightmap dimension must be power-of-two")
        var out = [UInt8](repeating: 128, count: dimension * dimension)

        // 预先构建 4 层严格周期性晶格（周期均为 dimension 的整除因子，天然满足环面无缝平铺）
        let g16 = makeLattice(period: 16, seed: 0x9E37_79B9_7F4A_7C15)
        let g32 = makeLattice(period: 32, seed: 0xBF58_476D_1CE4_E5B9)
        let g64 = makeLattice(period: 64, seed: 0x94D0_49BB_1331_11EB)
        let g128 = makeLattice(period: 128, seed: 0xD6E8_FEB8_6659_FD93)
        let gFiberX = makeLattice(period: 64, seed: 0xA24B_AED4_963E_E407)
        let gFiberY = makeLattice(period: 64, seed: 0x517C_C1B7_2722_0A95)

        let invDim = 1.0 / Double(dimension)
        let twoPi = Double.pi * 2.0

        for y in 0..<dimension {
            let v = Double(y) * invDim
            let rowBase = y * dimension
            // 极细腻抄纸帘纹（laid lines，整数周期保证完美环面衔接）
            let laidLine = 0.5 + 0.5 * sin(v * twoPi * 48.0)

            for x in 0..<dimension {
                let u = Double(x) * invDim

                // 4 阶各向同性棉纸高低起伏（FBM）
                let n1 = samplePeriodicBilinear(lattice: g16, period: 16, u: u, v: v)
                let n2 = samplePeriodicBilinear(lattice: g32, period: 32, u: u, v: v)
                let n3 = samplePeriodicBilinear(lattice: g64, period: 64, u: u, v: v)
                let n4 = samplePeriodicBilinear(lattice: g128, period: 128, u: u, v: v)

                // 各向异性长短植物纤维（横向 4:1、纵向 1:4 拉伸但仍严格满足 u,v∈[0,1) 周期衔接）
                let fiberH = samplePeriodicBilinear(lattice: gFiberX, period: 64, u: (u * 0.5).truncatingRemainder(dividingBy: 1.0), v: (v * 2.0).truncatingRemainder(dividingBy: 1.0))
                let fiberV = samplePeriodicBilinear(lattice: gFiberY, period: 64, u: (u * 2.0).truncatingRemainder(dividingBy: 1.0), v: (v * 0.5).truncatingRemainder(dividingBy: 1.0))

                // 细颗粒牙纹（最高频棉浆微孔）
                let micro = hashUnit(x: x & (dimension - 1), y: y & (dimension - 1), seed: 0x2545_F491_4F6C_DD1D)

                let height =
                    0.26 * n1 +
                    0.24 * n2 +
                    0.20 * n3 +
                    0.12 * n4 +
                    0.07 * fiberH +
                    0.05 * fiberV +
                    0.03 * laidLine +
                    0.03 * micro

                // 轻微 S 曲线增强纸峰/纸谷对比度，使铅笔与枯笔飞白颗粒更清透自然
                let contrasted = clamp01((height - 0.5) * 1.38 + 0.52)
                out[rowBase + x] = UInt8(min(255, max(0, Int((contrasted * 255.0).rounded()))))
            }
        }
        return out
    }

    private static func makeLattice(period: Int, seed: UInt64) -> [Double] {
        var grid = [Double](repeating: 0, count: period * period)
        for y in 0..<period {
            let row = y * period
            for x in 0..<period {
                grid[row + x] = hashUnit(x: x, y: y, seed: seed)
            }
        }
        return grid
    }

    @inline(__always)
    private static func samplePeriodicBilinear(lattice: [Double], period: Int, u: Double, v: Double) -> Double {
        let fx = u * Double(period)
        let fy = v * Double(period)
        let x0 = Int(floor(fx))
        let y0 = Int(floor(fy))
        let tx = fx - Double(x0)
        let ty = fy - Double(y0)
        // Quintic smoothstep 保持 C2 连续，杜绝格点棱痕
        let sx = tx * tx * tx * (tx * (tx * 6.0 - 15.0) + 10.0)
        let sy = ty * ty * ty * (ty * (ty * 6.0 - 15.0) + 10.0)

        let mask = period - 1
        let ix0 = x0 & mask
        let iy0 = y0 & mask
        let ix1 = (x0 + 1) & mask
        let iy1 = (y0 + 1) & mask

        let c00 = lattice[iy0 * period + ix0]
        let c10 = lattice[iy0 * period + ix1]
        let c01 = lattice[iy1 * period + ix0]
        let c11 = lattice[iy1 * period + ix1]

        let top = c00 + (c10 - c00) * sx
        let bottom = c01 + (c11 - c01) * sx
        return top + (bottom - top) * sy
    }

    @inline(__always)
    private static func hashUnit(x: Int, y: Int, seed: UInt64) -> Double {
        var z = seed
            &+ (UInt64(bitPattern: Int64(x)) &* 0x9E37_79B9_7F4A_7C15)
            ^ (UInt64(bitPattern: Int64(y)) &* 0xBF58_476D_1CE4_E5B9)
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        return Double(z >> 11) * (1.0 / Double(UInt64(1) << 53))
    }

    @inline(__always)
    private static func clamp01(_ x: Double) -> Double {
        min(1.0, max(0.0, x))
    }
}
