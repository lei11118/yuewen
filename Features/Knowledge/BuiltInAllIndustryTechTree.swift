import Foundation

/// 内置全教科书知识图谱与学科云统计摘要。
public struct BuiltInTechTreeStatistics: Equatable, Hashable, Sendable {
    public let totalNodes: Int
    public let totalKnowledgeUnits: Int
    public let totalXP: Int
    public let totalHours: Int
    public let totalEdges: Int
    public let crossDomainEdges: Int
    public let domainCounts: [TechTreeDomain: Int]
    public let tierCounts: [TechTreeTier: Int]
    public let stageCounts: [TechTreeTextbookStage: Int]

    public init(
        totalNodes: Int,
        totalKnowledgeUnits: Int = 0,
        totalXP: Int = 0,
        totalHours: Int = 0,
        totalEdges: Int,
        crossDomainEdges: Int,
        domainCounts: [TechTreeDomain: Int],
        tierCounts: [TechTreeTier: Int],
        stageCounts: [TechTreeTextbookStage: Int] = [:]
    ) {
        self.totalNodes = totalNodes
        self.totalKnowledgeUnits = totalKnowledgeUnits
        self.totalXP = totalXP
        self.totalHours = totalHours
        self.totalEdges = totalEdges
        self.crossDomainEdges = crossDomainEdges
        self.domainCounts = domainCounts
        self.tierCounts = tierCounts
        self.stageCounts = stageCounts
    }
}

/// 人类全学段教科书知识节点云（静态内置，零 I/O 风险）。
/// 贯通小学 K1–K6 -> 初中 -> 高中 -> 大学本科 -> 研博前沿 -> 最外层已知边界合流（6 大真实学段）：
/// - 覆盖 9 大跨学科领域、199 个课程类别节点与 1,194 个可逐条打卡的教科书具体知识点；
/// - 每个节点均含前置依赖与下一步推进路径，并支持 Lv.1–Lv.100 MAX 量化升级直至「人类未至区域」；
/// - 100% 通过 `TechTreeGraph.validateDAG(mode: .builtInStrict)`。
public enum BuiltInAllIndustryTechTree: Sendable {
    public static let graphID = "yuewen.builtin.all_industry.v1"

    public static let graph: TechTreeGraph = buildGraph()

    public static func buildGraph() -> TechTreeGraph {
        let allNodes: [TechTreeNode] =
            foundationsK12AndCoreNodes() + foundationsAdvAndHorizonNodes()
            + computingAIK12AndCoreNodes() + computingAIAdvAndHorizonNodes()
            + naturalSciencesK12AndCoreNodes() + naturalSciencesAdvAndHorizonNodes()
            + lifeMedicineK12AndCoreNodes() + lifeMedicineAdvAndHorizonNodes()
            + engineeringTechK12AndCoreNodes() + engineeringTechAdvAndHorizonNodes()
            + economicsBusinessK12AndCoreNodes() + economicsBusinessAdvAndHorizonNodes()
            + societyLawK12AndCoreNodes() + societyLawAdvAndHorizonNodes()
            + humanitiesArtsK12AndCoreNodes() + humanitiesArtsAdvAndHorizonNodes()
            + agricultureServicesK12AndCoreNodes() + agricultureServicesAdvAndHorizonNodes()

        return TechTreeGraph(
            id: graphID,
            title: "人类全教科书知识节点云 · 升级图谱",
            subtitle: "9 大领域 · 6 阶学段 · 199 类别 / 1,194 教科书知识点",
            sourceFormat: "built-in",
            revision: 2,
            nodes: allNodes,
            createdAt: Date(timeIntervalSince1970: 1_735_689_600)
        )
    }

    public static func summaryStatistics() -> BuiltInTechTreeStatistics {
        let current = graph
        let nodeByID = Dictionary(uniqueKeysWithValues: current.nodes.map { ($0.id, $0) })
        var domainCounts: [TechTreeDomain: Int] = [:]
        var tierCounts: [TechTreeTier: Int] = [:]
        var stageCounts: [TechTreeTextbookStage: Int] = [:]
        var totalEdges = 0
        var crossDomainEdges = 0
        var totalUnits = 0
        var totalXP = 0
        var totalHours = 0

        for node in current.nodes {
            domainCounts[node.domain, default: 0] += 1
            tierCounts[node.tier, default: 0] += 1
            stageCounts[node.stage, default: 0] += 1
            totalUnits += node.resolvedKnowledgeUnits.count
            totalXP += node.totalXP
            totalHours += node.estimatedHours
            let uniquePrereqs = Set(node.prerequisiteIDs)
            for prereqID in uniquePrereqs {
                totalEdges += 1
                if let prereqNode = nodeByID[prereqID], prereqNode.domain != node.domain {
                    crossDomainEdges += 1
                }
            }
        }

        return BuiltInTechTreeStatistics(
            totalNodes: current.nodes.count,
            totalKnowledgeUnits: totalUnits,
            totalXP: totalXP,
            totalHours: totalHours,
            totalEdges: totalEdges,
            crossDomainEdges: crossDomainEdges,
            domainCounts: domainCounts,
            tierCounts: tierCounts,
            stageCounts: stageCounts
        )
    }

    // MARK: - 1. 数理逻辑与通识基础 (22 nodes)
    private static func foundationsK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "fnd.k6_arithmetic",
                title: "小学数学：四则运算与图形初识",
                subtitle: "K1–K6 Arithmetic, Fractions & Spatial Shapes",
                domain: .foundations,
                tier: .literacy,
                stage: .elementary,
                summary: "掌握整数/小数/分数四则运算、运算律、常见量与基本平面立体图形周长面积体积。",
                keyConcepts: ["整数竖式与四则运算律", "分数小数百分数互化", "长正方形与圆周长面积", "比与比例应用题"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u1", title: "多位整数加减乘除竖式与四则运算律", textbookRef: "人教版小学数学 · 1-4年级", xp: 18),
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u2", title: "小数意义、性质及小数乘除法运算", textbookRef: "人教版小学数学 · 五年级", xp: 18),
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u3", title: "因数、倍数、质数合数与公因数公倍数", textbookRef: "人教版小学数学 · 五年级下", xp: 20),
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u4", title: "分数通分约分、四则运算与百分数互化", textbookRef: "人教版小学数学 · 六年级", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u5", title: "平面周长面积与长方体圆柱圆锥体积", textbookRef: "人教版小学数学 · 图形与几何", xp: 20),
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u6", title: "比与比例、正反比例关系与鸡兔行程应用", textbookRef: "人教版小学数学 · 综合实践", xp: 22)
                ],
                estimatedHours: 20,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 5
            ),
            TechTreeNode(
                id: "fnd.critical_logic",
                title: "逻辑思辨与批判性推理",
                subtitle: "Critical Thinking & Formal Logic",
                domain: .foundations,
                tier: .literacy,
                stage: .elementary,
                summary: "建立命题逻辑、演绎归纳推理、谬误识别与科学论证的基本心智框架。",
                keyConcepts: ["命题逻辑", "三段论", "反证法", "逻辑谬误"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.critical_logic.u1", title: "概念内涵外延与准确下定义准则", textbookRef: "形式逻辑导论 · Ch.1", xp: 16),
                    TechTreeKnowledgeUnit(id: "fnd.critical_logic.u2", title: "充足理由律、同一律、矛盾律与排中律", textbookRef: "逻辑学基础 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "fnd.critical_logic.u3", title: "直言三段论有效式与文恩图检验", textbookRef: "逻辑学基础 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "fnd.critical_logic.u4", title: "命题联结词（且/或/非/蕴含）与真值表", textbookRef: "数理逻辑启蒙 · Ch.1", xp: 20),
                    TechTreeKnowledgeUnit(id: "fnd.critical_logic.u5", title: "归纳枚举、类比推理与谬误识别（稻草人/滑坡）", textbookRef: "批判性思维教材 · Ch.4", xp: 18),
                    TechTreeKnowledgeUnit(id: "fnd.critical_logic.u6", title: "反证法、构造法与归谬证明实战训练", textbookRef: "数学论证方法 · Ch.2", xp: 22)
                ],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "fnd.number_algebra",
                title: "初等数理与符号代数",
                subtitle: "Elementary Mathematics & Algebra",
                domain: .foundations,
                tier: .core,
                stage: .middleSchool,
                summary: "掌握函数映射、指数对数、空间几何与基本量化建模工具。",
                keyConcepts: ["函数映射", "代数方程", "几何直观", "量纲分析"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.number_algebra.u1", title: "高次方程消元降次与配方法思想延伸", textbookRef: "初高中数学衔接读本 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "fnd.number_algebra.u2", title: "一元二次不等式穿根法与含参分类讨论", textbookRef: "初高中数学衔接读本 · Ch.2", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.number_algebra.u3", title: "集合子交并补运算与充分必要条件", textbookRef: "人教A版高中必修一 · Ch.1", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.number_algebra.u4", title: "基本均值不等式与柯西不等式初步技巧", textbookRef: "人教A版高中必修一 · Ch.2", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.number_algebra.u5", title: "函数定义域、单调性奇偶性与抽象对称性", textbookRef: "人教A版高中必修一 · Ch.3", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.number_algebra.u6", title: "数学建模与量纲分析验证物理现实公式", textbookRef: "初阶数理建模 · Ch.1", xp: 20)
                ],
                estimatedHours: 18,
                prerequisiteIDs: ["fnd.k6_arithmetic", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "fnd.ms_algebra",
                title: "初中代数：方程与函数初阶",
                subtitle: "Middle School Equations, Inequalities & Functions",
                domain: .foundations,
                tier: .core,
                stage: .middleSchool,
                summary: "建立有理数与实数体系，精通一元一次、二元一次、一元二次方程与正反比例及二次函数图像。",
                keyConcepts: ["实数与整式分式化简", "一元二次方程与韦达定理", "不等式组解法", "一次与二次函数图像"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.ms_algebra.u1", title: "有理数、无理数实数系与绝对值数轴", textbookRef: "人教版初中数学 · 七年级", xp: 18),
                    TechTreeKnowledgeUnit(id: "fnd.ms_algebra.u2", title: "整式乘法公式、因式分解（十字相乘）", textbookRef: "人教版初中数学 · 八年级", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.ms_algebra.u3", title: "分式化简、二次根式性质与混合运算", textbookRef: "人教版初中数学 · 八年级下", xp: 20),
                    TechTreeKnowledgeUnit(id: "fnd.ms_algebra.u4", title: "一元一次与二元一次方程组应用建模", textbookRef: "人教版初中数学 · 七年级下", xp: 20),
                    TechTreeKnowledgeUnit(id: "fnd.ms_algebra.u5", title: "一元二次方程求根公式与韦达根系定理", textbookRef: "人教版初中数学 · 九年级上", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.ms_algebra.u6", title: "一次函数、反比例与二次函数图像最值", textbookRef: "人教版初中数学 · 函数模块", xp: 26)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["fnd.k6_arithmetic", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 22
            ),
            TechTreeNode(
                id: "fnd.ms_plane_geometry",
                title: "初中几何：全等、相似与圆",
                subtitle: "Euclidean Plane Geometry & Proofs",
                domain: .foundations,
                tier: .core,
                stage: .middleSchool,
                summary: "系统学习欧氏平面几何公理演绎：平行线、三角形全等与相似、勾股定理、锐角三角函数与圆幂性质。",
                keyConcepts: ["相交线与平行线判定", "三角形全等与相似模型", "勾股定理与解直角三角形", "圆周角与切线定理"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.ms_plane_geometry.u1", title: "相交线、平行线性质判定与内错同旁角", textbookRef: "人教版初中数学 · 七年级下", xp: 18),
                    TechTreeKnowledgeUnit(id: "fnd.ms_plane_geometry.u2", title: "全等三角形（SSS/SAS/ASA/HL）与角平分线", textbookRef: "人教版初中数学 · 八年级上", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.ms_plane_geometry.u3", title: "平行四边形、矩形菱形正方形判定性质", textbookRef: "人教版初中数学 · 八年级下", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.ms_plane_geometry.u4", title: "勾股定理逆定理与最短路径将军饮马模型", textbookRef: "人教版初中数学 · 几何专题", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.ms_plane_geometry.u5", title: "相似三角形判定与位似变换比例线段", textbookRef: "人教版初中数学 · 九年级下", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.ms_plane_geometry.u6", title: "圆周角垂径定理、切线长与锐角三角函数", textbookRef: "人教版初中数学 · 九年级", xp: 26)
                ],
                estimatedHours: 26,
                prerequisiteIDs: ["fnd.k6_arithmetic", "fnd.critical_logic"],
                isMilestone: true,
                customOrder: 24
            ),
            TechTreeNode(
                id: "fnd.hs_functions_calc",
                title: "高中数学 I：函数、三角与导数",
                subtitle: "High School Functions, Trigonometry & Pre-Calculus",
                domain: .foundations,
                tier: .core,
                stage: .highSchool,
                summary: "贯通指对幂函数、三角恒等变换、解三角形、平面向量以及高中导数单调性极值研究。",
                keyConcepts: ["指对幂函数与零点", "三角恒等变换与正余弦定理", "平面向量数量积", "导数切线与函数单调极值"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.hs_functions_calc.u1", title: "指数函数、对数运算法则与幂函数图像", textbookRef: "人教A版高中必修一 · Ch.4", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.hs_functions_calc.u2", title: "任意角弧度制、同角关系与诱导公式", textbookRef: "人教A版高中必修一 · Ch.5", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.hs_functions_calc.u3", title: "三角恒等变换（和差倍角辅助角）与波形", textbookRef: "人教A版高中必修一 · 三角", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.hs_functions_calc.u4", title: "平面向量线性运算、数量积与正余弦定理", textbookRef: "人教A版高中必修二 · Ch.6", xp: 26),
                    TechTreeKnowledgeUnit(id: "fnd.hs_functions_calc.u5", title: "复数四则运算、共轭与几何模长表示", textbookRef: "人教A版高中必修二 · Ch.7", xp: 20),
                    TechTreeKnowledgeUnit(id: "fnd.hs_functions_calc.u6", title: "瞬时变化率导数、切线及单调极值与零点", textbookRef: "人教A版选择性必修二 · Ch.5", xp: 30)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["fnd.ms_algebra", "fnd.ms_plane_geometry", "fnd.number_algebra"],
                isMilestone: true,
                customOrder: 31
            ),
            TechTreeNode(
                id: "fnd.hs_solid_analytic_geom",
                title: "高中数学 II：立体几何与解析几何",
                subtitle: "3D Geometry, Spatial Vectors & Conic Sections",
                domain: .foundations,
                tier: .core,
                stage: .highSchool,
                summary: "以空间点线面位置关系、空间向量法求解立体角距，并用代数方程统一圆、椭圆、双曲线与抛物线。",
                keyConcepts: ["空间线面平行与垂直", "空间向量建系求角距", "直线与圆位置方程", "圆锥曲线离心率与联立"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.hs_solid_analytic_geom.u1", title: "常见多面体旋转体表面积体积与斜二测", textbookRef: "人教A版高中必修二 · Ch.8", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.hs_solid_analytic_geom.u2", title: "空间点线面平行垂直八大判定性质定理", textbookRef: "人教A版高中必修二 · 立体几何", xp: 26),
                    TechTreeKnowledgeUnit(id: "fnd.hs_solid_analytic_geom.u3", title: "空间向量基底、法向量与二面角线面角", textbookRef: "人教A版选择性必修一 · Ch.1", xp: 28),
                    TechTreeKnowledgeUnit(id: "fnd.hs_solid_analytic_geom.u4", title: "直线斜率距离与圆方程、圆心弦长问题", textbookRef: "人教A版选择性必修一 · Ch.2", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.hs_solid_analytic_geom.u5", title: "椭圆双曲线抛物线定义、标准方程与离心率", textbookRef: "人教A版选择性必修一 · Ch.3", xp: 28),
                    TechTreeKnowledgeUnit(id: "fnd.hs_solid_analytic_geom.u6", title: "直曲联立韦达代换、弦长面积与定点定值", textbookRef: "高中解析几何压轴专题 · Ch.4", xp: 30)
                ],
                estimatedHours: 30,
                prerequisiteIDs: ["fnd.ms_algebra", "fnd.ms_plane_geometry"],
                isMilestone: false,
                customOrder: 33
            ),
            TechTreeNode(
                id: "fnd.hs_comb_prob",
                title: "高中数学 III：数列与概率统计",
                subtitle: "Sequences, Combinatorics & High School Statistics",
                domain: .foundations,
                tier: .core,
                stage: .highSchool,
                summary: "掌握等差等比与递推数列求和、分类分步计数与二项式定理、正态分布与线性回归检验。",
                keyConcepts: ["数列通项与裂项错位求和", "排列组合与二项式定理", "条件概率与超几何二项分布", "最小二乘回归与独立性检验"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.hs_comb_prob.u1", title: "等差与等比数列通项公式与前 n 项和", textbookRef: "人教A版选择性必修二 · Ch.4", xp: 24),
                    TechTreeKnowledgeUnit(id: "fnd.hs_comb_prob.u2", title: "递推数列（构造/累乘）与错位相减裂项", textbookRef: "人教A版选择性必修二 · 数列", xp: 26),
                    TechTreeKnowledgeUnit(id: "fnd.hs_comb_prob.u3", title: "分类加法分步乘法与捆绑插空排列组合", textbookRef: "人教A版选择性必修三 · Ch.6", xp: 26),
                    TechTreeKnowledgeUnit(id: "fnd.hs_comb_prob.u4", title: "二项式定理通项展开与系数赋值技巧", textbookRef: "人教A版选择性必修三 · Ch.6", xp: 22),
                    TechTreeKnowledgeUnit(id: "fnd.hs_comb_prob.u5", title: "全概率贝叶斯公式、二项与超几何分布", textbookRef: "人教A版选择性必修三 · Ch.7", xp: 28),
                    TechTreeKnowledgeUnit(id: "fnd.hs_comb_prob.u6", title: "正态分布、线性回归最小二乘与 χ² 检验", textbookRef: "人教A版选择性必修三 · Ch.8", xp: 24)
                ],
                estimatedHours: 26,
                prerequisiteIDs: ["fnd.ms_algebra", "fnd.number_algebra"],
                isMilestone: false,
                customOrder: 35
            )
        ]
    }

    private static func foundationsAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "fnd.calculus",
                title: "微积分与数学分析",
                subtitle: "Calculus & Mathematical Analysis",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "理解极限、连续变化率、多元偏导与定积分，刻画自然与工程中的连续演化。",
                keyConcepts: ["极限与连续", "导数与梯度", "多元微积分", "级数展开"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.calculus.u1", title: "数列极限 ε-N 严谨定义、洛必达与泰勒公式", textbookRef: "同济高数上册 · Ch.1–Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.calculus.u2", title: "不定积分换元分部与定积分牛顿-莱布尼茨", textbookRef: "同济高数上册 · Ch.4–Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.calculus.u3", title: "广义积分收敛判别与无穷级数傅里叶展开", textbookRef: "同济高数下册 · Ch.12", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.calculus.u4", title: "多元函数全微分、偏导数链式法则与极值", textbookRef: "同济高数下册 · Ch.9", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.calculus.u5", title: "二重积分、三重积分柱球坐标计算变换", textbookRef: "同济高数下册 · Ch.10", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.calculus.u6", title: "格林、高斯散度与斯托克斯曲线曲面积分", textbookRef: "同济高数下册 · Ch.11", xp: 38)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["fnd.hs_functions_calc", "fnd.hs_solid_analytic_geom"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "fnd.linear_algebra",
                title: "线性代数与矩阵论",
                subtitle: "Linear Algebra & Matrix Theory",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "用向量空间、线性变换与特征分解表达高维数据、物理态与神经网络表示。",
                keyConcepts: ["向量空间", "矩阵分解", "特征值与SVD", "正交投影"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.linear_algebra.u1", title: "线性方程组高斯消元、矩阵秩与初等变换", textbookRef: "Strang 线性代数导论 · Ch.1–Ch.3", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.linear_algebra.u2", title: "向量空间、基维数、四大子空间与零空间", textbookRef: "Strang 线性代数导论 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.linear_algebra.u3", title: "正交投影、Gram-Schmidt 与最小二乘解", textbookRef: "Strang 线性代数导论 · Ch.5", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.linear_algebra.u4", title: "行列式几何意义与矩阵特征值特征向量", textbookRef: "Strang 线性代数导论 · Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.linear_algebra.u5", title: "实对称矩阵正交对角化与二次型正定判定", textbookRef: "Strang 线性代数导论 · Ch.7", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.linear_algebra.u6", title: "奇异值分解 SVD 与低秩主成分近似矩阵", textbookRef: "Strang 线性代数导论 · Ch.7+", xp: 36)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["fnd.hs_functions_calc", "fnd.hs_solid_analytic_geom"],
                isMilestone: true,
                customOrder: 40
            ),
            TechTreeNode(
                id: "fnd.prob_stats",
                title: "概率论与数理统计",
                subtitle: "Probability & Mathematical Statistics",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "量化不确定性与随机规律，为机器学习、金融定价、实验设计与社会调研提供核心底座。",
                keyConcepts: ["条件概率", "贝叶斯定理", "中心极限定理", "假设检验"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.prob_stats.u1", title: "概率公理化、条件概率与全概率贝叶斯定理", textbookRef: "概率论与数理统计 · Ch.1", xp: 30),
                    TechTreeKnowledgeUnit(id: "fnd.prob_stats.u2", title: "常见离散与连续分布（泊松/指数/伽马/正态）", textbookRef: "概率论与数理统计 · Ch.2", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.prob_stats.u3", title: "联合分布、协方差矩阵与期望方差性质", textbookRef: "概率论与数理统计 · Ch.3–Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.prob_stats.u4", title: "大数定律（切比雪夫/辛钦）与中心极限定理", textbookRef: "概率论与数理统计 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.prob_stats.u5", title: "矩估计与最大似然估计 MLE 与置信区间", textbookRef: "数理统计 · Ch.6–Ch.7", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.prob_stats.u6", title: "t/F/χ² 假设检验、第一二类错误与 p 值剖析", textbookRef: "数理统计 · Ch.8", xp: 34)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["fnd.hs_comb_prob", "fnd.hs_functions_calc"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "fnd.discrete_math",
                title: "离散数学与图论基础",
                subtitle: "Discrete Mathematics & Graph Theory",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究集合关系、组合计数、数论与图网络结构，支撑计算机算法与社会网络建模。",
                keyConcepts: ["集合论", "图与树", "组合计数", "数论同余"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.discrete_math.u1", title: "一阶谓词逻辑、量词推导与自然演绎证明", textbookRef: "Rosen 离散数学 · Ch.1", xp: 30),
                    TechTreeKnowledgeUnit(id: "fnd.discrete_math.u2", title: "集合、等价关系偏序格与数学归纳递归", textbookRef: "Rosen 离散数学 · Ch.2/5/9", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.discrete_math.u3", title: "生成函数、容斥原理与递推关系求解", textbookRef: "Rosen 离散数学 · Ch.8", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.discrete_math.u4", title: "图与树、欧拉哈密顿回路与平面图四色问题", textbookRef: "Rosen 离散数学 · Ch.10–Ch.11", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.discrete_math.u5", title: "网络流最大流最小割与二分图匹配霍尔定理", textbookRef: "图论算法 · Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.discrete_math.u6", title: "初等数论同余模运算、欧拉定理与布尔代数", textbookRef: "Rosen 离散数学 · Ch.4/12", xp: 32)
                ],
                estimatedHours: 30,
                prerequisiteIDs: ["fnd.hs_comb_prob", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "fnd.diff_equations",
                title: "常微分与偏微分方程",
                subtitle: "Ordinary & Partial Differential Equations",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "建模热传导、波动、流体与动力系统的时空演化规律。",
                keyConcepts: ["常微分动力系统", "拉普拉斯方程", "傅里叶级数", "稳定性分析"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.diff_equations.u1", title: "一阶可分离变量、齐次与常数变易法 ODE", textbookRef: "常微分方程教程 · Ch.1–Ch.2", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.diff_equations.u2", title: "高阶常系数线性方程、特征根与共振特解", textbookRef: "常微分方程教程 · Ch.3", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.diff_equations.u3", title: "拉普拉斯变换求解带初始条件微分方程", textbookRef: "复变与积分变换 · Ch.6", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.diff_equations.u4", title: "线性方程组矩阵指数与相平面奇点稳定性", textbookRef: "动力系统初阶 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.diff_equations.u5", title: "热传导、波动与拉普拉斯三类经典偏微分", textbookRef: "数学物理方程 · Ch.1–Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.diff_equations.u6", title: "分离变量法与本征值 Sturm-Liouville 理论", textbookRef: "数学物理方程 · Ch.4", xp: 36)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["fnd.calculus", "fnd.linear_algebra"],
                isMilestone: false,
                customOrder: 70
            ),
            TechTreeNode(
                id: "fnd.convex_opt",
                title: "数值分析与凸优化",
                subtitle: "Numerical Analysis & Convex Optimization",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究大规模数值求解、梯度下降、拉格朗日对偶与工程最优设计方法。",
                keyConcepts: ["凸集与凸函数", "梯度算法", "KKT条件", "数值稳定性"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.convex_opt.u1", title: "IEEE 754 浮点误差、条件数与数值稳定性", textbookRef: "数值分析 · Ch.1", xp: 28),
                    TechTreeKnowledgeUnit(id: "fnd.convex_opt.u2", title: "LU/QR/Cholesky 与共轭梯度大型方程求解", textbookRef: "数值线性代数 · Ch.3–Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.convex_opt.u3", title: "牛顿法、拟牛顿 BFGS 与步长回溯线搜索", textbookRef: "Boyd 凸优化 · Ch.9", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.convex_opt.u4", title: "凸集凸函数判断、共轭函数与拉格朗日对偶", textbookRef: "Boyd 凸优化 · Ch.2–Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.convex_opt.u5", title: "KKT 最优性必要充分条件与强对偶 Slater", textbookRef: "Boyd 凸优化 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.convex_opt.u6", title: "梯度投影、近端梯度与 ADMM 分布式优化", textbookRef: "Boyd ADMM 专论 · Ch.3", xp: 36)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["fnd.calculus", "fnd.linear_algebra"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "fnd.stochastic_proc",
                title: "随机过程与统计推断",
                subtitle: "Stochastic Processes & Statistical Inference",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握马尔可夫链、布朗运动、极大似然与高维统计推断理论。",
                keyConcepts: ["马尔可夫链", "鞅与布朗运动", "MCMC采样", "非参数估计"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.stochastic_proc.u1", title: "测度论期望直观与鞅（Martingale）停时定理", textbookRef: "随机过程 · Ch.1", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.stochastic_proc.u2", title: "离散与连续时间马尔可夫链平稳分布遍历性", textbookRef: "Ross 随机过程 · Ch.4–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.stochastic_proc.u3", title: "泊松过程、更新理论与排队论 M/M/1 模型", textbookRef: "Ross 随机过程 · Ch.5/7", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.stochastic_proc.u4", title: "布朗运动二次变差与伊藤（Itô）随机积分", textbookRef: "随机微积分 · Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "fnd.stochastic_proc.u5", title: "布莱克-斯科尔斯与伊藤引理 SDE 数值模拟", textbookRef: "随机微积分 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.stochastic_proc.u6", title: "MCMC 吉布斯采样、变分推断 ELBO 与隐马尔可夫", textbookRef: "统计推断进阶 · Ch.8", xp: 38)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["fnd.prob_stats", "fnd.calculus"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "fnd.information_theory",
                title: "信息论与编码基础",
                subtitle: "Information Theory & Coding",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "以香农熵、互信息与信道容量为尺，连接通信传输、压缩算法与统计学习。",
                keyConcepts: ["香农熵", "KL散度", "信道编码", "率失真理论"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.information_theory.u1", title: "香农信息熵、联合熵、条件熵与互信息", textbookRef: "Cover 信息论基础 · Ch.2", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.information_theory.u2", title: "KL 散度、渐近均分性质 AEP 与信源压缩", textbookRef: "Cover 信息论基础 · Ch.3–Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.information_theory.u3", title: "霍夫曼编码、算术编码与 Lempel-Ziv 无损压缩", textbookRef: "数据压缩教程 · Ch.3–Ch.5", xp: 32),
                    TechTreeKnowledgeUnit(id: "fnd.information_theory.u4", title: "离散无记忆信道容量与香农第二编码定理", textbookRef: "Cover 信息论基础 · Ch.7", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.information_theory.u5", title: "高斯信道香农-哈特利公式与速率失真理论", textbookRef: "Cover 信息论基础 · Ch.9–Ch.10", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.information_theory.u6", title: "线性分组码、汉明码、LDPC 与极化 Polar 码", textbookRef: "现代纠错编码 · Ch.5", xp: 36)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["fnd.prob_stats", "fnd.discrete_math"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "fnd.game_theory",
                title: "博弈论与决策科学",
                subtitle: "Game Theory & Decision Science",
                domain: .foundations,
                tier: .specialization,
                stage: .undergraduate,
                summary: "分析多方理性互动、纳什均衡、拍卖激励与不确定环境下的最优决策。",
                keyConcepts: ["纳什均衡", "子博弈精炼", "机制设计", "期望效用"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.game_theory.u1", title: "标准式博弈、严格劣策略剔除与纳什均衡", textbookRef: "Osborne 博弈论教程 · Ch.2", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.game_theory.u2", title: "混合策略纳什均衡存在性与极大极小零和定理", textbookRef: "Osborne 博弈论教程 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.game_theory.u3", title: "扩展式动态博弈、逆向归纳与子博弈精炼", textbookRef: "Osborne 博弈论教程 · Ch.5–Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.game_theory.u4", title: "无限次重复博弈无名氏定理与声誉惩罚", textbookRef: "高级博弈论 · Ch.8", xp: 34),
                    TechTreeKnowledgeUnit(id: "fnd.game_theory.u5", title: "不完全信息贝叶斯纳什均衡与信号传递 Spence", textbookRef: "Fudenberg 博弈论 · Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.game_theory.u6", title: "Vickrey-Clarke-Groves (VCG) 拍卖与机制设计", textbookRef: "算法博弈论 · Ch.9", xp: 36)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["fnd.prob_stats", "fnd.discrete_math"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "fnd.complex_systems",
                title: "复杂系统与非线性科学",
                subtitle: "Complex Systems & Nonlinear Dynamics",
                domain: .foundations,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "探索混沌分岔、涌现现象、无标度网络与自组织临界性等跨学科统一规律。",
                keyConcepts: ["混沌与吸引子", "涌现行为", "网络级联", "多主体仿真"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.complex_systems.u1", title: "非线性分岔（鞍结/叉式/Hopf）与洛伦兹混沌", textbookRef: "Strogatz 非线性动力学 · Ch.3/8", xp: 40),
                    TechTreeKnowledgeUnit(id: "fnd.complex_systems.u2", title: "李雅普诺夫指数、奇异吸引子与分形维数", textbookRef: "Strogatz 非线性动力学 · Ch.10–Ch.12", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.complex_systems.u3", title: "耦合振子 Kuramoto 同步模型与自组织临界", textbookRef: "复杂性科学导论 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.complex_systems.u4", title: "小世界网络与无标度幂律优先连接演化模型", textbookRef: "网络科学导论 · Ch.3–Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.complex_systems.u5", title: "元胞自动机、主方程与基于智能体 ABM 仿真", textbookRef: "复杂适应系统 · Ch.6", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.complex_systems.u6", title: "伊辛模型平均场、重整化群与宏观涌现相变", textbookRef: "统计物理进阶 · Ch.7", xp: 42)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["fnd.diff_equations", "fnd.stochastic_proc"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "fnd.causal_inference",
                title: "因果推断与反事实建模",
                subtitle: "Causal Inference & Counterfactuals",
                domain: .foundations,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "超越相关性统计，利用结构因果图与潜在结果框架识别干预效应与政策因果链。",
                keyConcepts: ["有向无环因果图", "do算子", "工具变量", "双重稳健估计"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.causal_inference.u1", title: "鲁宾潜在结果框架与随机对照实验 ATE 估计", textbookRef: "Imbens 因果推断 · Ch.1–Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.causal_inference.u2", title: "Pearl 结构因果模型 SCM、d-分离与后门准则", textbookRef: "Pearl 因果论 · Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "fnd.causal_inference.u3", title: "前门准则、工具变量 IV 与局部平均处理效应", textbookRef: "Mostly Harmless Econometrics · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.causal_inference.u4", title: "断点回归（RDD）与合成控制法反事实构建", textbookRef: "因果推断实证教材 · Ch.6/10", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.causal_inference.u5", title: "双重差分 DID 多期交错偏误与事件研究法", textbookRef: "计量前沿综述 · DID", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.causal_inference.u6", title: "双重稳健估计与 Double/Debiased ML 异质效应", textbookRef: "因果机器学习专论 · Ch.4", xp: 40)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["fnd.stochastic_proc", "fnd.game_theory"],
                isMilestone: true,
                customOrder: 130
            ),
            TechTreeNode(
                id: "fnd.algebraic_topology",
                title: "拓扑数据分析与几何方法",
                subtitle: "Topological Data Analysis & Geometry",
                domain: .foundations,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "利用持续同调与流形几何提取高维复杂数据集中的稳健拓扑结构。",
                keyConcepts: ["持续同调", "单纯复形", "黎曼流形", "谱图几何"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.algebraic_topology.u1", title: "拓扑空间同胚、紧致性、连通性与商空间粘合", textbookRef: "Munkres 拓扑学 · Ch.2–Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "fnd.algebraic_topology.u2", title: "基本群同伦与 Seifert-van Kampen 覆盖空间", textbookRef: "Hatcher 代数拓扑 · Ch.1", xp: 42),
                    TechTreeKnowledgeUnit(id: "fnd.algebraic_topology.u3", title: "单纯同调与奇异同调群及贝蒂数 Betti 拓扑不变量", textbookRef: "Hatcher 代数拓扑 · Ch.2", xp: 42),
                    TechTreeKnowledgeUnit(id: "fnd.algebraic_topology.u4", title: "德拉姆上同调微分形式与流形 Stokes 统一", textbookRef: "Bott-Tu 代数拓扑中的微分形式", xp: 42),
                    TechTreeKnowledgeUnit(id: "fnd.algebraic_topology.u5", title: "持续同调（Persistent Homology）与拓扑条形码", textbookRef: "计算拓扑学 · Ch.7", xp: 40),
                    TechTreeKnowledgeUnit(id: "fnd.algebraic_topology.u6", title: "流形黎曼度量、联络曲率与信息几何 Fisher 度量", textbookRef: "黎曼几何与信息几何", xp: 44)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["fnd.linear_algebra", "fnd.discrete_math", "fnd.convex_opt"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "fnd.bayesian_decision",
                title: "贝叶斯推理与最优控制",
                subtitle: "Bayesian Inference & Optimal Control",
                domain: .foundations,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "融合变分推断、随机最优控制与信息理论，构建自适应不确定性决策体系。",
                keyConcepts: ["变分推断", "卡尔曼平滑", "HJB方程", "主动学习"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.bayesian_decision.u1", title: "贝叶斯决策损失函数、共轭先验与后验推断", textbookRef: "Bishop PRML / Murphy PML", xp: 36),
                    TechTreeKnowledgeUnit(id: "fnd.bayesian_decision.u2", title: "高斯过程回归内核函数、不确定性定量传播", textbookRef: "Rasmussen 高斯过程 · Ch.2", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.bayesian_decision.u3", title: "卡尔曼滤波、扩展/无迹卡尔曼与粒子滤波定位", textbookRef: "Probabilistic Robotics · Ch.3–Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "fnd.bayesian_decision.u4", title: "马尔可夫决策过程 MDP 与 Bellman 最优方程", textbookRef: "Bertsekas 动态规划与最优控制", xp: 40),
                    TechTreeKnowledgeUnit(id: "fnd.bayesian_decision.u5", title: "庞特里亚金极大值原理与 LQR 线性二次调节器", textbookRef: "现代最优控制理论 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "fnd.bayesian_decision.u6", title: "汤普森采样、多臂老虎机遗憾界与贝叶斯优化", textbookRef: "主动学习与序列决策 · Ch.6", xp: 38)
                ],
                estimatedHours: 45,
                prerequisiteIDs: ["fnd.convex_opt", "fnd.information_theory", "fnd.stochastic_proc"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "fnd.horizon_unity",
                title: "数理统一与公理化极限",
                subtitle: "Horizon: Foundations of Mathematics & Formal Limits",
                domain: .foundations,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "站立于形式逻辑与现代数学最外层：哥德尔不完备定理、纲领合流、随机复杂系统与因果决策统一视图。",
                keyConcepts: ["哥德尔不完备性与可判定性边界", "朗兰兹纲领跨分支对偶直觉", "复杂系统相变与信息极限", "已知数理形式化边界总览"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.horizon_unity.u1", title: "一阶逻辑完备性 vs 哥德尔第一/第二不完备定理", textbookRef: "元数学与数理逻辑 · Ch.6", xp: 46),
                    TechTreeKnowledgeUnit(id: "fnd.horizon_unity.u2", title: "可计算性 Church-Turing 论题与归约不可判定边疆", textbookRef: "计算理论导引 · Ch.4–Ch.5", xp: 44),
                    TechTreeKnowledgeUnit(id: "fnd.horizon_unity.u3", title: "概率-信息-热力学自由能最小化跨学科对偶", textbookRef: "自由能原理与信息热力学", xp: 46),
                    TechTreeKnowledgeUnit(id: "fnd.horizon_unity.u4", title: "范畴论函子、自然变换与现代数学结构大统一视角", textbookRef: "Awodey 范畴论 · Ch.1–Ch.7", xp: 48),
                    TechTreeKnowledgeUnit(id: "fnd.horizon_unity.u5", title: "朗兰兹纲领在数论与表示论中的宏观映射图景", textbookRef: "现代数学前沿纵览", xp: 48),
                    TechTreeKnowledgeUnit(id: "fnd.horizon_unity.u6", title: "人类已知公理化形式系统边界的未决核心问题集", textbookRef: "希尔伯特/千禧年未解难题档案", xp: 46)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["fnd.complex_systems", "fnd.causal_inference", "fnd.algebraic_topology", "fnd.bayesian_decision"],
                isMilestone: true,
                customOrder: 195
            )
        ]
    }

    // MARK: - 2. 信息计算与人工智能 (22 nodes)
    private static func computingAIK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "cmp.computational_thinking",
                title: "计算思维与数字素养",
                subtitle: "Computational Thinking & Digital Literacy",
                domain: .computingAI,
                tier: .literacy,
                stage: .elementary,
                summary: "理解抽象分解、模式识别、二进制编码与现代信息社会的基础运作方式。",
                keyConcepts: ["问题分解", "抽象层次", "二进制编码", "自动化思维"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.computational_thinking.u1", title: "问题抽象建模：剥离无关细节提炼核心对象属性", textbookRef: "计算思维导论 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.computational_thinking.u2", title: "分治拆解：将复杂任务逐层分解为独立子过程", textbookRef: "计算思维导论 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.computational_thinking.u3", title: "模式识别与复用：从重复现象归纳通用规律", textbookRef: "计算思维导论 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.computational_thinking.u4", title: "流程图、伪代码规范表达与状态机思维", textbookRef: "计算思维导论 · Ch.4", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.computational_thinking.u5", title: "逻辑真假判断、真值组合与布尔开关原理", textbookRef: "编码的奥秘 · Ch.11", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.computational_thinking.u6", title: "算法效率直觉：线性查找 vs 折半查找步骤对比", textbookRef: "算法图解 · Ch.1", xp: 20)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "cmp.k6_digital_spark",
                title: "小学信息科技：数字生活与图形编程",
                subtitle: "K1–K6 Digital Literacy & Block Coding",
                domain: .computingAI,
                tier: .literacy,
                stage: .elementary,
                summary: "认识软硬件组成、汉字输入与文件管理、网络安全常识，并通过图形化积木理解顺序、循环与分支逻辑。",
                keyConcepts: ["硬件外设与文件系统", "数字身份与网络反诈隐私", "图形化积木事件循环", "简单调试与拆解任务"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.k6_digital_spark.u1", title: "电脑主机外设、键盘指法盲打与文件夹树整理", textbookRef: "小学信息科技 · 三年级", xp: 14),
                    TechTreeKnowledgeUnit(id: "cmp.k6_digital_spark.u2", title: "图文排版、演示文稿制作与在线协同文档", textbookRef: "小学信息科技 · 四年级", xp: 16),
                    TechTreeKnowledgeUnit(id: "cmp.k6_digital_spark.u3", title: "数字身份隐私保护、强密码与识别网络诈骗", textbookRef: "小学信息科技 · 网络安全", xp: 16),
                    TechTreeKnowledgeUnit(id: "cmp.k6_digital_spark.u4", title: "图形化积木顺序执行、循环重复与事件响应", textbookRef: "小学信息科技 · Scratch 启蒙", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.k6_digital_spark.u5", title: "条件判断分支与积木广播制作互动小游戏", textbookRef: "小学信息科技 · 逻辑构建", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.k6_digital_spark.u6", title: "发现程序 Bug、单步调试与拆解日常算法步骤", textbookRef: "小学信息科技 · 思维实践", xp: 18)
                ],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 205
            ),
            TechTreeNode(
                id: "cmp.programming_basics",
                title: "程序设计基础与范式",
                subtitle: "Programming Fundamentals & Paradigms",
                domain: .computingAI,
                tier: .core,
                stage: .middleSchool,
                summary: "掌握变量控制流、函数递归、面向对象与函数式思维，能够编写模块化程序。",
                keyConcepts: ["类型系统", "递归与迭代", "模块化封装", "调试测试"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.programming_basics.u1", title: "函数一等公民、闭包作用域与递归调用栈帧", textbookRef: "SICP / 程序设计方法 · Ch.1", xp: 24),
                    TechTreeKnowledgeUnit(id: "cmp.programming_basics.u2", title: "面向对象类与接口、组合优于继承原则", textbookRef: "现代程序设计范式 · Ch.3", xp: 24),
                    TechTreeKnowledgeUnit(id: "cmp.programming_basics.u3", title: "函数式 map/filter/reduce 与不可变数据流", textbookRef: "现代程序设计范式 · Ch.5", xp: 24),
                    TechTreeKnowledgeUnit(id: "cmp.programming_basics.u4", title: "异常处理、Result 错误传播与资源自动释放", textbookRef: "工程编程规范 · Ch.4", xp: 22),
                    TechTreeKnowledgeUnit(id: "cmp.programming_basics.u5", title: "单元测试断言、边界用例驱动设计与调试器", textbookRef: "工程编程规范 · Ch.6", xp: 22),
                    TechTreeKnowledgeUnit(id: "cmp.programming_basics.u6", title: "Git 版本控制分支合并与模块职责划分规范", textbookRef: "软件工具与协同 · Ch.2", xp: 20)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["cmp.k6_digital_spark", "cmp.computational_thinking"],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "cmp.ms_python_info",
                title: "初中信息技术：Python 与算法初体验",
                subtitle: "Middle School Python, Web Basics & Data",
                domain: .computingAI,
                tier: .core,
                stage: .middleSchool,
                summary: "从积木过渡到 Python 文本代码，掌握变量列表字典、HTML/CSS 网页结构及二进制/ASCII 编码原理。",
                keyConcepts: ["Python 流程控制与函数", "列表字典枚举查表", "二进制与音视频图像编码", "HTML/CSS 静态网页基础"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.ms_python_info.u1", title: "Python 变量类型、输入输出与格式化字符串", textbookRef: "初中信息技术 · Python 初阶", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.ms_python_info.u2", title: "条件分支 if-elif-else 与 for/while 循环累加", textbookRef: "初中信息技术 · 控制流", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.ms_python_info.u3", title: "列表字典元组操作与函数 def 参数返回抽象", textbookRef: "初中信息技术 · 复合数据", xp: 22),
                    TechTreeKnowledgeUnit(id: "cmp.ms_python_info.u4", title: "进制转换：二进制、八/十六进制与 ASCII/UTF-8", textbookRef: "初中信息技术 · 编码原理", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.ms_python_info.u5", title: "HTML5 标签语义结构与 CSS 盒模型页面排版", textbookRef: "初中 Web 前端基础 · Ch.1–Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.ms_python_info.u6", title: "调用海龟画图与标准库解决数学生活实用问题", textbookRef: "初中 Python 综合项目", xp: 20)
                ],
                estimatedHours: 20,
                prerequisiteIDs: ["cmp.k6_digital_spark", "cmp.computational_thinking"],
                isMilestone: false,
                customOrder: 222
            ),
            TechTreeNode(
                id: "cmp.ms_digital_media",
                title: "初中数据表格、音视频与物联网",
                subtitle: "Spreadsheets, Multimedia & IoT Sensors",
                domain: .computingAI,
                tier: .core,
                stage: .middleSchool,
                summary: "掌握电子表格公式分析与可视化、矢量/位图媒体处理，以及单片机传感器采集控制基础。",
                keyConcepts: ["表格函数过滤与图表", "位图分辨率与无损压缩概念", "单片机 GPIO 与温湿度传感", "局域网路由器与 IP 寻址"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.ms_digital_media.u1", title: "电子表格 SUMIF/VLOOKUP 函数与透视表可视化", textbookRef: "初中数据处理与分析 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.ms_digital_media.u2", title: "位图像素深度、采样率与 JPEG/PNG 压缩对比", textbookRef: "多媒体技术基础 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "cmp.ms_digital_media.u3", title: "矢量图形贝塞尔锚点与数字音视频轨道剪辑", textbookRef: "多媒体技术基础 · Ch.4", xp: 16),
                    TechTreeKnowledgeUnit(id: "cmp.ms_digital_media.u4", title: "开源单片机（micro:bit/Arduino）数字模拟引脚", textbookRef: "初中物联网实验手册 · Ch.1", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.ms_digital_media.u5", title: "光敏/温湿度/超声波传感器数据采集与舵机响应", textbookRef: "初中物联网实验手册 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.ms_digital_media.u6", title: "家庭局域网 Wi-Fi、路由器 NAT 与 IP/DNS 解析常识", textbookRef: "初中网络技术 · Ch.2", xp: 18)
                ],
                estimatedHours: 16,
                prerequisiteIDs: ["cmp.k6_digital_spark", "cmp.computational_thinking"],
                isMilestone: false,
                customOrder: 225
            ),
            TechTreeNode(
                id: "cmp.hs_data_info_sys",
                title: "高中信息 I：数据编码与信息系统架构",
                subtitle: "High School Data Representation & Info Systems",
                domain: .computingAI,
                tier: .core,
                stage: .highSchool,
                summary: "理解高中信息必修一核心：大数据的特征、C/S 与 B/S 信息系统架构、RFID/传感网络与信息安全加密。",
                keyConcepts: ["采样量化与模数转换", "关系表与 SQL 初阶检索", "C/S 与 B/S 信息系统搭建", "对称与非对称密码常识"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.hs_data_info_sys.u1", title: "模数转换 ADC：声波/图像采样量化编码体积计算", textbookRef: "高中信息必修一 · Ch.2", xp: 22),
                    TechTreeKnowledgeUnit(id: "cmp.hs_data_info_sys.u2", title: "大数据体量多源高速低价值密度与隐私脱敏", textbookRef: "高中信息必修一 · 大数据", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.hs_data_info_sys.u3", title: "信息系统五要素：硬件、软件、数据、网络与人", textbookRef: "高中信息必修二 · Ch.1", xp: 20),
                    TechTreeKnowledgeUnit(id: "cmp.hs_data_info_sys.u4", title: "C/S 与 B/S 架构及物联网传感-传输-应用三层", textbookRef: "高中信息必修二 · Ch.2–Ch.3", xp: 24),
                    TechTreeKnowledgeUnit(id: "cmp.hs_data_info_sys.u5", title: "关系数据库表结构设计、主键外键与基础 SQL", textbookRef: "高中信息选择性必修 · 数据管理", xp: 24),
                    TechTreeKnowledgeUnit(id: "cmp.hs_data_info_sys.u6", title: "信息系统防火墙、对称/非对称加密与数字签名", textbookRef: "高中信息必修二 · Ch.4", xp: 24)
                ],
                estimatedHours: 22,
                prerequisiteIDs: ["cmp.ms_python_info", "cmp.ms_digital_media"],
                isMilestone: false,
                customOrder: 232
            ),
            TechTreeNode(
                id: "cmp.hs_algo_prog",
                title: "高中信息 II：递归、排序搜索与智能初步",
                subtitle: "High School Algorithms, Recursion & AI Basics",
                domain: .computingAI,
                tier: .core,
                stage: .highSchool,
                summary: "掌握二分查找、冒泡/快排、栈队列、递归分治与穷举优化，直观认识决策树、KNN 与神经网络雏形。",
                keyConcepts: ["线性表栈与队列应用", "二分查找与基础排序复杂度", "递归与分治回溯思想", "KNN 与线性分类直观"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.hs_algo_prog.u1", title: "一维/二维数组模拟与字符串模式基础处理", textbookRef: "高中信息选择性必修一 · Ch.1", xp: 22),
                    TechTreeKnowledgeUnit(id: "cmp.hs_algo_prog.u2", title: "栈（括号匹配/表达式）与队列（广度模拟）结构", textbookRef: "高中信息选择性必修一 · Ch.2", xp: 24),
                    TechTreeKnowledgeUnit(id: "cmp.hs_algo_prog.u3", title: "冒泡/选择/插入/快速排序过程与时间复杂度 O", textbookRef: "高中信息选择性必修一 · Ch.4", xp: 26),
                    TechTreeKnowledgeUnit(id: "cmp.hs_algo_prog.u4", title: "有序序列对半二分查找与枚举剪枝优化", textbookRef: "高中信息选择性必修一 · Ch.4+", xp: 24),
                    TechTreeKnowledgeUnit(id: "cmp.hs_algo_prog.u5", title: "递归调用树、斐波那契记忆化与动态规划初识", textbookRef: "高中算法进阶 · Ch.3", xp: 26),
                    TechTreeKnowledgeUnit(id: "cmp.hs_algo_prog.u6", title: "决策树分裂、K 近邻 KNN 与多层感知机初步认识", textbookRef: "高中人工智能初步 · Ch.2", xp: 24)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["cmp.ms_python_info", "cmp.programming_basics", "fnd.ms_algebra"],
                isMilestone: true,
                customOrder: 234
            )
        ]
    }

    private static func computingAIAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "cmp.data_algo",
                title: "数据结构与经典算法",
                subtitle: "Data Structures & Algorithms",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握树图哈希、动态规划与复杂度分析，训练高效计算与问题建模能力。",
                keyConcepts: ["时空复杂度", "图遍历与最短路", "动态规划", "平衡树与索引"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.data_algo.u1", title: "渐近分析 O/Ω/Θ、主定理分析与摊还复杂度", textbookRef: "CLRS 算法导论 · Ch.2–Ch.4/17", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.data_algo.u2", title: "散列表冲突解决、红黑平衡树与并查集压缩", textbookRef: "CLRS 算法导论 · Ch.11/13/21", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.data_algo.u3", title: "分治归并、堆优先队列与线性时间桶/基数排序", textbookRef: "CLRS 算法导论 · Ch.6–Ch.8", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.data_algo.u4", title: "动态规划最优子结构、背包 LIS/LCS 与区间 DP", textbookRef: "CLRS 算法导论 · Ch.15", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.data_algo.u5", title: "贪心选择性质、Dijkstra/Bellman-Ford 与最小生成树", textbookRef: "CLRS 算法导论 · Ch.16/22–24", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.data_algo.u6", title: "KMP 字符串匹配、前缀树与 NP 完全规约初步", textbookRef: "CLRS 算法导论 · Ch.32/34", xp: 38)
                ],
                estimatedHours: 45,
                prerequisiteIDs: ["cmp.hs_algo_prog", "fnd.hs_comb_prob"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "cmp.arch_os",
                title: "计算机体系结构与操作系统",
                subtitle: "Computer Architecture & Operating Systems",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "贯通指令流水线、内存层次、进程线程调度、并发锁与虚拟化底层机制。",
                keyConcepts: ["指令集与缓存", "虚拟内存", "并发调度", "文件系统"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.arch_os.u1", title: "布尔门组合时序电路、RISC-V 五级流水线与冒险", textbookRef: "CS:APP + 计算机组成 Hennessy-Patterson", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.arch_os.u2", title: "局部性原理、高速缓存 Cache 组相联与缓存行优化", textbookRef: "CS:APP · Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.arch_os.u3", title: "虚拟内存页表、TLB、缺页中断与写时复制 COW", textbookRef: "OSTEP 操作系统导论 · Ch.18–Ch.22", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.arch_os.u4", title: "进程线程切换、互斥锁条件变量、死锁预防与无锁 CAS", textbookRef: "OSTEP 操作系统导论 · Ch.26–Ch.32", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.arch_os.u5", title: "文件系统 inode、日志崩溃一致性 Journaling 与 NVMe", textbookRef: "OSTEP 操作系统导论 · Ch.39–Ch.42", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.arch_os.u6", title: "CPU 调度（CFS/MLFQ）、系统调用中断与容器 cgroup", textbookRef: "操作系统工程实践 · Ch.5", xp: 36)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["cmp.hs_data_info_sys", "eng.hs_control_electronic"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "cmp.databases",
                title: "数据库系统与事务处理",
                subtitle: "Database Systems & Transactions",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "理解关系代数、B+树索引、查询优化、ACID 事务隔离与列式存储引擎。",
                keyConcepts: ["关系模型", "B+树索引", "MVCC隔离", "SQL查询优化"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.databases.u1", title: "关系代数、规范化 1NF–BCNF 与复杂 SQL 窗口分析", textbookRef: "Database System Concepts · Ch.2–Ch.7", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.databases.u2", title: "B+ 树聚簇索引页分裂、LSM-Tree 与缓冲池管理", textbookRef: "CMU 15-445 · Storage & Indexing", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.databases.u3", title: "排序归并哈希连接 Join 与基于代价的查询优化器", textbookRef: "CMU 15-445 · Query Optimization", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.databases.u4", title: "ACID 事务、两阶段锁 2PL 与多版本并发控制 MVCC", textbookRef: "CMU 15-445 · Concurrency Control", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.databases.u5", title: "ARIES 预写日志 WAL（Undo/Redo）崩溃恢复协议", textbookRef: "CMU 15-445 · Recovery", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.databases.u6", title: "列式 OLAP 向量化执行与全文倒排/向量近似索引", textbookRef: "现代数据引擎 · OLAP & VectorDB", xp: 36)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["cmp.hs_data_info_sys", "cmp.hs_algo_prog"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "cmp.networks",
                title: "计算机网络与通信协议",
                subtitle: "Computer Networks & Protocols",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "剖析 TCP/IP 协议栈、拥塞控制、DNS/HTTP3 与现代加密网络传输。",
                keyConcepts: ["分层协议栈", "TCP拥塞控制", "路由转发", "TLS握手"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.networks.u1", title: "OSI 与 TCP/IP 五层分装、DNS 迭代与 HTTP/2/3", textbookRef: "Kurose 自顶向下计算机网络 · Ch.1–Ch.2", xp: 32),
                    TechTreeKnowledgeUnit(id: "cmp.networks.u2", title: "TCP 可靠传输 ARQ、三次握手四次挥手与时延 RTT", textbookRef: "Kurose 自顶向下计算机网络 · Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.networks.u3", title: "TCP 拥塞控制（AIMD/CUBIC/BBR）与 QUIC 无队头阻塞", textbookRef: "Kurose 自顶向下计算机网络 · Ch.3+", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.networks.u4", title: "IPv4/IPv6 CIDR 掩码划分、DHCP 与 NAT 穿透机制", textbookRef: "Kurose 自顶向下计算机网络 · Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "cmp.networks.u5", title: "链路状态 OSPF、距离矢量与全球 BGP 自治域路由", textbookRef: "Kurose 自顶向下计算机网络 · Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.networks.u6", title: "以太网交换机 ARP 自学习与 Wi-Fi CSMA/CA 无线接入", textbookRef: "Kurose 自顶向下计算机网络 · Ch.6–Ch.7", xp: 32)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["cmp.hs_data_info_sys", "cmp.hs_algo_prog"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "cmp.software_eng",
                title: "软件工程与系统架构",
                subtitle: "Software Engineering & Architecture",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握领域驱动设计、解耦边界、自动化测试矩阵与持续集成演进实践。",
                keyConcepts: ["领域建模", "异步并发架构", "契约测试", "可观测性"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.software_eng.u1", title: "需求领域建模 DDD、敏捷迭代与用户故事验收准则", textbookRef: "软件工程实践 · Ch.2–Ch.4", xp: 30),
                    TechTreeKnowledgeUnit(id: "cmp.software_eng.u2", title: "SOLID 原则、经典设计模式与反腐层模块化架构", textbookRef: "Clean Architecture · Ch.7–Ch.22", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.software_eng.u3", title: "类型驱动设计、契约测试与并发异步结构化取消", textbookRef: "现代系统设计 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.software_eng.u4", title: "CI/CD 自动化测试金字塔、蓝绿发布与金丝雀回滚", textbookRef: "持续交付 · Ch.5–Ch.10", xp: 32),
                    TechTreeKnowledgeUnit(id: "cmp.software_eng.u5", title: "可观测性（Metrics/Logging/Tracing）与 SLO 错误预算", textbookRef: "Google SRE 手册 · Ch.4–Ch.12", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.software_eng.u6", title: "代码审查、技术债度量与高性能低停顿性能剖析", textbookRef: "性能工程 · Profiling & Latency", xp: 34)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["cmp.data_algo", "cmp.databases"],
                isMilestone: false,
                customOrder: 70
            ),
            TechTreeNode(
                id: "cmp.distributed_sys",
                title: "分布式系统与云原生架构",
                subtitle: "Distributed Systems & Cloud Native",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "解决多节点共识（Raft/Paxos）、分片容错、弹性伸缩与海量高并发存储。",
                keyConcepts: ["CAP与PACELC", "Raft共识算法", "分布式事务", "容器编排"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.distributed_sys.u1", title: "逻辑时钟 Lamport、向量时钟与 FLP 不可能性定理", textbookRef: "MIT 6.824 / DDIA · Ch.8", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.distributed_sys.u2", title: "Paxos 与 Raft 领导选举、日志复制及成员变更安全", textbookRef: "MIT 6.824 · Raft Lab", xp: 42),
                    TechTreeKnowledgeUnit(id: "cmp.distributed_sys.u3", title: "一致哈希分片、Quorum NWR 读写仲裁与 Gossip 传播", textbookRef: "DDIA · Ch.5–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.distributed_sys.u4", title: "分布式事务 2PC/3PC、TCC、Saga 与全局时钟 Spanner", textbookRef: "DDIA · Ch.7/9", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.distributed_sys.u5", title: "流批一体事件窗口水印 Watermark 与有状态 Exactly-Once", textbookRef: "Streaming Systems · Ch.2–Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.distributed_sys.u6", title: "Kubernetes 声明式控制循环、服务网格与熔断限流", textbookRef: "云原生架构 · Ch.4–Ch.8", xp: 36)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["cmp.arch_os", "cmp.networks", "cmp.databases"],
                isMilestone: true,
                customOrder: 80
            ),
            TechTreeNode(
                id: "cmp.cybersecurity",
                title: "网络安全与现代密码学",
                subtitle: "Cybersecurity & Cryptography",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握对称非对称加密、零知识证明、内存安全防护与威胁建模攻防体系。",
                keyConcepts: ["公私钥密码", "零知识证明", "权限边界审计", "侧信道防御"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.cybersecurity.u1", title: "对称加密 AES-GCM 模式与公钥密码 RSA/ECC/DH 交换", textbookRef: "现代密码学 Katz-Lindell · Ch.3–Ch.11", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.cybersecurity.u2", title: "安全散列 SHA-256/3、HMAC 与 PKI 证书链 TLS 1.3", textbookRef: "网络安全基础 · Ch.4–Ch.7", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.cybersecurity.u3", title: "零知识证明直观、后量子格密码与区块链共识安全", textbookRef: "现代密码应用专题", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.cybersecurity.u4", title: "内存安全漏洞：栈溢出、UAF、ROP 与 ASLR/CFI 缓解", textbookRef: "二进制软件安全 · Ch.3–Ch.6", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.cybersecurity.u5", title: "Web 安全：SQL 注入、XSS/CSRF、OAuth2/OIDC 鉴权越权", textbookRef: "Web 安全深度剖析 · Ch.2–Ch.8", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.cybersecurity.u6", title: "威胁建模 STRIDE、渗透测试框架与零信任纵深防御", textbookRef: "安全架构工程 · Ch.6", xp: 34)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["cmp.networks", "fnd.discrete_math", "cmp.arch_os"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "cmp.machine_learning",
                title: "机器学习与统计学习理论",
                subtitle: "Machine Learning & Statistical Learning",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "系统掌握监督/无监督学习、核方法、集成树模型、泛化界与特征工程。",
                keyConcepts: ["偏差方差权衡", "支持向量机", "梯度提升树", "交叉验证"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.machine_learning.u1", title: "经验风险最小化、过拟合与 VC 维/Rademacher 泛化界", textbookRef: "统计学习方法 · Ch.1–Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.machine_learning.u2", title: "线性/逻辑回归、L1/L2 正则与广义线性模型推导", textbookRef: "PRML · Ch.3–Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.machine_learning.u3", title: "支持向量机 SVM 核技巧、对偶问题与 SMO 算法", textbookRef: "统计学习方法 · Ch.7", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.machine_learning.u4", title: "决策树剪枝、Random Forest 与 GBDT/XGBoost 二阶梯度", textbookRef: "集成学习专论 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.machine_learning.u5", title: "K-Means、EM 高斯混合期望最大化与 PCA/UMAP 降维", textbookRef: "PRML · Ch.9/12", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.machine_learning.u6", title: "交叉验证严谨评估、类别不平衡与贝叶斯超参调优", textbookRef: "机器学习工程实践 · Ch.5", xp: 34)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["cmp.data_algo", "fnd.linear_algebra", "fnd.prob_stats"],
                isMilestone: true,
                customOrder: 100
            ),
            TechTreeNode(
                id: "cmp.graphics_hci",
                title: "计算机图形学与人机交互",
                subtitle: "Computer Graphics & HCI",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "结合光栅化/光线追踪着色管线、Metal/GPU 计算与低延迟触控交互物理建模。",
                keyConcepts: ["PBR着色器", "几何变换", "GPU并行管线", "交互认知负荷"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.graphics_hci.u1", title: "齐次坐标透视投影变换与光栅化抗锯齿 Z-Buffer", textbookRef: "Games101 现代计算机图形学 · Ch.3–Ch.7", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.graphics_hci.u2", title: "微表面 PBR 基于物理材质、BRDF 与全局光照蒙特卡洛", textbookRef: "PBRT · Ch.5/8/13", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.graphics_hci.u3", title: "BVH 空间加速结构与路径追踪光线求交降噪", textbookRef: "PBRT · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.graphics_hci.u4", title: "Bézier/B 样条曲面、网格细分与 GPU 着色器管线", textbookRef: "Games101 · Ch.10–Ch.14", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.graphics_hci.u5", title: "Fitts 定律、视觉认知负荷、动效弹簧力学与无障碍", textbookRef: "人机交互设计原理 · Ch.3–Ch.8", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.graphics_hci.u6", title: "Apple Pencil 触控预测低延迟渲染与直接操纵隐喻", textbookRef: "空间计算与交互工程", xp: 34)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["cmp.data_algo", "fnd.linear_algebra"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "cmp.compilers_lang",
                title: "编译原理与程序设计语言理论",
                subtitle: "Compilers, Type Systems & PL Theory",
                domain: .computingAI,
                tier: .specialization,
                stage: .undergraduate,
                summary: "深入词法分析、上下文无关文法与 LL/LR 语法分析、静态类型推断、SSA 中间表示与目标代码优化。",
                keyConcepts: ["正则/DFA 与 LL(1)/LR(1) 分析", "语义分析与 Hindley-Milner 类型", "SSA 中间代码与寄存器分配", "垃圾回收与运行时系统"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.compilers_lang.u1", title: "词法分析有穷自动机 NFA->DFA 与最小化状态机", textbookRef: "龙书 编译原理 · Ch.3", xp: 34),
                    TechTreeKnowledgeUnit(id: "cmp.compilers_lang.u2", title: "上下文无关文法、消左递归与 LL(1)/LALR(1) 移进归约", textbookRef: "龙书 编译原理 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.compilers_lang.u3", title: "符号表作用域与 Hindley-Milner 多态静态类型推断", textbookRef: "Types & Programming Languages · Ch.22", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.compilers_lang.u4", title: "静态单赋值 SSA IR 构建、支配边界与 φ 函数插入", textbookRef: "SSA Compiler Design · Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.compilers_lang.u5", title: "死代码消除、循环不变量外提与图着色寄存器分配", textbookRef: "龙书 编译原理 · Ch.8–Ch.9", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.compilers_lang.u6", title: "追踪/分代标记清扫 GC 与即时编译器 JIT 分层优化", textbookRef: "虚拟机设计与 GC 手册", xp: 38)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["cmp.data_algo", "cmp.arch_os", "fnd.discrete_math"],
                isMilestone: false,
                customOrder: 255
            ),
            TechTreeNode(
                id: "cmp.deep_learning_llm",
                title: "深度学习与大语言模型",
                subtitle: "Deep Learning & Foundation Models",
                domain: .computingAI,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "深入 Transformer 自注意力机制、分布式预训练、指令微调与长程推理扩展律。",
                keyConcepts: ["Transformer架构", "Scaling Law", "RLHF对齐", "端侧推理量化"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.deep_learning_llm.u1", title: "反向传播自动微分计算图、残差连接与 LayerNorm", textbookRef: "深度学习花书 · Ch.6–Ch.8", xp: 36),
                    TechTreeKnowledgeUnit(id: "cmp.deep_learning_llm.u2", title: "Transformer 自注意力、RoPE 旋转位置编码与 KV Cache", textbookRef: "LLM 架构与系统 · Ch.2", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.deep_learning_llm.u3", title: "大模型 Pre-training Scaling Laws 与 Chinchilla 配比", textbookRef: "LLM 预训练综述", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.deep_learning_llm.u4", title: "SFT 微调、LoRA 低秩适配与 RLHF PPO/DPO 对齐", textbookRef: "LLM 后训练与对齐 · Ch.3–Ch.5", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.deep_learning_llm.u5", title: "FlashAttention 分块融合与分布式张量/流水线并行", textbookRef: "高性能 AI 系统 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "cmp.deep_learning_llm.u6", title: "RAG 检索增强、Tool Calling 智能体与思维链推理", textbookRef: "Agent 与推理系统前沿", xp: 38)
                ],
                estimatedHours: 56,
                prerequisiteIDs: ["cmp.machine_learning", "fnd.convex_opt", "fnd.information_theory"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "cmp.embodied_ai",
                title: "多模态智能与具身智能体",
                subtitle: "Multimodal & Embodied AI",
                domain: .computingAI,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "融合视觉语言表征、世界模型与物理环境闭环规划，赋予智能体真实世界行动力。",
                keyConcepts: ["视觉语言对齐", "世界模型", "强化学习规划", "Sim2Real迁移"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.embodied_ai.u1", title: "CLIP 对比跨模态对齐与 Diffusion 扩散去噪采样", textbookRef: "多模态表征学习 · Ch.2–Ch.4", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.embodied_ai.u2", title: "视觉-语言-动作大模型 VLA 端到端策略架构", textbookRef: "具身智能研究进展", xp: 42),
                    TechTreeKnowledgeUnit(id: "cmp.embodied_ai.u3", title: "三维重建 NeRF/3D Gaussian Splatting 实时渲染", textbookRef: "空间视觉前沿 · Ch.5", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.embodied_ai.u4", title: "视觉里程计 VIO、SLAM 回环与实时语义占据栅格", textbookRef: "视觉 SLAM 十四讲 · Ch.6–Ch.12", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.embodied_ai.u5", title: "模仿学习 Action Chunking 与 Sim-to-Real 域随机化", textbookRef: "机器人操作学习 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "cmp.embodied_ai.u6", title: "长期记忆规划、多智能体通信协同与环境工具使用", textbookRef: "自主智能体系统 · Ch.7", xp: 40)
                ],
                estimatedHours: 52,
                prerequisiteIDs: ["cmp.machine_learning", "cmp.graphics_hci", "cmp.software_eng"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "cmp.quantum_comp",
                title: "量子计算与量子算法",
                subtitle: "Quantum Computing & Algorithms",
                domain: .computingAI,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "探索量子比特门电路、Shor/Grover 加速、量子纠错码与混合变分求解器。",
                keyConcepts: ["量子纠缠门", "Shor大数分解", "表面码纠错", "VQE算法"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.quantum_comp.u1", title: "量子比特布洛赫球面、单/双量子比特纠缠门操作", textbookRef: "Nielsen & Chuang · Ch.1–Ch.4", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.quantum_comp.u2", title: "量子隐形传态、超密编码与 Bell 不等式检验", textbookRef: "Nielsen & Chuang · Ch.1–Ch.2", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.quantum_comp.u3", title: "QFT 量子傅里叶变换、Shor 质因数分解算法", textbookRef: "Nielsen & Chuang · Ch.5", xp: 44),
                    TechTreeKnowledgeUnit(id: "cmp.quantum_comp.u4", title: "Grover 二次加速无序搜索与振幅放大理论极限", textbookRef: "Nielsen & Chuang · Ch.6", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.quantum_comp.u5", title: "退相干噪声模型、表面码 Surface Code 与量子纠错", textbookRef: "Nielsen & Chuang · Ch.10", xp: 44),
                    TechTreeKnowledgeUnit(id: "cmp.quantum_comp.u6", title: "变分量子算法 VQE/QAOA 与 NISQ 混合算力现状", textbookRef: "近期量子计算应用 · Ch.4", xp: 40)
                ],
                estimatedHours: 50,
                prerequisiteIDs: ["cmp.data_algo", "nat.quantum_mech", "fnd.linear_algebra"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "cmp.ai_safety",
                title: "AI 安全、可解释性与对齐",
                subtitle: "AI Safety, Interpretability & Alignment",
                domain: .computingAI,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "研究机械可解释性、幻觉抑制、鲁棒对抗防御与人类价值观对齐工程。",
                keyConcepts: ["机械可解释性", "红队攻防", "价值对齐", "幻觉校验"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.ai_safety.u1", title: "形式化可解释性（Mechanistic Interpretability）电路", textbookRef: "机制可解释性前沿综述", xp: 42),
                    TechTreeKnowledgeUnit(id: "cmp.ai_safety.u2", title: "稀疏自编码器 SAE 拆解大模型多义神经元特征", textbookRef: "单语义性表示分析 · SAE", xp: 42),
                    TechTreeKnowledgeUnit(id: "cmp.ai_safety.u3", title: "越狱攻击鲁棒性、对抗样本红队评估与防护护栏", textbookRef: "AI 安全攻防实践 · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "cmp.ai_safety.u4", title: "奖励黑客（Reward Hacking）与分布外泛化失配", textbookRef: "AI 对齐核心问题 · Concrete Problems", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.ai_safety.u5", title: "监督者可扩展性（Scalable Oversight）与宪法 AI", textbookRef: "可扩展对齐框架 · Ch.5", xp: 40),
                    TechTreeKnowledgeUnit(id: "cmp.ai_safety.u6", title: "系统能力危险评估（CBRN/自主失控）与算力治理", textbookRef: "前沿模型安全评估规范", xp: 38)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["cmp.machine_learning", "cmp.cybersecurity", "hum.ethics_phil"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "cmp.horizon_agi_limits",
                title: "计算理论边界与通用智能前沿",
                subtitle: "Horizon: Computability, P vs NP & Frontier Intelligence",
                domain: .computingAI,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "直面计算可判定极限（停机问题、P vs NP）、量子优势边界与安全对齐通用智能的未知深空前沿。",
                keyConcepts: ["图灵可计算与复杂性类边界", "Scaling Laws 与表征泛化极限", "容错量子计算物理阈值", "价值对齐与人机共生边界"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "cmp.horizon_agi_limits.u1", title: "停机问题、莱斯定理与哥德尔不完备在计算上的映射", textbookRef: "Sipser 计算理论 · Ch.5–Ch.6", xp: 46),
                    TechTreeKnowledgeUnit(id: "cmp.horizon_agi_limits.u2", title: "P vs NP、指数时间假设 ETH 与平均情况复杂度", textbookRef: "Arora 计算复杂性 · Ch.2/18", xp: 48),
                    TechTreeKnowledgeUnit(id: "cmp.horizon_agi_limits.u3", title: "量子 BQP vs BPP 边界与物理系统能效朗道尔极限", textbookRef: "物理计算极限理论", xp: 46),
                    TechTreeKnowledgeUnit(id: "cmp.horizon_agi_limits.u4", title: "超级对齐、价值外推与跨尺度自主智能体控制边界", textbookRef: "通用智能安全与边界", xp: 48),
                    TechTreeKnowledgeUnit(id: "cmp.horizon_agi_limits.u5", title: "从头推理、自我反思进化与形式定理自动发现", textbookRef: "AI 科学发现前沿", xp: 46),
                    TechTreeKnowledgeUnit(id: "cmp.horizon_agi_limits.u6", title: "已知人类算法与数字智能教科书体系全维合流总检", textbookRef: "计算科学与智能科学大纲总成", xp: 44)
                ],
                estimatedHours: 52,
                prerequisiteIDs: ["cmp.deep_learning_llm", "cmp.embodied_ai", "cmp.quantum_comp", "cmp.ai_safety", "cmp.compilers_lang"],
                isMilestone: true,
                customOrder: 395
            )
        ]
    }

    // MARK: - 3. 物理化学与地球宇宙 (23 nodes)
    private static func naturalSciencesK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "nat.scientific_method",
                title: "科学方法与自然观察",
                subtitle: "Scientific Method & Natural Inquiry",
                domain: .naturalSciences,
                tier: .literacy,
                stage: .elementary,
                summary: "理解假设-实验-证伪的科学范式、误差控制与自然现象的数量级估算。",
                keyConcepts: ["可证伪性", "对照实验", "误差传播", "数量级估算"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.scientific_method.u1", title: "系统误差与随机误差、有效数字舍入与量纲一致性", textbookRef: "大学基础实验误差分析 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "nat.scientific_method.u2", title: "控制变量法、随机双盲与安慰剂对照实验设计", textbookRef: "科学探究方法论 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.scientific_method.u3", title: "贝叶斯观察归纳、奥卡姆剃刀与波普尔可证伪性", textbookRef: "科学哲学入门 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.scientific_method.u4", title: "时间、空间、温度与电磁传感器标定及数据绘表", textbookRef: "测量与科学仪器基础 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "nat.scientific_method.u5", title: "从散点异常值辨析真发现与统计噪声相关性假象", textbookRef: "实验数据分析基础 · Ch.4", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.scientific_method.u6", title: "实验可重复性记录规范与同行评审学术诚信准则", textbookRef: "科研规范指南 · Ch.1", xp: 18)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "nat.k6_nature_explore",
                title: "小学科学：物质变化与天文气象",
                subtitle: "K1–K6 Nature Observation, Weather & Matter",
                domain: .naturalSciences,
                tier: .literacy,
                stage: .elementary,
                summary: "通过小学科学课建立三态变化、磁铁电路、昼夜四季、日食月相、岩石土壤与对照实验对照变量意识。",
                keyConcepts: ["水三态变化与溶解沉淀", "简单串联电路与磁极", "昼夜交替与四季月相周期", "对比实验控制单一变量"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.k6_nature_explore.u1", title: "水的蒸发沸腾凝结结冰与常见物质溶解过滤分离", textbookRef: "人教/教科版小学科学 · 物质", xp: 16),
                    TechTreeKnowledgeUnit(id: "nat.k6_nature_explore.u2", title: "简单串并联灯泡电路、导体绝缘体与磁极同斥异吸", textbookRef: "教科版小学科学 · 电与磁", xp: 16),
                    TechTreeKnowledgeUnit(id: "nat.k6_nature_explore.u3", title: "日影变化、昼夜更替、月相盈亏与四季形成初步", textbookRef: "教科版小学科学 · 地球宇宙", xp: 16),
                    TechTreeKnowledgeUnit(id: "nat.k6_nature_explore.u4", title: "岩石矿物风化、土壤成分与水循环气象观测记录", textbookRef: "教科版小学科学 · 地球表面", xp: 16),
                    TechTreeKnowledgeUnit(id: "nat.k6_nature_explore.u5", title: "摆钟等时性、弹力摩擦推拉小车及声音振动传播", textbookRef: "教科版小学科学 · 运动与声", xp: 16),
                    TechTreeKnowledgeUnit(id: "nat.k6_nature_explore.u6", title: "设立对照组与仅改变单一实验变量的科学观察方法", textbookRef: "教科版小学科学 · 探究方法", xp: 16)
                ],
                estimatedHours: 16,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 405
            ),
            TechTreeNode(
                id: "nat.matter_cosmos",
                title: "物质结构与宇宙尺度",
                subtitle: "Matter, Energy & Cosmic Scale",
                domain: .naturalSciences,
                tier: .core,
                stage: .middleSchool,
                summary: "建立从基本粒子、原子分子到恒星演化与能量守恒的宏观物理图景。",
                keyConcepts: ["守恒定律", "元素周期律", "电磁波谱", "时空尺度"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.matter_cosmos.u1", title: "微观尺度的原子核、电子云到宏观宇宙百万光年", textbookRef: "物质尺度概论 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "nat.matter_cosmos.u2", title: "元素周期律直观、常见分子晶体与物质四态", textbookRef: "大众物理与化学启蒙 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.matter_cosmos.u3", title: "四种基本相互作用（引力/电磁/强弱核）直观", textbookRef: "当代物理学图景 · Ch.1", xp: 22),
                    TechTreeKnowledgeUnit(id: "nat.matter_cosmos.u4", title: "热运动、热传递三种方式与能量转化守恒观念", textbookRef: "自然科学通论 · Ch.4", xp: 18),
                    TechTreeKnowledgeUnit(id: "nat.matter_cosmos.u5", title: "太阳系行星运行、恒星诞生核聚变与银河系位置", textbookRef: "天文学入门 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.matter_cosmos.u6", title: "光谱红移与宇宙大爆炸微波背景辐射核心证据", textbookRef: "天文学入门 · Ch.6", xp: 20)
                ],
                estimatedHours: 14,
                prerequisiteIDs: ["nat.k6_nature_explore", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "nat.ms_physics",
                title: "初中物理：声光电热与力学基础",
                subtitle: "Middle School Physics: Mechanics, Optics & Circuits",
                domain: .naturalSciences,
                tier: .core,
                stage: .middleSchool,
                summary: "覆盖八九年级教材核心：声现象、光反射折射凸透镜、密度浮力压强、功和功率及欧姆定律串并联计算。",
                keyConcepts: ["光反射折射与凸透镜成像", "密度、压强与阿基米德浮力", "杠杆滑轮功与机械效率", "串并联电流电压与欧姆定律"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.ms_physics.u1", title: "机械运动参照物、声速回声及音调响度音色三要素", textbookRef: "人教版初中物理 · 八年级上", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.ms_physics.u2", title: "光的直线传播、平面镜、折射与凸透镜成像规律", textbookRef: "人教版初中物理 · 光现象", xp: 24),
                    TechTreeKnowledgeUnit(id: "nat.ms_physics.u3", title: "质量密度测量、牛顿第一惯性、重力与滑动摩擦", textbookRef: "人教版初中物理 · 力学基础", xp: 24),
                    TechTreeKnowledgeUnit(id: "nat.ms_physics.u4", title: "固体液体大气压强与阿基米德原理浮沉条件", textbookRef: "人教版初中物理 · 压强浮力", xp: 26),
                    TechTreeKnowledgeUnit(id: "nat.ms_physics.u5", title: "杠杆平衡条件、定动滑轮组、功功率与机械效率", textbookRef: "人教版初中物理 · 简单机械", xp: 24),
                    TechTreeKnowledgeUnit(id: "nat.ms_physics.u6", title: "比热容、内能热机效率与欧姆定律焦耳电功率", textbookRef: "人教版初中物理 · 九年级", xp: 26)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["nat.k6_nature_explore", "nat.scientific_method", "fnd.k6_arithmetic"],
                isMilestone: true,
                customOrder: 422
            ),
            TechTreeNode(
                id: "nat.ms_chemistry",
                title: "初中化学：常见元素、溶液与酸碱盐",
                subtitle: "Middle School Chemistry: Reactions, Solutions & Salts",
                domain: .naturalSciences,
                tier: .core,
                stage: .middleSchool,
                summary: "建立化学符号与质量守恒观念，精通氧/碳/金属活动性、溶解度曲线以及酸碱盐复分解反应规律。",
                keyConcepts: ["原子分子离子与化合价", "质量守恒与化学方程式配平", "空气氧气二氧化碳制取", "酸碱中和 pH 与盐溶解度"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.ms_chemistry.u1", title: "物理变化 vs 化学变化、仪器安全与空气中氧测定", textbookRef: "人教版初中化学 · 上册 Ch.1–2", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.ms_chemistry.u2", title: "分子原子核外电子排布、元素符号与化合价书写", textbookRef: "人教版初中化学 · 物质构成", xp: 22),
                    TechTreeKnowledgeUnit(id: "nat.ms_chemistry.u3", title: "质量守恒微观本质、化学方程式配平与设未知量计算", textbookRef: "人教版初中化学 · Ch.5", xp: 22),
                    TechTreeKnowledgeUnit(id: "nat.ms_chemistry.u4", title: "氧气/二氧化碳实验室制取收集、碳单质与金属顺序", textbookRef: "人教版初中化学 · 元素单质", xp: 24),
                    TechTreeKnowledgeUnit(id: "nat.ms_chemistry.u5", title: "饱和溶液溶质质量分数与固体溶解度曲线判读", textbookRef: "人教版初中化学 · 下册 Ch.9", xp: 22),
                    TechTreeKnowledgeUnit(id: "nat.ms_chemistry.u6", title: "常见酸碱通性 pH 测定、中和反应及盐复分解推断", textbookRef: "人教版初中化学 · 下册 Ch.10–11", xp: 26)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["nat.k6_nature_explore", "nat.matter_cosmos"],
                isMilestone: false,
                customOrder: 424
            ),
            TechTreeNode(
                id: "nat.ms_geography_earth",
                title: "初中地理：经纬网、气候与世界中国地形",
                subtitle: "Middle School Geography: Earth Grid, Climate & Regions",
                domain: .naturalSciences,
                tier: .core,
                stage: .middleSchool,
                summary: "识别等高线地形图、海陆分布与板块地震带、主要气候类型图判读、我国四大地理区划与山川水系。",
                keyConcepts: ["经纬网定向与等高线判读", "海陆热力与世界主要气候带", "板块构造与火山地震带", "中国地形三级阶梯与长江黄河"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.ms_geography_earth.u1", title: "经纬网定位、昼夜时差及等高线地形部位（山谷/鞍部）", textbookRef: "人教版初中地理 · 七年级上", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.ms_geography_earth.u2", title: "世界七大洲四大洋海陆变迁与六大板块火山地震带", textbookRef: "人教版初中地理 · 板块构造", xp: 18),
                    TechTreeKnowledgeUnit(id: "nat.ms_geography_earth.u3", title: "气温降水柱状曲线判读热带、温带、季风与地中海气候", textbookRef: "人教版初中地理 · 气候类型", xp: 22),
                    TechTreeKnowledgeUnit(id: "nat.ms_geography_earth.u4", title: "世界主要人口宗教人种与大洲典型区域地理经济特征", textbookRef: "人教版初中地理 · 世界地理", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.ms_geography_earth.u5", title: "中国三级阶梯地形山脉与季风区内外流河水文特征", textbookRef: "人教版初中地理 · 八年级上", xp: 20),
                    TechTreeKnowledgeUnit(id: "nat.ms_geography_earth.u6", title: "我国四大地理区域差异、农业工业基地与生态红线", textbookRef: "人教版初中地理 · 八年级下", xp: 20)
                ],
                estimatedHours: 20,
                prerequisiteIDs: ["nat.k6_nature_explore", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 426
            ),
            TechTreeNode(
                id: "nat.hs_physics_mech",
                title: "高中物理 I：运动学、动量与万有引力",
                subtitle: "High School Physics: Kinematics, Momentum & Gravitation",
                domain: .naturalSciences,
                tier: .core,
                stage: .highSchool,
                summary: "深入匀变速运动、牛顿动力学正交分解、平抛圆周运动、天体开普勒定律及机械能与动量双守恒碰撞。",
                keyConcepts: ["匀变速运动图像与追及相遇", "整体法隔离法动力学分析", "圆周运动临界与宇宙速度", "动量定理与弹性碰撞模型"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_mech.u1", title: "匀变速直线运动 v-t 图像推论及自由落体追及相遇", textbookRef: "人教版高中物理必修一 · Ch.1–2", xp: 26),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_mech.u2", title: "弹力胡克、摩擦力突变分析与受力整体隔离平衡法", textbookRef: "人教版高中物理必修一 · Ch.3", xp: 28),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_mech.u3", title: "牛顿第二定律瞬时性、超失重及传送带板块综合模型", textbookRef: "人教版高中物理必修一 · Ch.4", xp: 30),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_mech.u4", title: "抛体运动分解、圆周向心力临界与竖直面最高点模型", textbookRef: "人教版高中物理必修二 · Ch.5–6", xp: 28),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_mech.u5", title: "开普勒三定律、万有引力环绕天体与宇宙速度变轨", textbookRef: "人教版高中物理必修二 · Ch.7", xp: 28),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_mech.u6", title: "动能定理、机械能守恒及动量冲量与一维弹性碰撞", textbookRef: "高中物理必修二 + 选择性必修一", xp: 32)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["nat.ms_physics", "fnd.ms_algebra", "fnd.ms_plane_geometry"],
                isMilestone: true,
                customOrder: 432
            ),
            TechTreeNode(
                id: "nat.hs_physics_em_thermo",
                title: "高中物理 II：静电场、电磁感应与热光学",
                subtitle: "High School Physics: E&M, Induction, Thermo & Optics",
                domain: .naturalSciences,
                tier: .core,
                stage: .highSchool,
                summary: "攻克带电粒子在电场磁场中的偏转回旋、法拉第电磁感应切割双杆、交变电流变压器、气体定律与光电效应。",
                keyConcepts: ["电势能电场线与电容动态", "洛伦兹力圆周运动边界问题", "法拉第电磁感应与楞次定律", "热力学第一定律与光电波粒二象"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_em_thermo.u1", title: "库仑定律、静电场强度电势能、等势面与平行板电容", textbookRef: "人教版高中物理必修三 · Ch.9–10", xp: 30),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_em_thermo.u2", title: "闭合电路欧姆定律、伏安测阻与多用电表故障分析", textbookRef: "人教版高中物理必修三 · Ch.11–12", xp: 28),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_em_thermo.u3", title: "安培力受力、带电粒子在匀强磁场中圆周边界与复合场", textbookRef: "人教版高中选择性必修二 · Ch.1", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_em_thermo.u4", title: "法拉第电磁感应、楞次定律、单双杆切割与正弦交变电流", textbookRef: "人教版高中选择性必修二 · Ch.2–3", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_em_thermo.u5", title: "机械波振动干涉衍射与几何光全反射、双缝干涉", textbookRef: "人教版高中选择性必修一 · Ch.2–4", xp: 28),
                    TechTreeKnowledgeUnit(id: "nat.hs_physics_em_thermo.u6", title: "理想气体实验定律、热力学第一第二定律与光电核反应", textbookRef: "人教版高中选择性必修三 · 全册", xp: 30)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["nat.hs_physics_mech", "fnd.hs_functions_calc"],
                isMilestone: false,
                customOrder: 434
            ),
            TechTreeNode(
                id: "nat.hs_chemistry",
                title: "高中化学：反应原理、物质结构与有机",
                subtitle: "High School Chemistry: Equilibrium, Electrochem & Organic",
                domain: .naturalSciences,
                tier: .core,
                stage: .highSchool,
                summary: "覆盖物质的量、离子反应、电化学原电池电解池、勒夏特列平衡常数、轨道杂化及官能团有机推断。",
                keyConcepts: ["氧化还原配平与离子共存", "化学平衡常数与转化率计算", "原电池燃料电池与电解池", "杂化轨道与常见有机官能团反应"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.hs_chemistry.u1", title: "物质的量摩尔计算、阿伏伽德罗常数与离子反应方程式", textbookRef: "人教版高中化学必修一 · Ch.1–2", xp: 26),
                    TechTreeKnowledgeUnit(id: "nat.hs_chemistry.u2", title: "氧化还原反应配平规律与钠铝铁氯硫氮元素及转化网", textbookRef: "人教版高中化学必修 · 元素化合物", xp: 28),
                    TechTreeKnowledgeUnit(id: "nat.hs_chemistry.u3", title: "反应热盖斯定律、化学反应速率、勒夏特列与平衡常数 K", textbookRef: "高中化学选择性必修一 · Ch.1–2", xp: 30),
                    TechTreeKnowledgeUnit(id: "nat.hs_chemistry.u4", title: "弱电解质电离、盐类水解三大守恒及沉淀溶解 Ksp 平衡", textbookRef: "高中化学选择性必修一 · Ch.3", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.hs_chemistry.u5", title: "原电池、氢氧燃料电池、电解池电极反应与金属腐蚀", textbookRef: "高中化学选择性必修一 · Ch.4", xp: 30),
                    TechTreeKnowledgeUnit(id: "nat.hs_chemistry.u6", title: "sp³ 杂化晶胞结构与烃、卤代烃、醇醛羧酸酯有机合成推断", textbookRef: "高中化学选择性必修二与三", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["nat.ms_chemistry", "fnd.ms_algebra"],
                isMilestone: false,
                customOrder: 436
            )
        ]
    }

    private static func naturalSciencesAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "nat.classical_mech",
                title: "经典力学与分析力学",
                subtitle: "Classical & Analytical Mechanics",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "从牛顿运动定律进阶到拉格朗日与哈密顿变分原理，统一描述机械与天体运动。",
                keyConcepts: ["动量角动量守恒", "拉格朗日量", "哈密顿正则方程", "刚体振动"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.classical_mech.u1", title: "质点系动量矩、变质量火箭方程与角动量守恒", textbookRef: "理论力学 · Ch.1–Ch.2", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.classical_mech.u2", title: "刚体转动惯量张量、欧拉动力学方程与陀螺进动", textbookRef: "理论力学 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.classical_mech.u3", title: "广义坐标、达朗贝尔虚功原理与拉格朗日方程推导", textbookRef: "Goldstein / 朗道 力学 · Ch.1–2", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.classical_mech.u4", title: "对称性与诺特定理（时空均匀各项同性与三大守恒）", textbookRef: "朗道 力学 · Ch.2", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.classical_mech.u5", title: "勒让德变换、哈密顿正则方程与泊松括号结构", textbookRef: "Goldstein 经典力学 · Ch.8–9", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.classical_mech.u6", title: "哈密顿-雅可比方程、正交微振简正模与角动作变量", textbookRef: "Goldstein 经典力学 · Ch.6/10", xp: 38)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["nat.hs_physics_mech", "fnd.hs_functions_calc"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "nat.electromagnetism",
                title: "电磁学与光学基础",
                subtitle: "Electromagnetism & Optics",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握麦克斯韦方程组、电磁波传播、干涉衍射与现代激光光子学基础。",
                keyConcepts: ["麦克斯韦方程组", "电磁感应", "波动光学", "偏振与衍射"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.electromagnetism.u1", title: "真空静电场高斯定理、格林函数与分离变量解边值", textbookRef: "Griffiths 电动力学 · Ch.2–Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.electromagnetism.u2", title: "电介质极化束缚电荷、毕奥-萨伐尔与磁化强度 H", textbookRef: "Griffiths 电动力学 · Ch.4–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.electromagnetism.u3", title: "麦克斯韦方程组微分形式、位移电流与 Poynting 能流", textbookRef: "Griffiths 电动力学 · Ch.7–Ch.8", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.electromagnetism.u4", title: "真空与导体中平面电磁波、菲涅尔反射与波导谐振腔", textbookRef: "Griffiths 电动力学 · Ch.9", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.electromagnetism.u5", title: "推迟势、电偶极辐射拉莫尔公式与相对论四维张量", textbookRef: "Griffiths 电动力学 · Ch.11–Ch.12", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.electromagnetism.u6", title: "波动光学基尔霍夫衍射、时间空间相干性与偏振琼斯矩阵", textbookRef: "Born & Wolf 光学原理", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["nat.hs_physics_em_thermo", "fnd.hs_functions_calc"],
                isMilestone: true,
                customOrder: 40
            ),
            TechTreeNode(
                id: "nat.inorganic_chem",
                title: "无机化学与物理化学",
                subtitle: "Inorganic & Physical Chemistry",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "剖析化学键本质、化学热力学平衡、电化学驱动与反应动力学速率方程。",
                keyConcepts: ["分子轨道理论", "吉布斯自由能", "化学平衡", "反应动力学"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.inorganic_chem.u1", title: "原子轨函波函数、多电子屏蔽与元素周期性物理根源", textbookRef: "大学无机化学 · Ch.3–Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.inorganic_chem.u2", title: "分子轨道理论 MO、晶体场分裂能与配位化合物稳定", textbookRef: "大学无机化学 · Ch.5/9", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.inorganic_chem.u3", title: "热力学三大定律、自由能 G 与多相化学势平衡判据", textbookRef: "物理化学（傅献彩）· Ch.2–Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.inorganic_chem.u4", title: "单/多组分相图杠杆法则与统计热力学配分函数衔接", textbookRef: "物理化学 · Ch.5–Ch.7", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.inorganic_chem.u5", title: "化学动力学基元级数、阿伦尼乌斯、稳态近似与催化", textbookRef: "物理化学 · Ch.11", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.inorganic_chem.u6", title: "能斯特电极电势、不可逆电化学动力学与界面双电层", textbookRef: "物理化学 · Ch.9–Ch.10", xp: 34)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["nat.hs_chemistry"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "nat.earth_system",
                title: "地球系统与地质演变",
                subtitle: "Earth Systems & Geology",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "理解板块构造、岩石循环、地球化学风化与古气候演化的深时尺度记录。",
                keyConcepts: ["板块构造", "矿物与岩石", "地质年代学", "地球碳循环"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.earth_system.u1", title: "地球内圈核幔壳地震波反演与板块俯冲热柱对流", textbookRef: "普通地质学 · Ch.2–Ch.5", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.earth_system.u2", title: "三大岩类（火成/沉积/变质）造岩矿物晶体与演化", textbookRef: "普通地质学 · Ch.3–Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.earth_system.u3", title: "地质年代学同位素定年、地层化石对比与生命灾变史", textbookRef: "地球历史与地层学 · Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.earth_system.u4", title: "全球地表水文流域、冰川冻土与深海热盐环流体系", textbookRef: "自然地理学 · Ch.5", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.earth_system.u5", title: "碳-硅酸盐风化百万年反馈与生物地球化学元素循环", textbookRef: "地球系统科学 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.earth_system.u6", title: "地壳形变构造力学与地震火山灾害地球物理监测预警", textbookRef: "灾害地质学与地震监测 · Ch.3", xp: 32)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["nat.ms_geography_earth", "nat.hs_chemistry", "nat.hs_physics_mech"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "nat.quantum_mech",
                title: "量子力学与统计物理",
                subtitle: "Quantum & Statistical Physics",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "揭示波函数叠加、算符本征态、玻尔兹曼分布与微观量子世界的统计法则。",
                keyConcepts: ["薛定谔方程", "算符与测不准", "费米与玻色分布", "配分函数"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.quantum_mech.u1", title: "态矢希尔伯特空间、狄拉克符号与海森堡不确定关系", textbookRef: "Griffiths / Sakurai 量子力学 · Ch.1", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.quantum_mech.u2", title: "谐振子升降算符、氢原子球谐函数与角动量耦合 CG", textbookRef: "Griffiths 量子力学 · Ch.2–Ch.4", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.quantum_mech.u3", title: "定态非简并/简并微扰、变分法与 WKB 隧穿半经典", textbookRef: "Griffiths 量子力学 · Ch.6–Ch.8", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.quantum_mech.u4", title: "含时微扰费米黄金定则、跃迁选择定则与全同粒子交换", textbookRef: "Sakurai 现代量子力学 · Ch.5/7", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.quantum_mech.u5", title: "玻色-爱因斯坦分布、费米-狄拉克简并与量子简并态", textbookRef: "统计物理学 · 量子统计", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.quantum_mech.u6", title: "二次量子化产生湮灭算符、正则系综配分与系综等价", textbookRef: "统计物理学进阶 · Ch.4", xp: 40)
                ],
                estimatedHours: 50,
                prerequisiteIDs: ["nat.classical_mech", "nat.electromagnetism", "fnd.linear_algebra"],
                isMilestone: true,
                customOrder: 70
            ),
            TechTreeNode(
                id: "nat.organic_chem",
                title: "有机化学与分子合成",
                subtitle: "Organic Chemistry & Synthesis",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究碳骨架官能团反应机理、立体选择性与复杂天然产物逆合成路线设计。",
                keyConcepts: ["亲核亲电机理", "立体化学", "周环反应", "逆合成分析"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.organic_chem.u1", title: "电子效应（诱导/共轭/超共轭）、共振论与芳香性 4n+2", textbookRef: "Clayden 有机化学 · Ch.3–Ch.7", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.organic_chem.u2", title: "立体化学 R/S 手性、构象能量与不对称合成选择性", textbookRef: "Clayden 有机化学 · Ch.14", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.organic_chem.u3", title: "SN1/SN2 亲核取代与 E1/E2 消除竞争及溶剂化影响", textbookRef: "Clayden 有机化学 · Ch.15–Ch.17", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.organic_chem.u4", title: "羰基加成、羟醛缩合、迈克尔加成与周环反应前线轨道", textbookRef: "Clayden 有机化学 · Ch.12/34", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.organic_chem.u5", title: "有机金属 Pd/Ru 交叉偶联（Suzuki/Heck/复分解）催化", textbookRef: "高等有机合成 · 金属催化", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.organic_chem.u6", title: "逆合成分析（Retrosynthesis）断开法设计多步全合成", textbookRef: "Corey 逆合成分析 · Ch.1–Ch.5", xp: 40)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["nat.inorganic_chem"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "nat.analytical_chem",
                title: "分析化学与波谱表征",
                subtitle: "Analytical Chemistry & Spectroscopy",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "运用核磁共振、质谱、色谱与X射线衍射精准测定分子构型与痕量组分。",
                keyConcepts: ["核磁共振NMR", "高分辨质谱", "晶体X射线衍射", "痕量分离"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.analytical_chem.u1", title: "UV-Vis 紫外可见吸收与荧光光谱激发态定量灵敏度", textbookRef: "仪器分析 · Ch.2–Ch.3", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.analytical_chem.u2", title: "红外 FT-IR 官能团振动指纹与拉曼散射互补剖析", textbookRef: "仪器分析 · Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "nat.analytical_chem.u3", title: "¹H / ¹³C NMR 核磁共振化学位移、裂分 J 耦合与 2D", textbookRef: "有机波谱解析 · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.analytical_chem.u4", title: "高分辨质谱 ESI/MALDI/TOF 分子离子与碎片裂解规律", textbookRef: "有机波谱解析 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.analytical_chem.u5", title: "HPLC 高效液相与 GC 气相色谱塔板理论、联用定量", textbookRef: "现代色谱分析 · Ch.2–Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.analytical_chem.u6", title: "X 射线单晶衍射 XRD 布拉格定相与电镜 EDS 表面微区", textbookRef: "材料表征仪器学 · Ch.5", xp: 34)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["nat.inorganic_chem", "nat.electromagnetism"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "nat.astrophysics",
                title: "天体物理与广义相对论",
                subtitle: "Astrophysics & General Relativity",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究时空弯曲、黑洞引力波、恒星核合成与星系形成动力学。",
                keyConcepts: ["爱因斯坦场方程", "恒星演化轨迹", "引力波辐射", "黑洞热力学"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.astrophysics.u1", title: "狭义相对论洛伦兹四维张量与广义等效原理测地线", textbookRef: "Carroll 时空与几何 · Ch.1–Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.astrophysics.u2", title: "爱因斯坦场方程（度规/里奇张量/能量动量）物理直观", textbookRef: "Carroll 时空与几何 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "nat.astrophysics.u3", title: "史瓦西黑洞视界、水星进动与 Kerr 旋转黑洞引力波", textbookRef: "Carroll 时空与几何 · Ch.5–Ch.7", xp: 42),
                    TechTreeKnowledgeUnit(id: "nat.astrophysics.u4", title: "恒星结构流体静平衡、赫罗图核聚变主序与致密残骸", textbookRef: "天体物理导论 · Ch.10–Ch.16", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.astrophysics.u5", title: "双星吸积盘、活动星系核喷流与伽马暴高能现象", textbookRef: "高能天体物理 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.astrophysics.u6", title: "星系旋转曲线、暗物质引力透镜与大尺度纤维网结构", textbookRef: "星系天文学 · Ch.6", xp: 38)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["nat.classical_mech", "nat.electromagnetism", "fnd.calculus"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "nat.climate_atmos",
                title: "大气科学、海洋与气候建模",
                subtitle: "Atmospheric & Climate Modeling",
                domain: .naturalSciences,
                tier: .specialization,
                stage: .undergraduate,
                summary: "用地球流体动力方程与辐射传输模型模拟厄尔尼诺、季风环流与长期气候变化。",
                keyConcepts: ["大气环流", "海洋温盐环流", "辐射强迫", "地球系统模式"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.climate_atmos.u1", title: "大气垂直分层、太阳长短波辐射平衡与温室强迫效应", textbookRef: "大气物理学基础 · Ch.2–Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.climate_atmos.u2", title: "旋转地球柯氏力、地转风、热成风与大气斜压不稳定", textbookRef: "Holton 动力气象学 · Ch.2–Ch.7", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.climate_atmos.u3", title: "厄尔尼诺 ENSO 海气正反馈与全球大洋深层环流", textbookRef: "物理海洋学导论 · Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.climate_atmos.u4", title: "云微物理凝结核气溶胶、极端对流降水与台风热机机制", textbookRef: "大气云物理与天气 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.climate_atmos.u5", title: "大气化学臭氧平流层损耗与多尺度碳源碳汇定量观测", textbookRef: "大气环境化学 · Ch.3", xp: 34),
                    TechTreeKnowledgeUnit(id: "nat.climate_atmos.u6", title: "GCM 全球耦合大气海洋模式网格数值离散与 CMIP 情景", textbookRef: "气候数值建模基础 · Ch.4", xp: 36)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["nat.earth_system", "fnd.calculus", "fnd.prob_stats"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "nat.condensed_matter",
                title: "凝聚态物理与量子材料",
                subtitle: "Condensed Matter & Quantum Materials",
                domain: .naturalSciences,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "探索能带拓扑绝缘体、非常规超导、二维莫尔超晶格与强关联电子态。",
                keyConcepts: ["能带与费米面", "超导配对", "拓扑物态", "量子霍尔效应"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.condensed_matter.u1", title: "布拉菲晶格倒易空间、布里渊区与能带紧束缚近似模型", textbookRef: "Ashcroft & Mermin 固体物理 · Ch.4–10", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.condensed_matter.u2", title: "费米面、德哈斯-范阿尔芬振荡与半经典电子输运系数", textbookRef: "固体物理 · Ch.12–Ch.14", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.condensed_matter.u3", title: "晶格振动声子色散、德拜比热与电子-声子相互作用", textbookRef: "固体物理 · Ch.22–Ch.26", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.condensed_matter.u4", title: "BCS 电子配对超导能隙、迈斯纳效应与约瑟夫森隧穿", textbookRef: "Tinkham 超导导论 · Ch.2–Ch.6", xp: 42),
                    TechTreeKnowledgeUnit(id: "nat.condensed_matter.u5", title: "整/分数量子霍尔效应、拓扑绝缘体与陈数 Chern 不变量", textbookRef: "拓扑凝聚态物理 · Ch.3", xp: 44),
                    TechTreeKnowledgeUnit(id: "nat.condensed_matter.u6", title: "莫特绝缘体强关联、二维摩尔超晶格与自旋液体前沿", textbookRef: "强关联与量子材料前沿", xp: 42)
                ],
                estimatedHours: 52,
                prerequisiteIDs: ["nat.quantum_mech", "nat.analytical_chem"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "nat.computational_chem",
                title: "计算化学与分子动力学模拟",
                subtitle: "Computational Chemistry & Molecular Dynamics",
                domain: .naturalSciences,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "结合密度泛函理论(DFT)与 AI 势能面，在原子尺度从头预测新催化与药物分子性质。",
                keyConcepts: ["密度泛函DFT", "分子力场", "增强采样", "AI力场生成"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.computational_chem.u1", title: "Born-Oppenheimer 绝热近似与 Hartree-Fock 自洽场", textbookRef: "Szabo 现代量子化学 · Ch.1–Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.computational_chem.u2", title: "组态相互作用 CI、MP2 与耦合簇 CCSD(T) 金标准方法", textbookRef: "现代量子化学 · Ch.4–Ch.6", xp: 42),
                    TechTreeKnowledgeUnit(id: "nat.computational_chem.u3", title: "Hohenberg-Kohn 定理与 Kohn-Sham 密度泛函理论 DFT", textbookRef: "DFT 实践教程 · Ch.2–Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "nat.computational_chem.u4", title: "经典分子力场参数化、周期性 PME 与经典 MD 积分器", textbookRef: "分子模拟理解与实践 · Ch.3–Ch.6", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.computational_chem.u5", title: "增强采样（伞形采样/元动力学）自由能面重构 PMF", textbookRef: "计算统计力学 · Ch.7", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.computational_chem.u6", title: "等变图神经网络分子势能面 MLFF 与生成式分子筛选", textbookRef: "AI4Science 计算化学前沿", xp: 40)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["nat.quantum_mech", "nat.organic_chem", "cmp.data_algo"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "nat.cosmology_exoplanets",
                title: "观测宇宙学与系外行星探测",
                subtitle: "Observational Cosmology & Exoplanets",
                domain: .naturalSciences,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "结合微波背景辐射、暗能量巡天与光谱凌日法探索宜居系外行星大气特征。",
                keyConcepts: ["宇宙微波背景", "暗物质分布", "凌日光谱", "原初核合成"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.cosmology_exoplanets.u1", title: "FLRW 度规、弗里德曼方程、宇宙暴胀与视界平坦问题", textbookRef: "Dodelson 现代宇宙学 · Ch.1–Ch.6", xp: 42),
                    TechTreeKnowledgeUnit(id: "nat.cosmology_exoplanets.u2", title: "大爆炸核合成 BBN、宇宙微波背景各向异性与重子声波", textbookRef: "现代宇宙学 · Ch.8", xp: 42),
                    TechTreeKnowledgeUnit(id: "nat.cosmology_exoplanets.u3", title: "引力波 LIGO/LISA 干涉仪探测与多信使中子星并合", textbookRef: "引力波天文学 · Ch.4", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.cosmology_exoplanets.u4", title: "凌日法/视向速度法探测系外行星质量半径与宜居带评估", textbookRef: "系外行星观测导论 · Ch.2–Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.cosmology_exoplanets.u5", title: "系外行星透射与发射大气光谱反演（H₂O/CO₂/CH₄ 生物标）", textbookRef: "JWST 与大气光谱反演", xp: 40),
                    TechTreeKnowledgeUnit(id: "nat.cosmology_exoplanets.u6", title: "弱引力透镜统计、哈勃张力观测约束与下一代巡天数据", textbookRef: "观测宇宙学前沿 · Euclid/Rubin", xp: 40)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["nat.astrophysics", "fnd.diff_equations", "cmp.machine_learning"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "nat.earth_geoeng",
                title: "深地探测与碳中和地球工程",
                subtitle: "Deep Earth Geophysics & Carbon Sequestration",
                domain: .naturalSciences,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "研发地震层析成像、深部地热开采与玄武岩矿化封存二氧化碳的地球物理技术。",
                keyConcepts: ["地震波成像", "地质碳封存", "增强地热系统", "临界带监测"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.earth_geoeng.u1", title: "深部地震成像全波形反演（FWI）与深地超临界流体成矿", textbookRef: "深地探测地球物理 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.earth_geoeng.u2", title: "地热乾热岩水力致裂增强型地热 EGS 开采与微震监测", textbookRef: "地热工程学 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.earth_geoeng.u3", title: "碳捕集 DAC 直接空气吸收、胺洗与矿化玄武岩封存", textbookRef: "CCS/DAC 工程导论 · Ch.3–Ch.6", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.earth_geoeng.u4", title: "地质封存 CO₂ 多相渗流运移监测与泄露长期安全模型", textbookRef: "地下流体地质封存 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "nat.earth_geoeng.u5", title: "太阳辐射调控 SRM（平流层气溶胶/海洋云增亮）气候风险", textbookRef: "地球工程科学评估 · IPCC", xp: 36),
                    TechTreeKnowledgeUnit(id: "nat.earth_geoeng.u6", title: "地球关键带生态地球化学耦合数值评估与生态修复极限", textbookRef: "环境地球科学前沿", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["nat.climate_atmos", "nat.analytical_chem", "fnd.diff_equations"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "nat.horizon_cosmos_matter",
                title: "物质本源与宇宙演化统一边界",
                subtitle: "Horizon: Standard Model Beyond & Cosmic Limits",
                domain: .naturalSciences,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "站在现代物理、化学与地球科学最外层：引力量子化难题、暗物质暗能量、室温超导机理与行星宜居边界。",
                keyConcepts: ["标准模型外物理与暗物质探测", "量子引力与全息对偶猜想", "强关联电子体系与室温超导探索", "地球边界临界点与系外生命光谱"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "nat.horizon_cosmos_matter.u1", title: "标准模型规范场成功与中微子质量、CP 破缺未解鸿沟", textbookRef: "高能物理前沿总览", xp: 48),
                    TechTreeKnowledgeUnit(id: "nat.horizon_cosmos_matter.u2", title: "圈量子引力 vs 弦论 AdS/CFT 全息纠缠熵黑洞信息", textbookRef: "量子引力概念脉络", xp: 50),
                    TechTreeKnowledgeUnit(id: "nat.horizon_cosmos_matter.u3", title: "高压与常压室温超导临界机制寻找的物理极限边界", textbookRef: "超导与量子态前沿", xp: 48),
                    TechTreeKnowledgeUnit(id: "nat.horizon_cosmos_matter.u4", title: "分子复杂性涌现与化学反应网络从无生命到代谢自复制", textbookRef: "化学起源与复杂化学系统", xp: 46),
                    TechTreeKnowledgeUnit(id: "nat.horizon_cosmos_matter.u5", title: "人类地外生命探测与气候九大行星边界系统稳态阈值", textbookRef: "行星科学边界评估", xp: 46),
                    TechTreeKnowledgeUnit(id: "nat.horizon_cosmos_matter.u6", title: "物质科学从最小粒子到宇宙大尺度全谱教科书认知总检", textbookRef: "物质宇宙已知边界全览", xp: 46)
                ],
                estimatedHours: 54,
                prerequisiteIDs: ["nat.condensed_matter", "nat.computational_chem", "nat.cosmology_exoplanets", "nat.earth_geoeng"],
                isMilestone: true,
                customOrder: 595
            )
        ]
    }

    // MARK: - 4. 生命科学与现代医学 (22 nodes)
    private static func lifeMedicineK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "lif.human_health",
                title: "人体构造与健康素养",
                subtitle: "Human Body & Health Literacy",
                domain: .lifeMedicine,
                tier: .literacy,
                stage: .elementary,
                summary: "认识人体主要器官系统、代谢节律、循证医学常识与疾病一级预防。",
                keyConcepts: ["稳态调节", "循证健康", "营养代谢", "慢病预防"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.human_health.u1", title: "细胞是生命体最小结构单位与人体四大基本组织类型", textbookRef: "人体生物学入门 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "lif.human_health.u2", title: "心血管血液循环、心跳呼吸节律与有氧无氧运动响应", textbookRef: "人体健康素养 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "lif.human_health.u3", title: "神经系统感觉传入、睡眠周期（REM/NREM）与记忆整理", textbookRef: "人体健康素养 · Ch.4", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.human_health.u4", title: "血压血脂血糖核心指标范围与代谢综合征预防策略", textbookRef: "公共健康通识 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "lif.human_health.u5", title: "抗生素耐药危害机制与合理安全用药基本常识", textbookRef: "医学常识普及 · Ch.5", xp: 18),
                    TechTreeKnowledgeUnit(id: "lif.human_health.u6", title: "海姆立克急救法与成人胸外按压 AED 心肺复苏步骤", textbookRef: "红十字基础急救手册", xp: 20)
                ],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "lif.k6_body_hygiene",
                title: "小学健康与生命：器官、营养与急救",
                subtitle: "K1–K6 Human Body, Nutrition & First Aid",
                domain: .lifeMedicine,
                tier: .literacy,
                stage: .elementary,
                summary: "识别呼吸消化运动器官、膳食金字塔与口腔用眼卫生、传染病传播预防及擦伤烫伤止血心肺急救常识。",
                keyConcepts: ["呼吸消化器官协同功能", "膳食营养搭配与青春发育", "细菌病毒传染病预防", "外伤止血包扎与应急避险"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.k6_body_hygiene.u1", title: "人体消化呼吸与骨骼肌肉器官协同运转基本图解", textbookRef: "小学科学/健康 · 人体探索", xp: 14),
                    TechTreeKnowledgeUnit(id: "lif.k6_body_hygiene.u2", title: "中国居民膳食宝塔：谷蔬蛋白奶豆均衡与饮水卫生", textbookRef: "小学健康教育 · 营养篇", xp: 14),
                    TechTreeKnowledgeUnit(id: "lif.k6_body_hygiene.u3", title: "近视形成原因、正确读写坐姿用眼护眼与龋齿预防", textbookRef: "小学健康教育 · 卫生习惯", xp: 14),
                    TechTreeKnowledgeUnit(id: "lif.k6_body_hygiene.u4", title: "认识细菌与病毒区别、七步洗手法与疫苗防病原理", textbookRef: "小学健康教育 · 传染防护", xp: 16),
                    TechTreeKnowledgeUnit(id: "lif.k6_body_hygiene.u5", title: "烫伤冷水冲、擦伤消毒止血与防溺水防触电避险常识", textbookRef: "小学安全与急救指南", xp: 16),
                    TechTreeKnowledgeUnit(id: "lif.k6_body_hygiene.u6", title: "青春期身体初步变化、边界自我保护与情绪阳光表达", textbookRef: "小学健康教育 · 成长篇", xp: 14)
                ],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 605
            ),
            TechTreeNode(
                id: "lif.evolution_life",
                title: "生命演化与生物多样性",
                subtitle: "Evolution & Biodiversity",
                domain: .lifeMedicine,
                tier: .core,
                stage: .middleSchool,
                summary: "理解自然选择、物种谱系树、生态位适应与地球生命共同演化的宏大历史。",
                keyConcepts: ["自然选择", "系统发育树", "物种形成", "遗传漂变"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.evolution_life.u1", title: "林奈双名法与界门纲目科属种生物分类检索表运用", textbookRef: "生命演化基础 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "lif.evolution_life.u2", title: "病毒/原核细菌/真核藻菌植动五大类群主要特征比较", textbookRef: "生物多样性教程 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.evolution_life.u3", title: "拉马克用进废退 vs 达尔文自然选择过度繁殖学说", textbookRef: "进化论导读 · Ch.1–Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.evolution_life.u4", title: "化石地层年龄、同源器官比较解剖与胚胎发育证据", textbookRef: "进化生物学基础 · Ch.4", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.evolution_life.u5", title: "地理隔离导致生殖隔离与新物种适应辐射演化机制", textbookRef: "进化生物学基础 · Ch.7", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.evolution_life.u6", title: "地球五次生物大灭绝与现代濒危物种栖息地就地保护", textbookRef: "保护生物学入门 · Ch.2", xp: 18)
                ],
                estimatedHours: 14,
                prerequisiteIDs: ["lif.k6_body_hygiene", "nat.k6_nature_explore"],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "lif.ms_cell_ecology",
                title: "初中生物 I：显微镜、细胞与生物圈",
                subtitle: "Middle School Biology: Cells, Plants & Ecosystems",
                domain: .lifeMedicine,
                tier: .core,
                stage: .middleSchool,
                summary: "掌握光学显微镜操作、动植物细胞异同、光合呼吸蒸腾三大生理作用及食物链食物网生态系统稳定性。",
                keyConcepts: ["显微镜成像原理与临时装片", "细胞壁线粒体叶绿体功能", "植物光合呼吸与蒸腾作用", "生态金字塔与生物圈物质循环"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.ms_cell_ecology.u1", title: "光学显微镜对光焦距调节、倒像移动与临时装片染色", textbookRef: "人教版初中生物 · 七年级上", xp: 18),
                    TechTreeKnowledgeUnit(id: "lif.ms_cell_ecology.u2", title: "植物细胞壁液泡叶绿体 vs 动物细胞膜质核线粒体", textbookRef: "人教版初中生物 · 细胞结构", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.ms_cell_ecology.u3", title: "根毛吸水矿质运输、叶片气孔结构与植物蒸腾拉力", textbookRef: "人教版初中生物 · 被子植物", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.ms_cell_ecology.u4", title: "光合作用吸收二氧化碳释放氧气与呼吸作用实验验证", textbookRef: "人教版初中生物 · 碳氧平衡", xp: 22),
                    TechTreeKnowledgeUnit(id: "lif.ms_cell_ecology.u5", title: "生产者消费者分解者食物链网与有毒物质富集效应", textbookRef: "人教版初中生物 · 生态系统", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.ms_cell_ecology.u6", title: "生态农业桑基鱼塘、温室大棚调控与生物圈统一性", textbookRef: "人教版初中生物 · 综合应用", xp: 18)
                ],
                estimatedHours: 20,
                prerequisiteIDs: ["lif.k6_body_hygiene", "lif.evolution_life", "nat.k6_nature_explore"],
                isMilestone: false,
                customOrder: 622
            ),
            TechTreeNode(
                id: "lif.ms_physio_health",
                title: "初中生物 II：人体循环代谢与遗传常识",
                subtitle: "Middle School Biology: Human Systems & Basic Heredity",
                domain: .lifeMedicine,
                tier: .core,
                stage: .middleSchool,
                summary: "详解体循环/肺循环与心脏瓣膜、肾小球滤过重吸收、反射弧与激素调节、人体三大免疫防线与显隐性遗传。",
                keyConcepts: ["体循环肺循环血压流向", "肾单位原尿滤过与重吸收", "神经元反射弧与胰岛甲状腺素", "显隐性性状与伴性遗传初阶"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.ms_physio_health.u1", title: "淀粉脂肪蛋白质口腔胃小肠化学性物理性消化吸收", textbookRef: "人教版初中生物 · 七年级下", xp: 20),
                    TechTreeKnowledgeUnit(id: "lif.ms_physio_health.u2", title: "肺泡气体交换、心脏四腔瓣膜与体循环肺循环路线", textbookRef: "人教版初中生物 · 呼吸循环", xp: 24),
                    TechTreeKnowledgeUnit(id: "lif.ms_physio_health.u3", title: "肾单位肾小球滤过原尿与肾小管全部葡萄糖重吸收", textbookRef: "人教版初中生物 · 排泄调节", xp: 22),
                    TechTreeKnowledgeUnit(id: "lif.ms_physio_health.u4", title: "眼球成像近视凹透镜矫正、耳蜗听觉与条件非条件反射", textbookRef: "人教版初中生物 · 神经感官", xp: 22),
                    TechTreeKnowledgeUnit(id: "lif.ms_physio_health.u5", title: "人体三道免疫防线、抗原抗体与传染病控制三环节", textbookRef: "人教版初中生物 · 八年级下", xp: 22),
                    TechTreeKnowledgeUnit(id: "lif.ms_physio_health.u6", title: "染色体 DNA 基因传递、孟德尔豌豆显隐性杂交推断", textbookRef: "人教版初中生物 · 遗传变异", xp: 24)
                ],
                estimatedHours: 22,
                prerequisiteIDs: ["lif.human_health", "lif.k6_body_hygiene"],
                isMilestone: false,
                customOrder: 625
            ),
            TechTreeNode(
                id: "lif.hs_genetics_molec",
                title: "高中生物 I：分子代谢与遗传规律",
                subtitle: "High School Biology: Enzymes, Meiosis & Mendelian Laws",
                domain: .lifeMedicine,
                tier: .core,
                stage: .highSchool,
                summary: "精通细胞呼吸与光反应暗反应曲线、有丝/减数分裂染色体行为、孟德尔自由组合系谱推断及中心法则。",
                keyConcepts: ["酶特性与 ATP 细胞呼吸计算", "光合作用光反应暗反应耦合", "减数分裂配子异常遗传系谱", "DNA 半保留复制转录与翻译"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.hs_genetics_molec.u1", title: "水无机盐糖脂及蛋白质氨基酸脱水缩合与空间多样性", textbookRef: "人教版高中生物必修一 · Ch.1–2", xp: 24),
                    TechTreeKnowledgeUnit(id: "lif.hs_genetics_molec.u2", title: "生物膜流动镶嵌模型、自由主动协助运输与胞吞胞吐", textbookRef: "人教版高中生物必修一 · Ch.4", xp: 24),
                    TechTreeKnowledgeUnit(id: "lif.hs_genetics_molec.u3", title: "酶降低活化能、ATP 能量通货与有氧无氧呼吸计算", textbookRef: "人教版高中生物必修一 · Ch.5", xp: 26),
                    TechTreeKnowledgeUnit(id: "lif.hs_genetics_molec.u4", title: "有丝分裂 vs 减数分裂同源染色体分离自由组合图像", textbookRef: "人教版高中生物必修二 · Ch.1–2", xp: 28),
                    TechTreeKnowledgeUnit(id: "lif.hs_genetics_molec.u5", title: "孟德尔分离自由组合定律、伴性遗传与系谱概率计算", textbookRef: "人教版高中生物必修二 · Ch.2", xp: 30),
                    TechTreeKnowledgeUnit(id: "lif.hs_genetics_molec.u6", title: "肺炎链球菌/噬菌体转化证据、DNA 双螺旋转录翻译密码", textbookRef: "人教版高中生物必修二 · Ch.3–4", xp: 28)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["lif.ms_cell_ecology", "lif.ms_physio_health", "nat.ms_chemistry"],
                isMilestone: true,
                customOrder: 632
            ),
            TechTreeNode(
                id: "lif.hs_homeostasis_biotech",
                title: "高中生物 II：稳态调节、免疫与生物工程",
                subtitle: "High School Biology: Homeostasis, Immunity & Biotech",
                domain: .lifeMedicine,
                tier: .core,
                stage: .highSchool,
                summary: "剖析内环境渗透压平衡、神经电信号突触传递、体液与细胞免疫、群落演替及基因工程/发酵胚胎工程。",
                keyConcepts: ["静息电位动作电位与突触传递", "体液免疫细胞免疫与二次免疫", "种群 S/J 型曲线与能量传递", "PCR、质粒酶切与单克隆抗体"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.hs_homeostasis_biotech.u1", title: "内环境血浆组织液淋巴 pH 渗透压稳态调节机制", textbookRef: "人教版高中生物选择性必修一 · Ch.1", xp: 24),
                    TechTreeKnowledgeUnit(id: "lif.hs_homeostasis_biotech.u2", title: "Na⁺/K⁺ 离子通道静息/动作电位与化学突触递质兴奋抑制", textbookRef: "高中生物选择性必修一 · Ch.2", xp: 28),
                    TechTreeKnowledgeUnit(id: "lif.hs_homeostasis_biotech.u3", title: "下丘脑-垂体-靶腺分级负反馈调节与水盐体温血糖稳态", textbookRef: "高中生物选择性必修一 · Ch.3", xp: 28),
                    TechTreeKnowledgeUnit(id: "lif.hs_homeostasis_biotech.u4", title: "树突细胞、B/T 淋巴细胞体液免疫与细胞免疫记忆应答", textbookRef: "高中生物选择性必修一 · Ch.4", xp: 28),
                    TechTreeKnowledgeUnit(id: "lif.hs_homeostasis_biotech.u5", title: "种群 J/S 型 K 值增长、群落演替与生态金字塔 10%–20%", textbookRef: "高中生物选择性必修二 · 全册", xp: 26),
                    TechTreeKnowledgeUnit(id: "lif.hs_homeostasis_biotech.u6", title: "微生物无菌选择计数、单克隆抗体、PCR 与基因工程载体", textbookRef: "高中生物选择性必修三 · 全册", xp: 28)
                ],
                estimatedHours: 26,
                prerequisiteIDs: ["lif.hs_genetics_molec"],
                isMilestone: false,
                customOrder: 635
            )
        ]
    }

    private static func lifeMedicineAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "lif.cell_biology",
                title: "细胞生物学与遗传学",
                subtitle: "Cell Biology & Genetics",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "深入细胞器分工、有丝减数分裂、孟德尔遗传规律与细胞周期信号转导。",
                keyConcepts: ["细胞膜转运", "细胞周期", "染色体遗传", "信号通路"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.cell_biology.u1", title: "细胞器内质网高尔基体囊泡靶向分选 SRP 与 COP 蛋白", textbookRef: "Alberts 细胞分子生物学 · Ch.12–13", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.cell_biology.u2", title: "微丝微管中间丝细胞骨架动力学与驱动/动力蛋白马达", textbookRef: "Alberts 细胞分子生物学 · Ch.16", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.cell_biology.u3", title: "细胞周期 CDK-Cyclin 检查点调控与纺锤体有丝分裂", textbookRef: "Alberts 细胞分子生物学 · Ch.17", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.cell_biology.u4", title: "线粒体与凋亡（Apoptosis）Caspase 级联及自噬溶酶体", textbookRef: "细胞生物学教材 · Ch.15", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.cell_biology.u5", title: "GPCR 受体酪氨酸激酶 RTK 与 MAPK/PI3K 胞内信号传导", textbookRef: "Alberts 细胞分子生物学 · Ch.15", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.cell_biology.u6", title: "干细胞多能性诱导 iPSC 与细胞外基质 ECM 黏附迁移", textbookRef: "Alberts 细胞分子生物学 · Ch.19/22", xp: 34)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["lif.hs_genetics_molec"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "lif.biochemistry",
                title: "生物化学与分子代谢",
                subtitle: "Biochemistry & Molecular Metabolism",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "解析蛋白质三维折叠、酶催化动力学、糖酵解与三羧酸能量代谢网络。",
                keyConcepts: ["蛋白折叠", "米氏动力学", "ATP合成", "代谢通路调控"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.biochemistry.u1", title: "蛋白质一二三四级折叠、Ramachandran 图与分子伴侣", textbookRef: "Lehninger 生物化学 · Ch.3–Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.biochemistry.u2", title: "米氏方程 Km/Vmax、可逆抑制动力学与变构协同效应", textbookRef: "Lehninger 生物化学 · Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.biochemistry.u3", title: "糖酵解、三羧酸循环 TCA 调控枢纽与磷酸戊糖途径", textbookRef: "Lehninger 生物化学 · Ch.14–16", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.biochemistry.u4", title: "线粒体氧化磷酸化复合物 I–IV 质子梯度与 ATP 合酶", textbookRef: "Lehninger 生物化学 · Ch.19", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.biochemistry.u5", title: "脂肪酸 β-氧化、胆固醇与氮平衡尿素循环氨基酸代谢", textbookRef: "Lehninger 生物化学 · Ch.17–18", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.biochemistry.u6", title: "糖异生、胰岛素胰高血糖素整合跨器官能量稳态", textbookRef: "Lehninger 生物化学 · Ch.23", xp: 34)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["lif.hs_genetics_molec", "nat.hs_chemistry"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "lif.anatomy_physio",
                title: "人体解剖学与生理学",
                subtitle: "Human Anatomy & Physiology",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "系统掌握心血管、呼吸、神经内分泌与肾脏排泄的精密器官协作机制。",
                keyConcepts: ["动作电位", "血流动力学", "内分泌反馈", "酸碱平衡"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.anatomy_physio.u1", title: "全身骨关节韧带、骨格肌起止杠杆与横桥滑行收缩原理", textbookRef: "系统解剖学 + Guyton 生理学", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.anatomy_physio.u2", title: "心动周期瓣膜音律、ECG 心电波形与血压动脉微循环调控", textbookRef: "Guyton 医学生理学 · Ch.9–20", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.anatomy_physio.u3", title: "肺通气顺应性表面活性物质、血氧解离曲线与酸碱代偿", textbookRef: "Guyton 医学生理学 · Ch.38–42", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.anatomy_physio.u4", title: "肾小管逆流倍增浓缩尿液、RAAS 肾素-血管紧张素系统", textbookRef: "Guyton 医学生理学 · Ch.26–32", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.anatomy_physio.u5", title: "胃肠蠕动慢波电节律、内分泌激素谱与肝胆代谢解毒", textbookRef: "Guyton 医学生理学 · Ch.63–75", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.anatomy_physio.u6", title: "中枢脑脊髓解剖传导束、自主交感副交感拮抗与感官神经", textbookRef: "格氏解剖学 + 生理学 · Ch.46", xp: 38)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["lif.hs_homeostasis_biotech"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "lif.microbiology",
                title: "微生物学与免疫学基础",
                subtitle: "Microbiology & Immunology",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "认识细菌病毒复制机制以及先天免疫、适应性 T/B 细胞与抗体应答网络。",
                keyConcepts: ["病原体机制", "MHC抗原呈递", "抗体亲和成熟", "疫苗原理"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.microbiology.u1", title: "革兰氏阳阴性细菌细胞壁肽聚糖、芽孢及真菌放线菌", textbookRef: "Brock 微生物生物学 · Ch.2–Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "lif.microbiology.u2", title: "DNA/RNA/逆转录病毒复制周期、噬菌体溶原裂解转换", textbookRef: "病毒学导论 · Ch.3–Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.microbiology.u3", title: "固有免疫 TLRs 模式识别、补体系统膜攻击复合物 MAC", textbookRef: "Janeway 免疫生物学 · Ch.2–Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.microbiology.u4", title: "MHC-I/II 抗原呈递、V(D)J 重排受体库与 T/B 激活双信号", textbookRef: "Janeway 免疫生物学 · Ch.5–Ch.9", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.microbiology.u5", title: "中枢外周免疫耐受、自身免疫机制与 I–IV 型超敏反应", textbookRef: "Janeway 免疫生物学 · Ch.14–15", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.microbiology.u6", title: "黏膜免疫共生菌群微生物组与 mRNA/灭活疫苗佐剂原理", textbookRef: "现代免疫与微生物组前沿", xp: 34)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["lif.hs_homeostasis_biotech", "nat.hs_chemistry"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "lif.molecular_genetics",
                title: "分子生物学与基因组学",
                subtitle: "Molecular Biology & Genomics",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "剖析中心法则转录调控、表观遗传修饰、单细胞测序与功能基因组图谱。",
                keyConcepts: ["转录因子调控", "表观遗传学", "RNA剪接", "单细胞测序"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.molecular_genetics.u1", title: "原核与真核染色质重塑、复制叉端粒酶与 DNA 损伤修复", textbookRef: "Watson 基因的分子生物学 · Ch.8–11", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.molecular_genetics.u2", title: "RNA 聚合酶转录起始、剪接体剪切与表观遗传甲基化组蛋白", textbookRef: "基因的分子生物学 · Ch.12–14", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.molecular_genetics.u3", title: "核糖体翻译调控、miRNA/lncRNA 沉默与相分离转录凝集", textbookRef: "现代分子生物学 · Ch.15", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.molecular_genetics.u4", title: "非孟德尔遗传（母系线粒体/印记）与 GWAS 全基因组关联", textbookRef: "人类遗传学原理 · Ch.8–Ch.14", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.molecular_genetics.u5", title: "多基因病 PRS 风险评分、连锁不平衡与群体哈代-温伯格", textbookRef: "群体与数量遗传学 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.molecular_genetics.u6", title: "二代/三代单分子长读长测序与单细胞 scRNA-seq/空间转录", textbookRef: "前沿基因组技术综述", xp: 38)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["lif.cell_biology", "lif.biochemistry"],
                isMilestone: true,
                customOrder: 70
            ),
            TechTreeNode(
                id: "lif.neuroscience",
                title: "神经科学与脑认知机制",
                subtitle: "Neuroscience & Brain Mechanisms",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "从突触可塑性、神经环路编码到记忆巩固、注意控制与意识研究。",
                keyConcepts: ["突触可塑性", "神经环路", "海马记忆编码", "计算神经科学"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.neuroscience.u1", title: "Hodgkin-Huxley 离子电导数学方程与树突电缆整合计算", textbookRef: "Kandel 神经科学原理 · Ch.6–10", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.neuroscience.u2", title: "谷氨酸/GABA/多巴胺/5-羟色胺递质合成释放与受体机制", textbookRef: "Kandel 神经科学原理 · Ch.11–14", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.neuroscience.u3", title: "视听躯体感觉通路丘脑中继与初级皮层功能柱编码表征", textbookRef: "Kandel 神经科学原理 · Ch.21–31", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.neuroscience.u4", title: "海马 LTP 长时程增强、CA3 模式补全与情景记忆巩固", textbookRef: "Kandel 神经科学原理 · Ch.65–67", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.neuroscience.u5", title: "基底神经节直接间接环路、小脑运动协调与睡眠昼夜节律", textbookRef: "Kandel 神经科学原理 · Ch.42–46", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.neuroscience.u6", title: "前额叶执行控制、奖励多巴胺预测误差 TD 与情感神经环路", textbookRef: "认知与计算神经科学", xp: 38)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["lif.anatomy_physio", "lif.biochemistry"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "lif.pharmacology",
                title: "病理学与临床药理学",
                subtitle: "Pathology & Clinical Pharmacology",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究疾病发生病理演变、药物构效关系、药代动力学(PK/PD)与临床试验设计。",
                keyConcepts: ["构效关系", "PK/PD模型", "随机对照试验", "耐药机制"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.pharmacology.u1", title: "细胞水肿变性坏死焦亡、炎症血管渗出及肿瘤癌前异型增生", textbookRef: "Robbins 病理学基础 · Ch.1–Ch.7", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.pharmacology.u2", title: "心衰缺血休克、动脉粥样硬化血栓与多器官纤维化病生理", textbookRef: "Robbins 病理学基础 · Ch.8–Ch.11", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.pharmacology.u3", title: "药代动力学 ADME（首过效应/半衰期/生物利用度/稳态血浓）", textbookRef: "Katzung 临床药理学 · Ch.1–Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.pharmacology.u4", title: "药效动力学激动拮抗剂 量效曲线、治疗指数与 CYP450 代谢", textbookRef: "Katzung 临床药理学 · Ch.2/4", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.pharmacology.u5", title: "神经血管感染与抗肿瘤靶向激酶抑制剂临床用药规律", textbookRef: "临床药理学 · 系统用药", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.pharmacology.u6", title: "药品不良反应分型、临床 I–IV 期药物试验设计与毒理安全评估", textbookRef: "新药研发与毒理学概论", xp: 36)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["lif.anatomy_physio", "lif.microbiology", "nat.inorganic_chem"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "lif.epidemiology",
                title: "流行病学与生物统计学",
                subtitle: "Epidemiology & Biostatistics",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "利用队列研究、生存分析与传染病动力学模型评估人群健康干预策略。",
                keyConcepts: ["队列与病例对照", "Cox生存分析", "SEIR传播模型", "Meta分析"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.epidemiology.u1", title: "发病率患病率标化率与传染病 R0/有效再生数动力学 SEIR", textbookRef: "流行病学基础 · Ch.2–Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.epidemiology.u2", title: "队列研究、病例对照（OR/RR）与混杂偏倚匹配分层控制", textbookRef: "Rothman 现代流行病学 · Ch.5–Ch.8", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.epidemiology.u3", title: "分类预测 ROC/AUC、敏感度特异度与诊断筛检贝叶斯决策", textbookRef: "生物统计学 · Ch.7", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.epidemiology.u4", title: "Kaplan-Meier 生存曲线、Log-Rank 与 Cox 比例风险回归", textbookRef: "生存分析教材 · Ch.2–Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.epidemiology.u5", title: "广义线性模型（Logistic/Poisson）与混合效应纵向重复测量", textbookRef: "高等生物统计 · Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.epidemiology.u6", title: "随机对照临床试验 RCT 盲法意向性分析 ITT 与系统综述 Meta", textbookRef: "循证医学与临床试验 · Ch.3", xp: 36)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["lif.microbiology", "fnd.prob_stats"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "lif.bioinformatics",
                title: "生物信息学与计算生物学",
                subtitle: "Bioinformatics & Computational Biology",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "使用动态规划比对、隐马尔可夫模型与蛋白质结构预测算法解码生命大数据。",
                keyConcepts: ["序列比对", "蛋白结构预测", "多组学整合", "系统生物学"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.bioinformatics.u1", title: "全局/局部序列比对 Needleman-Wunsch/Smith-Waterman 与 BLAST", textbookRef: "生物信息学算法 · Ch.3–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.bioinformatics.u2", title: "De Bruijn 图全基因组拼接、BWT-FM 索引比对与变异检测 VCF", textbookRef: "生信核心算法与工具链 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.bioinformatics.u3", title: "系统发育最大似然/贝叶斯构树模型与选择压力 dN/dS 检验", textbookRef: "计算分子演化 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "lif.bioinformatics.u4", title: "转录组差异表达负二项分布（DESeq2）、共表达与通路富集", textbookRef: "多组学数据分析 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.bioinformatics.u5", title: "隐马尔可夫 HMM 基因结构预测与 AlphaFold 蛋白结构预测", textbookRef: "结构生物信息学前沿", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.bioinformatics.u6", title: "空间转录组细胞通讯互作建模与多模态临床组学融合推断", textbookRef: "计算系统生物学前沿", xp: 38)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["lif.biochemistry", "cmp.data_algo", "fnd.prob_stats"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "lif.clinical_diagnostics",
                title: "诊断学、内外科通论与循证临床",
                subtitle: "Clinical Medicine: Diagnostics, Internal Medicine & EBM",
                domain: .lifeMedicine,
                tier: .specialization,
                stage: .undergraduate,
                summary: "连接基础医学与真实临床：体格检查问诊、医学影像与检验判读、常见心肺消化内分泌急症与循证临床试验。",
                keyConcepts: ["问诊病史采集与心肺听诊", "血气生化与 CT/MRI 影像阅读", "内科多系统鉴别诊断路径", "随机对照临床试验与医学统计"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.clinical_diagnostics.u1", title: "临床规范病史采集问诊艺术与全身系统体格视触叩听检查", textbookRef: "临床诊断学 · Ch.1–Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.clinical_diagnostics.u2", title: "十二导联心电图 ECG 节律缺血判定与血气酸碱电解质分析", textbookRef: "临床检验与心电判读 · Ch.4", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.clinical_diagnostics.u3", title: "X 线、CT 多平面重建与 MRI T1/T2/DWI 经典影像读片", textbookRef: "医学影像诊断学 · Ch.2–Ch.6", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.clinical_diagnostics.u4", title: "呼吸循环消化内分泌内科常见急危重症鉴别诊断流程树", textbookRef: "实用内科学 · 症状鉴别", xp: 42),
                    TechTreeKnowledgeUnit(id: "lif.clinical_diagnostics.u5", title: "无菌术、围手术期水电解质评估与创伤休克急救外科总论", textbookRef: "外科学总论 · Ch.3–Ch.9", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.clinical_diagnostics.u6", title: "循证临床指南 GRADE 分级证据阅读与医患共享决策沟通", textbookRef: "循证临床实践 · Ch.5", xp: 36)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["lif.anatomy_physio", "lif.pharmacology", "lif.epidemiology"],
                isMilestone: false,
                customOrder: 656
            ),
            TechTreeNode(
                id: "lif.gene_editing",
                title: "基因编辑与合成生物学",
                subtitle: "Gene Editing & Synthetic Biology",
                domain: .lifeMedicine,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "结合 CRISPR 碱基/先导编辑与人工基因线路设计，重编程细胞功能与生物制造。",
                keyConcepts: ["CRISPR-Cas系统", "碱基与先导编辑", "人工基因线路", "生物安全锁"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.gene_editing.u1", title: "ZFN/TALEN 至 CRISPR-Cas9 切割双链修复 NHEJ/HDR 机制", textbookRef: "基因编辑技术原理 · Ch.1–Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.gene_editing.u2", title: "单碱基编辑器 CBE/ABE 与引导编辑 Prime Editing 精准改写", textbookRef: "基因编辑新工具综述", xp: 42),
                    TechTreeKnowledgeUnit(id: "lif.gene_editing.u3", title: "脱靶效应全基因组高通量 GUIDE-seq 检测与高保真变体工程", textbookRef: "基因编辑安全与质控 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.gene_editing.u4", title: "AAV 腺相关病毒与脂质纳米颗粒 LNP 器官靶向递送系统", textbookRef: "体内基因治疗递送工程", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.gene_editing.u5", title: "合成生物学标准生物元件（BioBricks）、逻辑门与振荡基因电路", textbookRef: "合成生物学导论 · Ch.3–Ch.6", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.gene_editing.u6", title: "从头最小化合成基因组与无细胞代谢途径人工定向演化", textbookRef: "合成生命前沿专论", xp: 42)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["lif.molecular_genetics", "lif.bioinformatics"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "lif.precision_medicine",
                title: "精准医疗与肿瘤免疫疗法",
                subtitle: "Precision Oncology & Immunotherapy",
                domain: .lifeMedicine,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "融合 CAR-T 细胞疗法、mRNA 肿瘤疫苗与多组学伴随诊断实现个体化靶向治疗。",
                keyConcepts: ["CAR-T疗法", "免疫检查点", "液体活检", "AI药物发现"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.precision_medicine.u1", title: "肿瘤基因组驱动突变 vs 乘客突变、克隆演化与微环境免疫逃逸", textbookRef: "肿瘤分子生物学 · Weinberg", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.precision_medicine.u2", title: "免疫检查点抑制剂 PD-1/PD-L1/CTLA-4 与耐药机理剖析", textbookRef: "肿瘤免疫治疗前沿 · Ch.3", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.precision_medicine.u3", title: "嵌合抗原受体 CAR-T/TCR-T 细胞设计、CRS 控制与实体瘤突破", textbookRef: "细胞免疫疗法工程 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "lif.precision_medicine.u4", title: "液体活检 ctDNA 微小残留病灶 MRD 早筛与伴随诊断", textbookRef: "精准肿瘤临床转化 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.precision_medicine.u5", title: "PROTAC 靶向蛋白降解与 ADC 抗体偶联药物精准投递设计", textbookRef: "现代创新药物化学 · Ch.6", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.precision_medicine.u6", title: "肿瘤新抗原 mRNA 个性化治疗疫苗设计与单细胞疗效预测", textbookRef: "癌症个性化疫苗前沿", xp: 40)
                ],
                estimatedHours: 50,
                prerequisiteIDs: ["lif.pharmacology", "lif.molecular_genetics", "nat.organic_chem"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "lif.bci_neurotech",
                title: "脑机接口与神经工程前沿",
                subtitle: "Brain-Computer Interfaces & Neurotech",
                domain: .lifeMedicine,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "连接柔性微电极阵列、神经信号解码算法与运动/语言假体重建技术。",
                keyConcepts: ["神经尖峰解码", "柔性电极", "闭环神经调控", "神经假体"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.bci_neurotech.u1", title: "侵入式柔性电极阵列 CMOS 集成微针与组织免疫相容", textbookRef: "神经工程与电极物理 · Ch.2", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.bci_neurotech.u2", title: "非侵入 EEG/fMRI/fNIRS 模态时空分辨率物理边界权衡", textbookRef: "脑信号采集工程 · Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "lif.bci_neurotech.u3", title: "高频神经元 Spike 分选、LFP 频带滤波与低信噪比实时解码", textbookRef: "脑机接口解码算法 · Ch.4", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.bci_neurotech.u4", title: "闭环运动意图假肢控制与语音喉肌神经信号高速文本重建", textbookRef: "BCI 临床重建突破综述", xp: 42),
                    TechTreeKnowledgeUnit(id: "lif.bci_neurotech.u5", title: "双向神经调控：深部脑刺激 DBS 与聚焦超声自适应反馈", textbookRef: "神经调控技术原理 · Ch.6", xp: 38),
                    TechTreeKnowledgeUnit(id: "lif.bci_neurotech.u6", title: "神经解码隐私权保护与脑机长期在体稳定临床转化挑战", textbookRef: "神经技术伦理与规制", xp: 36)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["lif.neuroscience", "cmp.machine_learning", "eng.signal_control"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "lif.longevity_regen",
                title: "再生医学与衰老生物学",
                subtitle: "Regenerative Medicine & Aging Biology",
                domain: .lifeMedicine,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "探索 iPSC 诱导多能干细胞、类器官构建、细胞重编程与长寿干预机制。",
                keyConcepts: ["iPSC重编程", "类器官模型", "端粒与衰老时钟", "衰老细胞清除"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.longevity_regen.u1", title: "衰老十二大分子标志（端粒/表观遗传时钟/细胞衰老 SASP）", textbookRef: "Hallmarks of Aging 综述", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.longevity_regen.u2", title: "山中因子 Yamanaka OSKM 部分重编程与表观遗传年轻化重置", textbookRef: "再生与抗衰前沿 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "lif.longevity_regen.u3", title: "Senolytics 精准清除衰老细胞与 mTOR/NAD+/AMPK 代谢通路", textbookRef: "长寿干预药理学机制", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.longevity_regen.u4", title: "体外类器官（Organoids）自组织发育模型与高通量疾病建模", textbookRef: "干细胞与类器官工程 · Ch.5", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.longevity_regen.u5", title: "生物 3D 打印多血管支架与异种基因编辑器官移植抗排斥", textbookRef: "组织工程与移植前沿 · Ch.6", xp: 40),
                    TechTreeKnowledgeUnit(id: "lif.longevity_regen.u6", title: "健康寿命（Healthspan）多组学衰老时钟定量评估标准体系", textbookRef: "衰老临床转化与评估", xp: 38)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["lif.molecular_genetics", "lif.pharmacology", "lif.epidemiology"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "lif.horizon_life_consciousness",
                title: "生命合成与神经意识科学边界",
                subtitle: "Horizon: Synthetic Life, Longevity & Consciousness",
                domain: .lifeMedicine,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "抵达生命科学与临床医学的最外沿：人工最小基因组与从头生命设计、器官再生、脑意识神经相关物与全周期医学。",
                keyConcepts: ["从头设计蛋白与人工合成细胞", "细胞重编程与衰老逆转限界", "意识神经相关物 NCC 与高通量脑机", "跨尺度数字孪生人体医学模型"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "lif.horizon_life_consciousness.u1", title: "细胞全基因组网络与多尺度虚拟数字细胞完整可计算边界", textbookRef: "系统生物学终极目标", xp: 46),
                    TechTreeKnowledgeUnit(id: "lif.horizon_life_consciousness.u2", title: "从非生命化学网络跨越至人工从头设计合成细胞边界", textbookRef: "人工生命与合成基因组限界", xp: 48),
                    TechTreeKnowledgeUnit(id: "lif.horizon_life_consciousness.u3", title: "器官组织损伤不可逆逆转、衰老时钟上限与生命再生边界", textbookRef: "再生长寿医学边界", xp: 46),
                    TechTreeKnowledgeUnit(id: "lif.horizon_life_consciousness.u4", title: "大脑千亿突触连接组映射与主观体验（Qualia）神经相关物", textbookRef: "意识科学最外层未决命题", xp: 50),
                    TechTreeKnowledgeUnit(id: "lif.horizon_life_consciousness.u5", title: "基因编辑生殖系边界与人机混合智能生命伦理全球共识", textbookRef: "人类生命未来边界档案", xp: 46),
                    TechTreeKnowledgeUnit(id: "lif.horizon_life_consciousness.u6", title: "生命科学从个体保健到临床医疗至全谱百科已知体系总检", textbookRef: "生命与医学学科已知边界全览", xp: 46)
                ],
                estimatedHours: 52,
                prerequisiteIDs: ["lif.gene_editing", "lif.precision_medicine", "lif.bci_neurotech", "lif.longevity_regen", "lif.clinical_diagnostics"],
                isMilestone: true,
                customOrder: 795
            )
        ]
    }

    // MARK: - 5. 工程制造与能源材料 (22 nodes)
    private static func engineeringTechK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "eng.design_thinking",
                title: "工程思维与系统设计入门",
                subtitle: "Engineering Design Thinking",
                domain: .engineeringTech,
                tier: .literacy,
                stage: .elementary,
                summary: "掌握约束权衡、失效模式分析(FMEA)、系统边界定义与原型快速迭代方法。",
                keyConcepts: ["约束与权衡", "安全系数", "原型迭代", "可靠性工程"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.design_thinking.u1", title: "从需求洞察与痛点拆解精确定义工程设计约束条件", textbookRef: "工程导论 · 设计思维 Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "eng.design_thinking.u2", title: "功能分解与形态学矩阵（Morphological Chart）多解发散", textbookRef: "工程设计方法 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.design_thinking.u3", title: "方案多维度权重决策矩阵：成本、性能、可制造与可靠性", textbookRef: "工程设计方法 · Ch.4", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.design_thinking.u4", title: "快速低保真原型验证（Paper/CAD）与“失败-反馈”缩圈迭代", textbookRef: "以用户为中心的设计 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "eng.design_thinking.u5", title: "FMEA 失效模式分析初步：识别最薄弱环节点", textbookRef: "可靠性工程入门 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.design_thinking.u6", title: "工程伦理、人机尺度舒适区与可拆解环保绿色设计准则", textbookRef: "可持续工程通识 · Ch.5", xp: 18)
                ],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "eng.k6_handcraft_tool",
                title: "小学劳动与通用技术：工具与简单机械",
                subtitle: "K1–K6 Simple Machines, Tools & Craft",
                domain: .engineeringTech,
                tier: .literacy,
                stage: .elementary,
                summary: "安全使用尺规剪锯钳等常用工具，体验杠杆、滑轮、斜面与齿轮传动，完成纸桥承重或木制小车作品。",
                keyConcepts: ["尺规精度测量与安全操作", "杠杆轮轴齿轮机械原型", "三角桁架稳定性实践", "草图构思到实物试制改进"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.k6_handcraft_tool.u1", title: "直尺角尺游标粗测、手锯美工刀剥线钳等常用工具安全规范", textbookRef: "小学劳动与技术 · 工具篇", xp: 14),
                    TechTreeKnowledgeUnit(id: "eng.k6_handcraft_tool.u2", title: "等臂/省力/费力杠杆支点实测与定滑轮动滑轮组省力体验", textbookRef: "小学科学与工程 · 简单机械", xp: 16),
                    TechTreeKnowledgeUnit(id: "eng.k6_handcraft_tool.u3", title: "斜面省力斜面坡度测定及齿轮啮合加速减速传动组装", textbookRef: "小学工程实践 · 机械传动", xp: 16),
                    TechTreeKnowledgeUnit(id: "eng.k6_handcraft_tool.u4", title: "三角形稳定桁架与拱形桥梁结构设计并测试承重极限", textbookRef: "小学 STEM · 纸桥/木桥制作", xp: 18),
                    TechTreeKnowledgeUnit(id: "eng.k6_handcraft_tool.u5", title: "橡皮筋/风力/重力小车轮轴摩擦调节与直线跑偏矫正", textbookRef: "小学工程实践 · 动力车", xp: 16),
                    TechTreeKnowledgeUnit(id: "eng.k6_handcraft_tool.u6", title: "从问题草图、选材裁剪组装到测试反思迭代工程思维启蒙", textbookRef: "小学工程设计循环 · Ch.1", xp: 16)
                ],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 805
            ),
            TechTreeNode(
                id: "eng.workshop_cad",
                title: "工程制图、公差与测量常识",
                subtitle: "Technical Drawing, CAD & Metrology",
                domain: .engineeringTech,
                tier: .core,
                stage: .middleSchool,
                summary: "学习三维参数化建模、几何尺寸与公差(GD&T)及精密制造基础工艺。",
                keyConcepts: ["三视图投影", "GD&T公差", "参数化CAD", "精密量具"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.workshop_cad.u1", title: "国标机械制图图幅比例、粗实线细虚线中心线与表面粗糙度", textbookRef: "工程图学基础 · Ch.1–2", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.workshop_cad.u2", title: "组合体形体分析画法、局部放大与断面图完整表达", textbookRef: "工程图学基础 · Ch.4–6", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.workshop_cad.u3", title: "标准件螺纹键销滚动轴承国标代号与常用装配配合公差带", textbookRef: "工程图学与互换性 · Ch.8", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.workshop_cad.u4", title: "参数化草图全约束建模、特征树回溯与多零件装配干涉检查", textbookRef: "现代三维 CAD 实战 · Ch.3", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.workshop_cad.u5", title: "钳工划线钻孔攻丝基本操作与激光切割/3D打印公差补偿", textbookRef: "现代金工与快速成形", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.workshop_cad.u6", title: "检验测量误差剔除与典型部件爆炸装配工艺规程卡片编制", textbookRef: "制造工艺基础 · Ch.2", xp: 20)
                ],
                estimatedHours: 16,
                prerequisiteIDs: ["eng.k6_handcraft_tool", "eng.design_thinking"],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "eng.ms_blueprint_craft",
                title: "初中制图与结构：三视图、模型制作",
                subtitle: "Middle School Technical Drawing & Prototyping",
                domain: .engineeringTech,
                tier: .core,
                stage: .middleSchool,
                summary: "掌握正投影长对正高平齐宽相等规律，阅读剖视图与装配草图，动手体验开源硬件焊接与结构加载试验。",
                keyConcepts: ["正投影与机械三视图识读", "公差配合与游标卡尺千分尺", "电子焊接与万用表排障", "木竹/金属小型结构承压实验"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.ms_blueprint_craft.u1", title: "中心投影与正投影原理、“长对正高平齐宽相等”三视图规范", textbookRef: "初中劳动技术 · 制图基础", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.ms_blueprint_craft.u2", title: "尺寸标注三要素（界线/线/数字）与简单剖视图表达内腔", textbookRef: "初中制图与草图规范 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.ms_blueprint_craft.u3", title: "游标卡尺（0.02mm）与螺旋测微器精确读数及公差概念", textbookRef: "初中物理/工程测量实践", xp: 18),
                    TechTreeKnowledgeUnit(id: "eng.ms_blueprint_craft.u4", title: "安全使用电烙铁焊接洞洞板、万用表测通断与阻值压降", textbookRef: "初中电子制作技能实训", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.ms_blueprint_craft.u5", title: "简单三维模型（Tinkercad/Blender）拉伸布尔与 3D 打印切片", textbookRef: "初中创客制造入门", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.ms_blueprint_craft.u6", title: "竹木/亚克力小型桁架、连杆机构激光切割装配承压检测", textbookRef: "初中结构工艺实操项目", xp: 20)
                ],
                estimatedHours: 20,
                prerequisiteIDs: ["eng.k6_handcraft_tool", "eng.design_thinking", "fnd.ms_plane_geometry"],
                isMilestone: false,
                customOrder: 822
            ),
            TechTreeNode(
                id: "eng.ms_electricity_robot",
                title: "初中电工与开源硬件机器人",
                subtitle: "Middle School Practical Circuits & Microcontrollers",
                domain: .engineeringTech,
                tier: .core,
                stage: .middleSchool,
                summary: "安全用电常识与家庭配电电路、电机驱动与步进舵机控制、超声波红外循迹及结构机构联动装配。",
                keyConcepts: ["交流安全用电与家庭空气开关", "直流电机 H 桥驱动与舵机 PWM", "传感器阈值校准与闭环循迹", "连杆曲柄机构组装调校"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.ms_electricity_robot.u1", title: "家庭交流电 220V 火零地线识别、空气开关漏保与触电急救", textbookRef: "初中安全用电与家庭电路", xp: 18),
                    TechTreeKnowledgeUnit(id: "eng.ms_electricity_robot.u2", title: "发光二极管极性限流电阻、蜂鸣器与光敏电阻光控小夜灯", textbookRef: "初中基础电子实验", xp: 18),
                    TechTreeKnowledgeUnit(id: "eng.ms_electricity_robot.u3", title: "L298N / H 桥直流电机正反转与 PWM 占空比调速控制", textbookRef: "初中开源机器人 · 驱动篇", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.ms_electricity_robot.u4", title: "超声波测距避障与红外对管黑线 PID 粗略循迹算法实现", textbookRef: "初中开源机器人 · 传感篇", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.ms_electricity_robot.u5", title: "舵机角度脉冲宽度调节与四连杆、曲柄滑块机械机构组装", textbookRef: "初中机械机构装配", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.ms_electricity_robot.u6", title: "电池供电稳压防反接检查及整机线路走线扎带工程整理", textbookRef: "创客机器人调试实战", xp: 18)
                ],
                estimatedHours: 18,
                prerequisiteIDs: ["eng.k6_handcraft_tool", "nat.k6_nature_explore"],
                isMilestone: false,
                customOrder: 825
            ),
            TechTreeNode(
                id: "eng.hs_design_structure",
                title: "高中通用技术 I：结构受力与工艺流程",
                subtitle: "High School Structural Mechanics & Process Design",
                domain: .engineeringTech,
                tier: .core,
                stage: .highSchool,
                summary: "学习通用技术必修模块：构件五种基本受力（拉压剪弯扭）、结构稳定性与强度设计、流程时序优化与金工木工工艺。",
                keyConcepts: ["结构五类基本内力与形变", "重心支撑面与桁架稳定性优化", "工期网络图与流程瓶颈消除", "方案权衡矩阵与人机工程规范"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.hs_design_structure.u1", title: "结构五种基本受力（受拉/受压/受剪切/受扭转/受弯曲）辨析", textbookRef: "高中通用技术必修二 · Ch.1", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.hs_design_structure.u2", title: "影响结构稳定性的三要素（重心高度/支撑面/几何形状）", textbookRef: "高中通用技术必修二 · 结构设计", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.hs_design_structure.u3", title: "利用材料截面惯性矩（工字/空心管）与连接节点方式强固设计", textbookRef: "高中通用技术必修二 · 结构优化", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.hs_design_structure.u4", title: "时序与环节划分、流程方框图绘制与串并行工艺工期缩减", textbookRef: "高中通用技术必修二 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "eng.hs_design_structure.u5", title: "系统的整体性相关性目的性及复杂项目冲突优化求解权衡", textbookRef: "高中通用技术必修二 · Ch.3", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.hs_design_structure.u6", title: "设计全流程国标规范人机工程尺寸测试评价与改进方案撰写", textbookRef: "高中通用技术必修一 · 全册", xp: 22)
                ],
                estimatedHours: 22,
                prerequisiteIDs: ["eng.ms_blueprint_craft", "eng.workshop_cad", "nat.ms_physics"],
                isMilestone: true,
                customOrder: 832
            ),
            TechTreeNode(
                id: "eng.hs_control_electronic",
                title: "高中通用技术 II：开环闭环控制与电子电路",
                subtitle: "High School Control Loops & Logic Electronics",
                domain: .engineeringTech,
                tier: .core,
                stage: .highSchool,
                summary: "掌握开环与反馈闭环控制系统框图、抗干扰鲁棒性、三极管开关放大特性及与或非门组合逻辑电路设计。",
                keyConcepts: ["控制方框图：给定/控制器/执行器", "闭环负反馈与抗干扰抑制", "三极管饱和截止与继电器驱动", "数字与或非门及触发器逻辑"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.hs_control_electronic.u1", title: "开环（定时/声控灯）与闭环负反馈控制系统五大方框图", textbookRef: "高中通用技术必修二 · Ch.4", xp: 24),
                    TechTreeKnowledgeUnit(id: "eng.hs_control_electronic.u2", title: "闭环控制器比较、外部干扰量识别与典型恒温水箱防抖控制", textbookRef: "高中通用技术必修二 · 控制分析", xp: 24),
                    TechTreeKnowledgeUnit(id: "eng.hs_control_electronic.u3", title: "常用物理量传感器（温度热敏/干簧管/光敏/湿敏）选型接法", textbookRef: "高中通用技术选修 · 电子控制", xp: 22),
                    TechTreeKnowledgeUnit(id: "eng.hs_control_electronic.u4", title: "NPN/PNP 三极管截止放大饱和三区与驱动继电器续流二极管", textbookRef: "高中电子控制技术 · Ch.2–3", xp: 24),
                    TechTreeKnowledgeUnit(id: "eng.hs_control_electronic.u5", title: "基本与/或/非/与非逻辑门真值表与简明组合电路防盗报警设计", textbookRef: "高中数字逻辑基础 · Ch.4", xp: 24),
                    TechTreeKnowledgeUnit(id: "eng.hs_control_electronic.u6", title: "555 多谐振荡定时电路识读及面包板实操故障电压排查法", textbookRef: "高中电子制作与调试", xp: 22)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["eng.ms_electricity_robot", "eng.hs_design_structure"],
                isMilestone: false,
                customOrder: 835
            )
        ]
    }

    private static func engineeringTechAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "eng.stat_dynamics",
                title: "工程力学与结构静动力学",
                subtitle: "Engineering Mechanics & Structures",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "分析桁架梁板应力应变、疲劳断裂、结构模态与有限元数值仿真基础。",
                keyConcepts: ["应力应变张量", "屈曲与疲劳", "有限元FEA", "模态振动"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.stat_dynamics.u1", title: "空间任意力系简化主矢主矩、摩擦自锁与桁架节点截面解法", textbookRef: "静力学（Hibbeler / 哈工大）· Ch.2–6", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.stat_dynamics.u2", title: "材料力学轴向拉压、剪切、圆轴扭转与梁剪力弯矩图绘制", textbookRef: "材料力学 · Ch.1–Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.stat_dynamics.u3", title: "弯曲正应力、莫尔圆主应力强度理论（第一至第四强度校核）", textbookRef: "材料力学 · Ch.6–Ch.8", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.stat_dynamics.u4", title: "压杆稳定欧拉临界载荷与静不定结构叠加能量虚功法求解", textbookRef: "材料力学 · Ch.9–Ch.11", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.stat_dynamics.u5", title: "质点及刚体平面运动学合成（牵连加速度/科里奥利加速度）", textbookRef: "理论动力学 · Ch.6–Ch.8", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.stat_dynamics.u6", title: "动能定理、动量矩与多自由度微振动固有频率模态提取", textbookRef: "动力学与振动基础 · Ch.9", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["eng.hs_design_structure", "nat.hs_physics_mech"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "eng.thermo_fluid",
                title: "工程热力学与流体力学",
                subtitle: "Thermodynamics & Fluid Mechanics",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握热机循环、熵产分析、纳维-斯托克斯方程、湍流边界层与传热换热设计。",
                keyConcepts: ["卡诺循环", "伯努利与NS方程", "雷诺数与湍流", "对流传热"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.thermo_fluid.u1", title: "热力学闭口开口系统第一定律、卡诺循环与熵增不可逆分析", textbookRef: "工程热力学 · Ch.1–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.thermo_fluid.u2", title: "水蒸气相变、湿空气焓湿图与朗肯发电/蒸汽压缩制冷循环", textbookRef: "工程热力学 · Ch.7–Ch.10", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.thermo_fluid.u3", title: "导热傅里叶/对流牛顿冷却与黑体辐射斯特藩-玻尔兹曼换热", textbookRef: "传热学 · Ch.1–Ch.8", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.thermo_fluid.u4", title: "流体静压与控制体雷诺输运、伯努利能量方程及粘性流态", textbookRef: "流体力学 · Ch.1–Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.thermo_fluid.u5", title: "纳维-斯托克斯 N-S 方程、层流泊肃叶解与边界层阻力分离", textbookRef: "流体力学 · Ch.6–Ch.8", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.thermo_fluid.u6", title: "一维定常可压缩流马赫数、正激波与拉瓦尔超音速喷管", textbookRef: "空气动力学初步 · Ch.9", xp: 38)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["eng.hs_design_structure", "nat.hs_physics_em_thermo"],
                isMilestone: true,
                customOrder: 40
            ),
            TechTreeNode(
                id: "eng.circuits_elec",
                title: "电路分析与电子系统基础",
                subtitle: "Circuits & Electronics Engineering",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "理解基尔霍夫网络、运放滤波、MOSFET 开关器件、数字逻辑与嵌入式传感链路。",
                keyConcepts: ["拉普拉斯电路分析", "放大器与滤波", "CMOS数字逻辑", "PCB信号完整性"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.circuits_elec.u1", title: "KCL/KVL 节点网孔分析与戴维南/诺顿等效二端口网络变换", textbookRef: "模拟/电路分析基础 · Ch.1–Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.circuits_elec.u2", title: "RC/RL/RLC 一二阶动态响应与交流正弦稳态相量复阻抗功率", textbookRef: "电路分析 · Ch.7–Ch.10", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.circuits_elec.u3", title: "运算放大器虚短虚断反相/同相/差分/积分微分精密模拟前端", textbookRef: "模拟电子技术基础 · Ch.5–Ch.7", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.circuits_elec.u4", title: "MOSFET/BJT 小信号等效与共射共源放大频率响应稳定性", textbookRef: "模拟电子技术 · Ch.2–Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.circuits_elec.u5", title: "卡诺图化简、异步同步时序触发器 FSM 与 Verilog 硬件描述", textbookRef: "数字逻辑与数字设计 · Ch.3–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.circuits_elec.u6", title: "ADC/DAC 转换精度、开关电源 Buck/Boost 及高速 PCB 布线规范", textbookRef: "硬件电路工程实践 · Ch.8", xp: 36)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["eng.hs_control_electronic", "nat.hs_physics_em_thermo"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "eng.materials_basis",
                title: "材料科学基础与晶体结构",
                subtitle: "Fundamentals of Materials Science",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "关联晶体缺陷、相图热处理、金属陶瓷高分子微观组织与宏观力学/光电性能。",
                keyConcepts: ["晶体点阵与位错", "二元相图", "热处理强化", "高分子力学"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.materials_basis.u1", title: "金属晶体密排六方/面心体心立方点阵、晶向指数与空位位错", textbookRef: "材料科学基础 · Ch.1–Ch.3", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.materials_basis.u2", title: "合金固溶体相图共晶共析杠杆法则（铁碳相图奥氏体马氏体）", textbookRef: "材料科学基础 · Ch.5–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.materials_basis.u3", title: "菲克第一第二固体扩散定律与马氏体相变退火淬火热处理调控", textbookRef: "材料科学基础 · Ch.4/7", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.materials_basis.u4", title: "材料屈服加工硬化断裂韧性与疲劳 S-N 曲线蠕变失效机理", textbookRef: "材料力学行为 · Ch.6–Ch.10", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.materials_basis.u5", title: "高分子聚合物玻璃化转变、结晶力学行为与功能陶瓷离子传导", textbookRef: "高分子与陶瓷材料学", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.materials_basis.u6", title: "能带视角下半导体掺杂 p-n 结与复合材料界面增强力学模型", textbookRef: "电子材料与复合材料", xp: 36)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["eng.hs_design_structure", "nat.hs_chemistry"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "eng.signal_control",
                title: "信号系统与自动控制理论",
                subtitle: "Signals, Systems & Control Theory",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握频域响应、PID 与状态空间反馈、卡尔曼滤波与模型预测控制(MPC)。",
                keyConcepts: ["傅里叶与Z变换", "状态空间控制", "LQR/MPC", "鲁棒稳定性"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.signal_control.u1", title: "线性时不变 LTI 卷积积分、零极点物理意义与冲激阶跃响应", textbookRef: "Oppenheim 信号与系统 · Ch.2–Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.signal_control.u2", title: "连续离散傅里叶变换 FFT 快速谱分析与奈奎斯特采样防混叠", textbookRef: "数字信号处理 · Ch.2/8", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.signal_control.u3", title: "FIR 窗函数 vs IIR 巴特沃斯切比雪夫滤波器零相位实时滤波", textbookRef: "数字信号处理 · Ch.7", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.signal_control.u4", title: "传递函数根轨迹、奈奎斯特/伯德频域稳定裕度（GM/PM）", textbookRef: "自动控制原理 · Ch.4–Ch.6", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.signal_control.u5", title: "工业经典 PID 控制律（积分抗饱和/前馈补偿）与 Z-N 参数整定", textbookRef: "自动控制原理 · PID 工程篇", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.signal_control.u6", title: "状态空间可控性可观测性极点配置与 Luenberger 状态观测器", textbookRef: "现代控制工程 · Ch.9–Ch.10", xp: 40)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["eng.circuits_elec", "nat.electromagnetism", "fnd.calculus", "fnd.linear_algebra"],
                isMilestone: true,
                customOrder: 70
            ),
            TechTreeNode(
                id: "eng.vlsi_chip",
                title: "集成电路设计与半导体工艺",
                subtitle: "VLSI Design & Semiconductor Fabrication",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "覆盖 RTL 硬件描述、静态时序收敛、光刻蚀刻前道工艺与先进 Chiplet 封装。",
                keyConcepts: ["Verilog/RTL", "时序与功耗收敛", "极紫外光刻", "Chiplet互连"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.vlsi_chip.u1", title: "深亚微米 MOSFET 短沟道效应、FinFET/GAA 器件物理 I-V", textbookRef: "现代半导体器件物理 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.vlsi_chip.u2", title: "CMOS 反相器静态噪声容限与传输延迟 RC Elmore 模型估算", textbookRef: "Rabaey 数字集成电路 · Ch.3–5", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.vlsi_chip.u3", title: "高速加法器/SRAM 6T 单元时序建立保持（Setup/Hold）静态分析", textbookRef: "数字集成电路设计 · Ch.6/11", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.vlsi_chip.u4", title: "前端 RTL 综合、DFT 可测性扫描链及后端布局布线时钟树 CTS", textbookRef: "ASIC 芯片物理实现全流程", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.vlsi_chip.u5", title: "半导体光刻 Rayleigh 分辨率、离子注入、CVD/ALD 薄膜与 CMP", textbookRef: "半导体制造工艺原理 · Ch.4–9", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.vlsi_chip.u6", title: "异构 Chiplet 先进封装硅中介层 UCIe 互联与片上散热瓶颈", textbookRef: "先进封装与微电子系统", xp: 36)
                ],
                estimatedHours: 50,
                prerequisiteIDs: ["eng.circuits_elec", "eng.materials_basis", "nat.electromagnetism", "cmp.arch_os"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "eng.mechatronics",
                title: "精密机械与机电一体化",
                subtitle: "Mechatronics & Precision Engineering",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "融合伺服驱动、柔顺机构、传感器融合与数控机床高精运动控制。",
                keyConcepts: ["伺服电机驱动", "机器人运动学", "闭环传感反馈", "精密减振"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.mechatronics.u1", title: "平面空间连杆机械奇异点、凸轮型线设计及精密滚珠丝杠", textbookRef: "机械原理与机械设计 · Ch.3–Ch.8", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.mechatronics.u2", title: "齿轮减速比强度校核与谐波/RV 精密机器人关节零背隙传动", textbookRef: "精密机械设计 · Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.mechatronics.u3", title: "无刷直流 BLDC/永磁同步 PMSM 磁场定向矢量控制 FOC 推导", textbookRef: "现代电机控制 · FOC 篇", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.mechatronics.u4", title: "光电增量绝对编码器、IMU 零偏标定与六维腕力传感器耦合标定", textbookRef: "机电测控传感器技术 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.mechatronics.u5", title: "EtherCAT 工业实时总线下微秒级伺服三环（位置/速度/力矩）", textbookRef: "运动控制工程 · Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.mechatronics.u6", title: "机构刚体动力学谐振抑制、零点回零精度校准与结构热变形补偿", textbookRef: "精密仪器制造技术 · Ch.7", xp: 36)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["eng.stat_dynamics", "eng.circuits_elec", "nat.classical_mech"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "eng.energy_storage",
                title: "新型电力系统与电化学储能",
                subtitle: "Power Grids & Electrochemical Storage",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究高比例新能源并网逆变、固态锂钠电池电化学机制与微电网能量调度。",
                keyConcepts: ["电力电子逆变", "锂离子嵌入机制", "BMS状态估计", "风光储协同"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.energy_storage.u1", title: "单相三相交流发输电标幺值潮流计算与高压直流特高压输电", textbookRef: "电力系统分析 · Ch.2–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.energy_storage.u2", title: "风电光伏 MPPT 最大功率跟踪与电网构网型逆变器（Grid-Forming）", textbookRef: "可再生能源并网控制 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.energy_storage.u3", title: "锂离子电池正负极（三元/磷酸铁锂）嵌入脱嵌机理与 SEI 老化", textbookRef: "电化学储能原理 · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.energy_storage.u4", title: "BMS 扩展卡尔曼 SoC/SoH 估算、电芯主动被动均衡与热失控防护", textbookRef: "动力电池管理系统 · Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.energy_storage.u5", title: "钠离子、全固态硫化物电解质与液流储能长时调峰比较经济性", textbookRef: "新型储能系统综述 · Ch.7", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.energy_storage.u6", title: "电力微网虚拟电厂需求响应调度与电力现货市场博弈出清模型", textbookRef: "智能电网与电力市场", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["eng.thermo_fluid", "eng.circuits_elec", "eng.materials_basis"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "eng.civil_infra",
                title: "现代土木建造与智能交通",
                subtitle: "Civil Infrastructure & Smart Mobility",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "结合抗震韧性结构、BIM 数字孪生、绿色低碳建材与交通流协同调度。",
                keyConcepts: ["抗震韧性设计", "岩土边坡稳态", "BIM数字孪生", "交通流仿真"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.civil_infra.u1", title: "静定/超静定桁架刚架位移力法矩分配及地震反应谱结构抗震", textbookRef: "结构力学 · Ch.5–Ch.9", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.civil_infra.u2", title: "钢筋混凝土受弯斜截面受剪设计与钢结构屈曲全寿命耐久", textbookRef: "混凝土与钢结构设计原理", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.civil_infra.u3", title: "土力学有效应力原理、固结沉降、桩基承载与深基坑支护力学", textbookRef: "土力学与基础工程 · Ch.4–7", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.civil_infra.u4", title: "BIM 全生命周期建筑信息协同与装配式模块化预制吊装施工", textbookRef: "智能建造与 BIM 技术 · Ch.3", xp: 32),
                    TechTreeKnowledgeUnit(id: "eng.civil_infra.u5", title: "盾构隧道围岩流变控制、大跨斜拉悬索桥空气动力抗风颤振", textbookRef: "桥隧工程专项原理 · Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.civil_infra.u6", title: "交通四阶段预测、信号配时绿波优化与车路协同智慧交通设施", textbookRef: "智能交通系统工程 · Ch.4", xp: 34)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["eng.stat_dynamics", "eng.materials_basis", "nat.earth_system"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "eng.mfg_industrial_iot",
                title: "智能制造、CAD/CAE 与数字孪生",
                subtitle: "Smart Manufacturing, FEM & Digital Twin",
                domain: .engineeringTech,
                tier: .specialization,
                stage: .undergraduate,
                summary: "结合 CNC 数控加工与增材制造工艺，开展有限元结构热力仿真、PLC 产线自动化及工业互联网数字孪生运维。",
                keyConcepts: ["有限元网格划分与应力云图分析", "数控 G 代码与增减材复合制造", "工业 PLC 梯形图与现场总线", "产线排产调度与设备预测性维护"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.mfg_industrial_iot.u1", title: "实体几何建模、G0/G1/G2 曲率连续与 CNC 五轴联动加工路径", textbookRef: "CAD/CAM 原理与数控技术", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.mfg_industrial_iot.u2", title: "SLS/SLM 金属选区激光熔化增材制造热残余应力调控与拓扑优化", textbookRef: "先进增材制造工程 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "eng.mfg_industrial_iot.u3", title: "有限元法 FEM 弱形式变分、四面体单元刚度组装与热力耦合仿真", textbookRef: "有限元理论与 ANSYS/Abaqus", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.mfg_industrial_iot.u4", title: "工业 PLC（IEC 61131-3）顺序功能与 OPC-UA/MQTT 边云采集", textbookRef: "工业自动化系统 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.mfg_industrial_iot.u5", title: "车间流水线排产优化与零缺陷统计过程控制 SPC 六西格玛", textbookRef: "现代生产与质量工程 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "eng.mfg_industrial_iot.u6", title: "基于振动电流声学模态的旋转机械数字孪生与剩余寿命 RUL 预测", textbookRef: "智能运维数字孪生 · Ch.6", xp: 36)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["eng.stat_dynamics", "eng.mechatronics", "eng.materials_basis"],
                isMilestone: false,
                customOrder: 856
            ),
            TechTreeNode(
                id: "eng.robotics_auto",
                title: "自主机器人与无人驾驶系统",
                subtitle: "Autonomous Robotics & Self-Driving",
                domain: .engineeringTech,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "打通 SLAM 建图定位、端到端轨迹规划与双足/灵巧手全身动力学控制。",
                keyConcepts: ["激光视觉SLAM", "轨迹优化", "端到端智驾", "灵巧操作"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.robotics_auto.u1", title: "刚体李群 SE(3)/SO(3)、DH 参数与正逆运动学解析及数值迭代", textbookRef: "Modern Robotics (Lynch) · Ch.3–6", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.robotics_auto.u2", title: "拉格朗日机械臂刚体动力学、阻抗柔顺与全身力控 QP 全身控制", textbookRef: "Modern Robotics · Ch.8–11", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.robotics_auto.u3", title: "RRT*/PRM 采样避障规划与基于轨迹优化最小加加速度控制", textbookRef: "机器人运动规划 · Ch.4–7", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.robotics_auto.u4", title: "LiDAR-视觉多传感器外参时空标定、BEV 鸟瞰融合感知与占网", textbookRef: "自动驾驶感知工程 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.robotics_auto.u5", title: "模型预测控制 MPC（自行车动力学模型）与极端工况防失稳轨迹", textbookRef: "自动驾驶规划控制 · Ch.6", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.robotics_auto.u6", title: "人形双足零力矩点 ZMP / 强化学习 Sim2Real 全地形自适应", textbookRef: "前沿足式人形机器人", xp: 42)
                ],
                estimatedHours: 54,
                prerequisiteIDs: ["eng.signal_control", "eng.mechatronics", "cmp.machine_learning"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "eng.aerospace",
                title: "航空航天推进与轨道动力学",
                subtitle: "Aerospace Propulsion & Astrodynamics",
                domain: .engineeringTech,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "深入可重复使用火箭液氧甲烷推进、高超声速气动热防护与深空轨道转移。",
                keyConcepts: ["可回收制导", "冲压与液体推进", "气动热防护", "深空引力助推"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.aerospace.u1", title: "二体问题开普勒轨道六要素、霍曼转移 Δv 与重力弹弓借力", textbookRef: "轨道动力学基础（Bate）· Ch.1–6", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.aerospace.u2", title: "姿态动力学四元数刚体控制、动量轮与敏感器姿态确定卡尔曼", textbookRef: "航天器姿态动力学 · Ch.4", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.aerospace.u3", title: "跨音速升阻气动特性、翼型激波与航天再入黑障极端热防护", textbookRef: "高超声速气动热力学 · Ch.5", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.aerospace.u4", title: "齐奥尔科夫斯基公式、液氧甲烷火箭涡轮泵与霍尔离子电推进", textbookRef: "火箭推进理论 · Sutton Ch.2–12", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.aerospace.u5", title: "GNC 制导导航与垂直着陆回收制导凸优化（Lossless Convex）", textbookRef: "可重复使用运载火箭控制", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.aerospace.u6", title: "深空测控链路预算、低时延自主避障着陆与空间在轨燃料加注", textbookRef: "深空探测系统工程", xp: 40)
                ],
                estimatedHours: 52,
                prerequisiteIDs: ["eng.thermo_fluid", "eng.signal_control", "nat.astrophysics"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "eng.fusion_clean_energy",
                title: "核聚变工程与零碳能源网络",
                subtitle: "Nuclear Fusion & Zero-Carbon Energy",
                domain: .engineeringTech,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "聚焦托卡马克高温超导磁约束、等离子体稳态控制与跨洲智能零碳电网。",
                keyConcepts: ["磁约束托卡马克", "高温超导磁体", "氘氚氚增殖", "虚拟电厂"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.fusion_clean_energy.u1", title: "劳森三重积判据 nTτ_E 与氘-氚磁约束核聚变物理释放阈值", textbookRef: "受控核聚变物理基础 · Ch.1–2", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.fusion_clean_energy.u2", title: "磁流体力学 MHD 平衡（Grad-Shafranov）、扭曲模与锯齿控制", textbookRef: "托卡马克等离子体物理 · Ch.5", xp: 44),
                    TechTreeKnowledgeUnit(id: "eng.fusion_clean_energy.u3", title: "第一壁抗高热流钨材料、偏滤器排热与超导磁体强场绕组工程", textbookRef: "聚变堆核心工程材料 · Ch.4", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.fusion_clean_energy.u4", title: "氚增殖包层全闭环燃料自持与中子辐照损伤微观机理评估", textbookRef: "核聚变核工程与安全 · Ch.6", xp: 42),
                    TechTreeKnowledgeUnit(id: "eng.fusion_clean_energy.u5", title: "第四代高温气冷/熔盐快堆与微型模块化反应堆固有安全设计", textbookRef: "先进核裂变堆工程 · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.fusion_clean_energy.u6", title: "全零碳多能流互补网络（风光核储氢）长期可靠性充裕度规划", textbookRef: "零碳能源系统工程", xp: 38)
                ],
                estimatedHours: 50,
                prerequisiteIDs: ["eng.energy_storage", "nat.quantum_mech", "cmp.distributed_sys"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "eng.nanomaterials",
                title: "先进复合材料与微纳制造",
                subtitle: "Nanomaterials & Additive Manufacturing",
                domain: .engineeringTech,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "结合原子层沉积(ALD)、超材料设计、金属增材制造与AI逆向材料合成。",
                keyConcepts: ["机械超材料", "原子层沉积", "金属3D打印", "高通量表征"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.nanomaterials.u1", title: "量子限域效应、表面等离子体共振与碳管/石墨烯二维物理特性", textbookRef: "纳米材料科学基础 · Ch.2–4", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.nanomaterials.u2", title: "化学气相沉积 CVD、外延生长与原子层沉积 ALD 精准单分子控制", textbookRef: "微纳加工薄膜制备 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.nanomaterials.u3", title: "超构表面 Metasurface 相位梯度波前调控与纳米光子集成芯片", textbookRef: "微纳光子学前沿 · Ch.5", xp: 40),
                    TechTreeKnowledgeUnit(id: "eng.nanomaterials.u4", title: "碳纤维/陶瓷基复合材料多尺度界面增强与航天轻质抗冲击", textbookRef: "先进复合材料工程 · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.nanomaterials.u5", title: "电子束曝光 EBL、纳米压印与微流控 MEMS 芯片刻蚀集成", textbookRef: "微纳系统 MEMS 工艺 · Ch.6", xp: 38),
                    TechTreeKnowledgeUnit(id: "eng.nanomaterials.u6", title: "扫描隧道电镜 STM 原子操纵表征与自适应智能隐身/自修复材料", textbookRef: "智能微纳前沿材料", xp: 40)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["eng.vlsi_chip", "nat.quantum_mech", "nat.analytical_chem"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "eng.horizon_physical_creation",
                title: "物理造物、核聚变与深空工程极限",
                subtitle: "Horizon: Atomic Precision, Fusion & Interplanetary Eng.",
                domain: .engineeringTech,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "站立于人类物理工程最外沿：原子级 EUV/量子器件制造、磁约束可控核聚变点火、地月深空在轨建造与自主物理智能。",
                keyConcepts: ["原子级制造与先进光刻极限", "托卡马克等离子体稳态 Q>10 边界", "深空核推进与月球原位建造", "通用具身机器人在非结构化世界作业"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eng.horizon_physical_creation.u1", title: "原子级制造极限：自下而上分子机器与极限光学光刻融合边界", textbookRef: "极限制造技术前沿", xp: 48),
                    TechTreeKnowledgeUnit(id: "eng.horizon_physical_creation.u2", title: "可控核聚变净能量商业化发电并网 Q>10 工程跨越最后一道墙", textbookRef: "未来人类能源临界点", xp: 50),
                    TechTreeKnowledgeUnit(id: "eng.horizon_physical_creation.u3", title: "突破材料强度/耐温/超导比物理上限的多尺度反演合成框架", textbookRef: "极限材料设计物理界限", xp: 48),
                    TechTreeKnowledgeUnit(id: "eng.horizon_physical_creation.u4", title: "地月拉格朗日原位资源利用与星际无人自动工厂自我复制构想", textbookRef: "行星级造物与深空工程", xp: 48),
                    TechTreeKnowledgeUnit(id: "eng.horizon_physical_creation.u5", title: "具备通用物理世界模型与精细灵巧手的自治工业社会基础设施", textbookRef: "具身物理智能边界", xp: 46),
                    TechTreeKnowledgeUnit(id: "eng.horizon_physical_creation.u6", title: "工程制造材料能量从原始铁匠至前沿深空物理造物体系全检", textbookRef: "工程学已知教科书边界总览", xp: 46)
                ],
                estimatedHours: 54,
                prerequisiteIDs: ["eng.robotics_auto", "eng.aerospace", "eng.fusion_clean_energy", "eng.nanomaterials", "eng.mfg_industrial_iot"],
                isMilestone: true,
                customOrder: 995
            )
        ]
    }

    // MARK: - 6. 经济金融与商业管理 (22 nodes)
    private static func economicsBusinessK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "eco.econ_intuition",
                title: "经济学直觉与稀缺性思维",
                subtitle: "Economic Intuition & Scarcity",
                domain: .economicsBusiness,
                tier: .literacy,
                stage: .elementary,
                summary: "理解机会成本、边际效用、比较优势与价格信号如何自发协调海量社会分工。",
                keyConcepts: ["机会成本", "边际分析", "比较优势", "激励相容"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.econ_intuition.u1", title: "资源有限性 vs 人类欲望无限性推导一切经济学核心——稀缺性", textbookRef: "曼昆经济学原理 · Ch.1", xp: 16),
                    TechTreeKnowledgeUnit(id: "eco.econ_intuition.u2", title: "机会成本：每做出一种选择放弃的最高价值替代用途估算", textbookRef: "经济学原理 · 十大原则", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.econ_intuition.u3", title: "边际收益与边际成本比较（MB vs MC）避免沉没成本谬误", textbookRef: "经济学思维方式 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.econ_intuition.u4", title: "价格信号机制：供过于求降价出清 vs 供不应求涨价刺激供给", textbookRef: "曼昆经济学原理 · Ch.4", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.econ_intuition.u5", title: "自愿交易创造双方剩余：亚当·斯密分工提升全社会生产率", textbookRef: "经济学导论 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.econ_intuition.u6", title: "激励改变行为（显性奖励与逆向意外激励副作用辨析）", textbookRef: "身边的经济学 · Ch.5", xp: 16)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "eco.k6_money_trade",
                title: "小学财经素养：货币交换与储蓄预算",
                subtitle: "K1–K6 Money, Exchange, Needs & Saving",
                domain: .economicsBusiness,
                tier: .literacy,
                stage: .elementary,
                summary: "理解以物易物到货币支付的演进、区分必要需要与欲望、编制零花钱记账预算并建立利息复利初识。",
                keyConcepts: ["货币职能与数字支付常识", "需要 vs 想要与机会选择", "个人收支记账与预算计划", "储蓄利率与复利滚雪球"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.k6_money_trade.u1", title: "以物易物难点、一般等价物贝壳铸币纸币及电子扫码支付", textbookRef: "小学财经与社会课 · 货币起源", xp: 12),
                    TechTreeKnowledgeUnit(id: "eco.k6_money_trade.u2", title: "区分生存必需的「需要」与娱乐改善的「想要」学会延迟满足", textbookRef: "小学财经素养 · 消费选择", xp: 14),
                    TechTreeKnowledgeUnit(id: "eco.k6_money_trade.u3", title: "使用四格收支账本记录零花钱收入与支出并提前制定周预算", textbookRef: "小学数学实践 · 预算记账", xp: 14),
                    TechTreeKnowledgeUnit(id: "eco.k6_money_trade.u4", title: "认识银行活期定期存款、利息计算与复利滚雪球直观图解", textbookRef: "小学财经素养 · 储蓄利息", xp: 14),
                    TechTreeKnowledgeUnit(id: "eco.k6_money_trade.u5", title: "小微校园跳蚤市场定价谈判、成本核算与诚信找零交易体验", textbookRef: "小学综合实践 · 交换贸易", xp: 14),
                    TechTreeKnowledgeUnit(id: "eco.k6_money_trade.u6", title: "树立劳动创造财富、不盲目攀比、识别诱导消费的理财健康观", textbookRef: "小学品德与财经 · Ch.6", xp: 12)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 1005
            ),
            TechTreeNode(
                id: "eco.financial_literacy",
                title: "个人财务与商业运行常识",
                subtitle: "Financial Literacy & Business Basics",
                domain: .economicsBusiness,
                tier: .core,
                stage: .middleSchool,
                summary: "掌握复利贴现、风险分散、企业利润表基本结构与商业价值创造逻辑。",
                keyConcepts: ["复利与现值", "现金流意识", "风险收益比", "商业模式画布"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.financial_literacy.u1", title: "资产、负债、净资产个人资产负债表与每月主动被动现金流盘点", textbookRef: "个人财务规划导论 · Ch.1", xp: 20),
                    TechTreeKnowledgeUnit(id: "eco.financial_literacy.u2", title: "货币时间价值终值现值（FV/PV）计算与年金折现购房车贷对比", textbookRef: "基础金融算术 · Ch.2", xp: 22),
                    TechTreeKnowledgeUnit(id: "eco.financial_literacy.u3", title: "企业利润表营收毛利净利与现金流量表“赚到钱不等于有现金”", textbookRef: "财报阅读入门 · Ch.1–Ch.3", xp: 22),
                    TechTreeKnowledgeUnit(id: "eco.financial_literacy.u4", title: "商业画布（客户细分/价值主张/成本结构/收入流）拆解真实小微店", textbookRef: "商业思维通识 · Ch.4", xp: 20),
                    TechTreeKnowledgeUnit(id: "eco.financial_literacy.u5", title: "股权稀释、天使投资与分红退出机制初步理解创业融资逻辑", textbookRef: "创业金融常识 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "eco.financial_literacy.u6", title: "识别庞氏骗局高息诱惑、杀猪盘与非法集资的风险防控边界", textbookRef: "金融安全素养手册", xp: 18)
                ],
                estimatedHours: 14,
                prerequisiteIDs: ["eco.k6_money_trade", "fnd.k6_arithmetic"],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "eco.ms_trade_enterprise",
                title: "初中经济常识：分工贸易与价格波动",
                subtitle: "Middle School Division of Labor & Market Price",
                domain: .economicsBusiness,
                tier: .core,
                stage: .middleSchool,
                summary: "认识社会分工比较优势、价格随供求波动信号、常见企业组织形式（个体/合伙/公司）与税收公共服务。",
                keyConcepts: ["比较优势与专业化分工", "价格与供求关系的直观平衡", "公司有限责任公司与股权初识", "纳税义务与公共财政用途"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.ms_trade_enterprise.u1", title: "绝对优势与李嘉图比较优势：为何强弱双方都能通过专业分工获益", textbookRef: "初中社会与经济常识 · 分工", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.ms_trade_enterprise.u2", title: "商品价格由成本、供求共同拉扯，认识蛛网波动与薄利多销", textbookRef: "初中经济常识 · 价格信号", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.ms_trade_enterprise.u3", title: "个体工商户、合伙企业、有限责任公司与股份有限公司权责区别", textbookRef: "初中经济与法律 · 市场主体", xp: 20),
                    TechTreeKnowledgeUnit(id: "eco.ms_trade_enterprise.u4", title: "营业收入、固定成本（房租）与变动成本（原料）算出盈亏平衡点", textbookRef: "青少年商业启蒙 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "eco.ms_trade_enterprise.u5", title: "增值税消费税个人所得税常识与政府公共教育医疗基建经费来源", textbookRef: "初中法治与社会 · 税收公共品", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.ms_trade_enterprise.u6", title: "知识产权商标专利对企业研发创新的保护与反垄断公平竞争", textbookRef: "初中市场规范常识 · Ch.5", xp: 18)
                ],
                estimatedHours: 16,
                prerequisiteIDs: ["eco.k6_money_trade", "eco.econ_intuition"],
                isMilestone: false,
                customOrder: 1022
            ),
            TechTreeNode(
                id: "eco.ms_household_finance",
                title: "初中个人理财：风险收益、信用与保险",
                subtitle: "Middle School Household Credit, Risk & Insurance",
                domain: .economicsBusiness,
                tier: .core,
                stage: .middleSchool,
                summary: "识别征信与违约成本、股票债券基金基础差异、通货膨胀对购买力侵蚀及医疗/财产商业保险风险分散机制。",
                keyConcepts: ["个人信用评分与借贷利率", "通胀购买力与分散配置意识", "社会保险与商业保险保障机制", "常见消费金融陷阱与反诈"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.ms_household_finance.u1", title: "央行个人征信记录构成、按时履约的重要性与逾期失信惩戒代价", textbookRef: "初中理财常识 · 信用体系", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.ms_household_finance.u2", title: "单利 vs 复利 72 法则、信用卡分期实际年化 APR 拆解防超前消费", textbookRef: "初中理财常识 · 利率陷阱", xp: 20),
                    TechTreeKnowledgeUnit(id: "eco.ms_household_finance.u3", title: "通胀 CPI 温和上升对现金购买力的侵蚀与长期跑赢通胀思维", textbookRef: "初中财经通识 · 购买力", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.ms_household_finance.u4", title: "活期储蓄、国债债券、股票与指数基金在风险收益光谱中的定位", textbookRef: "家庭理财入门 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "eco.ms_household_finance.u5", title: "“别把鸡蛋放在一个篮子”资产分散与紧急备用金 3–6 个月原则", textbookRef: "家庭理财入门 · Ch.5", xp: 18),
                    TechTreeKnowledgeUnit(id: "eco.ms_household_finance.u6", title: "五险一金基本社会保障 vs 商业重疾医疗意外险风险对冲机制", textbookRef: "风险与保险常识 · Ch.2", xp: 18)
                ],
                estimatedHours: 16,
                prerequisiteIDs: ["eco.k6_money_trade", "eco.financial_literacy"],
                isMilestone: false,
                customOrder: 1025
            ),
            TechTreeNode(
                id: "eco.hs_political_econ",
                title: "高中经济生活 I：生产消费与基本经济制度",
                subtitle: "High School Economic Life: Value, Production & Allocation",
                domain: .economicsBusiness,
                tier: .core,
                stage: .highSchool,
                summary: "掌握高中政治经济必修核心：商品价值量与社会必要劳动时间、生产分配消费四环节、按劳分配与要素分配并存制度。",
                keyConcepts: ["使用价值、价值与价值规律", "价格弹性与替代品互补品", "公有制主体与非公经济共同发展", "初次分配效率与再分配公平"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.hs_political_econ.u1", title: "商品使用价值与价值二因素、社会必要劳动时间与价值规律曲线", textbookRef: "高中思想政治《经济与社会》", xp: 22),
                    TechTreeKnowledgeUnit(id: "eco.hs_political_econ.u2", title: "需求价格弹性（生活必需品 vs 高档品）与替代/互补品联动效应", textbookRef: "高中经济专题 · 价格变动", xp: 24),
                    TechTreeKnowledgeUnit(id: "eco.hs_political_econ.u3", title: "基本经济制度：公有制主导地位与民营小微非公有制经济活力协同", textbookRef: "高中思想政治必修二 · 第一课", xp: 22),
                    TechTreeKnowledgeUnit(id: "eco.hs_political_econ.u4", title: "生产、分配、交换、消费四环节及消费对产业升级反作用机理", textbookRef: "高中经济生活 · 再生产链", xp: 22),
                    TechTreeKnowledgeUnit(id: "eco.hs_political_econ.u5", title: "按劳分配为主与劳动资本技术知识数据按贡献参与要素分配制度", textbookRef: "高中经济生活 · 个人收入分配", xp: 24),
                    TechTreeKnowledgeUnit(id: "eco.hs_political_econ.u6", title: "基尼系数、初次分配注重效率与再分配税收社保及三次分配共富", textbookRef: "高中经济生活 · 社会保障", xp: 22)
                ],
                estimatedHours: 22,
                prerequisiteIDs: ["eco.ms_trade_enterprise", "eco.ms_household_finance"],
                isMilestone: true,
                customOrder: 1032
            ),
            TechTreeNode(
                id: "eco.hs_market_global_econ",
                title: "高中经济生活 II：宏观调控与国际贸易",
                subtitle: "High School Market Regulation, Trade & Exchange Rates",
                domain: .economicsBusiness,
                tier: .core,
                stage: .highSchool,
                summary: "理解市场决定性作用与政府财政/货币调控协同、GDP/CPI 指标、外汇汇率波动及全球化跨国产业链。",
                keyConcepts: ["市场自发性盲目性与宏观调控", "积极财政税收与稳健货币工具", "汇率升贬值对进出口影响", "国际贸易顺差逆差与关税壁垒"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.hs_market_global_econ.u1", title: "市场在资源配置中决定性作用及自发性、盲目性、滞后性三大弊端", textbookRef: "高中思想政治必修二 · 市场体制", xp: 24),
                    TechTreeKnowledgeUnit(id: "eco.hs_market_global_econ.u2", title: "宏观调控财政政策（减税降费/国债基建）与货币政策（利率/准金率）", textbookRef: "高中思想政治必修二 · 政府调控", xp: 26),
                    TechTreeKnowledgeUnit(id: "eco.hs_market_global_econ.u3", title: "GDP 国内生产总值、CPI 通胀率、PPI 与失业率核心宏观读数", textbookRef: "高中经济选修 · 宏观指标", xp: 22),
                    TechTreeKnowledgeUnit(id: "eco.hs_market_global_econ.u4", title: "外汇汇率直接标价、人民币升贬值对出口制造与留学旅游双向冲击", textbookRef: "高中经济与政治 · 外汇汇率", xp: 24),
                    TechTreeKnowledgeUnit(id: "eco.hs_market_global_econ.u5", title: "全球化跨国公司微笑曲线、比较贸易与关税/非关税壁垒博弈", textbookRef: "高中选择性必修一 · 当代经济", xp: 22),
                    TechTreeKnowledgeUnit(id: "eco.hs_market_global_econ.u6", title: "贯彻创新协调绿色开放共享五大新发展理念与构建双循环格局", textbookRef: "高中经济高质量发展专题", xp: 22)
                ],
                estimatedHours: 22,
                prerequisiteIDs: ["eco.hs_political_econ"],
                isMilestone: false,
                customOrder: 1035
            )
        ]
    }

    private static func economicsBusinessAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "eco.microeconomics",
                title: "微观经济学与市场均衡",
                subtitle: "Microeconomics & Market Equilibrium",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "严密推导消费者选择、生产者成本、完全与不完全竞争及一般均衡福利定理。",
                keyConcepts: ["供需弹性", "一般均衡", "外部性与公共品", "信息不对称"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.microeconomics.u1", title: "消费者偏好公理、无差异曲线、预算线与效用最大化 MRS=P₁/P₂", textbookRef: "Varian 中级微观 · Ch.2–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.microeconomics.u2", title: "斯卢茨基方程分解替代效应与收入效应（吉芬商品逆向需求解）", textbookRef: "Varian 中级微观 · Ch.8", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.microeconomics.u3", title: "短期/长期 Cobb-Douglas 生产函数、边际报酬递减与成本最小化", textbookRef: "Varian 中级微观 · Ch.19–22", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.microeconomics.u4", title: "完全竞争市场长期零经济利润均衡与消费者/生产者社会总剩余", textbookRef: "Varian 中级微观 · Ch.14/24", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.microeconomics.u5", title: "完全垄断定价勒纳指数与古诺（Cournot）/伯川德（Bertrand）寡头", textbookRef: "Varian 中级微观 · Ch.25/28", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.microeconomics.u6", title: "帕累托最优埃奇沃思盒第一二福利定理与信息不对称逆向选择道德风险", textbookRef: "Varian 中级微观 · Ch.32/38", xp: 38)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["eco.hs_political_econ", "fnd.hs_functions_calc"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "eco.macroeconomics",
                title: "宏观经济学与货币政策",
                subtitle: "Macroeconomics & Monetary Policy",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "剖析国民收入核算、IS-LM 框架、菲利普斯曲线、央行利率工具与长期增长源泉。",
                keyConcepts: ["GDP与全要素生产率", "货币传导机制", "通胀与就业", "财政乘数"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.macroeconomics.u1", title: "国民收入核算 GDP 三方法（生产/支出/收入）与索洛 Solow 长期增长", textbookRef: "曼昆宏观经济学 · Ch.2/8–9", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.macroeconomics.u2", title: "全要素生产率 TFP 与内生技术进步 Romer 研发驱动增长模型", textbookRef: "宏观经济学进阶 · 增长理论", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.macroeconomics.u3", title: "IS-LM 短期总需求框架与菲利普斯曲线（通胀-失业短期权衡及预期）", textbookRef: "曼昆宏观经济学 · Ch.11–14", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.macroeconomics.u4", title: "蒙代尔-弗莱明开放模型“三元悖论”（固定汇率/独立货币/资本流动）", textbookRef: "国际经济学 Krugman · Ch.16", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.macroeconomics.u5", title: "央行泰勒规则、零利率下限量化宽松 QE 与银行业挤兑流动性", textbookRef: "货币银行学 Mishkin · Ch.15", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.macroeconomics.u6", title: "跨期预算约束与李嘉图等价、政府债务可持续动态 r-g 判定条件", textbookRef: "现代宏观经济学 · Ch.19", xp: 36)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["eco.hs_market_global_econ", "eco.hs_political_econ"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "eco.accounting_corp",
                title: "财务会计与公司金融基础",
                subtitle: "Accounting & Corporate Finance",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "精通三张财务报表勾稽关系、DCF 现金流估值、资本结构与并购资本配置。",
                keyConcepts: ["三表勾稽", "DCF自由现金流", "WACC资本成本", "营运资金效率"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.accounting_corp.u1", title: "复式记账借贷平衡与权责发生制下收入确认成本结转原则", textbookRef: "财务会计原理 · Ch.1–Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "eco.accounting_corp.u2", title: "资产负债表（流动/非流）、利润表与现金流量表三大报表的内在勾稽", textbookRef: "会计学原理 · Ch.5–Ch.8", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.accounting_corp.u3", title: "财务比率杜邦分析 DuPont（ROE 拆解：净利率 × 周转率 × 权益乘数）", textbookRef: "财务报表分析 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.accounting_corp.u4", title: "NPV 净现值、IRR 内部收益率与增量现金流资本预算项目评估", textbookRef: "Ross 公司理财 · Ch.5–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.accounting_corp.u5", title: "MM 定理（无税/有税资本结构权衡理论）与加权平均资本成本 WACC", textbookRef: "Ross 公司理财 · Ch.13–17", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.accounting_corp.u6", title: "股利分配政策信号理论、营运资本现金周期管理与并购协同估值", textbookRef: "Ross 公司理财 · Ch.19/29", xp: 34)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["eco.hs_political_econ", "fnd.hs_comb_prob"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "eco.org_strategy",
                title: "管理学原理与竞争战略",
                subtitle: "Management & Competitive Strategy",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "运用产业结构分析、核心壁垒构建、组织激励设计与创新者窘境破局思维。",
                keyConcepts: ["护城河理论", "组织架构演化", "OKR目标对齐", "第二曲线创新"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.org_strategy.u1", title: "波特五力产业结构分析、价值链拆解与成本领先/差异化战略定位", textbookRef: "波特竞争战略 · Ch.1–Ch.2", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.org_strategy.u2", title: "基于资源基础观 VRIO 模型（稀缺/难以模仿）构建长期护城河", textbookRef: "战略管理教程 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.org_strategy.u3", title: "创新者的窘境：延续性技术 vs 破坏性创新与企业第二曲线布局", textbookRef: "克里斯坦森 创新者的窘境", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.org_strategy.u4", title: "职能制、事业部与矩阵跨部门敏捷组织设计及 OKR 目标协同对齐", textbookRef: "现代组织管理学 · Ch.6–8", xp: 32),
                    TechTreeKnowledgeUnit(id: "eco.org_strategy.u5", title: "明茨伯格战略规划与涌现战略融合、授权激励与绩效归因管理", textbookRef: "管理学原理 Robbins · Ch.9", xp: 32),
                    TechTreeKnowledgeUnit(id: "eco.org_strategy.u6", title: "多元化并购整合陷阱分析与跨文化全球总部-本土子公司协同", textbookRef: "全球战略管理 · Ch.7", xp: 32)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["eco.hs_market_global_econ", "eco.hs_political_econ"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "eco.econometrics",
                title: "计量经济学与实证分析",
                subtitle: "Econometrics & Empirical Analysis",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "利用面板回归、双重差分(DID)、断点回归与时间序列检验真实经济政策效应。",
                keyConcepts: ["OLS与内生性", "双重差分DID", "断点回归RDD", "VAR时间序列"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.econometrics.u1", title: "多元线性回归 OLS 代数推导、高斯-马尔可夫 BLUE 最优无偏定理", textbookRef: "Wooldridge 计量经济学导论 · Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.econometrics.u2", title: "渐近一致性、异方差稳健标准误 White 与自相关 Newey-West 修正", textbookRef: "Wooldridge · Ch.5/8", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.econometrics.u3", title: "内生性（遗漏变量/反向因果/测量误差）与 2SLS 两阶段工具变量", textbookRef: "Wooldridge · Ch.15", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.econometrics.u4", title: "固定效应 FE/随机效应 RE 面板模型与 Hausman 设定检验选择", textbookRef: "Wooldridge · Ch.13–14", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.econometrics.u5", title: "Logit/Probit 离散选择、Tobit 截尾回归与极大似然检验 LR/Wald", textbookRef: "计量经济学进阶 · Ch.17", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.econometrics.u6", title: "时间序列平稳单位根 ADF、ARIMA、VAR 脉冲响应与协整 ECM", textbookRef: "Enders 应用计量时间序列", xp: 38)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["eco.microeconomics", "eco.macroeconomics", "fnd.prob_stats"],
                isMilestone: true,
                customOrder: 70
            ),
            TechTreeNode(
                id: "eco.quant_finance",
                title: "资产定价与量化金融工程",
                subtitle: "Asset Pricing & Quantitative Finance",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握均值方差组合、多因子定价、Black-Scholes 期权衍生品与波动率建模。",
                keyConcepts: ["CAPM与多因子", "无套利定价", "期权希腊字母", "风险在险价值VaR"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.quant_finance.u1", title: "马科维茨均值-方差有效前沿与 CAPM 资本资产定价模型 β 推导", textbookRef: "Bodie 投资学 · Ch.7–Ch.9", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.quant_finance.u2", title: "Fama-French 多因子 Alpha 剥离、套利定价理论 APT 与夏普比率", textbookRef: "Bodie 投资学 · Ch.10–13", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.quant_finance.u3", title: "固定收益债券久期（Duration）、凸性对冲免疫与收益率曲线构造", textbookRef: "Bodie 投资学 · Ch.14–16", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.quant_finance.u4", title: "无套利期权平价关系、二叉树与布莱克-斯科尔斯 BSM 偏微分推导", textbookRef: "Hull 期权期货 · Ch.11–15", xp: 40),
                    TechTreeKnowledgeUnit(id: "eco.quant_finance.u5", title: "希腊字母（Delta/Gamma/Vega/Theta）动态中性对冲与波动率微笑", textbookRef: "Hull 期权期货 · Ch.19–20", xp: 40),
                    TechTreeKnowledgeUnit(id: "eco.quant_finance.u6", title: "蒙特卡洛路径依赖模拟方差缩减及组合 VaR / CVaR 尾部风险测度", textbookRef: "风险管理与量化工程 · Ch.8", xp: 38)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["eco.accounting_corp", "fnd.prob_stats", "fnd.calculus", "cmp.data_algo"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "eco.supply_chain",
                title: "供应链运筹与精益运营",
                subtitle: "Supply Chain & Operations Research",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "使用线性规划、库存报童模型与全球韧性供应链网络优化降低牛鞭效应。",
                keyConcepts: ["线性整数规划", "随机库存控制", "牛鞭效应抑制", "精益六西格玛"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.supply_chain.u1", title: "线性规划单形法、对偶影子价格与混合整数规划 MILP 设施选址", textbookRef: "运筹学教程 · Ch.2–Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.supply_chain.u2", title: "经典 EOQ 经济订货批量模型、安全库存服务水平与报童 Newsvendor", textbookRef: "Chopra 供应链管理 · Ch.11–12", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.supply_chain.u3", title: "长鞭效应（Bullwhip Effect）信息失真成因与 VMI 协同补货消解", textbookRef: "Chopra 供应链管理 · Ch.10", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.supply_chain.u4", title: "多级网络路径优化 VRP（带时间窗车辆调度）与启发式求解加速", textbookRef: "物流网络优化 · Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.supply_chain.u5", title: "精益生产 JIT、看板拉动系统、约束理论 TOC 瓶颈产线平衡优化", textbookRef: "制造运营管理 · Ch.7", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.supply_chain.u6", title: "地缘供应链双源冗余韧性评估、动态定价收入管理 RM 与碳足迹追踪", textbookRef: "现代全球运营前沿", xp: 34)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["eco.org_strategy", "fnd.linear_algebra", "cmp.databases"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "eco.marketing_growth",
                title: "消费者行为与增长科学",
                subtitle: "Consumer Behavior & Growth Science",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "结合 A/B 实验归因、留存漏斗、用户生命周期价值(LTV)与品牌心智定位。",
                keyConcepts: ["A/B因果实验", "LTV/CAC平衡", "群组留存分析", "心智定位"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.marketing_growth.u1", title: "STP 市场细分、目标选择与心智定位差异化锚点品牌资产建设", textbookRef: "Kotler 营销管理 · Ch.8–11", xp: 32),
                    TechTreeKnowledgeUnit(id: "eco.marketing_growth.u2", title: "AARRR 海盗漏斗、北极星指标设计、留存群组 Cohort 与 LTV/CAC", textbookRef: "增长黑客与产品指标 · Ch.3", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.marketing_growth.u3", title: "随机化 A/B 测试样本量功效、辛普森悖论及多重比较偏差修正", textbookRef: "在线可控实验 Kohavi · Ch.2–8", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.marketing_growth.u4", title: "多点触控归因 MTA 与基于时间序列营销组合归因模型 MMM 定量优化", textbookRef: "计量营销分析 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.marketing_growth.u5", title: "消费心理学社会认同、稀缺锚定与品牌全渠道内容种草转化协同", textbookRef: "消费者行为学 · Ch.6–9", xp: 32),
                    TechTreeKnowledgeUnit(id: "eco.marketing_growth.u6", title: "客户流失 Churn 预警建模与 RFM 精细分层及推荐增购交叉转化", textbookRef: "CRM 量化运营模型 · Ch.4", xp: 32)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["eco.org_strategy", "soc.psychology_basis"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "eco.behavioral_econ",
                title: "行为经济学与机制设计",
                subtitle: "Behavioral Economics & Mechanism Design",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究前景理论、有限理性偏差与助推(Nudge)政策，重塑真实场景激励规则。",
                keyConcepts: ["前景理论", "跨期贴现偏差", "显示偏好", "逆向激励设计"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.behavioral_econ.u1", title: "前景理论（Prospect Theory）：损失厌恶 2.25 倍与 S 形价值权重", textbookRef: "卡尼曼《思考，快与慢》+ 论文", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.behavioral_econ.u2", title: "框架效应、心理账户与现状偏见启发式偏差（可得性/代表性）", textbookRef: "Thaler 助推与行为经济学", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.behavioral_econ.u3", title: "双曲贴现（Hyperbolic Discounting）揭示拖延症与承诺装置设计", textbookRef: "行为经济学教程 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.behavioral_econ.u4", title: "默认选项架构 Nudge、社会规范反馈在不限制自由下改善公共决策", textbookRef: "Thaler & Sunstein《助推》", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.behavioral_econ.u5", title: "迈尔森激励相容与展示原理机制设计构建防作弊真实汇报市场", textbookRef: "机制设计导论 · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.behavioral_econ.u6", title: "多边匹配市场（医院/学校择校）：Gale-Shapley 延迟接受稳定机制", textbookRef: "Roth 市场设计 · Ch.2–5", xp: 38)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["eco.microeconomics", "soc.psychology_basis"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "eco.corp_law_tax_audit",
                title: "商业税法、审计实务与估值建模",
                subtitle: "Valuation Modeling, Tax Strategy & Financial Auditing",
                domain: .economicsBusiness,
                tier: .specialization,
                stage: .undergraduate,
                summary: "落地三张财务报表勾稽、DCF/可比公司估值模型、企业所得税与增值税筹划及独立审计函证与内控合规。",
                keyConcepts: ["资产负债/利润/现金流三表联动", "WACC 折现现金流 DCF 估值", "流转税/所得税与国际税收筹划", "内部控制审计与实质性程序"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.corp_law_tax_audit.u1", title: "三大表历史钩稽调整、非经常性损益还原与自由现金流 FCFF 估算", textbookRef: "投资银行财务建模 · Ch.2–Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.corp_law_tax_audit.u2", title: "绝对估值 DCF 永续增长终值（TV）敏感性与可比 EV/EBITDA 估值法", textbookRef: "估值建模实战（Rosenbaum）", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.corp_law_tax_audit.u3", title: "增值税进销抵扣、企业所得税加计扣除与跨境避税反滥用合规架构", textbookRef: "中国/国际税法实务 · Ch.3–6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.corp_law_tax_audit.u4", title: "审计风险模型（固有/控制/检查风险）、重要性水平及内部控制穿行", textbookRef: "注册会计师审计实务 · Ch.5–8", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.corp_law_tax_audit.u5", title: "函证、盘点、收入截止性测试与识别虚增营收隐匿负债舞弊红旗", textbookRef: "财务舞弊识别与实质性审计", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.corp_law_tax_audit.u6", title: "上市公司信息披露规则、ESG 可持续披露准则 ISSB 与董监高勤勉", textbookRef: "公司治理与证券合规", xp: 32)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["eco.accounting_corp", "eco.microeconomics"],
                isMilestone: false,
                customOrder: 1056
            ),
            TechTreeNode(
                id: "eco.algo_trading",
                title: "算法交易与系统性金融风控",
                subtitle: "Algorithmic Finance & Systemic Risk",
                domain: .economicsBusiness,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "结合订单簿微结构建模、另类文本情绪因子与复杂网络宏观审慎压力测试。",
                keyConcepts: ["市场微结构", "高频做市策略", "金融网络传染", "反欺诈风控"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.algo_trading.u1", title: "限价订单簿 LOB 撮合微结构、买卖价差分解与永久临时市场冲击", textbookRef: "算法交易与市场微结构 · Ch.2", xp: 40),
                    TechTreeKnowledgeUnit(id: "eco.algo_trading.u2", title: "TWAP/VWAP 与 Almgren-Chriss 最优执行拆单（冲击 vs 波动权衡）", textbookRef: "Algorithmic Trading (Cartea) · Ch.6", xp: 42),
                    TechTreeKnowledgeUnit(id: "eco.algo_trading.u3", title: "统计套利配对交易协整价差、截面动量反转 Alpha 与正交化过滤", textbookRef: "量化策略研报 · 统计套利", xp: 40),
                    TechTreeKnowledgeUnit(id: "eco.algo_trading.u4", title: "极值做市商 Avellaneda-Stoikov 库存风险控制与高频延迟对抗规避", textbookRef: "高频交易数学模型 · Ch.10", xp: 42),
                    TechTreeKnowledgeUnit(id: "eco.algo_trading.u5", title: "回测严谨防线：前视泄露、幸存者偏差与 Deflated Sharpe 多重检验", textbookRef: "Lopez de Prado 金融机器学习", xp: 42),
                    TechTreeKnowledgeUnit(id: "eco.algo_trading.u6", title: "系统性尾部流动性枯竭熔断风控、保证金级联去杠杆实时监控引擎", textbookRef: "金融系统性风控架构", xp: 38)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["eco.quant_finance", "eco.econometrics", "cmp.machine_learning"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "eco.platform_digital",
                title: "平台经济与双边数字生态",
                subtitle: "Platform Economics & Digital Ecosystems",
                domain: .economicsBusiness,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "分析交叉网络效应、算法定价合规、开源生态商业化与数字资产治理规则。",
                keyConcepts: ["双边网络效应", "冷启动飞轮", "平台治理规则", "数据要素定价"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.platform_digital.u1", title: "双边市场直接/跨边网络效应及非对称交叉补贴“免费+抽成”定价", textbookRef: "Rochet & Tirole 双边平台理论", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.platform_digital.u2", title: "冷启动突破、跨平台多归属（Multi-Homing）竞争与生态锁定壁垒", textbookRef: "Platform Revolution · Ch.4–6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.platform_digital.u3", title: "在线广告广义二价拍卖 GSP 与实时竞价 RTB eCPM 流量分发机制", textbookRef: "计算广告（刘鹏）· Ch.5–9", xp: 40),
                    TechTreeKnowledgeUnit(id: "eco.platform_digital.u4", title: "数据飞轮、数字产品零边际复制经济学及隐私与个性化推荐权衡", textbookRef: "数字经济学综述 · Goldfarb", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.platform_digital.u5", title: "双边平台“自我优待/杀熟”算法共谋识别与现代数字反垄断规制", textbookRef: "数字经济反垄断前沿", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.platform_digital.u6", title: "开放协议生态 API 化治理与基于声誉信用的陌生人大规模协作网络", textbookRef: "数字组织与生态治理", xp: 36)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["eco.behavioral_econ", "eco.marketing_growth", "fnd.game_theory", "cmp.distributed_sys"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "eco.esg_circular",
                title: "绿色金融与循环经济体系",
                subtitle: "Sustainable Finance & Circular Economy",
                domain: .economicsBusiness,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "构建碳交易市场定价、产品全生命周期(LCA)核算与供应链脱碳转型金融方案。",
                keyConcepts: ["碳定价机制", "全生命周期LCA", "绿色债券评估", "闭环再生商业"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.esg_circular.u1", title: "气候外部性庇古税 vs 科斯产权界定、总量控制与碳排放交易 ETS", textbookRef: "环境与资源经济学 · Ch.3–6", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.esg_circular.u2", title: "产品全生命周期 LCA 与企业 Scope 1/2/3 温室气体边界精准盘查", textbookRef: "企业碳核算标准 GHG Protocol", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.esg_circular.u3", title: "绿色债券、转型金融挂钩贷款与碳中和承诺防“漂绿”第三方核查", textbookRef: "可持续金融实务 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.esg_circular.u4", title: "“开采-丢弃”向逆向再制造闭环工业生态与生产者责任延伸 EPR", textbookRef: "循环经济学概论 · Ch.3–5", xp: 34),
                    TechTreeKnowledgeUnit(id: "eco.esg_circular.u5", title: "TNFD 自然相关财务风险评估与自然资本生态服务功能定量估值", textbookRef: "ESG 与自然金融前沿", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.esg_circular.u6", title: "CBAM 碳边境调节机制下跨国高耗能制造业绿色重塑与合规博弈", textbookRef: "全球绿色贸易政策前沿", xp: 36)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["eco.supply_chain", "nat.climate_atmos", "agr.agroecology"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "eco.global_macro",
                title: "全球宏观周期与产业政策博弈",
                subtitle: "Global Macroeconomics & Industrial Policy",
                domain: .economicsBusiness,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "研判主权债务周期、汇率制度协调、关键技术供应链安全与现代产业政策。",
                keyConcepts: ["主权债务周期", "不可能三角", "产业集群演化", "跨国供应链韧性"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.global_macro.u1", title: "金融周期与康波 Kondratiev / 达里奥债务大周期杠杆与去杠杆", textbookRef: "金融危机史与周期模型", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.global_macro.u2", title: "新凯恩斯 DSGE 动态随机一般均衡跨期决策微观基础构建与脉冲", textbookRef: "Gali 货币政策与 DSGE · Ch.3", xp: 42),
                    TechTreeKnowledgeUnit(id: "eco.global_macro.u3", title: "美元霸权特里芬两难、全球美元流动性互换网与主权债务违约重组", textbookRef: "国际货币体系演变 · Eichengreen", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.global_macro.u4", title: "工业化赶超产业政策、前沿技术出口管制与国家间战略贸易博弈", textbookRef: "国际政治经济学 IPE · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "eco.global_macro.u5", title: "人口老龄化达峰与 AI 通用全要素跃升交叉下的长期潜在增速测算", textbookRef: "宏观长期增长展望", xp: 36),
                    TechTreeKnowledgeUnit(id: "eco.global_macro.u6", title: "央行数字货币 CBDC 跨境支付多边桥与金融制裁绕行网络博弈", textbookRef: "数字货币地缘政治前沿", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["eco.econometrics", "soc.public_policy", "fnd.game_theory"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "eco.horizon_complex_civilization",
                title: "复杂经济系统与全球博弈平衡边界",
                subtitle: "Horizon: Mechanism Design, Macro Complexity & Global Order",
                domain: .economicsBusiness,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "探索人类经济管理学最外沿：多智能体宏观 ABM 模拟、AI 定价与全自动市场机制设计及行星级资源负外部性约束。",
                keyConcepts: ["动态机制设计与激励相容极限", "Agent-Based 宏观系统性危机仿真", "碳定价与代际跨期贴现伦理", "后稀缺算力经济下的分配秩序"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "eco.horizon_complex_civilization.u1", title: "动态一般均衡在非均匀异质智能体（HANK/ABM）下涌现失稳边界", textbookRef: "复杂经济学前沿", xp: 46),
                    TechTreeKnowledgeUnit(id: "eco.horizon_complex_civilization.u2", title: "全自动 AI 定价博弈算法共谋边界与激励相容机制设计极限", textbookRef: "智能市场经济理论", xp: 48),
                    TechTreeKnowledgeUnit(id: "eco.horizon_complex_civilization.u3", title: "在物理地球承载碳汇上限下人类福利跨期最优代际公平函数", textbookRef: "跨代增长与可持续边界", xp: 46),
                    TechTreeKnowledgeUnit(id: "eco.horizon_complex_civilization.u4", title: "通用自动化浪潮中人类劳动要素占比重塑与社会分配制度演化", textbookRef: "后稀缺经济学思想前沿", xp: 46),
                    TechTreeKnowledgeUnit(id: "eco.horizon_complex_civilization.u5", title: "全球金融网络系统性传播级联崩溃的实测监控与流动性防波堤", textbookRef: "宏观金融系统安全限界", xp: 46),
                    TechTreeKnowledgeUnit(id: "eco.horizon_complex_civilization.u6", title: "经济学管理学从个人预算记账至全球复杂市场教科书认知总检", textbookRef: "经济金融 known horizon 全览", xp: 44)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["eco.algo_trading", "eco.platform_digital", "eco.esg_circular", "eco.global_macro", "eco.corp_law_tax_audit"],
                isMilestone: true,
                customOrder: 1195
            )
        ]
    }

    // MARK: - 7. 社会心理与法学治理 (22 nodes)
    private static func societyLawK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "soc.civic_media",
                title: "公民素养、媒介识读与社会观察",
                subtitle: "Civic & Media Literacy",
                domain: .societyLaw,
                tier: .literacy,
                stage: .elementary,
                summary: "培养公共事务理解力、多源信息核查能力以及识别传播偏见与回音室效应的意识。",
                keyConcepts: ["信源交叉核验", "公共议题思辨", "传播偏见", "契约精神"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.civic_media.u1", title: "区分经多方交叉验证的客观事实（Fact）与个人主观价值判断", textbookRef: "媒介素养与信息辨伪 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.civic_media.u2", title: "新闻五要素 5W1H、一手信源追溯与识别标题党和断章取义剪辑", textbookRef: "现代媒介识读教程 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.civic_media.u3", title: "认识推荐算法信息茧房、回声室效应，主动破圈接触多维视角", textbookRef: "数字公民素养 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.civic_media.u4", title: "基础公共辩论规范：对事不对人、澄清概念前提与建设性反驳", textbookRef: "公共表达与协商手册", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.civic_media.u5", title: "了解公共舆论调查抽样代表性偏误，不被小样本网络热评误导", textbookRef: "社会观察统计常识 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.civic_media.u6", title: "尊重他人肖像隐私名誉及版权合规，承担负责任的网络言行边界", textbookRef: "网络数字公民守则", xp: 16)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "soc.k6_rules_community",
                title: "小学道德与法治：规则、礼仪与安全保护",
                subtitle: "K1–K6 Ethics, Civic Rules & Safety",
                domain: .societyLaw,
                tier: .literacy,
                stage: .elementary,
                summary: "养成诚实守信与尊重他人的公民品格，了解交通消防校园规则、未成年人自我保护及基本国家象征与法制意识。",
                keyConcepts: ["规则契约与公共场所秩序", "情绪识别与友善倾听合作", "未成年人保护与防欺凌自救", "宪法日与基本权利义务启蒙"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.k6_rules_community.u1", title: "红绿灯交通标线识别、校园课堂公约与公共场所排队静音契约", textbookRef: "小学道德与法治 · 规则篇", xp: 12),
                    TechTreeKnowledgeUnit(id: "soc.k6_rules_community.u2", title: "情绪管理小方法、诚实守信不撒谎与主动沟通倾听团队合作", textbookRef: "小学道德与法治 · 品格篇", xp: 14),
                    TechTreeKnowledgeUnit(id: "soc.k6_rules_community.u3", title: "识别身体隐私红线、防校园欺凌求助途径与拒绝陌生危险诱惑", textbookRef: "小学安全法治 · 自护篇", xp: 14),
                    TechTreeKnowledgeUnit(id: "soc.k6_rules_community.u4", title: "家庭责任分担、尊老爱幼以及理解不同职业劳动者社会价值", textbookRef: "小学道德与法治 · 社区篇", xp: 14),
                    TechTreeKnowledgeUnit(id: "soc.k6_rules_community.u5", title: "国旗国徽国歌规范敬礼、我国多民族团结与基本家乡风俗文化", textbookRef: "小学道德与法治 · 家国篇", xp: 12),
                    TechTreeKnowledgeUnit(id: "soc.k6_rules_community.u6", title: "认识国家宪法日，知道我们出生即受未成年人保护法全面守护", textbookRef: "小学法治教育大纲 · 启蒙", xp: 14)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 1205
            ),
            TechTreeNode(
                id: "soc.psychology_intro",
                title: "心理认知与人际沟通基础",
                subtitle: "Introduction to Psychology & Communication",
                domain: .societyLaw,
                tier: .core,
                stage: .middleSchool,
                summary: "认识注意感知、情绪调节、动机习惯养成与非暴力高效共情沟通方法。",
                keyConcepts: ["情绪调节", "习惯回路", "非暴力沟通", "认知偏差觉察"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.psychology_intro.u1", title: "感官阈限韦伯定律、错觉图形与自上而下/自下而上知觉组织", textbookRef: "心理学导论 · 感知觉篇", xp: 20),
                    TechTreeKnowledgeUnit(id: "soc.psychology_intro.u2", title: "经典条件反射（巴甫洛夫）与操作性条件作用（斯金纳强化消退）", textbookRef: "心理学导论 · 学习篇", xp: 20),
                    TechTreeKnowledgeUnit(id: "soc.psychology_intro.u3", title: "工作记忆 7±2 组块容量与长时记忆语义网络提取线索效应", textbookRef: "心理学导论 · 记忆篇", xp: 20),
                    TechTreeKnowledgeUnit(id: "soc.psychology_intro.u4", title: "皮亚杰认知发展四阶段（感知/前运算/具体/形式运算）发展脉络", textbookRef: "发展心理学入门 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "soc.psychology_intro.u5", title: "马斯洛需求层次、内在自主胜任归属感（自我决定理论 SDT）", textbookRef: "动机与情绪基础 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.psychology_intro.u6", title: "大五人格特质 OCEAN 模型直观认知与常见心理防卫投射合理化", textbookRef: "人格与咨询心理学基础", xp: 18)
                ],
                estimatedHours: 14,
                prerequisiteIDs: ["soc.k6_rules_community", "lif.k6_body_hygiene"],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "soc.ms_morality_law",
                title: "初中道德与法治：宪法、民法与责任担当",
                subtitle: "Middle School Civics: Constitution, Law & Adolescent Growth",
                domain: .societyLaw,
                tier: .core,
                stage: .middleSchool,
                summary: "系统学习初中道法核心：宪法至上与国家机构职权、民事违法与刑事犯罪界限、公民基本权利义务及青春期心理调适。",
                keyConcepts: ["宪法根本法地位与依宪治国", "民事/行政/刑事违法责任区分", "人大制度、政协与基层自治", "尊重生命、抗逆力与网络法治"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.ms_morality_law.u1", title: "宪法至高法律效力、尊重保障人权及国家机关权力受宪法监督", textbookRef: "人教版初中道法 · 八年级下", xp: 22),
                    TechTreeKnowledgeUnit(id: "soc.ms_morality_law.u2", title: "公民选举政治、人身自由、人格尊严、受教育权与四大基本义务", textbookRef: "初中道德与法治 · 权利义务", xp: 20),
                    TechTreeKnowledgeUnit(id: "soc.ms_morality_law.u3", title: "严谨区分一般违法（民事/行政）与犯罪（严重危害/刑罚）界限", textbookRef: "初中道德与法治 · 八年级上", xp: 22),
                    TechTreeKnowledgeUnit(id: "soc.ms_morality_law.u4", title: "人民代表大会制度、政治协商制度、民族区域自治与基层村居自治", textbookRef: "初中道德与法治 · 我国制度", xp: 20),
                    TechTreeKnowledgeUnit(id: "soc.ms_morality_law.u5", title: "理解青春期矛盾情绪、挫败抗逆力培养与合理调节焦虑压力", textbookRef: "初中道德与法治 · 生命成长", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.ms_morality_law.u6", title: "模拟法庭了解民事自诉、行政复议与遭遇侵权时寻求法律援助", textbookRef: "初中法治实践课程", xp: 18)
                ],
                estimatedHours: 20,
                prerequisiteIDs: ["soc.k6_rules_community", "soc.civic_media"],
                isMilestone: false,
                customOrder: 1222
            ),
            TechTreeNode(
                id: "soc.ms_psych_comm",
                title: "初中成长心理、社会观察与调查研究",
                subtitle: "Middle School Developmental Psych & Field Inquiry",
                domain: .societyLaw,
                tier: .core,
                stage: .middleSchool,
                summary: "理解情绪调节与记忆遗忘曲线、同伴团体从众心理、媒介信息甄别及开展问卷访谈与社区田野调研的基本规范。",
                keyConcepts: ["艾宾浩斯遗忘与高效学习策略", "青春期自我认同与亲子沟通", "舆论偏见、回声室与事实核查", "抽样问卷设计与访谈记录伦理"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.ms_psych_comm.u1", title: "认识艾宾浩斯遗忘曲线、间隔重复与元认知“费曼复述学习法”", textbookRef: "学习心理与认知成长 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.ms_psych_comm.u2", title: "情绪 ABC 理论：事件并非直接引起情绪，核心在于个人信念评估", textbookRef: "青少年心理健康读本 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.ms_psych_comm.u3", title: "亲社会合作与从众阿希实验启示：独立判断并温柔拒绝同伴压力", textbookRef: "社会生活心理 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.ms_psych_comm.u4", title: "非暴力沟通四步（观察/感受/需要/请求）改善亲子与同伴冲突", textbookRef: "人际沟通心理实务 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "soc.ms_psych_comm.u5", title: "设计清晰无引导偏见的调研问卷与小规模随机问卷分发整理", textbookRef: "初中社会探究研究方法 · Ch.2", xp: 16),
                    TechTreeKnowledgeUnit(id: "soc.ms_psych_comm.u6", title: "遵守受访者匿名知情同意伦理，并据真实统计图表撰写小调研报告", textbookRef: "青少年田野考察规范", xp: 16)
                ],
                estimatedHours: 16,
                prerequisiteIDs: ["soc.k6_rules_community", "soc.psychology_intro"],
                isMilestone: false,
                customOrder: 1225
            ),
            TechTreeNode(
                id: "soc.hs_politics_law",
                title: "高中政治与法治：政体制度与依法治国",
                subtitle: "High School Political Institutions & Rule of Law",
                domain: .societyLaw,
                tier: .core,
                stage: .highSchool,
                summary: "掌握国体政体区别、人民代表大会与司法独立审判监督机制、依法行政与公正司法程序以及国际多极化与国际法常识。",
                keyConcepts: ["国体政体与权力监督制衡体系", "科学立法、严格执法与公正司法", "诉讼程序（举证/辩护/上诉）", "国际组织、主权平等与国际格局"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.hs_politics_law.u1", title: "国家本质阶级属性与国体 vs 政体（议会制/总统制/人民代表）", textbookRef: "高中思想政治《当代国际政治》", xp: 22),
                    TechTreeKnowledgeUnit(id: "soc.hs_politics_law.u2", title: "民主集中制、国家立法行政司法监察职权运行及政务公开监督体系", textbookRef: "高中思想政治《政治与法治》", xp: 24),
                    TechTreeKnowledgeUnit(id: "soc.hs_politics_law.u3", title: "科学立法、严格规范公正执法、司法独立公正审判与全民守法格局", textbookRef: "高中思政必修三 · 法治建设", xp: 24),
                    TechTreeKnowledgeUnit(id: "soc.hs_politics_law.u4", title: "民法基本原则与民事主体身份、物权抵押质押、合同违约与侵权", textbookRef: "高中选必二《法律与生活》", xp: 26),
                    TechTreeKnowledgeUnit(id: "soc.hs_politics_law.u5", title: "劳动者合同权益维权仲裁、婚姻继承法定顺序与三大诉讼举证分配", textbookRef: "高中选必二 · 就业创业与诉讼", xp: 26),
                    TechTreeKnowledgeUnit(id: "soc.hs_politics_law.u6", title: "国家主权、联合国宪章宗旨与多极化全球治理下非传统安全合作", textbookRef: "高中选必一 · 国际组织篇", xp: 22)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["soc.ms_morality_law", "soc.ms_psych_comm"],
                isMilestone: true,
                customOrder: 1232
            ),
            TechTreeNode(
                id: "soc.hs_philosophy_logic",
                title: "高中哲学与逻辑：唯物辩证与思维方法",
                subtitle: "High School Philosophy & Formal Reasoning Rules",
                domain: .societyLaw,
                tier: .core,
                stage: .highSchool,
                summary: "学习物质与意识辩证关系、对立统一矛盾分析法、实践检验真理标准及高中选修形式逻辑同一律矛盾律三段论。",
                keyConcepts: ["物质意识、联系发展与矛盾规律", "认识论：实践与真理辩证飞跃", "逻辑三大基本规律与概念划分", "假言三段论、归纳与类比推理"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.hs_philosophy_logic.u1", title: "哲学基本问题（思维与存在第一性/同一性）区分唯物 vs 唯心", textbookRef: "高中思政必修四《哲学与文化》", xp: 22),
                    TechTreeKnowledgeUnit(id: "soc.hs_philosophy_logic.u2", title: "世界物质统一性及运动静止、规律客观性与发挥主观能动性结合", textbookRef: "高中哲学 · 唯物论", xp: 24),
                    TechTreeKnowledgeUnit(id: "soc.hs_philosophy_logic.u3", title: "唯物辩证法普遍联系、永恒发展质变量变及对立统一核心矛盾法", textbookRef: "高中哲学 · 辩证法", xp: 26),
                    TechTreeKnowledgeUnit(id: "soc.hs_philosophy_logic.u4", title: "实践是检验真理唯一标准、社会存在决定意识及群众历史主体观", textbookRef: "高中哲学 · 认识与历史观", xp: 24),
                    TechTreeKnowledgeUnit(id: "soc.hs_philosophy_logic.u5", title: "高中逻辑与思维：概念内涵外延、周延项三段论四项错误识别", textbookRef: "高中选必三《逻辑与思维》", xp: 26),
                    TechTreeKnowledgeUnit(id: "soc.hs_philosophy_logic.u6", title: "类比归纳求同求异探因果与辩证分析综合创新逆向发散思维方法", textbookRef: "高中选必三 · 逻辑与创新", xp: 24)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["soc.ms_morality_law", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 1235
            )
        ]
    }

    private static func societyLawAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "soc.psychology_basis",
                title: "认知心理学与实验研究法",
                subtitle: "Cognitive Psychology & Experimental Methods",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "系统掌握工作记忆模型、双加工思维、心理测量信效度与严谨行为实验设计。",
                keyConcepts: ["工作记忆容量", "认知负荷理论", "实验被试设计", "心理测量学"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.psychology_basis.u1", title: "双加工认知系统注意过滤、工作记忆语音回路与视觉空间画板", textbookRef: "认知心理学（Eysenck）· Ch.2–6", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.psychology_basis.u2", title: "内隐记忆启动效应、图式重构与目击者记忆可塑性错误植入", textbookRef: "认知心理学 · Ch.7–8", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.psychology_basis.u3", title: "心理测量信度（重测/α系数）与效度（内容/效标/构念）评估", textbookRef: "心理统计学与测量学 · Ch.3–5", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.psychology_basis.u4", title: "被试内/被试间真实验设计、拉丁方平衡混淆及方差分析 ANOVA", textbookRef: "实验心理学 · Ch.4–7", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.psychology_basis.u5", title: "心理物理学信号检测论 SDT（d' 辨别力与反应偏向 β 计算）", textbookRef: "实验心理学 · Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.psychology_basis.u6", title: "效应量 Cohen's d、统计检验力 Power 分析与心理学可重复性规范", textbookRef: "研究设计与统计进阶", xp: 34)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["soc.hs_philosophy_logic", "lif.hs_homeostasis_biotech"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "soc.sociology",
                title: "社会学理论与社会分层结构",
                subtitle: "Sociological Theory & Social Structure",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "剖析社会制度、阶层流动、城市化变迁、弱关系网络与群体集体行动逻辑。",
                keyConcepts: ["社会资本", "结构功能论", "社会流动", "定量问卷调查"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.sociology.u1", title: "涂尔干社会事实与机械/有机团结、韦伯理性化科层制与马克思", textbookRef: "经典社会学理论 · Ch.1–Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.sociology.u2", title: "社会分层（阶级/地位/权力）与教育代际社会流动性跨代变迁追踪", textbookRef: "社会学概论（吉登斯）· Ch.11", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.sociology.u3", title: "社会制度规范、偏差行为标签理论、默顿失范张力与越轨控制", textbookRef: "社会学概论 · Ch.19", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.sociology.u4", title: "越弱越有力量 Granovetter 弱关系理论与社会资本结构洞视角", textbookRef: "社会网络分析基础 · Ch.2", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.sociology.u5", title: "量化社会问卷分层抽样权重 vs 扎根理论参与式民族志田野编码", textbookRef: "社会学研究方法（Babbie）", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.sociology.u6", title: "当代城市化、老龄化抚养比与数字零工经济重构劳动关系变迁", textbookRef: "当代中国/全球社会变迁", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["soc.hs_politics_law", "hum.hs_world_civilization"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "soc.jurisprudence",
                title: "法理学、宪法与民商法基础",
                subtitle: "Jurisprudence, Constitutional & Civil Law",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "建立权力制衡、正当程序、物权债权契约自由与侵权归责的现代法治思维。",
                keyConcepts: ["正当法律程序", "请求权基础", "违约与侵权", "法益权衡"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.jurisprudence.u1", title: "哈特承认规则法律实证主义 vs 富勒/德沃金自然法道德内在关联", textbookRef: "法理学（张文显 / Hart）· Ch.2", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.jurisprudence.u2", title: "霍菲尔德基本法律概念（权利-义务/权力-责任）精准规范解剖", textbookRef: "法理学分析 · 法律关系篇", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.jurisprudence.u3", title: "文义、体系、目的与合宪性法律解释方法及疑难案件自由裁量边界", textbookRef: "法律方法论 · Ch.3–5", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.jurisprudence.u4", title: "宪法基本权利（比例原则三阶审查）与国家机构分权制衡监督逻辑", textbookRef: "宪法学原理 · Ch.4–8", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.jurisprudence.u5", title: "法人人格否认刺破面纱、私法意思自治与公法行政合法合理原则", textbookRef: "民商与行政法通论 · Ch.3", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.jurisprudence.u6", title: "法经济学效率 Coase 定理（零交易成本/产权明晰）分析法律规则", textbookRef: "法经济学导论 · Posner", xp: 36)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["soc.hs_politics_law", "soc.hs_philosophy_logic"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "soc.pedagogy",
                title: "教育学原理与学习科学",
                subtitle: "Pedagogy & Learning Sciences",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "结合建构主义、间隔重复、提取练习与元认知监控，优化个体与组织学习效率。",
                keyConcepts: ["最近发展区", "间隔提取练习", "元认知脚手架", "迁移学习"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.pedagogy.u1", title: "建构主义（维果茨基最近发展区 ZPD）与奥苏贝尔有意义学习", textbookRef: "教育心理学与学习科学 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.pedagogy.u2", title: "布鲁姆认知分类学（记忆->理解->应用->分析->评价->创造）层级", textbookRef: "课程与教学论 · Ch.3", xp: 32),
                    TechTreeKnowledgeUnit(id: "soc.pedagogy.u3", title: "间隔提取练习（Testing Effect）、交错练习与元认知监控调节", textbookRef: "认知科学指导教学指南", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.pedagogy.u4", title: "认知负荷理论（内在/外在/相关负荷）精简多媒体与笔记界面设计", textbookRef: "Sweller 认知负荷理论 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.pedagogy.u5", title: "理解性逆向课程设计 UbD（先定目标证据，再建教学活动）", textbookRef: "Wiggins《追求理解的教学设计》", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.pedagogy.u6", title: "形成性即时诊断反馈 vs 总结性评价促动学生内部学习动因", textbookRef: "教学评估与动机引导", xp: 32)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["soc.hs_philosophy_logic", "hum.hs_literature_lang"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "soc.public_policy",
                title: "公共政策分析与政府治理",
                subtitle: "Public Policy & Governance",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "剖析政策议程设定、财政预算绩效、社会保障制度设计与多中心协同治理。",
                keyConcepts: ["政策成本收益", "多中心治理", "社会保障设计", "监管沙盒"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.public_policy.u1", title: "公共物品非排他非竞争（搭便车）、公地悲剧与政府干预失灵", textbookRef: "公共经济学 · Ch.3–Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.public_policy.u2", title: "政策周期议程设立（多源流模型）、合法化落地与街头官僚执行偏差", textbookRef: "公共政策分析（Dunn）· Ch.2–5", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.public_policy.u3", title: "成本收益分析 CBA（影子价格/折现率）与多目标政策冲突权衡", textbookRef: "政策分析实务方法 · Ch.6", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.public_policy.u4", title: "财政分权联邦制“用脚投票”竞争、转移支付均等化与税收归宿", textbookRef: "公共财政学 · Ch.9–11", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.public_policy.u5", title: "福利制度普惠 vs 精准靶向救助激励扭曲，失业养老医保跨期精算", textbookRef: "社会保障政策评估 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.public_policy.u6", title: "政策试点“由点及面”容错试错机理与跨部门协同治理网络评估", textbookRef: "比较治理与政策实验", xp: 32)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["soc.sociology", "eco.macroeconomics"],
                isMilestone: false,
                customOrder: 70
            ),
            TechTreeNode(
                id: "soc.ip_tech_law",
                title: "知识产权、数据合规与科技法",
                subtitle: "IP, Data Privacy & Technology Law",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "应对开源协议版权、专利布局、跨境数据合规与自动化决策法律责任界定。",
                keyConcepts: ["著作权与开源", "隐私计算合规", "反垄断规制", "算法问责"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.ip_tech_law.u1", title: "著作权自动产生、思想表达二分与合理使用四要素判定及开源协议", textbookRef: "知识产权法（吴汉东）· 版权", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.ip_tech_law.u2", title: "发明专利新颖性创造性实用性审查、权利要求界定与 FTO 侵权比对", textbookRef: "知识产权法 · 专利", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.ip_tech_law.u3", title: "GDPR 与《个保法》知情同意、最小必要、被遗忘权与跨境流动评估", textbookRef: "数字隐私与数据合规实务", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.ip_tech_law.u4", title: "商业秘密三性保密举措保护与员工竞业限制及反不正当竞争法边界", textbookRef: "商业法与竞争法实务 · Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "soc.ip_tech_law.u5", title: "软件漏洞披露免责边界、网络安全等保分类与平台避风港红旗标准", textbookRef: "互联网与科技法实务", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.ip_tech_law.u6", title: "AIGC 训练语料合理使用争议、生成物可版权性及开源合规审计", textbookRef: "人工智能知识产权前沿", xp: 34)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["soc.jurisprudence", "cmp.networks"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "soc.org_psych",
                title: "组织行为学与社会心理学",
                subtitle: "Organizational & Social Psychology",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究群体极化、心理安全感、领导力演化与跨文化高绩效协作团队建设。",
                keyConcepts: ["心理安全感", "群体决策偏差", "内驱力理论", "变革管理"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.org_psych.u1", title: "认知失调改变态度、归因基本错误（内归因过高）与社会促进懒惰", textbookRef: "Aronson 社会心理学 · Ch.4–8", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.org_psych.u2", title: "米尔格拉姆权威服从实验、群体极化、集体迷思与少数派异议影响", textbookRef: "社会心理学 · 从众与群体", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.org_psych.u3", title: "组织激励双因素公平期望理论与心理安全感对高敏捷创新团队催化", textbookRef: "Robbins 组织行为学 · Ch.7–10", xp: 32),
                    TechTreeKnowledgeUnit(id: "soc.org_psych.u4", title: "变革型领导力、分布式决策授权与跨部门建设性任务冲突转化", textbookRef: "组织行为学 · 领导力与冲突", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.org_psych.u5", title: "组织文化冰山核心假设（Schein）、组织学习能力与结构惯性克服", textbookRef: "组织文化与变革管理", xp: 32),
                    TechTreeKnowledgeUnit(id: "soc.org_psych.u6", title: "远程混编分布式组织沟通去中心化、职业倦怠干预与韧性组织建立", textbookRef: "数字时代组织心理学", xp: 32)
                ],
                estimatedHours: 30,
                prerequisiteIDs: ["soc.psychology_basis", "soc.sociology"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "soc.edtech_assess",
                title: "教育测量、课程设计与学习分析",
                subtitle: "Educational Measurement & Learning Analytics",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "运用项目反应理论(IRT)、知识追踪模型与形成性评价构建个性化学习路径。",
                keyConcepts: ["项目反应理论", "知识追踪", "逆向课程设计", "素养评价"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.edtech_assess.u1", title: "项目反应理论 IRT（1PL/2PL/3PL 参数逻辑斯蒂曲线）与信息函数", textbookRef: "教育测量与心理统计进阶 · Ch.4", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.edtech_assess.u2", title: "自适应计算机化测试 CAT 题库曝光控制与动态能力 θ 实时估计", textbookRef: "教育测量技术 · CAT", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.edtech_assess.u3", title: "知识追踪（BKT 隐马尔可夫 & DKT 深度序列预测学生做题概率）", textbookRef: "教育数据挖掘 EDM · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.edtech_assess.u4", title: "形成性多维认知诊断 Q 矩阵划分，精确定位概念掌握薄弱点", textbookRef: "认知诊断评估 CDA · Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.edtech_assess.u5", title: "学习分析仪表盘早期学业预警模型构建与算法偏见公平性校验", textbookRef: "Learning Analytics Handbook", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.edtech_assess.u6", title: "交互式模拟实验探究、即时提示支架（Scaffolding）学习效果评估", textbookRef: "教育技术实验研究", xp: 34)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["soc.pedagogy", "soc.psychology_basis"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "soc.comp_social",
                title: "计算社会科学与社会网络分析",
                subtitle: "Computational Social Science",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "融合大规模社会图谱、传播动力学仿真与自然语言文本挖掘洞察社会趋势。",
                keyConcepts: ["中心性与社团", "信息级联传播", "主体建模ABM", "社会实验"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.comp_social.u1", title: "复杂社会网络度分布、聚类中心性、同质性（Homophily）与社群发现", textbookRef: "Easley & Kleinberg 网络群体市场", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.comp_social.u2", title: "信息级联传播 SIR/阈值模型、谣言辟谣网络干预与舆情演化动力学", textbookRef: "计算社会学前沿 · 传播", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.comp_social.u3", title: "数字化痕迹（移动信令/消费/文本语料）大规模非介入社会测量", textbookRef: "Salganik《Bit by Bit》· Ch.2", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.comp_social.u4", title: "社会科学研究中结构化文本主题分析 LDA / 政治立场嵌入量化空间", textbookRef: "文本即数据（Text as Data）", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.comp_social.u5", title: "多智能体社会仿真模拟谢林隔离模型与制度政策压力测试", textbookRef: "ABM 社会仿真方法 · Ch.5", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.comp_social.u6", title: "大规模数字田野实验道德伦理边界、用户知情同意与数据匿名重识别风险", textbookRef: "计算社会科学伦理规范", xp: 34)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["soc.sociology", "cmp.data_algo", "fnd.prob_stats"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "soc.criminal_civil_proc",
                title: "部门法精要：刑法、民法典与诉讼实务",
                subtitle: "Substantive & Procedural Law: Civil Code, Criminal & Litigation",
                domain: .societyLaw,
                tier: .specialization,
                stage: .undergraduate,
                summary: "深挖法律核心教材：民法典物权债权婚姻侵权、刑法犯罪构成三阶层与量刑体系，以及民刑行政三大诉讼证据规则。",
                keyConcepts: ["民法典物权变动、合同违约与侵权", "刑法三阶层犯罪构成与共同犯罪", "刑事非法证据排除与无罪推定", "公司治理合规与商事仲裁调解"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.criminal_civil_proc.u1", title: "民法典物权公示公信善意取得、抵押质押与担保物权顺位竞合", textbookRef: "民法学（王利明 / 崔建远）· 物权", xp: 40),
                    TechTreeKnowledgeUnit(id: "soc.criminal_civil_proc.u2", title: "合同要约承诺、违约预期救济与无过错/过错推定侵权责任分配", textbookRef: "民法学 · 债与合同侵权", xp: 40),
                    TechTreeKnowledgeUnit(id: "soc.criminal_civil_proc.u3", title: "刑法阶层理论：构成要件该当性、违法阻却正当防卫与有责性", textbookRef: "刑法学（张明楷）· 总论 Ch.5–9", xp: 42),
                    TechTreeKnowledgeUnit(id: "soc.criminal_civil_proc.u4", title: "故意过失认识错误、未遂中止既遂与共同犯罪主从胁从认定实务", textbookRef: "刑法学 · 犯罪形态篇", xp: 40),
                    TechTreeKnowledgeUnit(id: "soc.criminal_civil_proc.u5", title: "民事/行政/刑事诉讼管辖、回避、证据八类审查与非法证据排除", textbookRef: "三大诉讼法学实务 · Ch.4–8", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.criminal_civil_proc.u6", title: "公司股权回购、反担保风控尽调及涉外国际商事仲裁裁决承认", textbookRef: "商事合规与争议解决", xp: 38)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["soc.jurisprudence", "soc.hs_politics_law"],
                isMilestone: false,
                customOrder: 1256
            ),
            TechTreeNode(
                id: "soc.ai_governance",
                title: "人工智能全球治理与算法规制",
                subtitle: "AI Governance & Algorithmic Regulation",
                domain: .societyLaw,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "探索大模型分级监管、算力合规审计、深度伪造水印法律框架与国际AI安全条约。",
                keyConcepts: ["风险分级监管", "算法审计标准", "数字水印溯源", "人权影响评估"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.ai_governance.u1", title: "算法可问责透明性文档（Model Cards / Datasheets）与第三方审计", textbookRef: "AI 治理与可审计工程", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.ai_governance.u2", title: "算法公平性不可兼得定理（统计均等 vs 校准均等）及偏见消减", textbookRef: "Fairness & Machine Learning", xp: 40),
                    TechTreeKnowledgeUnit(id: "soc.ai_governance.u3", title: "欧盟 AI Act 高风险分级合规 vs 敏捷沙盒监管全球比较制度谱系", textbookRef: "全球 AI 立法比较研究", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.ai_governance.u4", title: "深度伪造 Deepfake 水印溯源认证与选举公共言论失真防治机制", textbookRef: "数字信息安全治理前沿", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.ai_governance.u5", title: "基础大模型算力监测门槛、开源与闭源权重生物核安全风险权衡", textbookRef: "前沿算力与模型治理 · Ch.5", xp: 40),
                    TechTreeKnowledgeUnit(id: "soc.ai_governance.u6", title: "AI 自动裁决司法医疗场景人类终局否决权与侵权责任保险归责", textbookRef: "智能时代法理学新探", xp: 38)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["soc.ip_tech_law", "soc.public_policy", "cmp.machine_learning"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "soc.urban_science",
                title: "智慧城市规划与复杂社会治理",
                subtitle: "Urban Science & Smart Governance",
                domain: .societyLaw,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "结合空间句法、多源城市感知数据与应急韧性调度打造以人为本的智慧城市。",
                keyConcepts: ["城市新陈代谢", "15分钟生活圈", "时空大数据治理", "韧性社区"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.urban_science.u1", title: "城市标度律（Bettencourt 超线性创新 GDP vs 亚线性管网基建）", textbookRef: "West《规模》& 城市科学", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.urban_science.u2", title: "TOD 公共交通导向混合土地利用、职住平衡与十五分钟生活圈计算", textbookRef: "城市空间分析与规划", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.urban_science.u3", title: "手机信令与轨迹热力图城市活力脉搏反演、防洪涝韧性生命线网络", textbookRef: "智慧城市空间计算", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.urban_science.u4", title: "城市交通拥堵动态定价、网约车双边时空匹配与物流微仓路网协同", textbookRef: "城市运筹与交通治理", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.urban_science.u5", title: "保障房空间公平可达性评估与老旧街区参与式微更新社区共生设计", textbookRef: "包容性城市治理 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.urban_science.u6", title: "数字孪生城市应急指挥多源态势感知：地震台风热岛极端情景推演", textbookRef: "韧性城市防灾系统工程", xp: 36)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["soc.comp_social", "eng.civil_infra", "fnd.stochastic_proc"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "soc.neuro_education",
                title: "认知神经教育与自适应学习",
                subtitle: "Neuroeducation & Adaptive Learning",
                domain: .societyLaw,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "联结脑科学发展规律、双编码视觉记忆与 AI 导师系统实现终身深度自主学习。",
                keyConcepts: ["脑发育可塑性", "认知负荷自适应", "多模态助学", "终身学习图谱"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.neuro_education.u1", title: "读写算脑网络可塑性（视觉词形区 VWFA 与额顶顶内沟数感通道）", textbookRef: "Dehaene《脑与阅读/精准学习》", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.neuro_education.u2", title: "儿童执行功能（抑制/工作记忆/灵活性）发育轨迹与阅读障碍早期神经标", textbookRef: "教育神经科学基础 · Ch.3", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.neuro_education.u3", title: "多感官编码、主动检索唤醒记忆巩固与睡眠纺锤波对学业记忆强化", textbookRef: "Dehaene 学习四大支柱", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.neuro_education.u4", title: "多模态学习生物指标（眼动追踪微跳/脑电负荷）评估知识吸收拐点", textbookRef: "神经教育测量前沿", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.neuro_education.u5", title: "基于认知神经曲线个性自适应学习引擎与游戏化内源心流（Flow）调控", textbookRef: "自适应学习系统架构", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.neuro_education.u6", title: "神经增强技术伦理边界与青少年数字注意力碎片化神经保护干预", textbookRef: "发展脑科学与教育伦理", xp: 36)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["soc.edtech_assess", "lif.neuroscience"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "soc.behavioral_policy",
                title: "循证公共政策与社会因果评估",
                subtitle: "Evidence-Based Policy & Causal Evaluation",
                domain: .societyLaw,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "将随机田野实验(RCT)与结构因果评估嵌入减贫、医疗保障与教育公平改革实践。",
                keyConcepts: ["随机田野实验", "政策外推性", "异质性处理效应", "福利最大化"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.behavioral_policy.u1", title: "将助推 Nudge 嵌入税收申报、器官捐献、养老储蓄与低碳消费公共政策", textbookRef: "行为公共政策实战案例集", xp: 36),
                    TechTreeKnowledgeUnit(id: "soc.behavioral_policy.u2", title: "政策随机对照实地试验 RCT 多层级聚类抽样与外推外部有效性（Externality）", textbookRef: "Banerjee & Duflo《贫穷的本质》", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.behavioral_policy.u3", title: "利用行政大数据融合 DID/合成控制法实时评估社保就业扶贫政策净效应", textbookRef: "循证政府政策评估指南", xp: 38),
                    TechTreeKnowledgeUnit(id: "soc.behavioral_policy.u4", title: "减少行政“污泥”（Sludge）负担：简化福利申领流程提升弱势触达率", textbookRef: "Sunstein《Sludge》专题", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.behavioral_policy.u5", title: "政策实验预先注册（Pre-analysis Plan）防止学术与官僚选择性报告偏差", textbookRef: "开放社会科学实证规范", xp: 34),
                    TechTreeKnowledgeUnit(id: "soc.behavioral_policy.u6", title: "气候健康危机应对下公众风险感知误区澄清与高信任危机沟通设计", textbookRef: "公共危机行为治理", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["soc.public_policy", "soc.org_psych", "eco.econometrics"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "soc.horizon_human_governance",
                title: "文明治理、认知教育与全球法度边界",
                subtitle: "Horizon: Global Governance, Institutional Design & Learning Science",
                domain: .societyLaw,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "面对人类社会治理与教育心理学最外沿：人工智能主权与算法宪法、超级都市韧性治理、脑科学个性化终身教育架构。",
                keyConcepts: ["跨国 AI 算法宪法与责任主体边界", "大规模社会演化计算实验极限", "自适应脑科学学习系统工程", "人类制度演进与公共善平衡"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "soc.horizon_human_governance.u1", title: "人类制度设计与法治演进：在自由、公平与效率三角中寻找动态平衡点", textbookRef: "政治法律哲学前沿总论", xp: 46),
                    TechTreeKnowledgeUnit(id: "soc.horizon_human_governance.u2", title: "当人工智能参与立法执法决策时人类主体责权与宪法护栏最终界定", textbookRef: "智能社会法治边界", xp: 48),
                    TechTreeKnowledgeUnit(id: "soc.horizon_human_governance.u3", title: "突破传统班级授课制的神经自适应终身教育与个体潜能全周期解放", textbookRef: "未来教育科学境界", xp: 46),
                    TechTreeKnowledgeUnit(id: "soc.horizon_human_governance.u4", title: "超级都市社会生态耦合系统抗全球突发黑天鹅冲击的最优治理结构", textbookRef: "人类文明系统韧性", xp: 46),
                    TechTreeKnowledgeUnit(id: "soc.horizon_human_governance.u5", title: "社会科学因果律、测量精度极限与复杂自反性预言效应理论界限", textbookRef: "社会科学方法论极限", xp: 48),
                    TechTreeKnowledgeUnit(id: "soc.horizon_human_governance.u6", title: "社科法律心理教育从日常规则到文明治理教科书已知全貌总检", textbookRef: "社会治理已知边界全览", xp: 44)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["soc.ai_governance", "soc.urban_science", "soc.neuro_education", "soc.behavioral_policy", "soc.criminal_civil_proc"],
                isMilestone: true,
                customOrder: 1395
            )
        ]
    }

    // MARK: - 8. 哲学历史与人文艺术 (22 nodes)
    private static func humanitiesArtsK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "hum.reading_rhetoric",
                title: "深度阅读、逻辑写作与修辞",
                subtitle: "Critical Reading, Writing & Rhetoric",
                domain: .humanitiesArts,
                tier: .literacy,
                stage: .elementary,
                summary: "训练文本细读、论证结构梳理、清晰准确写作以及跨语境共情表达基本功。",
                keyConcepts: ["文本细读", "论证结构", "修辞张力", "学术表达规范"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.reading_rhetoric.u1", title: "精读（批注疑点拆解结构）vs 略读扫读（定位关键主题句）策略切换", textbookRef: "高效阅读方法论 · Ch.1–2", xp: 18),
                    TechTreeKnowledgeUnit(id: "hum.reading_rhetoric.u2", title: "辨析中心论点、分论点及道理论证/举例/对比/归谬四种核心论证手法", textbookRef: "逻辑写作与修辞 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "hum.reading_rhetoric.u3", title: "掌握明喻暗喻排比反问夸张设问等修辞格增强文本节奏感与画面张力", textbookRef: "中文修辞学入门 · Ch.4", xp: 18),
                    TechTreeKnowledgeUnit(id: "hum.reading_rhetoric.u4", title: "提炼英文学术长段 Topic Sentence 与信号转折词逻辑路标（However/Yet）", textbookRef: "学术读写基础 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "hum.reading_rhetoric.u5", title: "信息准确摘要复述、直接引用标注与严防学术无意剽窃基本写作伦理", textbookRef: "写作规范与诚信手册", xp: 18),
                    TechTreeKnowledgeUnit(id: "hum.reading_rhetoric.u6", title: "组织清晰的口头主题演讲与结构化汇报框架（结论先行·SCQA）", textbookRef: "表达与沟通技巧 · Ch.5", xp: 18)
                ],
                estimatedHours: 16,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "hum.k6_chinese_literacy",
                title: "小学语文与双语启蒙：识字、朗读与写话",
                subtitle: "K1–K6 Literacy, Classical Verse & Bilingual Reading",
                domain: .humanitiesArts,
                tier: .literacy,
                stage: .elementary,
                summary: "掌握汉语拼音与常用3000汉字笔顺字义、经典小学古诗词背诵、记叙观察作文，以及英文自然拼读与日常会话核心词汇。",
                keyConcepts: ["汉语拼音、部首查字与高频汉字", "古诗词意象与语调朗诵鉴赏", "六要素记叙文与想象日记写作", "英语自然拼读与核心基础句型"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.k6_chinese_literacy.u1", title: "汉语拼音声母韵母整体认读音节、四声调拼读与音序部首查字典", textbookRef: "人教版小学语文 · 一二年级", xp: 14),
                    TechTreeKnowledgeUnit(id: "hum.k6_chinese_literacy.u2", title: "小学 2500–3000 常用规范汉字间架结构笔顺书写、多音字与形近辨析", textbookRef: "人教版小学语文 · 识字写字", xp: 18),
                    TechTreeKnowledgeUnit(id: "hum.k6_chinese_literacy.u3", title: "背诵鉴赏小学必背 75+ 首经典古诗词，感知边塞山水思乡意象", textbookRef: "人教版小学语文 · 古诗积累", xp: 16),
                    TechTreeKnowledgeUnit(id: "hum.k6_chinese_literacy.u4", title: "看图写话、记叙文六要素（时地人物起因经过结果）与细节修辞描写", textbookRef: "人教版小学语文 · 习作入门", xp: 18),
                    TechTreeKnowledgeUnit(id: "hum.k6_chinese_literacy.u5", title: "英文 26 字母与常见字母组合自然拼读（Phonics）发音解码高频词", textbookRef: "小学英语通用教材 · 拼读", xp: 16),
                    TechTreeKnowledgeUnit(id: "hum.k6_chinese_literacy.u6", title: "小学英语 600–800 基础核心词汇与日常问候时间天气动物简单对话", textbookRef: "小学英语通用教材 · 听说写", xp: 16)
                ],
                estimatedHours: 18,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 1405
            ),
            TechTreeNode(
                id: "hum.world_history",
                title: "世界文明通史与文化视野",
                subtitle: "World Civilizations & Cultural Literacy",
                domain: .humanitiesArts,
                tier: .core,
                stage: .middleSchool,
                summary: "俯瞰轴心时代、丝绸之路、大航海与工业革命交汇下的人类跨文明演进脉络。",
                keyConcepts: ["文明比较视野", "贸易与迁徙", "制度变迁", "技术与社会"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.world_history.u1", title: "两河流域美索不达米亚、古埃及尼罗河、印度与中华四大原生文明比照", textbookRef: "全球通史（斯塔夫里阿诺斯）", xp: 20),
                    TechTreeKnowledgeUnit(id: "hum.world_history.u2", title: "轴心时代（孔孟老庄、古希腊苏柏亚、古印度思想）突破与遗产对照", textbookRef: "世界文明史 · 轴心时代", xp: 20),
                    TechTreeKnowledgeUnit(id: "hum.world_history.u3", title: "丝绸之路、印度洋季风贸易与跨欧亚农作物技术宗教扩散碰撞网", textbookRef: "丝绸之路与全球互动", xp: 20),
                    TechTreeKnowledgeUnit(id: "hum.world_history.u4", title: "伊斯兰黄金时代科学翻译运动与中世纪欧洲大学兴起及商业行会网络", textbookRef: "中世纪世界史导论", xp: 20),
                    TechTreeKnowledgeUnit(id: "hum.world_history.u5", title: "哥伦布大交换（马铃薯玉米白银疫病）重构世界生态与全球重心转移", textbookRef: "全球史观专题读本", xp: 22),
                    TechTreeKnowledgeUnit(id: "hum.world_history.u6", title: "工业革命前中外分流与当代多元化世界文化共生与文明对话视野", textbookRef: "世界现代文明概览", xp: 20)
                ],
                estimatedHours: 16,
                prerequisiteIDs: ["hum.k6_chinese_literacy", "soc.k6_rules_community"],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "hum.ms_chinese_classics",
                title: "初中语文与英文：文言文、名著与语法写作",
                subtitle: "Middle School Classics, Literary Genres & English Grammar",
                domain: .humanitiesArts,
                tier: .core,
                stage: .middleSchool,
                summary: "精通初中文言实词虚词与名篇精读、小说散文议论文三大文体分析，以及英语时态从句完形与段落写作结构。",
                keyConcepts: ["文言常用虚词实词与古今异义", "现代散文小说人物心理刻画", "初中英语八大时态与定状从句", "中外名著精读批注与读后感"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.ms_chinese_classics.u1", title: "初中核心文言文 150 个实词“一词多义”、通假词类活用与判断倒装句", textbookRef: "人教版初中语文 · 文言全册", xp: 24),
                    TechTreeKnowledgeUnit(id: "hum.ms_chinese_classics.u2", title: "古代名篇（岳阳楼记/桃花源记/出师表/曹刿论战）知人论世精读鉴赏", textbookRef: "人教版初中语文 · 古诗文选", xp: 24),
                    TechTreeKnowledgeUnit(id: "hum.ms_chinese_classics.u3", title: "现代散文小说记叙顺序（顺/倒/插叙）、环境烘托与典型人物形象分析", textbookRef: "人教版初中语文 · 现代文", xp: 22),
                    TechTreeKnowledgeUnit(id: "hum.ms_chinese_classics.u4", title: "规范议论文“引论-本论-结论”结构写作及精当充实事例分析论证", textbookRef: "人教版初中语文 · 写作训练", xp: 22),
                    TechTreeKnowledgeUnit(id: "hum.ms_chinese_classics.u5", title: "初中英语 1600 核心词、八大核心时态被动语态及宾语/状语/定语从句", textbookRef: "人教版初中英语 · 语法核心", xp: 26),
                    TechTreeKnowledgeUnit(id: "hum.ms_chinese_classics.u6", title: "中外名著精读（西游/水浒/骆驼祥子/钢铁/简爱）情节人物跨书对比", textbookRef: "初中名著导读全编", xp: 20)
                ],
                estimatedHours: 26,
                prerequisiteIDs: ["hum.k6_chinese_literacy", "hum.reading_rhetoric"],
                isMilestone: false,
                customOrder: 1422
            ),
            TechTreeNode(
                id: "hum.ms_history_arts",
                title: "初中历史与美育：中国通史与基础造型乐理",
                subtitle: "Middle School Chinese History, Sketching & Music Theory",
                domain: .humanitiesArts,
                tier: .core,
                stage: .middleSchool,
                summary: "梳理夏商周秦汉唐宋元明清至改革开放脉络，掌握素描透视色彩基础与简谱五线谱视唱调式乐理素养。",
                keyConcepts: ["古代王朝制度变迁与丝绸之路", "中国近现代抗争与现代化进程", "一点两点透视与色彩冷暖明度", "节拍音程大小调式基础乐理"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.ms_history_arts.u1", title: "中国古代史：夏商周礼乐、秦汉大一统、唐宋繁荣、明清转型制度主线", textbookRef: "人教版初中历史 · 七年级上下", xp: 22),
                    TechTreeKnowledgeUnit(id: "hum.ms_history_arts.u2", title: "中国近现代史：百年抗争救亡、新中国成立建设与改革开放腾飞历程", textbookRef: "人教版初中历史 · 八年级上下", xp: 22),
                    TechTreeKnowledgeUnit(id: "hum.ms_history_arts.u3", title: "世界古代中世纪文明演进至文艺复兴、工业革命与两次世界大战概览", textbookRef: "人教版初中历史 · 九年级上下", xp: 22),
                    TechTreeKnowledgeUnit(id: "hum.ms_history_arts.u4", title: "美术基础造型：明暗五调子素描练习、一点两点透视与色彩三要素", textbookRef: "初中美术与造型基础教材", xp: 18),
                    TechTreeKnowledgeUnit(id: "hum.ms_history_arts.u5", title: "中外代表性经典建筑雕塑绘画（唐三彩/宋山水/文艺复兴名画）作品赏析", textbookRef: "初中美术鉴赏课", xp: 18),
                    TechTreeKnowledgeUnit(id: "hum.ms_history_arts.u6", title: "音乐简谱五线谱双识读、拍号节奏型、大小调音阶与常见中外乐器音色", textbookRef: "初中音乐基础乐理教材", xp: 18)
                ],
                estimatedHours: 24,
                prerequisiteIDs: ["hum.k6_chinese_literacy", "hum.world_history"],
                isMilestone: false,
                customOrder: 1425
            ),
            TechTreeNode(
                id: "hum.hs_literature_lang",
                title: "高中语文与英语：先秦诸子、唐宋诗词与学术读写",
                subtitle: "High School Literature, Ancient Prose & Academic English",
                domain: .humanitiesArts,
                tier: .core,
                stage: .highSchool,
                summary: "研读论语孟子庄子、史记与唐宋诗赋宋词，训练思辨性时评大作文；掌握高中非谓语倒装虚拟语气及长难句学术阅读。",
                keyConcepts: ["先秦散文史传与唐宋诗词格律", "思辨议论文立意、辩证论证结构", "英语非谓语动词、虚拟与长难句", "跨文化长篇英文原版阅读策略"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.hs_literature_lang.u1", title: "先秦诸子散文与《史记》、魏晋六朝诗赋、唐诗宋词元曲风骨意脉精研", textbookRef: "人教版高中语文 · 古典篇目", xp: 26),
                    TechTreeKnowledgeUnit(id: "hum.hs_literature_lang.u2", title: "经典戏剧悲喜剧、乡土现代文学与思辨哲学随笔深度细读分析", textbookRef: "人教版高中语文 · 现当代", xp: 24),
                    TechTreeKnowledgeUnit(id: "hum.hs_literature_lang.u3", title: "高阶思辨议论文：二元对立概念辨析、辩证逻辑与深刻历史时代关怀", textbookRef: "高中语文 · 思辨大作文", xp: 26),
                    TechTreeKnowledgeUnit(id: "hum.hs_literature_lang.u4", title: "高中英语 3500 核心词根词缀拓展与非谓语（doing/done/to do）精讲", textbookRef: "高中英语语法与词汇", xp: 28),
                    TechTreeKnowledgeUnit(id: "hum.hs_literature_lang.u5", title: "虚拟语气、倒装强调、名词性从句与复杂长难句主干剥离快速精准翻译", textbookRef: "高中英语读写核心 · 进阶", xp: 28),
                    TechTreeKnowledgeUnit(id: "hum.hs_literature_lang.u6", title: "英文原版简写及外刊短篇推理阅读、概要写作（Summary）与应用表达", textbookRef: "高中英语综合能力突破", xp: 24)
                ],
                estimatedHours: 30,
                prerequisiteIDs: ["hum.ms_chinese_classics", "hum.ms_history_arts"],
                isMilestone: true,
                customOrder: 1432
            ),
            TechTreeNode(
                id: "hum.hs_world_civilization",
                title: "高中历史纲要与选择性必修：全球文明与制度",
                subtitle: "High School World History & Institutional Evolution",
                domain: .humanitiesArts,
                tier: .core,
                stage: .highSchool,
                summary: "从古代两河地中海至新航路、启蒙运动、两次工业革命、世界大战及国家治理、文化交流史，建立唯物史观与史料实证。",
                keyConcepts: ["新航路开辟、早期殖民与全球贸易", "文艺复兴、启蒙理性与近代革命", "两次工业革命与当代世界秩序", "国家政治制度、选官与法律演变史"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.hs_world_civilization.u1", title: "人类从采集狩猎进入农耕文明及早期帝国治国、法律文字成文制度", textbookRef: "高中历史《中外历史纲要(下)》", xp: 22),
                    TechTreeKnowledgeUnit(id: "hum.hs_world_civilization.u2", title: "新航路开辟后早期殖民、三角贸易与商业革命价格革命对欧洲重心重塑", textbookRef: "高中历史 · 全球联系", xp: 24),
                    TechTreeKnowledgeUnit(id: "hum.hs_world_civilization.u3", title: "文艺复兴、宗教改革、科学革命与启蒙思想（天赋人权/三权分立）谱系", textbookRef: "高中历史 · 思想解放", xp: 26),
                    TechTreeKnowledgeUnit(id: "hum.hs_world_civilization.u4", title: "英法美资产阶级革命政体确立及两次工业革命生产力与工人运动兴起", textbookRef: "高中历史 · 工业与革命", xp: 24),
                    TechTreeKnowledgeUnit(id: "hum.hs_world_civilization.u5", title: "一战凡尔赛华盛顿、十月革命、经济大危机至二战反法西斯及冷战多极", textbookRef: "高中历史 · 20世纪风云", xp: 26),
                    TechTreeKnowledgeUnit(id: "hum.hs_world_civilization.u6", title: "选择性必修专题：古今中外政治制度、货币赋税、商路迁移与文化传承", textbookRef: "高中历史选择性必修 1/2/3", xp: 26)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["hum.ms_history_arts", "hum.world_history"],
                isMilestone: false,
                customOrder: 1435
            )
        ]
    }

    private static func humanitiesArtsAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "hum.ethics_phil",
                title: "哲学导论、认识论与伦理学",
                subtitle: "Philosophy, Epistemology & Ethics",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "探讨知识如何可能、心身问题以及功利主义、义务论与美德伦理的价值追问。",
                keyConcepts: ["认识论怀疑与确证", "义务与功利伦理", "语言哲学", "正义论"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.ethics_phil.u1", title: "古希腊柏拉图理念论、亚里士多德四因说与“幸福 Eudaimonia”德性伦理", textbookRef: "西方哲学史 · 古代篇", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.ethics_phil.u2", title: "认识论之争：笛卡尔“我思故我在”唯理论 vs 休谟经验论因果怀疑", textbookRef: "哲学导论 · 认识论", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.ethics_phil.u3", title: "康德哥白尼式革命：先天综合判断与绝对命令“人是目的而非工具”", textbookRef: "西方哲学史 · 康德篇", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.ethics_phil.u4", title: "功利主义边沁密尔最大幸福原则 vs 义务论与罗尔斯正义“无知之幕”", textbookRef: "桑德尔《公正》/ 伦理学导论", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.ethics_phil.u5", title: "先秦儒家仁义礼与道德修养 vs 道家自然无为与齐物论境界比较分析", textbookRef: "中国哲学简史（冯友兰）", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.ethics_phil.u6", title: "自由意志决定论相容论辩析、心灵“缸中之脑”思想实验及应用伦理", textbookRef: "当代分析哲学导读", xp: 34)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["hum.hs_literature_lang", "soc.hs_philosophy_logic"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "hum.historiography",
                title: "历史学方法与全球近代史",
                subtitle: "Historiography & Modern Global History",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握一手档案考证、口述史与长时段史学观，理解现代世界格局的思想与经济根源。",
                keyConcepts: ["二重证据法", "年鉴学派长时段", "全球现代性", "档案批判"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.historiography.u1", title: "兰克客观实证史学史料互证 vs 二重证据法与文献口述考古三重实证", textbookRef: "史学方法与史料学 · Ch.2–4", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.historiography.u2", title: "年鉴学派布罗代尔长时段结构地理气候历史观打破“纯帝王将相史”", textbookRef: "西方史学史 · 年鉴学派", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.historiography.u3", title: "微观史学（《奶酪与蛆虫》）、新文化史与底层视角重构日常社会记忆", textbookRef: "当代史学理论潮流 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.historiography.u4", title: "一手档案文献（契约/日记/地方志/报刊）辨伪断代与避免时代错置误读", textbookRef: "历史学田野档案研读规范", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.historiography.u5", title: "现代全球史与跨国比较历史方法（大分流/现代民族国家建构路径比较）", textbookRef: "全球现代史研究 · Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.historiography.u6", title: "量化历史数据库 Cliometrics（物价/家谱/关税长期序列统计检验）", textbookRef: "量化史学入门 · Ch.4", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["hum.hs_world_civilization"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "hum.linguistics",
                title: "语言学概论与语义句法结构",
                subtitle: "General Linguistics & Semantics",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "揭示音系形态、生成句法树、形式语义学与语用隐含在人类自然语言中的普遍规律。",
                keyConcepts: ["语音与音系", "句法树结构", "组合语义", "语用合作原则"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.linguistics.u1", title: "语音学 IPA 国际音标发音器官调音位置与音位学最小对立同位变体", textbookRef: "语言学纲要（叶蜚声）· Ch.3–4", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.linguistics.u2", title: "形态学语素词根屈折派生构词规则与乔姆斯基 X-Bar 树状生成句法结构", textbookRef: "当代语言学导论（Fromkin）", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.linguistics.u3", title: "语义学指称真值条件、隐喻多义放射网络与奥斯汀言语行为理论", textbookRef: "语义学与语用学教程 · Ch.5–6", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.linguistics.u4", title: "格赖斯合作原则四准则（量/质/关联/方式）与会话隐涵推理（Implicature）", textbookRef: "语用学 · Levinson Ch.3", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.linguistics.u5", title: "历史比较语言学音变规则（格林定律）、语系谱系树分化与语言接触融合", textbookRef: "历史语言学 · Campbell Ch.5", xp: 32),
                    TechTreeKnowledgeUnit(id: "hum.linguistics.u6", title: "社会语言学方言地理、语码转换双语认知与心理语言学人脑词库提取机制", textbookRef: "心理与社会语言学 · Ch.7", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["hum.hs_literature_lang", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "hum.art_aesthetics",
                title: "美学原理与中外艺术史",
                subtitle: "Aesthetics & History of Art",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "比较东方写意留白与西方透视光影演变，建立造型、建筑、音乐与电影形式审美鉴赏。",
                keyConcepts: ["形式与意境", "透视与空间", "风格史演变", "符号学图像志"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.art_aesthetics.u1", title: "康德审美“无利害快感”判断力、优美与崇高及艺术模仿说表达说形式说", textbookRef: "西方美学史 / 美学十五讲", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.art_aesthetics.u2", title: "中国古典美学意境、气韵生动、留白虚实相生与“文以载道/言志”谱系", textbookRef: "宗白华《美学散步》+ 美学史", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.art_aesthetics.u3", title: "欧洲艺术通史：希腊罗马古典、哥特、文艺复兴透视、巴洛克与印象派现代主义", textbookRef: "贡布里希《艺术的故事》", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.art_aesthetics.u4", title: "中国绘画书法史脉：晋唐人物山水、宋元文人墨戏“书画同源”金石气", textbookRef: "中国美术史纲 · Ch.3–8", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.art_aesthetics.u5", title: "音乐曲式奏鸣曲复调对位、交响管弦织体与东西方传统民族乐律体系对照", textbookRef: "西方与东方音乐简史", xp: 32),
                    TechTreeKnowledgeUnit(id: "hum.art_aesthetics.u6", title: "建筑空间秩序（古典柱式/中国木构斗拱/包豪斯现代主义）与电影视听剪辑蒙太奇", textbookRef: "建筑与电影美学通论", xp: 34)
                ],
                estimatedHours: 30,
                prerequisiteIDs: ["hum.hs_world_civilization", "hum.hs_literature_lang"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "hum.comparative_lit",
                title: "比较文学与叙事学分析",
                subtitle: "Comparative Literature & Narratology",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "跨文化剖析史诗、现代主义小说与跨媒介叙事的时间视角、隐喻与互文结构。",
                keyConcepts: ["叙事聚焦", "互文性", "诗学隐喻", "世界文学脉络"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.comparative_lit.u1", title: "影响研究（法学派）与平行研究（美学派）：跨文明跨语种经典母题比较", textbookRef: "比较文学概论 · 乐黛云", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.comparative_lit.u2", title: "热奈特叙事学框架：聚焦（全知/内/外）、叙事时间次序与不可靠叙述者", textbookRef: "当代叙事学理论（Phelan）", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.comparative_lit.u3", title: "俄国形式主义陌生化、新批评细读隐喻张力与结构/解构主义互文性阅读", textbookRef: "Eagleton 当代文学理论", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.comparative_lit.u4", title: "世界文学史诗母题（荷马/摩诃婆罗多/吉尔伽美什）英雄叙事与民间形态", textbookRef: "神话与原型批评（弗莱）", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.comparative_lit.u5", title: "女性主义、后殖民理论萨义德“东方学”及生态批评视野重新解读经典文本", textbookRef: "跨学科批评方法前沿", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.comparative_lit.u6", title: "跨媒介叙事转换分析（文学原著 -> 剧场/电影/互动电子叙事）张力评估", textbookRef: "跨媒介叙事学 · Ch.6", xp: 32)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["hum.historiography", "hum.linguistics"],
                isMilestone: false,
                customOrder: 70
            ),
            TechTreeNode(
                id: "hum.phil_science",
                title: "科学哲学与技术哲学",
                subtitle: "Philosophy of Science & Technology",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "审视科学范式革命、还原论边界以及技术具身化对人类感知与社会秩序的塑造。",
                keyConcepts: ["范式转换", "科学实在论", "技术现象学", "算法主体性"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.phil_science.u1", title: "逻辑实证主义证实原则与波普尔否证（Falsification）科学划界标准", textbookRef: "科学哲学（查尔默斯）· Ch.1–6", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.phil_science.u2", title: "库恩《科学革命的结构》范式（Paradigm）、不可通约性与科学共同体", textbookRef: "科学革命的结构 · 全书", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.phil_science.u3", title: "拉卡托斯科学研究纲领保护带与费耶阿本德“反对方法”科学实践考察", textbookRef: "当代科学哲学 · Ch.8–10", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.phil_science.u4", title: "科学实在论（无奇迹论证）vs 工具主义反实在论与悲观元归纳大争论", textbookRef: "科学哲学的核心难题 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.phil_science.u5", title: "海德格尔技术“座架”追问、斯蒂格勒技术哲学与人-机-身体具身中介现象学", textbookRef: "技术哲学经典选读 · Ihde", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.phil_science.u6", title: "技术价值负荷（Langdon Winner）与从基础科研到技术工程的伦理责任追踪", textbookRef: "科技哲学与 STS 导论", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["hum.ethics_phil", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "hum.visual_design",
                title: "视觉传达与书籍装帧排印美学",
                subtitle: "Visual Communication & Book Typography",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "融合网格系统、中西文字体排印、纸张比例与精装书籍工艺设计克制优雅的阅读媒介。",
                keyConcepts: ["瑞士网格系统", "中西文字体配对", "黄金与白银比例", "书籍装帧工艺"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.visual_design.u1", title: "网格系统（Swiss Grid）黄金比例 φ 模数阶梯与多栏信息主次视觉动线", textbookRef: "平面设计中的网格系统 · Muller-Brockmann", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.visual_design.u2", title: "中西文字体解剖（衬线/无衬线/宋体/楷体）字偶微调 Kerning 与混排对齐", textbookRef: "字体排印学 · Bringhurst", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.visual_design.u3", title: "传统手造书籍（宣纸线装/硬壳方脊盲压烫金/丝带书签/切口刷边）实体装帧", textbookRef: "书籍装帧设计原理 · 吕敬人", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.visual_design.u4", title: "色彩系统 HSB/Lab 感知均匀度、冷暖双色撞色克制与无障碍 WCAG 对比度检验", textbookRef: "色彩设计与视觉传达", xp: 32),
                    TechTreeKnowledgeUnit(id: "hum.visual_design.u5", title: "视觉层级微交互设计原则：动效物理阻尼弹簧曲线传递空间因果关系", textbookRef: "动态版式与数字界面设计", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.visual_design.u6", title: "信息图表设计伦理（Tufte 高数据墨水比、消除图表垃圾防止视觉误导）", textbookRef: "Tufte 视觉展示定量信息", xp: 34)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["hum.art_aesthetics", "cmp.programming_basics"],
                isMilestone: true,
                customOrder: 90
            ),
            TechTreeNode(
                id: "hum.interaction_design",
                title: "体验设计、建筑空间与工业美学",
                subtitle: "UX, Spatial & Industrial Aesthetics",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "从包豪斯少即是多到可供性(Affordance)与物理质感反馈，打造顺手且克制的器物界面。",
                keyConcepts: ["可供性与心智模型", "空间比例尺", "材质与触感", "无障碍包容设计"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.interaction_design.u1", title: "唐·诺曼可见性（Affordance）、意符、约束与心智概念模型匹配人因", textbookRef: "《设计心理学》全卷 · Norman", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.interaction_design.u2", title: "建筑空间动线序列（起承转合/光影开合/尺度安全感）与现象学场所精神", textbookRef: "建筑空间组合原理 · Ch.3–6", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.interaction_design.u3", title: "人机工程学坐姿阅读视距倾角、手部握持力矩与工业产品材质肌理表面处理", textbookRef: "人机工程与工业设计 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.interaction_design.u4", title: "服务设计蓝图（Service Blueprint）梳理前台物理触点与后台系统异步支撑", textbookRef: "服务设计思维实务 · Ch.3", xp: 32),
                    TechTreeKnowledgeUnit(id: "hum.interaction_design.u5", title: "高密度信息工作台无干扰沉浸化状态设计：渐进披露与防误触安全缓冲", textbookRef: "软件交互架构原则 · Cooper", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.interaction_design.u6", title: "全龄无障碍通用设计（手写笔倾斜悬停/voiceOver 语义树/动态字号适配）", textbookRef: "全纳交互设计指南", xp: 32)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["hum.art_aesthetics", "soc.psychology_basis"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "hum.corpus_ling",
                title: "语料库语言学与翻译理论实践",
                subtitle: "Corpus Linguistics & Translation Studies",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "结合语料搭配统计、词形还原与功能对等翻译理论，实现精准而传神的跨语际转换。",
                keyConcepts: ["语料库搭配", "词义消歧", "功能对等理论", "术语库一致性"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.corpus_ling.u1", title: "千万/十亿级平衡语料库 POS 词性标注、句法依存树库与词频 Zipf 分布", textbookRef: "语料库语言学与统计文本分析", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.corpus_ling.u2", title: "词语搭配量化指标（互信息 MI / t-score / 对数似然比 G²）自动抽取固定搭配", textbookRef: "语料库定量方法 · Ch.5", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.corpus_ling.u3", title: "奈达功能对等（动态对等）、韦努蒂异化/归化策略与功能目的论 Skopos 指导", textbookRef: "当代西方翻译理论 · Munday", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.corpus_ling.u4", title: "英汉形合（Hypotaxis）与意合（Parataxis）转换、长句切分重组及文化负载词传译", textbookRef: "英汉对比翻译教程 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.corpus_ling.u5", title: "术语库一致性 QA、语境词义消歧（WSD）与双语平行语料句对齐自动算法", textbookRef: "翻译技术与本地化工程", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.corpus_ling.u6", title: "机器翻译评估 BLEU/METEOR/COMET 局限与人类译后编辑（MTPE）审美润色规范", textbookRef: "机器翻译实务与评测", xp: 32)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["hum.linguistics", "cmp.data_algo"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "hum.classical_philology_lit",
                title: "中外哲学史、古典文献与现当代文学",
                subtitle: "History of Philosophy, Classical Philology & Modern Lit.",
                domain: .humanitiesArts,
                tier: .specialization,
                stage: .undergraduate,
                summary: "精读古希腊至康德黑格尔、经史子集版本目录与训诂学、鲁迅至现当代世界现代主义文学经典文本细读。",
                keyConcepts: ["古希腊本体论至康德先验哲学", "先秦儒道理学与佛教哲学流变", "小学文字音韵训诂与版本校勘", "20世纪现代主义与后现代文学流派"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.classical_philology_lit.u1", title: "巴门尼德、黑格尔辩证逻辑、现象学海德格尔“存在与时间”及解释学核心", textbookRef: "现代欧洲大陆哲学精读", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.classical_philology_lit.u2", title: "先秦经史子集《四库》目录体系与汉唐注疏、宋明理学心性义理谱系梳理", textbookRef: "国学文献与经学哲学史", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.classical_philology_lit.u3", title: "中国传统小学：说文解字六书字形、古音上古音韵反切及文献校勘四大法则", textbookRef: "文字音韵训诂学基础", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.classical_philology_lit.u4", title: "古典学术版本学识别（宋元刊本/抄本/校本）与西方语文学文本批判校雠", textbookRef: "东西方古典校勘比较", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.classical_philology_lit.u5", title: "19 世纪写实主义（托尔斯泰/巴尔扎克/狄更斯）与 20 世纪现代派意识流精读", textbookRef: "外国文学史经典选读", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.classical_philology_lit.u6", title: "鲁迅至现当代中国文学现代性转型、审美叙事语言革新与文本细读方法", textbookRef: "中国现当代文学史 · 钱理群", xp: 34)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["hum.ethics_phil", "hum.historiography", "hum.hs_literature_lang"],
                isMilestone: false,
                customOrder: 1456
            ),
            TechTreeNode(
                id: "hum.digital_humanities",
                title: "数字人文、古籍重构与知识考古",
                subtitle: "Digital Humanities & Archival Reconstruction",
                domain: .humanitiesArts,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "运用 OCR 古籍识别、历史地理信息系统(HGIS)与知识图谱活化沉睡的人类文献遗产。",
                keyConcepts: ["古籍版面分析", "历史GIS重建", "文本计量风格", "开放档案标准"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.digital_humanities.u1", title: "TEI XML 古籍数字文本深度标引（人名/地名/官职/典故实体本体关联知识网）", textbookRef: "数字人文方法论 · TEI", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.digital_humanities.u2", title: "古典手写体 OCR 识别（敦煌卷子/雕版善本）版面切分、异体字归并与人工校勘协同", textbookRef: "古籍数字化工程专题", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.digital_humanities.u3", title: "历史 GIS 空间人文地图制图：复原历史政区变迁、文人行迹迁徙时空轨迹网", textbookRef: "历史空间人文地理 HGIS", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.digital_humanities.u4", title: "大规模文学体裁计量文体学分析（Stylometry 词频矩阵揭示作者风格归属及流变）", textbookRef: "远距离阅读（Moretti）与文体计量", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.digital_humanities.u5", title: "多光谱成像 XRF 揭示褪色羊皮纸与碳墨覆写文献（Palimpsest）底层消逝文字", textbookRef: "数字文物修复与光谱成像", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.digital_humanities.u6", title: "语义网关联数据 CIDOC-CRM 构建跨博物馆档案馆文化遗产可查知识底座", textbookRef: "文化遗产数字化保护", xp: 34)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["hum.comparative_lit", "hum.corpus_ling", "cmp.databases"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "hum.generative_art",
                title: "生成艺术、空间计算与沉浸叙事",
                subtitle: "Generative Art & Spatial Storytelling",
                domain: .humanitiesArts,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "以参数化算法、Shader 光影与空间交互语言拓展当代视觉艺术与交互叙事疆界。",
                keyConcepts: ["参数化美学", "实时着色器艺术", "空间交互叙事", "人机共创边界"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.generative_art.u1", title: "算法生成美学基础：L-System 分形生长、Perlin 柏林噪声与粒子物理场绘图", textbookRef: "Casey Reas《Processing/代码之美》", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.generative_art.u2", title: "GLSL/Metal 实时片段着色器 Raymarching SDF、折射物理纹理与实时交互反馈", textbookRef: "Shader 实时艺术编程", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.generative_art.u3", title: "生成对抗/扩散视觉艺术：潜在空间漫步、ControlNet 构图控制与个人美学风格微调", textbookRef: "生成式视觉艺术工作流", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.generative_art.u4", title: "交互装置：激光雷达 LiDAR/深度相机体感追踪与声音-视觉跨感官即时共鸣", textbookRef: "交互新媒体装置设计 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.generative_art.u5", title: "沉浸式空间计算叙事（Apple Vision/XR 空间体素舞台调度与观众视线共情指引）", textbookRef: "空间计算交互美学", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.generative_art.u6", title: "计算机辅助声学物理建模合成与人工智能多轨道音乐动机协同创作审美", textbookRef: "生成音乐与声音设计前沿", xp: 34)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["hum.visual_design", "hum.interaction_design", "cmp.graphics_hci"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "hum.bioethics_tech",
                title: "生命伦理与前沿科技人文反思",
                subtitle: "Bioethics & Posthuman Philosophy",
                domain: .humanitiesArts,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "回应基因增强、脑机融合与通用智能时代的人类尊严、责任归属与数字永生伦理难题。",
                keyConcepts: ["基因编辑伦理", "认知增强边界", "数字人格权", "代际公平"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.bioethics_tech.u1", title: "生命医学四大黄金原则：尊重自主、不伤害、行善与医疗资源分配公正", textbookRef: "Beauchamp 生命伦理学原理", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.bioethics_tech.u2", title: "CRISPR 生殖系基因编辑禁区、人类增强（Enhancement） vs 疾病治疗伦理鸿沟", textbookRef: "基因科技与人类未来伦理", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.bioethics_tech.u3", title: "脑机接口神经认知增强导致的个人同一性改变、意识隐私与社会阶层分化危机", textbookRef: "神经伦理学前沿 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.bioethics_tech.u4", title: "机器人自主杀伤性武器系统（LAWS）禁止边界与人类尊严道德主体底线维护", textbookRef: "战争科技与 AI 伦理条约", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.bioethics_tech.u5", title: "气候地球工程（太阳地球工程）跨代际不可逆风险决策与全球程序正义机制", textbookRef: "环境与科技正义前沿", xp: 34),
                    TechTreeKnowledgeUnit(id: "hum.bioethics_tech.u6", title: "负责任研发（RRI）前瞻性伦理嵌入工程原型期而非事后补救的机制规范", textbookRef: "科技向善研发治理规范", xp: 34)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["hum.phil_science", "lif.molecular_genetics", "soc.jurisprudence"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "hum.cross_cultural_ai",
                title: "多语种语义对齐与文化保护",
                subtitle: "Multilingual Semantics & Heritage AI",
                domain: .humanitiesArts,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "构建低资源濒危语言数字保存与跨文化语境精准对齐的人文增强型翻译基础设施。",
                keyConcepts: ["跨语种词义对齐", "低资源语言保护", "文化隐喻保真", "词典知识工程"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.cross_cultural_ai.u1", title: "世界 7000 余种语言中仅数百种有数字化文本的“低资源语言数字断裂”抢救框架", textbookRef: "低资源计算语言学综述", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.cross_cultural_ai.u2", title: "多语种共享语义空间跨语言对齐（mBERT/XLM-R）与保留地域方言文化意象翻译", textbookRef: "多语种大模型表示工程", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.cross_cultural_ai.u3", title: "识别预训练多语模型内在的“西方视角单一中心偏见”及多文化价值分布微调", textbookRef: "多文化 AI 对齐评估前沿", xp: 38),
                    TechTreeKnowledgeUnit(id: "hum.cross_cultural_ai.u4", title: "濒危口传非物质文化遗产语音语料抢救性转录、多模态全息建模与活态保存", textbookRef: "数字非遗抢救保护技术", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.cross_cultural_ai.u5", title: "多文字系统（汉字古籍/阿拉伯连写/藏文/梵文）高鲁棒混合版面 OCR 识别协同", textbookRef: "多文字排版 OCR 技术", xp: 36),
                    TechTreeKnowledgeUnit(id: "hum.cross_cultural_ai.u6", title: "构建尊重差异而不强制同质化的全球知识表征网络助力人类文明多声部共生", textbookRef: "跨文化 AI 与人类共同记忆", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["hum.corpus_ling", "cmp.machine_learning"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "hum.horizon_meaning_horizon",
                title: "人类精神史、语言哲学与审美极限",
                subtitle: "Horizon: Philosophy of Mind, Meaning & Civilizational Memory",
                domain: .humanitiesArts,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "站在人文艺术追问的最外沿：语言意义与心智哲学的不可翻译之境、人类文明千年文献保存、以及机器时代人的创造力与尊严。",
                keyConcepts: ["语言哲学：指称、意义与可表达边界", "数字记忆抢救与跨文明理解之网", "硅基创作时代的审美主体性哲学", "科技伦理与人类存在终极追问"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "hum.horizon_meaning_horizon.u1", title: "弗雷格、后期维特根斯坦“语言游戏”至当代分析哲学对世界可言说限度探索", textbookRef: "语言与意义边界哲学", xp: 46),
                    TechTreeKnowledgeUnit(id: "hum.horizon_meaning_horizon.u2", title: "面向千年万载深时尺度的数字文明胶囊与跨语言文字破译自解压设计", textbookRef: "长期文明档案工程", xp: 46),
                    TechTreeKnowledgeUnit(id: "hum.horizon_meaning_horizon.u3", title: "当人工智能生成一切完美作品后人类为什么仍在写作绘画思考的存在美学答卷", textbookRef: "人机共存时代美学哲学", xp: 48),
                    TechTreeKnowledgeUnit(id: "hum.horizon_meaning_horizon.u4", title: "全人类历史上所有文化经典、口述故事与科学思想的数字重塑统一知识记忆网", textbookRef: "人类全知识人文档案馆", xp: 46),
                    TechTreeKnowledgeUnit(id: "hum.horizon_meaning_horizon.u5", title: "自由意志、主观美感、悲悯共情与超越纯粹效用最大化的科技终极价值导航", textbookRef: "科技人文终极伦理边框", xp: 46),
                    TechTreeKnowledgeUnit(id: "hum.horizon_meaning_horizon.u6", title: "人文艺术历史从小学识字读诗至人类精神极限全谱教科书认知总检", textbookRef: "人文精神已知边界全览", xp: 44)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["hum.digital_humanities", "hum.generative_art", "hum.bioethics_tech", "hum.cross_cultural_ai", "hum.classical_philology_lit"],
                isMilestone: true,
                customOrder: 1595
            )
        ]
    }

    // MARK: - 9. 农林生态与现代服务 (22 nodes)
    private static func agricultureServicesK12AndCoreNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "agr.ecology_food",
                title: "生态循环与现代食物体系常识",
                subtitle: "Ecology & Food Systems Literacy",
                domain: .agricultureServices,
                tier: .literacy,
                stage: .elementary,
                summary: "理解生态系统能量流动、水土资源约束以及从农田到餐桌的全球食物供应链。",
                keyConcepts: ["营养级流动", "生物地球化学循环", "粮食安全", "可持续饮食"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.ecology_food.u1", title: "太阳光电能量沿食物链生产者->初级/次级消费者流动与生态金字塔", textbookRef: "基础生态学导论 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.ecology_food.u2", title: "森林草原湿地农田海洋五大自然与人工生态系统氮/碳/水物质平衡", textbookRef: "生态循环通识 · Ch.4", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.ecology_food.u3", title: "读懂食物营养成分表（卡路里/蛋白/反式脂肪/钠）与加工食品防腐剂原理", textbookRef: "现代食品安全与营养常识", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.ecology_food.u4", title: "化学合成化肥高效增产收益与面源氮磷径流引发水体富营养化权衡", textbookRef: "农业环境常识 · Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.ecology_food.u5", title: "餐厨垃圾减量减废堆肥与农业秸秆禁烧还田燃料饲料多级生态资源化", textbookRef: "绿色循环生活实践", xp: 16),
                    TechTreeKnowledgeUnit(id: "agr.ecology_food.u6", title: "识别有机/绿色/无公害农产品认证及现代冷链确保生鲜保鲜原理常识", textbookRef: "现代食品供应链通识", xp: 16)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "agr.k6_seasons_plants",
                title: "小学自然与农耕：节气、植物栽培与食物源流",
                subtitle: "K1–K6 Solar Terms, Plants & Food Origins",
                domain: .agricultureServices,
                tier: .literacy,
                stage: .elementary,
                summary: "了解二十四节气物候变化、种子萌发条件、水稻小麦蔬菜常见农作物生长周期及节约粮食尊重劳动的日常素养。",
                keyConcepts: ["二十四节气与物候农事对应", "种子萌发水分温度空气条件", "主要粮食果蔬田间生长周期", "从农田到餐桌食物链与惜粮习惯"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.k6_seasons_plants.u1", title: "认识春雨惊春清谷天至大寒二十四节气与我国物候温度降水耕作历对应", textbookRef: "小学自然与劳动 · 二十四节气", xp: 14),
                    TechTreeKnowledgeUnit(id: "agr.k6_seasons_plants.u2", title: "亲自开展绿豆大豆种子发芽实验：验证水、适宜温度、充足空气三大缺一不可", textbookRef: "小学科学 · 植物生长周期", xp: 14),
                    TechTreeKnowledgeUnit(id: "agr.k6_seasons_plants.u3", title: "分辨水稻小麦玉米马铃薯等主粮与常见叶菜果蔬在土壤里生长的营养器官", textbookRef: "小学自然与农耕常识", xp: 12),
                    TechTreeKnowledgeUnit(id: "agr.k6_seasons_plants.u4", title: "了解蚯蚓疏松土壤、蜜蜂蝴蝶植物授粉以及有机堆肥化落叶为沃土的生态循环", textbookRef: "小学科学 · 土壤与传粉", xp: 14),
                    TechTreeKnowledgeUnit(id: "agr.k6_seasons_plants.u5", title: "追踪面包米饭牛奶苹果经历“选种->耕播->收割->储运->烹饪”上餐桌链条", textbookRef: "小学社会与劳动 · 食物源流", xp: 12),
                    TechTreeKnowledgeUnit(id: "agr.k6_seasons_plants.u6", title: "体会“谁知盘中餐，粒粒皆辛苦”，日常光盘节约粮食并掌握家用小盆栽照料", textbookRef: "小学劳动教育实践 · Ch.6", xp: 12)
                ],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 1605
            ),
            TechTreeNode(
                id: "agr.service_culture",
                title: "服务科学、体验经济与职业伦理",
                subtitle: "Service Science & Experience Economy",
                domain: .agricultureServices,
                tier: .core,
                stage: .middleSchool,
                summary: "认识现代第三产业的价值共创特征、服务蓝图触点设计以及高信任专业服务素养。",
                keyConcepts: ["价值共创", "服务蓝图", "峰值体验", "服务质量模型"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.service_culture.u1", title: "理解从实物制造业迈向体验与服务主导逻辑（Service-Dominant Logic）特征", textbookRef: "服务科学导论 · Ch.1–Ch.2", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.service_culture.u2", title: "服务核心四大属性：无形性、不可分离同步性、异质波动与不可存储易逝性", textbookRef: "服务管理基础 · Ch.1", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.service_culture.u3", title: "服务接触“关键时刻”（Moment of Truth）情绪感染共情与冷静化解客户抱怨", textbookRef: "优质服务心理沟通 · Ch.4", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.service_culture.u4", title: "识别服务业一线隐私保密守则、食品医疗安全红线与零虚假宣传职业伦理", textbookRef: "职业规范与服务伦理 · Ch.2", xp: 16),
                    TechTreeKnowledgeUnit(id: "agr.service_culture.u5", title: "通过排队等候区心理学（透明告知/转移焦虑/公平先到先得）重构服务体验", textbookRef: "服务流程优化基础 · Ch.5", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.service_culture.u6", title: "建立团队协作契约精神、跨代沟与跨文化游客尊重包容的服务基本态度", textbookRef: "现代服务素养通论", xp: 16)
                ],
                estimatedHours: 12,
                prerequisiteIDs: ["agr.k6_seasons_plants", "soc.k6_rules_community"],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "agr.ms_ecology_rural",
                title: "初中自然生态与乡土产业地理",
                subtitle: "Middle School Agro-Ecology & Rural Geography",
                domain: .agricultureServices,
                tier: .core,
                stage: .middleSchool,
                summary: "理解因地制宜发展农业的区位条件（光热水土市场）、水土流失与湿地保护，及乡土手工艺与现代生态旅游常识。",
                keyConcepts: ["农作物水热地形区位因素", "水土保持、退耕还林与湿地净化", "农产品分级包装与电商产销", "职业体验、安全规范与工匠态度"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.ms_ecology_rural.u1", title: "剖析农业区位自然因素（光照积温地形土壤水源）与社会交通政策市场约束", textbookRef: "初中地理/农林 · 农业区位", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.ms_ecology_rural.u2", title: "东北黑土耕地保护、华北盐碱节水滴灌、南方立体梯田茶果园因地制宜模式", textbookRef: "中国乡土农业地理典型案例", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.ms_ecology_rural.u3", title: "水土流失成因黄土高原梯田固沟、退耕还林还草还湿工程改善微气候机制", textbookRef: "生态环境保护实务 · Ch.3", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.ms_ecology_rural.u4", title: "现代农产品清洗分选等级、保鲜冷库预冷及乡村合作社电商直播直连销路", textbookRef: "现代农村产业常识 · Ch.4", xp: 16),
                    TechTreeKnowledgeUnit(id: "agr.ms_ecology_rural.u5", title: "非遗乡土手工艺（竹编/草木染/陶艺）材料物理特性保护与文旅活化创意", textbookRef: "乡土美育与劳动体验", xp: 16),
                    TechTreeKnowledgeUnit(id: "agr.ms_ecology_rural.u6", title: "参与真实社区劳动或研学：安全操作农具并理解服务一线岗位协同尊严", textbookRef: "初中劳动教育课程标准实践", xp: 14)
                ],
                estimatedHours: 16,
                prerequisiteIDs: ["agr.k6_seasons_plants", "agr.ecology_food", "nat.ms_geography_earth"],
                isMilestone: false,
                customOrder: 1622
            ),
            TechTreeNode(
                id: "agr.ms_culinary_craft",
                title: "初中营养烹饪、基础家居与服务实操",
                subtitle: "Middle School Nutrition, Household Tech & Service Craft",
                domain: .agricultureServices,
                tier: .core,
                stage: .middleSchool,
                summary: "实践均衡营养食谱设计、食材生熟安全存放、家电维护清洁技巧及基础应急助人与服务沟通礼仪。",
                keyConcepts: ["宏量营养素配餐与食品安全温度", "衣物面料洗涤与家居节能收纳", "家电基本故障排查与断电安全", "同理心倾听与规范公共服务礼仪"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.ms_culinary_craft.u1", title: "合理规划青少年每日碳水/优质蛋白/维生素矿物质饮食谱并学煮家常主菜", textbookRef: "初中劳动 · 烹饪与营养", xp: 16),
                    TechTreeKnowledgeUnit(id: "agr.ms_culinary_craft.u2", title: "砧板刀具生熟严格分离、冰箱分温区保存与辨识常见食物发霉变质菌毒危害", textbookRef: "家庭食品安全实操守则", xp: 16),
                    TechTreeKnowledgeUnit(id: "agr.ms_culinary_craft.u3", title: "棉麻丝毛化纤面料缩水烫熨温度识别及衣物修补缝纫收纳整洁习惯养成", textbookRef: "初中劳动 · 家居生活技能", xp: 14),
                    TechTreeKnowledgeUnit(id: "agr.ms_culinary_craft.u4", title: "熟悉日常常用小家电清灰除垢、更换电池滤芯及确认断电后再检修安全规范", textbookRef: "实用家居技术常识", xp: 14),
                    TechTreeKnowledgeUnit(id: "agr.ms_culinary_craft.u5", title: "学习面对陌生问路、长辈协助与小组接待时眼神微笑倾听等规范社交礼仪", textbookRef: "社会服务与礼仪沟通入门", xp: 14),
                    TechTreeKnowledgeUnit(id: "agr.ms_culinary_craft.u6", title: "居家燃气泄漏不开关灯火、开窗撤离与初期火灾干粉灭火器“提拔握压”实操", textbookRef: "中学公共应急安全实训", xp: 16)
                ],
                estimatedHours: 14,
                prerequisiteIDs: ["agr.k6_seasons_plants", "agr.service_culture", "lif.k6_body_hygiene"],
                isMilestone: false,
                customOrder: 1625
            ),
            TechTreeNode(
                id: "agr.hs_agro_sustainability",
                title: "高中自然资源、粮食安全与可持续发展",
                subtitle: "High School Food Security, Land Use & Sustainability",
                domain: .agricultureServices,
                tier: .core,
                stage: .highSchool,
                summary: "分析耕地红线与粮食安全战略、农业现代化集约化与生态循环农业模式、流域水资源调度及碳达峰可持续转型。",
                keyConcepts: ["耕地保护红线与粮食供应链韧性", "设施温室滴灌与绿色循环农场", "资源枯竭风险与可再生替代路径", "生态足迹核算与全球绿色协议"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.hs_agro_sustainability.u1", title: "全球 80 亿人口增长下十八亿亩耕地红线、粮食安全战略储备与育种危机应对", textbookRef: "高中地理选择性必修 · 粮食安全", xp: 22),
                    TechTreeKnowledgeUnit(id: "agr.hs_agro_sustainability.u2", title: "智慧温室环境光照湿度闭环精准调节、水肥一体化滴灌节约 60% 农业用水", textbookRef: "现代设施农业概论 · Ch.3", xp: 22),
                    TechTreeKnowledgeUnit(id: "agr.hs_agro_sustainability.u3", title: "大田单一高密连作脆弱性 vs 轮作休耕、稻渔鸭共生零农药生态种养平衡", textbookRef: "农业生态可持续专题 · Ch.4", xp: 22),
                    TechTreeKnowledgeUnit(id: "agr.hs_agro_sustainability.u4", title: "矿产石油非可再生资源枯竭风险评估与生物质燃料替代生命周期净减排分析", textbookRef: "资源与环境安全 · Ch.5", xp: 20),
                    TechTreeKnowledgeUnit(id: "agr.hs_agro_sustainability.u5", title: "跨行政流域上下游用水分配生态补偿与湿地公园净水滞洪多功能海绵生态", textbookRef: "环境管理与可持续规划", xp: 20),
                    TechTreeKnowledgeUnit(id: "agr.hs_agro_sustainability.u6", title: "个人与城市生态足迹计算，理解联合国可持续发展目标 SDG 2/12/13/15", textbookRef: "全球可持续发展概论", xp: 20)
                ],
                estimatedHours: 20,
                prerequisiteIDs: ["agr.ms_ecology_rural", "agr.ms_culinary_craft", "lif.ms_cell_ecology"],
                isMilestone: true,
                customOrder: 1632
            ),
            TechTreeNode(
                id: "agr.hs_modern_hospitality",
                title: "高中职业规划、质量标准与现代服务业",
                subtitle: "High School Service Standards, QA & Career Literacy",
                domain: .agricultureServices,
                tier: .core,
                stage: .highSchool,
                summary: "掌握现代服务业标准化 SOP、ISO 质量管理思维、职业生涯规划与多元能力评估、突发公共场所应急疏散组织。",
                keyConcepts: ["PDCA 质量改进环与服务标准化", "供应链物流、康养与文旅业态", "生涯兴趣能力匹配与终身学习观", "大型场所消防应急疏散与急救流程"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.hs_modern_hospitality.u1", title: "PDCA（计划-执行-检查-改进）质量持续环与编写清晰零歧义服务作业 SOP", textbookRef: "现代服务标准化基础 · Ch.2", xp: 20),
                    TechTreeKnowledgeUnit(id: "agr.hs_modern_hospitality.u2", title: "识别快递即时物流、文旅康养、数字软件支持与教育医疗不同服务链关键节点", textbookRef: "现代服务产业概览 · Ch.3", xp: 20),
                    TechTreeKnowledgeUnit(id: "agr.hs_modern_hospitality.u3", title: "霍兰德职业兴趣、核心技能盘点与主动应对产业技术剧变的中长期生涯规划", textbookRef: "高中生涯规划与职业素养", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.hs_modern_hospitality.u4", title: "公共大型场馆（机场/景区/学校）踩踏预防人流热力疏导与紧急疏散指挥", textbookRef: "公共场所应急管理常识", xp: 18),
                    TechTreeKnowledgeUnit(id: "agr.hs_modern_hospitality.u5", title: "客户净推荐值 NPS 追踪拆解、神秘顾客质量审校与结构化服务失误即时补偿", textbookRef: "服务质量管理实务 · Ch.5", xp: 20),
                    TechTreeKnowledgeUnit(id: "agr.hs_modern_hospitality.u6", title: "理解人工智能客服、自助结算替代重复环节与人类高温度定制服务协同趋势", textbookRef: "人机协同新服务生态", xp: 18)
                ],
                estimatedHours: 18,
                prerequisiteIDs: ["agr.ms_culinary_craft", "agr.service_culture"],
                isMilestone: false,
                customOrder: 1635
            )
        ]
    }

    private static func agricultureServicesAdvAndHorizonNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "agr.agronomy_soil",
                title: "植物生理、土壤学与作物栽培",
                subtitle: "Agronomy & Soil Science",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握光合固碳、土壤微生物肥力、水肥一体化调控与抗逆作物育种基础原理。",
                keyConcepts: ["土壤团粒结构", "植物矿质营养", "光合效率", "分子辅助育种"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.agronomy_soil.u1", title: "土壤矿物质粒级质地、团粒孔隙结构、阳离子代换 CEC 与 pH 酸碱调理", textbookRef: "土壤学（黄昌勇）· Ch.2–Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.agronomy_soil.u2", title: "植物矿质大量元素 NPK 与微量铁锌硼营养缺素诊断及精准平衡施肥处方", textbookRef: "植物营养学 · Ch.3–5", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.agronomy_soil.u3", title: "植物光周期春化开花激素调控（生长素/赤霉素/脱落酸）与逆境抗旱耐盐机理", textbookRef: "植物生理学（潘瑞炽）· Ch.7–10", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.agronomy_soil.u4", title: "杂交育种杂种优势、回交转育与现代分子标记辅助全基因组加速育种（MAS/GS）", textbookRef: "作物育种学总论 · Ch.4–8", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.agronomy_soil.u5", title: "保护性免耕覆盖、水肥气热土壤微域微环境调控与大田高产稳产栽培模型", textbookRef: "作物栽培学总论 · Ch.5", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.agronomy_soil.u6", title: "IPM 病虫草害综合治理（天敌生防/抗病品种/物理诱捕/减量低毒靶向化学防）", textbookRef: "植物保护学基础 · Ch.6", xp: 34)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["agr.hs_agro_sustainability", "nat.hs_chemistry"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "agr.forestry_conserv",
                title: "森林生态学与生物多样性保护",
                subtitle: "Forestry & Biodiversity Conservation",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "研究群落演替、生态廊道规划、外来入侵物种防治与国家公园保护地管理。",
                keyConcepts: ["群落演替", "岛屿生物地理", "生态廊道", "濒危物种保护"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.forestry_conserv.u1", title: "森林群落垂直分层光能利用、演替顶级群落理论与火烧/采伐天然更新机制", textbookRef: "森林生态学 · Ch.3–Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.forestry_conserv.u2", title: "立木材积测量激光样方、蓄积生长量数学建模与异龄混交林近自然可持续经营", textbookRef: "测树学与森林经理学 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.forestry_conserv.u3", title: "生物多样性 α/β/γ 测度与基于物种分布模型 SDM 规划廊道破碎栖息地连通", textbookRef: "保护生物学（Primack）· Ch.6–11", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.forestry_conserv.u4", title: "退化草原沙化矿山植被重建（适地适树/菌根接种）与天然湿地表层泥炭固碳", textbookRef: "恢复生态学理论与实践", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.forestry_conserv.u5", title: "森林野火行为物理蔓延传播模型、航空生物预警与科学计划烧除防火带", textbookRef: "森林防火与灾害管理", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.forestry_conserv.u6", title: "外来入侵物种繁殖扩散危害风险定量评估与国境检疫及生态天敌安全控阻", textbookRef: "生物安全与入侵生态学", xp: 32)
                ],
                estimatedHours: 30,
                prerequisiteIDs: ["agr.hs_agro_sustainability", "lif.hs_homeostasis_biotech"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "agr.food_science",
                title: "食品科学、发酵与营养工程",
                subtitle: "Food Science & Nutrition Engineering",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "理解美拉德反应、益生菌发酵工程、食品风味化学与冷杀菌保鲜技术。",
                keyConcepts: ["食品物性学", "微生物发酵", "功能营养素", "非热杀菌工艺"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.food_science.u1", title: "食品碳水糊化老化、美拉德非酶褐变风味呈色、脂质氧化与蛋白凝胶乳化特性", textbookRef: "Fennema 食品化学 · Ch.2–Ch.6", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.food_science.u2", title: "水分活度 aw 与玻璃化转变调控菌群繁殖安全货架期及栅栏防腐技术组合", textbookRef: "食品微生物与保藏 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.food_science.u3", title: "热灭菌 D/Z/F 值定量数学计算、超高压 HPP/脉冲电场非热杀菌与冻结速冻晶核", textbookRef: "食品工程原理与工艺 · Ch.5–9", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.food_science.u4", title: "乳酸菌/酵母菌/米曲霉工业固态液态发酵生物反应器传质溶氧代谢动力学", textbookRef: "现代食品发酵工程 · Ch.4", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.food_science.u5", title: "感官评定三角测试/描述剖面分析定量量化风味质地与食谱工程精准风味还原", textbookRef: "食品感官科学 · Ch.4", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.food_science.u6", title: "食品质构仪器流变剪切粘弹测试及营养强化包埋缓释微胶囊制剂工艺", textbookRef: "食品物性与功能食品开发", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["agr.hs_agro_sustainability", "nat.hs_chemistry"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "agr.service_ops",
                title: "现代服务运营与文旅管理",
                subtitle: "Service Operations & Hospitality",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "掌握收益管理、排队调度、沉浸式文旅策划与多触点服务标准体系建设。",
                keyConcepts: ["动态收益管理", "排队系统优化", "目的地策划", "服务品控"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.service_ops.u1", title: "服务运营排队网络模型 Erlang-C、服务窗口排班线性规划及顾客等待体验干预", textbookRef: "Fitzsimmons 服务管理 · Ch.7–11", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.service_ops.u2", title: "文化旅游目的地产品叙事打造、生态环境容量阈值管控与淡旺季收益动态定价", textbookRef: "现代文旅运营与遗产活化", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.service_ops.u3", title: "SERVQUAL 五维度（有形/可靠/响应/保证/移情）差距诊断精准服务补救 SOP", textbookRef: "服务质量与运营管理 · Ch.6", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.service_ops.u4", title: "多门店特许加盟品控稽核、核心品牌标准数字化赋能与供应链集中央厨协同", textbookRef: "连锁服务体系运营管理", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.service_ops.u5", title: "大型会展体育赛事节事数万人流流线规划、志愿调配、应急医疗与安保集成", textbookRef: "大型会展与赛事项目管理", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.service_ops.u6", title: "数据赋能客户细分体验定制、NPS 闭环改进与一线服务人员情绪劳动激励支撑", textbookRef: "现代服务体验工程", xp: 32)
                ],
                estimatedHours: 28,
                prerequisiteIDs: ["agr.hs_modern_hospitality", "eco.hs_political_econ"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "agr.agroecology",
                title: "生态农业与可持续流域治理",
                subtitle: "Agroecology & Watershed Management",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "推行保护性耕作、生物天敌防控、林农复合经营与面源污染湿地生态拦截。",
                keyConcepts: ["轮作间作", "害虫综合防治", "流域生态补偿", "再生农业"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.agroecology.u1", title: "农田间作套种、化感抑草与多样性抑制病虫流行的农业生态学量化增产机理", textbookRef: "Gliessman 农业生态学 · Ch.6–10", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.agroecology.u2", title: "种养一体粪污沼气厌氧消化碳氮闭环回收实现零废弃绿色能量净正产出农场", textbookRef: "循环农业工程设计 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.agroecology.u3", title: "小流域生态工程：植物缓冲带截留面源污染、梯田滞流补给地下水含水层", textbookRef: "流域水土与面源污染防治", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.agroecology.u4", title: "耐极端热旱洪涝生物多样种质资源原地保存、农家参与式选育与区域韧性", textbookRef: "农业生物多样性与气候韧性", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.agroecology.u5", title: "全生态系统水土肥碳审计 LCA 验证有机再生农业土壤碳固存增汇真实性", textbookRef: "再生农业核算与认证前沿", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.agroecology.u6", title: "城乡生态农场直供社区支持农业（CSA）与绿水青山生态产品价值 VEP 核算", textbookRef: "生态产品价值实现机制", xp: 32)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["agr.agronomy_soil", "agr.forestry_conserv", "nat.earth_system"],
                isMilestone: true,
                customOrder: 70
            ),
            TechTreeNode(
                id: "agr.precision_agri",
                title: "智慧农业、遥感监测与植保",
                subtitle: "Precision Agriculture & Remote Sensing",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "集成多光谱卫星/无人机遥感、土壤物联网传感器与变量精准施药施肥决策。",
                keyConcepts: ["NDVI光谱指数", "农田物联网", "变量作业处方图", "病虫害识别"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.precision_agri.u1", title: "卫星多光谱高光谱植被指数 NDVI/EVI 与无人机低空遥感氮素水分冠层反演", textbookRef: "农业遥感与智慧感知 · Ch.3–6", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.precision_agri.u2", title: "农用 GNSS/RTK 厘米级自动导航机械化播种、变量精准施药及漏喷重喷消减", textbookRef: "精准农业装备与技术 · Ch.4", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.precision_agri.u3", title: "田间气象墒情物联网无线网感知驱动作物生长过程动态模型（DSSAT/APSIM）", textbookRef: "数字农作与作物模拟模型", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.precision_agri.u4", title: "土壤压实传感器处方图与可变速率施肥机实时协同匹配农田微区空间异质性", textbookRef: "变量处方精准作业工程", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.precision_agri.u5", title: "基于深度学习田间杂草与虫害早期图像原位识别驱动机械激光/微滴除草", textbookRef: "智慧植保机器视觉前沿", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.precision_agri.u6", title: "覆盖“耕种管收”全程农机作业轨迹调度与数字农场全地块农艺处方决策大脑", textbookRef: "智慧农场管理平台系统", xp: 36)
                ],
                estimatedHours: 38,
                prerequisiteIDs: ["agr.agronomy_soil", "eng.circuits_elec", "cmp.data_algo"],
                isMilestone: false,
                customOrder: 80
            ),
            TechTreeNode(
                id: "agr.food_safety",
                title: "食品安全溯源与冷链智慧物流",
                subtitle: "Food Safety Traceability & Cold Chain",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "整合 HACCP 危害控制、高灵敏农残快检与温湿度全程可信数字溯源链条。",
                keyConcepts: ["HACCP体系", "冷链热力学控制", "全程可追溯码", "货架期预测"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.food_safety.u1", title: "HACCP 危害分析与关键控制点体系设计及 ISO 22000 食品企业合规内审验证", textbookRef: "食品安全管理体系实战", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.food_safety.u2", title: "全链条不可篡改批次溯源电子档案（源头用药/加工批号/冷链断点一码追溯）", textbookRef: "食品安全区块链与物联网溯源", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.food_safety.u3", title: "多温区生鲜冷链断链微震与时间-温度历史指示器 TTI 动力学预测残余保质期", textbookRef: "现代冷链物流与品质调控", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.food_safety.u4", title: "气相质谱 LC-MS/MS 及免疫胶体金现场快检精准测农残兽药重金属真菌毒素", textbookRef: "现代食品安全快速检测技术", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.food_safety.u5", title: "电商高频前置仓多品温分层拣选优化与最小耗材可循环环保生鲜冷链周转箱", textbookRef: "新零售生鲜智慧物流", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.food_safety.u6", title: "跨国农产品检验检疫 SPS 合规及食源性致病菌污染召回应急逆向物流闭环", textbookRef: "全球食品召回与风险应对", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["agr.food_science", "eco.org_strategy", "cmp.databases"],
                isMilestone: false,
                customOrder: 90
            ),
            TechTreeNode(
                id: "agr.marine_aquaculture",
                title: "海洋牧场与可持续水产养殖",
                subtitle: "Marine Ecology & Sustainable Aquaculture",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "发展多营养层次综合养殖(IMTA)、循环水高密度工厂化养殖与蓝色粮仓生态养护。",
                keyConcepts: ["循环水养殖RAS", "蓝碳海藻养殖", "渔业资源评估", "海洋牧场人工礁"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.marine_aquaculture.u1", title: "深远海智能网箱抗风浪流锚泊水动力工程、自动精准投喂与水下双目鱼群生物量估重", textbookRef: "深远海智能养殖工程", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.marine_aquaculture.u2", title: "陆基封闭循环水养殖系统 RAS：微滤脱氮硝化生物膜与纯氧溶氧精细水质调控", textbookRef: "循环水产养殖工程（Timmons）", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.marine_aquaculture.u3", title: "多营养层次综合养殖 IMTA（鱼类排泄->大型藻吸收无机氮磷->贝参滤食有机碎屑）", textbookRef: "生态水产与海洋牧场原理", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.marine_aquaculture.u4", title: "人工鱼礁流场上升流营造、近海海草床蓝碳生境修复与重要渔业资源科学增殖放流", textbookRef: "海洋牧场生态工程学", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.marine_aquaculture.u5", title: "鱼虾贝高抗逆全基因组选择育种、海洋病毒快速诊断与无抗养殖免疫防控方案", textbookRef: "水产病害防治与种业科技", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.marine_aquaculture.u6", title: "可持续最大持续产量 MSY 渔业限额科学配额管理及深海微生物功能天然产物开发", textbookRef: "海洋生物资源可持续利用", xp: 34)
                ],
                estimatedHours: 34,
                prerequisiteIDs: ["agr.forestry_conserv", "nat.earth_system", "lif.microbiology"],
                isMilestone: false,
                customOrder: 100
            ),
            TechTreeNode(
                id: "agr.health_tourism",
                title: "循证康养服务与银发健康管理",
                subtitle: "Wellness Services & Elder Care Management",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "融合老年医学照护、森林自然疗愈、适老化空间设计以及慢性病长期生活支持。",
                keyConcepts: ["适老化交互", "自然疗愈处方", "长期照护评估", "多学科康养"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.health_tourism.u1", title: "老年慢性病（三高/肌少/轻度认知障碍）筛查评估、功能性适老空间无障碍设计", textbookRef: "老年医学与适老环境评估", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.health_tourism.u2", title: "遵循循证运动处方与营养干预、园艺/森林五感自然疗愈（Shinrin-yoku）实证机制", textbookRef: "循证康养与自然疗愈学", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.health_tourism.u3", title: "可穿戴生命体征连续监测（HRV/跌倒姿态/睡眠呼吸）赋能居家智慧养老远程守望", textbookRef: "数字健康与智慧养老系统", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.health_tourism.u4", title: "慢性疲劳与术后亚健康人群个性化睡眠、心理正念冥想及温泉水疗康复旅居套餐", textbookRef: "现代旅居康养产品设计", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.health_tourism.u5", title: "适老化旅居紧急医疗绿色直通联动机制及全过程服务安全责任与适老保险匹配", textbookRef: "银发服务风控与医疗联动", xp: 32),
                    TechTreeKnowledgeUnit(id: "agr.health_tourism.u6", title: "长期照护保险政策精算及医养结合（医疗护理-日间照料-机构托养）协同社区网", textbookRef: "现代健康服务与医养生态", xp: 32)
                ],
                estimatedHours: 32,
                prerequisiteIDs: ["agr.service_ops", "lif.anatomy_physio", "soc.psychology_basis"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "agr.animal_vet_science",
                title: "动物科学、兽医临床与生物资源保护",
                subtitle: "Animal Science, Veterinary Medicine & Biosecurity",
                domain: .agricultureServices,
                tier: .specialization,
                stage: .undergraduate,
                summary: "覆盖畜禽营养饲料配方、动物繁殖育种、常见动物疫病诊断与免疫防制、人兽共患病防控及野生动物迁地保护。",
                keyConcepts: ["动物精准营养代谢与饲料配方", "遗传育种与基因组选择技术", "兽医病理、疫苗接种与疫病净空", "人兽共患病一体化健康 One Health"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.animal_vet_science.u1", title: "单胃反刍动物瘤胃微生物协同蛋白能量代谢净能体系与全价精准低蛋白日粮", textbookRef: "动物营养学（杨凤）· Ch.3–8", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.animal_vet_science.u2", title: "数量遗传学 BLUP 育种值评估、基因组选择育种芯及胚胎移植扩繁优良种群", textbookRef: "动物遗传育种学 · Ch.5–7", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.animal_vet_science.u3", title: "兽医基础病理、免疫血清抗原 ELISA/PCR 快检与重要畜禽烈性传染病扑灭", textbookRef: "兽医传染病学 · Ch.3–6", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.animal_vet_science.u4", title: "细菌耐药性监管与减抗替抗益生菌植物提取物绿色健康安全养殖规范", textbookRef: "现代动物健康与生物安全", xp: 34),
                    TechTreeKnowledgeUnit(id: "agr.animal_vet_science.u5", title: "“一体化健康”（One Health）追踪流感/人兽共患病原跨物种溢出传播防控网", textbookRef: "人兽共患病流行病学前沿", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.animal_vet_science.u6", title: "珍稀濒危野生动物谱系管理避免近交衰退与人工野化放归生理适应监测", textbookRef: "野生动物救护与迁地保护", xp: 32)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["agr.agronomy_soil", "lif.microbiology", "lif.anatomy_physio"],
                isMilestone: false,
                customOrder: 1656
            ),
            TechTreeNode(
                id: "agr.smart_agritech",
                title: "无人农场、植物工厂与农业机器人",
                subtitle: "Autonomous Farms & Vertical Agriculture",
                domain: .agricultureServices,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "结合人工光环境精准配方、全自动采摘机械臂与农机无人集群协同作业。",
                keyConcepts: ["环控植物工厂", "光配方调控", "采摘视觉伺服", "无人农机协同"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.smart_agritech.u1", title: "全人工光封闭式植物工厂 LED 光配方（红蓝光比光谱调节）、CO₂ 气肥与营养液 EC/pH 自动化", textbookRef: "垂直农业与植物工厂前沿", xp: 40),
                    TechTreeKnowledgeUnit(id: "agr.smart_agritech.u2", title: "无人农场农机群协同路径覆盖规划、自动停靠补给充电与无监督全天候精耕作业", textbookRef: "无人农业机械协同前沿", xp: 40),
                    TechTreeKnowledgeUnit(id: "agr.smart_agritech.u3", title: "灵巧型采摘机器人视觉三维果实定位、柔性气动抓手无损采摘与力触觉闭环控制", textbookRef: "农业采摘与精密作业机器人", xp: 42),
                    TechTreeKnowledgeUnit(id: "agr.smart_agritech.u4", title: "高通量全表型自动化扫描室与无人机作物表型组动态测量加速优良作物品种发现", textbookRef: "数字表型组学前沿 · Ch.5", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.smart_agritech.u5", title: "跨省跨国极端自然灾害产区冲击下数字孪生农情监测预警及应急弹性农业保障调运", textbookRef: "全球粮食数字安全系统", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.smart_agritech.u6", title: "太阳能微电网赋能零碳智慧农场实现农田作业与设施环境能源自给自足", textbookRef: "零碳农业能源集成", xp: 36)
                ],
                estimatedHours: 44,
                prerequisiteIDs: ["agr.precision_agri", "eng.mechatronics", "cmp.machine_learning"],
                isMilestone: true,
                customOrder: 120
            ),
            TechTreeNode(
                id: "agr.alt_protein",
                title: "合成食品工程与未来替代蛋白",
                subtitle: "Cellular Agriculture & Alternative Proteins",
                domain: .agricultureServices,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "突破精密发酵重组乳蛋白、细胞培养肉支架与低碳高效微生物蛋白制造。",
                keyConcepts: ["精密发酵", "细胞培养肉", "植物蛋白挤压", "生物反应器放大"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.alt_protein.u1", title: "植物基蛋白高精度挤出纤维化（高水分挤压 HME）模拟真实肉类肌纤维咀嚼口感", textbookRef: "植物基替代蛋白工艺", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.alt_protein.u2", title: "精密发酵工程设计工程酵母/丝状真菌高效异源表达动物酪蛋白、乳清与血红素", textbookRef: "精密发酵与合成食品工程", xp: 42),
                    TechTreeKnowledgeUnit(id: "agr.alt_protein.u3", title: "细胞培养肉动物肌肉/脂肪干细胞无血清低成本培养基配方与大型灌流生物反应器放大", textbookRef: "细胞农业（Cultivated Meat）", xp: 42),
                    TechTreeKnowledgeUnit(id: "agr.alt_protein.u4", title: "酶催化与化学人工合成淀粉突破自然光合效率限制（CO₂+H₂ 体外人工合成碳水路径）", textbookRef: "合成淀粉与碳固定前沿", xp: 42),
                    TechTreeKnowledgeUnit(id: "agr.alt_protein.u5", title: "食源真菌菌丝体固态发酵（Mycoprotein）高效蛋白转化与低碳零耕地面积耗水评估", textbookRef: "未来微蛋白工业生产", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.alt_protein.u6", title: "新型替代蛋白致敏原风险评估、全毒理消化模拟与各国新型食品（Novel Food）合规准入", textbookRef: "未来食品安全监管科学", xp: 36)
                ],
                estimatedHours: 42,
                prerequisiteIDs: ["agr.food_safety", "lif.molecular_genetics"],
                isMilestone: false,
                customOrder: 130
            ),
            TechTreeNode(
                id: "agr.carbon_sink_eco",
                title: "农林海碳汇核算与生态修复",
                subtitle: "Carbon Sinks & Ecological Restoration",
                domain: .agricultureServices,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "建立森林/农田/红树林蓝碳精确遥感核证(MRV)方法学与退化生态系重野化修复。",
                keyConcepts: ["数字MRV核证", "红树林蓝碳", "土壤固碳增汇", "生态重野化"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.carbon_sink_eco.u1", title: "基于激光雷达 LiDAR 单木扫描与微气象涡度相关通量塔精确测量森林真实净碳交换 NEE", textbookRef: "生态系统碳通量观测原理", xp: 40),
                    TechTreeKnowledgeUnit(id: "agr.carbon_sink_eco.u2", title: "红树林、滨海盐沼湿地、海草床与大型海藻（蓝碳 Blue Carbon）千年沉积碳库核算", textbookRef: "海洋与滨海蓝碳科学", xp: 40),
                    TechTreeKnowledgeUnit(id: "agr.carbon_sink_eco.u3", title: "农业土壤有机碳 SOC 稳定性机制（矿物结合态/颗粒态）与生物炭 Biochar 百年尺度固碳", textbookRef: "土壤碳汇前沿技术", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.carbon_sink_eco.u4", title: "卫星遥感动态追踪打击“幽灵虚高碳汇项目”及防止森林火灾释放逆转（Reversal）机制", textbookRef: "高质量碳信用核证与遥感", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.carbon_sink_eco.u5", title: "退化极地冻土/矿山/红树林生态系统自恢复关键阈值物种引入与协同重野化（Rewilding）", textbookRef: "生态重野化与碳修复", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.carbon_sink_eco.u6", title: "区域农林渔草湿地碳汇全口径核查与绿色自愿减排市场（CCER/VCS）精准定价协同", textbookRef: "生态碳资产管理前沿", xp: 36)
                ],
                estimatedHours: 40,
                prerequisiteIDs: ["agr.agroecology", "agr.marine_aquaculture", "nat.climate_atmos"],
                isMilestone: false,
                customOrder: 140
            ),
            TechTreeNode(
                id: "agr.omni_service",
                title: "智慧文旅、全域服务与数字交付",
                subtitle: "Intelligent Service Systems & Omnichannel",
                domain: .agricultureServices,
                tier: .frontier,
                stage: .graduateResearch,
                summary: "融合空间数字孪生导览、个性化行程智能编排与线上线下无缝协同的高品质服务交付。",
                keyConcepts: ["全域服务架构", "AR文化导览", "智能行程编排", "高信任服务闭环"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.omni_service.u1", title: "基于实时空间计算与城市大模型驱动全域个性化智慧文旅路线动态生成（规避拥堵共情引导）", textbookRef: "智能文旅体验系统架构", xp: 38),
                    TechTreeKnowledgeUnit(id: "agr.omni_service.u2", title: "打通线下物理空间感知、移动端沉浸导览与线上数字纪念馆跨空间无摩擦服务编排体系", textbookRef: "全域服务蓝图数字工程", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.omni_service.u3", title: "利用物联网数字孪生与实时客流预测自适应调度能源照明、冷热舒适与保洁补给零等待", textbookRef: "智慧园区与场馆全自动化", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.omni_service.u4", title: "深度融合当地文化语料与多语种实时精准翻译消除跨国旅游体验语言孤岛与文化隔阂", textbookRef: "无障碍跨国服务生态", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.omni_service.u5", title: "构建银发、残障与幼童等全人群包容性服务全路径自动触发无障碍辅助与人工温暖兜底", textbookRef: "全龄友好全域服务社会", xp: 36),
                    TechTreeKnowledgeUnit(id: "agr.omni_service.u6", title: "将医疗健康随访、营养餐配、文体旅游融合为全生命周期高质量主动式幸福服务基础设施", textbookRef: "大健康全域服务平台", xp: 38)
                ],
                estimatedHours: 36,
                prerequisiteIDs: ["agr.health_tourism", "eco.marketing_growth", "hum.interaction_design", "cmp.distributed_sys"],
                isMilestone: false,
                customOrder: 150
            ),
            TechTreeNode(
                id: "agr.horizon_biosphere_stewardship",
                title: "生物圈稳态与行星级生态服务边界",
                subtitle: "Horizon: Planetary Stewardship, Bio-Systems & Care Economy",
                domain: .agricultureServices,
                tier: .frontier,
                stage: .frontierHorizon,
                summary: "站在维系人类生存底座的最外层：闭环地外生命维持生态圈、合成生物零碳供粮与全球老龄化高质量照护服务体系。",
                keyConcepts: ["受控生态生命保障系统 CELSS", "地球九大行星边界调控与生态修复", "人工细胞工厂高效合成蛋白碳水", "全龄健康长寿与高尊严智慧照护网"],
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "agr.horizon_biosphere_stewardship.u1", title: "全封闭受控生态生命保障系统 CELSS（空间站/月球基地人-植-菌物质能流 100% 闭环循环）", textbookRef: "空间再生生态技术边界", xp: 48),
                    TechTreeKnowledgeUnit(id: "agr.horizon_biosphere_stewardship.u2", title: "不新增寸土耕地同时通过合成食品/植物工厂满足百亿人口全营养素供应与生态大归还自然", textbookRef: "行星食物与土地自由上限", xp: 48),
                    TechTreeKnowledgeUnit(id: "agr.horizon_biosphere_stewardship.u3", title: "全球九大行星边界（气候/生物多样性/氮磷/淡水）监测反馈网与人工气候生态精细稳态平衡", textbookRef: "地球系统管理最外层疆界", xp: 48),
                    TechTreeKnowledgeUnit(id: "agr.horizon_biosphere_stewardship.u4", title: "覆盖全球老龄化时代零孤独、高尊严健康寿终协同照护网与社会资源最优化温情调度", textbookRef: "人文社会服务体系终极边界", xp: 46),
                    TechTreeKnowledgeUnit(id: "agr.horizon_biosphere_stewardship.u5", title: "融合机器人农场、生物固碳与海洋牧场构筑碳负排放绿色工业底座的科学边界探索", textbookRef: "碳负行星工程极限", xp: 46),
                    TechTreeKnowledgeUnit(id: "agr.horizon_biosphere_stewardship.u6", title: "农林生态生命支撑与现代服务从节气耕作至行星生命圈全谱教科书认知总检", textbookRef: "生态服务已知边界全览", xp: 44)
                ],
                estimatedHours: 46,
                prerequisiteIDs: ["agr.smart_agritech", "agr.alt_protein", "agr.carbon_sink_eco", "agr.omni_service", "agr.animal_vet_science"],
                isMilestone: true,
                customOrder: 1795
            )
        ]
    }
}
