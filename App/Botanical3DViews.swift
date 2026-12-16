import SceneKit
import SwiftUI
import UIKit

// MARK: - 3D 绿色四分之一金葵花程序化雕塑视图

/// 首页右下角 1/4 视域的精致 3D 植物金葵花模型：
/// - 真三维斐波那契花盘籽粒（137.5° 黄金角排布）+ 三层立体折脊花瓣；
/// - 素瓷白绿花瓣面配合立体翡翠描边轮廓带，将平面描边美感与真实三维体积光影融为一体；
/// - 按需触发平滑三维旋转/点头/退场动效，闲置零耗能（`rendersContinuously = false`）。
public struct GoldenSunflower3DView: View {
    public let isDarkTheme: Bool
    public let interactionPulse: Int
    public let isGlidingAway: Bool
    public var onTapFlower: (() -> Void)? = nil

    public init(
        isDarkTheme: Bool,
        interactionPulse: Int,
        isGlidingAway: Bool,
        onTapFlower: (() -> Void)? = nil
    ) {
        self.isDarkTheme = isDarkTheme
        self.interactionPulse = interactionPulse
        self.isGlidingAway = isGlidingAway
        self.onTapFlower = onTapFlower
    }

    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // 2D 植物几何辅线圆环，使平面构图与 3D 立体向日葵浑然一体
            BotanicalCompassArcsOverlay(isDarkTheme: isDarkTheme)
                .allowsHitTesting(false)

            SunflowerSceneKitRepresentable(
                isDarkTheme: isDarkTheme,
                interactionPulse: interactionPulse,
                isGlidingAway: isGlidingAway
            )
            .contentShape(Rectangle())
            .onTapGesture {
                onTapFlower?()
            }
            .accessibilityLabel("金葵花三维植物雕塑")
            .accessibilityIdentifier("home.sunflower3D")
        }
        .offset(
            x: isGlidingAway ? 260 : 0,
            y: isGlidingAway ? 190 : 0
        )
        .rotationEffect(.degrees(isGlidingAway ? 22 : 0), anchor: .bottomTrailing)
        .scaleEffect(isGlidingAway ? 0.84 : 1.0, anchor: .bottomTrailing)
        .opacity(isGlidingAway ? 0.0 : 1.0)
        .animation(YuewenMotion.sunflowerGlide, value: isGlidingAway)
    }
}

private struct BotanicalCompassArcsOverlay: View {
    let isDarkTheme: Bool

    var body: some View {
        Canvas { ctx, size in
            let pivot = CGPoint(x: size.width * 0.94, y: size.height * 0.94)
            let emerald = isDarkTheme
                ? Color(red: 0.44, green: 0.84, blue: 0.64)
                : Color(red: 0.11, green: 0.37, blue: 0.26)
            let gold = isDarkTheme
                ? Color(red: 0.90, green: 0.72, blue: 0.33)
                : Color(red: 0.77, green: 0.57, blue: 0.17)

            let radii: [CGFloat] = [210, 295, 390, 470]
            for (idx, r) in radii.enumerated() {
                var p = Path()
                p.addArc(
                    center: pivot,
                    radius: r,
                    startAngle: .degrees(180),
                    endAngle: .degrees(275),
                    clockwise: false
                )
                let strokeColor = (idx % 2 == 0 ? emerald : gold).opacity(idx == 2 ? 0.22 : 0.14)
                let style = idx == 1
                    ? StrokeStyle(lineWidth: 0.9, dash: [5, 7])
                    : StrokeStyle(lineWidth: 0.85)
                ctx.stroke(p, with: .color(strokeColor), style: style)
            }

            // 精致经纬十字刻度线（对齐四分之一向日葵焦点）
            for deg in stride(from: 192.0, through: 258.0, by: 22.0) {
                let rad = deg * .pi / 180.0
                let p0 = CGPoint(x: pivot.x + cos(rad) * 288, y: pivot.y + sin(rad) * 288)
                let p1 = CGPoint(x: pivot.x + cos(rad) * 302, y: pivot.y + sin(rad) * 302)
                var tick = Path()
                tick.move(to: p0)
                tick.addLine(to: p1)
                ctx.stroke(tick, with: .color(gold.opacity(0.32)), lineWidth: 1.0)
            }
        }
    }
}

private struct SunflowerSceneKitRepresentable: UIViewRepresentable {
    let isDarkTheme: Bool
    let interactionPulse: Int
    let isGlidingAway: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.rendersContinuously = false
        view.isPlaying = false
        view.allowsCameraControl = false
        view.preferredFramesPerSecond = 60
        #if targetEnvironment(simulator)
        view.antialiasingMode = .none
        #else
        view.antialiasingMode = .multisampling4X
        #endif

        let scene = BotanicalSunflowerSceneBuilder.buildScene(isDarkTheme: isDarkTheme)
        view.scene = scene
        context.coordinator.sceneRoot = scene.rootNode.childNode(withName: "sunflowerPivot", recursively: true)
        context.coordinator.lastDarkTheme = isDarkTheme
        context.coordinator.lastPulse = interactionPulse
        context.coordinator.lastGlidingAway = isGlidingAway

        // 初次登场轻盈绽放微旋转（单元测试环境下跳过转场以保持极速挂载）
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
           let pivot = context.coordinator.sceneRoot {
            pivot.eulerAngles.z = 0.16
            pivot.scale = SCNVector3(0.92, 0.92, 0.92)
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.64
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
            pivot.eulerAngles.z = 0.0
            pivot.scale = SCNVector3(1.0, 1.0, 1.0)
            SCNTransaction.commit()
        }

        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        if context.coordinator.lastDarkTheme != isDarkTheme {
            context.coordinator.lastDarkTheme = isDarkTheme
            let scene = BotanicalSunflowerSceneBuilder.buildScene(isDarkTheme: isDarkTheme)
            uiView.scene = scene
            context.coordinator.sceneRoot = scene.rootNode.childNode(withName: "sunflowerPivot", recursively: true)
        }

        guard let pivot = context.coordinator.sceneRoot else { return }

        if context.coordinator.lastGlidingAway != isGlidingAway {
            context.coordinator.lastGlidingAway = isGlidingAway
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.56
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            if isGlidingAway {
                pivot.eulerAngles = SCNVector3(Float(-0.22), Float(0.28), Float(-0.42))
                pivot.scale = SCNVector3(0.86, 0.86, 0.86)
            } else {
                pivot.eulerAngles = SCNVector3(Float(-0.14), Float(-0.18), Float(0))
                pivot.scale = SCNVector3(1.0, 1.0, 1.0)
            }
            SCNTransaction.commit()
        } else if context.coordinator.lastPulse != interactionPulse {
            context.coordinator.lastPulse = interactionPulse
            let swayDirection: Float = (interactionPulse % 2 == 0) ? 0.11 : -0.09
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.64
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            pivot.eulerAngles.z += swayDirection
            pivot.eulerAngles.y = (interactionPulse % 2 == 0) ? -0.24 : -0.14
            SCNTransaction.commit()
        }
    }

    @MainActor
    final class Coordinator {
        var sceneRoot: SCNNode?
        var lastDarkTheme: Bool = false
        var lastPulse: Int = 0
        var lastGlidingAway: Bool = false
    }
}

@MainActor
private enum BotanicalSunflowerSceneBuilder {
    static func buildScene(isDarkTheme: Bool) -> SCNScene {
        let scene = SCNScene()

        // 透视相机朝向右下角，让花盘中心恰好位于画布右下角点附近，从而优美地呈现左上方四分之一花姿
        let cameraNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = 35
        cam.zNear = 0.5
        cam.zFar = 60
        cameraNode.camera = cam
        cameraNode.position = SCNVector3(-1.45, 1.45, 7.2)
        cameraNode.look(at: SCNVector3(-0.75, 0.75, 0.0))
        scene.rootNode.addChildNode(cameraNode)

        // 三点植物棚拍光影：暖白主光 + 翡翠侧轮廓光 + 柔和环境漫反射
        let keyLight = SCNNode()
        let key = SCNLight()
        key.type = .directional
        key.intensity = isDarkTheme ? 1050 : 980
        key.color = isDarkTheme
            ? UIColor(red: 0.94, green: 0.98, blue: 0.93, alpha: 1)
            : UIColor(red: 1.0, green: 0.99, blue: 0.96, alpha: 1)
        keyLight.light = key
        keyLight.eulerAngles = SCNVector3(-Float.pi / 4.2, -Float.pi / 4.5, 0)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        let rim = SCNLight()
        rim.type = .directional
        rim.intensity = isDarkTheme ? 760 : 520
        rim.color = isDarkTheme
            ? UIColor(red: 0.42, green: 0.88, blue: 0.65, alpha: 1)
            : UIColor(red: 0.70, green: 0.92, blue: 0.78, alpha: 1)
        rimLight.light = rim
        rimLight.eulerAngles = SCNVector3(Float.pi / 3.5, Float.pi / 3.0, 0)
        scene.rootNode.addChildNode(rimLight)

        let ambientNode = SCNNode()
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = isDarkTheme ? 420 : 560
        ambient.color = isDarkTheme
            ? UIColor(red: 0.14, green: 0.30, blue: 0.22, alpha: 1)
            : UIColor(red: 0.90, green: 0.96, blue: 0.92, alpha: 1)
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let pivot = SCNNode()
        pivot.name = "sunflowerPivot"
        // 锚定在右下视域坐标，令四分之一（左上象限）自然舒展
        pivot.position = SCNVector3(0.42, -0.46, 0.0)
        pivot.eulerAngles = SCNVector3(-0.14, -0.18, 0.0)
        scene.rootNode.addChildNode(pivot)

        // 1) 素瓷绿脉双层立体花瓣（3 圈斐波那契旋转排布）
        let innerPetalMat = SCNMaterial()
        innerPetalMat.lightingModel = .physicallyBased
        innerPetalMat.diffuse.contents = isDarkTheme
            ? UIColor(red: 0.14, green: 0.34, blue: 0.25, alpha: 0.95)
            : UIColor(red: 0.965, green: 0.992, blue: 0.968, alpha: 0.96)
        innerPetalMat.roughness.contents = 0.42
        innerPetalMat.metalness.contents = 0.04
        innerPetalMat.isDoubleSided = true

        let outerSepalMat = SCNMaterial()
        outerSepalMat.lightingModel = .physicallyBased
        outerSepalMat.diffuse.contents = isDarkTheme
            ? UIColor(red: 0.18, green: 0.48, blue: 0.34, alpha: 0.94)
            : UIColor(red: 0.843, green: 0.929, blue: 0.875, alpha: 0.95)
        outerSepalMat.roughness.contents = 0.48
        outerSepalMat.metalness.contents = 0.05
        outerSepalMat.isDoubleSided = true

        let emeraldOutlineMat = SCNMaterial()
        emeraldOutlineMat.lightingModel = .physicallyBased
        emeraldOutlineMat.diffuse.contents = isDarkTheme
            ? UIColor(red: 0.42, green: 0.86, blue: 0.64, alpha: 1.0)
            : UIColor(red: 0.106, green: 0.369, blue: 0.259, alpha: 1.0)
        emeraldOutlineMat.emission.contents = isDarkTheme
            ? UIColor(red: 0.12, green: 0.36, blue: 0.24, alpha: 1.0)
            : UIColor(red: 0.03, green: 0.12, blue: 0.08, alpha: 1.0)
        emeraldOutlineMat.roughness.contents = 0.32
        emeraldOutlineMat.metalness.contents = 0.18
        emeraldOutlineMat.isDoubleSided = true

        let goldRibMat = SCNMaterial()
        goldRibMat.lightingModel = .physicallyBased
        goldRibMat.diffuse.contents = isDarkTheme
            ? UIColor(red: 0.92, green: 0.74, blue: 0.35, alpha: 1.0)
            : UIColor(red: 0.77, green: 0.57, blue: 0.18, alpha: 1.0)
        goldRibMat.roughness.contents = 0.28
        goldRibMat.metalness.contents = 0.62
        goldRibMat.isDoubleSided = true

        let (innerBladeGeom, outerBladeGeom, outlineRibGeom, goldVeinGeom) = buildBatchedPetals()

        let innerNode = SCNNode(geometry: innerBladeGeom)
        innerBladeGeom.materials = [innerPetalMat]
        pivot.addChildNode(innerNode)

        let outerNode = SCNNode(geometry: outerBladeGeom)
        outerBladeGeom.materials = [outerSepalMat]
        pivot.addChildNode(outerNode)

        let outlineNode = SCNNode(geometry: outlineRibGeom)
        outlineRibGeom.materials = [emeraldOutlineMat]
        pivot.addChildNode(outlineNode)

        let goldVeinNode = SCNNode(geometry: goldVeinGeom)
        goldVeinGeom.materials = [goldRibMat]
        pivot.addChildNode(goldVeinNode)

        // 2) 花盘环领与黄金角籽粒花蕊
        let collarTorus = SCNTorus(ringRadius: 0.88, pipeRadius: 0.045)
        collarTorus.ringSegmentCount = 64
        collarTorus.pipeSegmentCount = 14
        collarTorus.materials = [emeraldOutlineMat]
        let collarNode = SCNNode(geometry: collarTorus)
        collarNode.eulerAngles.x = .pi / 2
        collarNode.position.z = 0.08
        pivot.addChildNode(collarNode)

        let goldRing = SCNTorus(ringRadius: 0.81, pipeRadius: 0.022)
        goldRing.ringSegmentCount = 56
        goldRing.pipeSegmentCount = 10
        goldRing.materials = [goldRibMat]
        let goldRingNode = SCNNode(geometry: goldRing)
        goldRingNode.eulerAngles.x = .pi / 2
        goldRingNode.position.z = 0.12
        pivot.addChildNode(goldRingNode)

        let seedBaseDome = SCNSphere(radius: 0.82)
        seedBaseDome.segmentCount = 36
        let baseDomeMat = SCNMaterial()
        baseDomeMat.lightingModel = .physicallyBased
        baseDomeMat.diffuse.contents = isDarkTheme
            ? UIColor(red: 0.09, green: 0.22, blue: 0.16, alpha: 1)
            : UIColor(red: 0.15, green: 0.34, blue: 0.25, alpha: 1)
        baseDomeMat.roughness.contents = 0.65
        seedBaseDome.materials = [baseDomeMat]
        let domeNode = SCNNode(geometry: seedBaseDome)
        domeNode.scale = SCNVector3(1.0, 1.0, 0.28)
        domeNode.position.z = 0.02
        pivot.addChildNode(domeNode)

        let seedsGeom = buildBatchedFibonacciSeeds()
        seedsGeom.materials = [goldRibMat]
        let seedsNode = SCNNode(geometry: seedsGeom)
        pivot.addChildNode(seedsNode)

        return scene
    }

    private struct PetalBatchSpec {
        let count: Int
        let startRadius: Float
        let length: Float
        let width: Float
        let zOffset: Float
        let liftAngle: Float
        let angleOffset: Float
        let isOuterSepal: Bool
    }

    private static func buildBatchedPetals() -> (SCNGeometry, SCNGeometry, SCNGeometry, SCNGeometry) {
        var innerPos: [SCNVector3] = []
        var innerNorm: [SCNVector3] = []
        var innerIdx: [UInt32] = []

        var outerPos: [SCNVector3] = []
        var outerNorm: [SCNVector3] = []
        var outerIdx: [UInt32] = []

        var rimPos: [SCNVector3] = []
        var rimNorm: [SCNVector3] = []
        var rimIdx: [UInt32] = []

        var veinPos: [SCNVector3] = []
        var veinNorm: [SCNVector3] = []
        var veinIdx: [UInt32] = []

        let tiers: [PetalBatchSpec] = [
            // 内冠嫩瓣（素白带微金脉）
            PetalBatchSpec(count: 21, startRadius: 0.80, length: 1.18, width: 0.24, zOffset: 0.14, liftAngle: 0.28, angleOffset: 0.12, isOuterSepal: false),
            // 主舒展大花瓣（白瓷叠翠描边）
            PetalBatchSpec(count: 34, startRadius: 0.86, length: 1.98, width: 0.34, zOffset: 0.06, liftAngle: 0.11, angleOffset: 0.0, isOuterSepal: false),
            // 外护青萼瓣（清翠叶序托底）
            PetalBatchSpec(count: 18, startRadius: 0.90, length: 2.38, width: 0.42, zOffset: -0.04, liftAngle: -0.06, angleOffset: 0.19, isOuterSepal: true)
        ]

        let axialSegments = 10

        for spec in tiers {
            for pIdx in 0..<spec.count {
                let baseTheta = Float(pIdx) * (2.0 * Float.pi / Float(spec.count)) + spec.angleOffset
                let twistRoll: Float = sin(Float(pIdx) * 1.618) * 0.11
                let lengthJitter: Float = 1.0 + sin(Float(pIdx) * 2.3999) * 0.06
                let actualLen = spec.length * lengthJitter

                var centerPoints: [SCNVector3] = []
                var leftPoints: [SCNVector3] = []
                var rightPoints: [SCNVector3] = []

                for step in 0...axialSegments {
                    let t = Float(step) / Float(axialSegments)
                    let radial = spec.startRadius + t * actualLen
                    // 花瓣轮廓函数：根部收窄 -> 中段丰腴 -> 尖端优雅收锋
                    let profile = sin(pow(t, 0.72) * Float.pi)
                    let halfW = spec.width * 0.5 * max(0.03, profile)
                    // 优雅仰卷曲线 + 中脉隆起高度
                    let arcLift = sin(t * Float.pi * 0.85) * spec.liftAngle * actualLen
                        - pow(max(0, t - 0.55), 2.0) * 0.28
                    let midribHeight: Float = (1.0 - t) * 0.055 + 0.015

                    let cosT = cos(baseTheta)
                    let sinT = sin(baseTheta)
                    let perpX = -sinT
                    let perpY = cosT

                    let cx = cosT * radial
                    let cy = sinT * radial
                    let cz = spec.zOffset + arcLift + midribHeight

                    let edgeDrop = sin(twistRoll) * halfW * 0.35
                    let lx = cx + perpX * halfW
                    let ly = cy + perpY * halfW
                    let lz = spec.zOffset + arcLift - 0.025 + edgeDrop

                    let rx = cx - perpX * halfW
                    let ry = cy - perpY * halfW
                    let rz = spec.zOffset + arcLift - 0.025 - edgeDrop

                    centerPoints.append(SCNVector3(cx, cy, cz))
                    leftPoints.append(SCNVector3(lx, ly, lz))
                    rightPoints.append(SCNVector3(rx, ry, rz))
                }

                // 写入花瓣实体面片
                func appendQuadSheet(pos: inout [SCNVector3], norm: inout [SCNVector3], idx: inout [UInt32]) {
                    let baseV = UInt32(pos.count)
                    for step in 0...axialSegments {
                        let l = leftPoints[step]
                        let c = centerPoints[step]
                        let r = rightPoints[step]
                        pos.append(contentsOf: [l, c, r])

                        // 两侧斜脊法线微偏，凸显明暗折叠棱线
                        let tanDir = step < axialSegments
                            ? normalize(sub(centerPoints[step + 1], c))
                            : normalize(sub(c, centerPoints[step - 1]))
                        let nLeft = normalize(cross(sub(c, l), tanDir))
                        let nRight = normalize(cross(tanDir, sub(r, c)))
                        let nCenter = normalize(add(nLeft, nRight))
                        norm.append(contentsOf: [nLeft, nCenter, nRight])
                    }
                    for step in 0..<axialSegments {
                        let row = baseV + UInt32(step * 3)
                        let next = baseV + UInt32((step + 1) * 3)
                        // 左半瓣
                        idx.append(contentsOf: [row + 0, row + 1, next + 0])
                        idx.append(contentsOf: [row + 1, next + 1, next + 0])
                        // 右半瓣
                        idx.append(contentsOf: [row + 1, row + 2, next + 1])
                        idx.append(contentsOf: [row + 2, next + 2, next + 1])
                    }
                }

                if spec.isOuterSepal {
                    appendQuadSheet(pos: &outerPos, norm: &outerNorm, idx: &outerIdx)
                } else {
                    appendQuadSheet(pos: &innerPos, norm: &innerNorm, idx: &innerIdx)
                }

                // 写入立体翡翠描边轮廓带（沿左右花缘立体加粗，呈现清晰植物线描轮廓）
                let rimThickness: Float = spec.isOuterSepal ? 0.024 : 0.028
                let zBias: Float = 0.008
                for (edgeIndex, edgePoints) in [leftPoints, rightPoints].enumerated() {
                    let baseV = UInt32(rimPos.count)
                    let sign: Float = (edgeIndex == 0) ? 1.0 : -1.0
                    for step in 0...axialSegments {
                        let p = edgePoints[step]
                        let dirOut = normalize(SCNVector3(p.x, p.y, 0))
                        let innerPt = SCNVector3(
                            p.x - dirOut.x * 0.004,
                            p.y - dirOut.y * 0.004,
                            p.z + zBias
                        )
                        let perpFlat = SCNVector3(-dirOut.y, dirOut.x, 0)
                        let pOut = SCNVector3(
                            innerPt.x + perpFlat.x * rimThickness * sign + dirOut.x * 0.010,
                            innerPt.y + perpFlat.y * rimThickness * sign + dirOut.y * 0.010,
                            p.z + zBias + 0.005
                        )
                        rimPos.append(contentsOf: [innerPt, pOut])
                        let upN = SCNVector3(0, 0, 1)
                        rimNorm.append(contentsOf: [upN, upN])
                    }
                    for step in 0..<axialSegments {
                        let r0 = baseV + UInt32(step * 2)
                        let r1 = baseV + UInt32((step + 1) * 2)
                        rimIdx.append(contentsOf: [r0, r0 + 1, r1])
                        rimIdx.append(contentsOf: [r0 + 1, r1 + 1, r1])
                    }
                }

                // 写入中心淡金花脉细脊（仅在内冠与中层绘制，精致点金不夺目）
                if !spec.isOuterSepal {
                    let baseV = UInt32(veinPos.count)
                    let veinHalfW: Float = 0.011
                    for step in 0...axialSegments {
                        let c = centerPoints[step]
                        let taper = 1.0 - Float(step) / Float(axialSegments) * 0.65
                        let radial = normalize(SCNVector3(c.x, c.y, 0))
                        let perp = SCNVector3(-radial.y, radial.x, 0)
                        let vL = SCNVector3(c.x + perp.x * veinHalfW * taper, c.y + perp.y * veinHalfW * taper, c.z + 0.006)
                        let vR = SCNVector3(c.x - perp.x * veinHalfW * taper, c.y - perp.y * veinHalfW * taper, c.z + 0.006)
                        veinPos.append(contentsOf: [vL, vR])
                        veinNorm.append(contentsOf: [SCNVector3(0, 0, 1), SCNVector3(0, 0, 1)])
                    }
                    for step in 0..<axialSegments {
                        let r0 = baseV + UInt32(step * 2)
                        let r1 = baseV + UInt32((step + 1) * 2)
                        veinIdx.append(contentsOf: [r0, r0 + 1, r1])
                        veinIdx.append(contentsOf: [r0 + 1, r1 + 1, r1])
                    }
                }
            }
        }

        return (
            makeGeometry(positions: innerPos, normals: innerNorm, indices: innerIdx),
            makeGeometry(positions: outerPos, normals: outerNorm, indices: outerIdx),
            makeGeometry(positions: rimPos, normals: rimNorm, indices: rimIdx),
            makeGeometry(positions: veinPos, normals: veinNorm, indices: veinIdx)
        )
    }

    private static func buildBatchedFibonacciSeeds() -> SCNGeometry {
        var pos: [SCNVector3] = []
        var norm: [SCNVector3] = []
        var idx: [UInt32] = []

        let goldenAngle: Float = 2.39996323
        let count = 110
        let maxR: Float = 0.77

        for i in 1...count {
            let normR = sqrt(Float(i) / Float(count))
            let r = normR * maxR
            let theta = Float(i) * goldenAngle
            let cx = cos(theta) * r
            let cy = sin(theta) * r
            let cz = 0.14 + (1.0 - normR * normR) * 0.12

            // 每粒籽实呈四角钻石菱形微凸八面顶
            let size: Float = 0.032 + normR * 0.022
            let baseV = UInt32(pos.count)
            let apex = SCNVector3(cx, cy, cz + size * 0.9)
            let pN = SCNVector3(cx, cy + size, cz)
            let pE = SCNVector3(cx + size, cy, cz)
            let pS = SCNVector3(cx, cy - size, cz)
            let pW = SCNVector3(cx - size, cy, cz)

            pos.append(contentsOf: [apex, pN, pE, pS, pW])
            norm.append(contentsOf: [
                SCNVector3(0, 0, 1),
                SCNVector3(0, 0.55, 0.84),
                SCNVector3(0.55, 0, 0.84),
                SCNVector3(0, -0.55, 0.84),
                SCNVector3(-0.55, 0, 0.84)
            ])
            idx.append(contentsOf: [
                baseV + 0, baseV + 2, baseV + 1,
                baseV + 0, baseV + 3, baseV + 2,
                baseV + 0, baseV + 4, baseV + 3,
                baseV + 0, baseV + 1, baseV + 4
            ])
        }

        return makeGeometry(positions: pos, normals: norm, indices: idx)
    }

    private static func makeGeometry(positions: [SCNVector3], normals: [SCNVector3], indices: [UInt32]) -> SCNGeometry {
        let posSrc = SCNGeometrySource(vertices: positions)
        let normSrc = SCNGeometrySource(normals: normals)
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [posSrc, normSrc], elements: [element])
    }

    private static func sub(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
        SCNVector3(a.x - b.x, a.y - b.y, a.z - b.z)
    }

    private static func add(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
        SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z)
    }

    private static func cross(_ a: SCNVector3, _ b: SCNVector3) -> SCNVector3 {
        SCNVector3(
            a.y * b.z - a.z * b.y,
            a.z * b.x - a.x * b.z,
            a.x * b.y - a.y * b.x
        )
    }

    private static func normalize(_ v: SCNVector3) -> SCNVector3 {
        let len = max(1e-5, sqrt(v.x * v.x + v.y * v.y + v.z * v.z))
        return SCNVector3(v.x / len, v.y / len, v.z / len)
    }
}

// MARK: - 3D 精装实体书开启转场动画系统

public struct BookOpeningDescriptor: Equatable, Sendable {
    public let title: String
    public let category: String
    public let formatLabel: String

    public init(title: String, category: String, formatLabel: String) {
        self.title = title
        self.category = category
        self.formatLabel = formatLabel
    }
}

/// 精装书籍 3D 真书打开转场覆盖层：
/// - 承接首页退场：封面印有当前选定书名与植物烫金压纹；
/// - 封面绕左侧书脊平滑掀开 156°，三页宣纸内页随惯性扇形翻开，随后顺滑融入全屏超净阅读纸面。
public struct BookOpeningTransitionOverlay: View {
    public let descriptor: BookOpeningDescriptor
    public let isDarkTheme: Bool
    public let phase: CGFloat

    public init(descriptor: BookOpeningDescriptor, isDarkTheme: Bool, phase: CGFloat) {
        self.descriptor = descriptor
        self.isDarkTheme = isDarkTheme
        self.phase = phase
    }

    public var body: some View {
        ZStack {
            // 过渡柔白/深森幕布：随掀开进度轻柔遮盖旧首页并衔接入纯净白纸
            (isDarkTheme
                ? Color(red: 0.043, green: 0.098, blue: 0.071)
                : Color(red: 0.978, green: 0.990, blue: 0.978))
                .opacity(Double(min(0.96, phase * 1.15)))
                .ignoresSafeArea()

            BookOpeningSceneKitRepresentable(
                descriptor: descriptor,
                isDarkTheme: isDarkTheme,
                phase: phase
            )
            .ignoresSafeArea()
            .scaleEffect(0.88 + 0.24 * phase)
            .opacity(phase > 0.86 ? Double(max(0, (1.0 - phase) / 0.14)) : 1.0)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct BookOpeningSceneKitRepresentable: UIViewRepresentable {
    let descriptor: BookOpeningDescriptor
    let isDarkTheme: Bool
    let phase: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.rendersContinuously = false
        view.isPlaying = false
        #if targetEnvironment(simulator)
        view.antialiasingMode = .none
        #else
        view.antialiasingMode = .multisampling2X
        #endif

        let coverImage = renderCoverArtwork(descriptor: descriptor, isDarkTheme: isDarkTheme)
        let refs = BookSceneBuilder.buildScene(coverImage: coverImage, isDarkTheme: isDarkTheme)
        view.scene = refs.scene
        context.coordinator.refs = refs
        context.coordinator.applyPhase(0.02, immediate: true)

        // 流畅的 3D 真书展开骨骼动画，配合内部页扇展开（纯 MainActor Task，严守 Swift 6 并发安全）
        let coordinator = context.coordinator
        Task { @MainActor in
            await Task.yield()
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.52
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.90, 0.26, 1.0)
            coordinator.applyPhase(1.0, immediate: false)
            SCNTransaction.commit()
        }

        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}

    @MainActor
    final class Coordinator {
        var refs: BookSceneBuilder.SceneRefs?

        func applyPhase(_ p: CGFloat, immediate: Bool) {
            guard let refs else { return }
            let t = Float(max(0, min(1, p)))
            // 整书由立体斜视滑入平视阅读平面
            refs.bookPivot.eulerAngles = SCNVector3(
                (1.0 - t) * 0.22,
                (1.0 - t) * -0.44,
                (1.0 - t) * -0.06
            )
            refs.bookPivot.position = SCNVector3(
                (1.0 - t) * -0.35,
                (1.0 - t) * -0.15,
                t * 1.45
            )
            // 前封面绕脊梁翻开 -160 度
            refs.frontCoverHinge.eulerAngles.y = -t * 2.78
            // 三层动态内页滞后跟随扇形展开
            let p1 = max(0, min(1, (t - 0.08) / 0.88))
            let p2 = max(0, min(1, (t - 0.16) / 0.82))
            let p3 = max(0, min(1, (t - 0.24) / 0.76))
            refs.leaf1Hinge.eulerAngles.y = -p1 * 2.66
            refs.leaf2Hinge.eulerAngles.y = -p2 * 2.52
            refs.leaf3Hinge.eulerAngles.y = -p3 * 0.14
        }
    }

    private func renderCoverArtwork(descriptor: BookOpeningDescriptor, isDarkTheme: Bool) -> UIImage {
        let size = CGSize(width: 512, height: 700)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let bounds = CGRect(origin: .zero, size: size)

            // 深植物祖母绿装帧布面底色
            let bgColors = [
                UIColor(red: 0.086, green: 0.282, blue: 0.196, alpha: 1.0).cgColor,
                UIColor(red: 0.118, green: 0.369, blue: 0.259, alpha: 1.0).cgColor
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }

            // 烫金植物细框线
            let gold = UIColor(red: 0.88, green: 0.72, blue: 0.36, alpha: 0.88)
            cg.setStrokeColor(gold.cgColor)
            cg.setLineWidth(2.4)
            let frameRect = bounds.insetBy(dx: 36, dy: 42)
            UIBezierPath(roundedRect: frameRect, cornerRadius: 14).stroke()

            cg.setLineWidth(1.0)
            let innerRect = bounds.insetBy(dx: 46, dy: 52)
            UIBezierPath(roundedRect: innerRect, cornerRadius: 10).stroke()

            // 右下角微雕四分之一太阳花压纹印记
            cg.saveGState()
            cg.setStrokeColor(gold.withAlphaComponent(0.34).cgColor)
            cg.setLineWidth(1.5)
            let flowerOrigin = CGPoint(x: size.width - 48, y: size.height - 54)
            for idx in 0..<10 {
                let rad = CGFloat(idx) * 0.175 + CGFloat.pi
                let p1 = CGPoint(x: flowerOrigin.x + cos(rad) * 44, y: flowerOrigin.y + sin(rad) * 44)
                let p2 = CGPoint(x: flowerOrigin.x + cos(rad) * 110, y: flowerOrigin.y + sin(rad) * 110)
                cg.move(to: p1)
                cg.addLine(to: p2)
            }
            cg.strokePath()
            cg.restoreGState()

            // 格式与分类角标
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 20, weight: .bold),
                .foregroundColor: gold
            ]
            "\(descriptor.formatLabel) · \(descriptor.category)"
                .draw(in: CGRect(x: 68, y: 84, width: 376, height: 34), withAttributes: badgeAttrs)

            // 书名标题居中偏上排版
            let titleFont = UIFont(name: "Georgia-Bold", size: 36) ?? UIFont.systemFont(ofSize: 36, weight: .bold)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: UIColor(red: 0.97, green: 0.99, blue: 0.97, alpha: 1.0)
            ]
            descriptor.title.draw(in: CGRect(x: 68, y: 170, width: 376, height: 220), withAttributes: titleAttrs)

            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .medium),
                .foregroundColor: UIColor(red: 0.80, green: 0.92, blue: 0.85, alpha: 0.78)
            ]
            "YUEWEN BOTANICAL EDITION".draw(in: CGRect(x: 68, y: 580, width: 340, height: 30), withAttributes: footerAttrs)
        }
    }
}

@MainActor
private enum BookSceneBuilder {
    struct SceneRefs {
        let scene: SCNScene
        let bookPivot: SCNNode
        let frontCoverHinge: SCNNode
        let leaf1Hinge: SCNNode
        let leaf2Hinge: SCNNode
        let leaf3Hinge: SCNNode
    }

    static func buildScene(coverImage: UIImage, isDarkTheme: Bool) -> SceneRefs {
        let scene = SCNScene()

        let cameraNode = SCNNode()
        let cam = SCNCamera()
        cam.fieldOfView = 34
        cameraNode.camera = cam
        cameraNode.position = SCNVector3(0, 0, 5.2)
        scene.rootNode.addChildNode(cameraNode)

        let keyLight = SCNNode()
        let key = SCNLight()
        key.type = .directional
        key.intensity = 1100
        keyLight.light = key
        keyLight.eulerAngles = SCNVector3(-0.45, 0.35, 0)
        scene.rootNode.addChildNode(keyLight)

        let ambientNode = SCNNode()
        let amb = SCNLight()
        amb.type = .ambient
        amb.intensity = 520
        ambientNode.light = amb
        scene.rootNode.addChildNode(ambientNode)

        let bookPivot = SCNNode()
        scene.rootNode.addChildNode(bookPivot)

        let w: CGFloat = 1.65
        let h: CGFloat = 2.26
        let boardT: CGFloat = 0.045
        let paperT: CGFloat = 0.14

        let clothMat = SCNMaterial()
        clothMat.lightingModel = .physicallyBased
        clothMat.diffuse.contents = UIColor(red: 0.095, green: 0.310, blue: 0.215, alpha: 1.0)
        clothMat.roughness.contents = 0.72

        let coverFaceMat = SCNMaterial()
        coverFaceMat.lightingModel = .physicallyBased
        coverFaceMat.diffuse.contents = coverImage
        coverFaceMat.roughness.contents = 0.45

        let endpaperMat = SCNMaterial()
        endpaperMat.lightingModel = .physicallyBased
        endpaperMat.diffuse.contents = isDarkTheme
            ? UIColor(red: 0.94, green: 0.97, blue: 0.95, alpha: 1.0)
            : UIColor(red: 0.988, green: 0.996, blue: 0.988, alpha: 1.0)
        endpaperMat.roughness.contents = 0.85

        // 后封底
        let backBox = SCNBox(width: w, height: h, length: boardT, chamferRadius: 0.014)
        backBox.materials = [clothMat]
        let backNode = SCNNode(geometry: backBox)
        backNode.position = SCNVector3(0, 0, -Float(paperT * 0.5 + boardT * 0.5))
        bookPivot.addChildNode(backNode)

        // 右侧整块实体书芯白纸
        let pageBlock = SCNBox(width: w - 0.06, height: h - 0.08, length: paperT, chamferRadius: 0.008)
        pageBlock.materials = [endpaperMat]
        let pageBlockNode = SCNNode(geometry: pageBlock)
        pageBlockNode.position = SCNVector3(0.02, 0, 0)
        bookPivot.addChildNode(pageBlockNode)

        // 精装书脊（紧贴左侧书缝）
        let spineGeom = SCNBox(width: 0.09, height: h, length: paperT + boardT * 2.0, chamferRadius: 0.025)
        spineGeom.materials = [clothMat]
        let spineNode = SCNNode(geometry: spineGeom)
        spineNode.position = SCNVector3(-Float(w * 0.5), 0, 0)
        bookPivot.addChildNode(spineNode)

        let hingeX = -Float(w * 0.5)

        // 翻动内页工厂（锚点严格对齐左侧书脊）
        func makeTurningLeaf(zBase: Float) -> SCNNode {
            let hinge = SCNNode()
            hinge.position = SCNVector3(hingeX + 0.03, 0, zBase)
            let sheet = SCNBox(width: w - 0.08, height: h - 0.10, length: 0.008, chamferRadius: 0.002)
            sheet.materials = [endpaperMat]
            let sheetNode = SCNNode(geometry: sheet)
            sheetNode.position = SCNVector3(Float((w - 0.08) * 0.5), 0, 0)
            hinge.addChildNode(sheetNode)
            bookPivot.addChildNode(hinge)
            return hinge
        }

        let leaf1 = makeTurningLeaf(zBase: Float(paperT * 0.5) - 0.010)
        let leaf2 = makeTurningLeaf(zBase: Float(paperT * 0.5) - 0.024)
        let leaf3 = makeTurningLeaf(zBase: Float(paperT * 0.5) - 0.038)

        // 前封面铰链节点（正面装帧印画，内侧素雅环衬白纸）
        let frontCoverHinge = SCNNode()
        frontCoverHinge.position = SCNVector3(hingeX, 0, Float(paperT * 0.5 + boardT * 0.5))

        let frontCoverBox = SCNBox(width: w, height: h, length: boardT, chamferRadius: 0.014)
        frontCoverBox.materials = [coverFaceMat, clothMat, endpaperMat, clothMat, clothMat, clothMat]
        let frontCoverNode = SCNNode(geometry: frontCoverBox)
        frontCoverNode.position = SCNVector3(Float(w * 0.5), 0, 0)
        frontCoverHinge.addChildNode(frontCoverNode)
        bookPivot.addChildNode(frontCoverHinge)

        return SceneRefs(
            scene: scene,
            bookPivot: bookPivot,
            frontCoverHinge: frontCoverHinge,
            leaf1Hinge: leaf1,
            leaf2Hinge: leaf2,
            leaf3Hinge: leaf3
        )
    }
}
