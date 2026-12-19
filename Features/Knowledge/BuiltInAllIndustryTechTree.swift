import Foundation

/// 内置人类全行业全知识科技树统计摘要。
public struct BuiltInTechTreeStatistics: Equatable, Hashable, Sendable {
    public let totalNodes: Int
    public let totalEdges: Int
    public let crossDomainEdges: Int
    public let domainCounts: [TechTreeDomain: Int]
    public let tierCounts: [TechTreeTier: Int]

    public init(
        totalNodes: Int,
        totalEdges: Int,
        crossDomainEdges: Int,
        domainCounts: [TechTreeDomain: Int],
        tierCounts: [TechTreeTier: Int]
    ) {
        self.totalNodes = totalNodes
        self.totalEdges = totalEdges
        self.crossDomainEdges = crossDomainEdges
        self.domainCounts = domainCounts
        self.tierCounts = tierCounts
    }
}

/// 人类全行业全知识学习科技树（静态内置，零 I/O 风险）。
/// 参考 UNESCO ISCED-F 2013、OpenAlex 全学科脉络、p10node/tree-of-science、Metacademy 与 roadmap.sh 架构特化构建：
/// - 覆盖 9 大行业与学科领域 × 4 层纵深（通识启蒙 -> 学科基石 -> 专业精深 -> 交叉前沿）；
/// - 共 135 个真实知识节点与 230+ 条依赖边（含大量跨领域桥梁边）；
/// - 100% 通过 `TechTreeGraph.validateDAG(mode: .builtInStrict)`：全图单一弱连通分量、零孤立死节点、非终点均有下一步推进路线。
public enum BuiltInAllIndustryTechTree: Sendable {
    public static let graphID = "yuewen.builtin.all_industry.v1"

    public static let graph: TechTreeGraph = buildGraph()

    public static func buildGraph() -> TechTreeGraph {
        let allNodes: [TechTreeNode] =
            foundationsNodes()
            + computingAINodes()
            + naturalSciencesNodes()
            + lifeMedicineNodes()
            + engineeringTechNodes()
            + economicsBusinessNodes()
            + societyLawNodes()
            + humanitiesArtsNodes()
            + agricultureServicesNodes()

        return TechTreeGraph(
            id: graphID,
            title: "人类全行业全知识学习科技树",
            subtitle: "9 大领域 · 135 核心节点 · 纵贯通识启蒙至交叉前沿",
            sourceFormat: "built-in",
            revision: 1,
            nodes: allNodes,
            createdAt: Date(timeIntervalSince1970: 1_735_689_600)
        )
    }

    public static func summaryStatistics() -> BuiltInTechTreeStatistics {
        let current = graph
        let nodeByID = Dictionary(uniqueKeysWithValues: current.nodes.map { ($0.id, $0) })
        var domainCounts: [TechTreeDomain: Int] = [:]
        var tierCounts: [TechTreeTier: Int] = [:]
        var totalEdges = 0
        var crossDomainEdges = 0

        for node in current.nodes {
            domainCounts[node.domain, default: 0] += 1
            tierCounts[node.tier, default: 0] += 1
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
            totalEdges: totalEdges,
            crossDomainEdges: crossDomainEdges,
            domainCounts: domainCounts,
            tierCounts: tierCounts
        )
    }

    // MARK: - 1. 数理逻辑与通识基础 (foundations, 15 nodes)

    private static func foundationsNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "fnd.critical_logic",
                title: "逻辑思辨与批判性推理",
                subtitle: "Critical Thinking & Formal Logic",
                domain: .foundations,
                tier: .literacy,
                summary: "建立命题逻辑、演绎归纳推理、谬误识别与科学论证的基本心智框架。",
                keyConcepts: ["命题逻辑", "三段论", "反证法", "逻辑谬误"],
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
                tier: .literacy,
                summary: "掌握函数映射、指数对数、空间几何与基本量化建模工具。",
                keyConcepts: ["函数映射", "代数方程", "几何直观", "量纲分析"],
                estimatedHours: 18,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "fnd.calculus",
                title: "微积分与数学分析",
                subtitle: "Calculus & Mathematical Analysis",
                domain: .foundations,
                tier: .core,
                summary: "理解极限、连续变化率、多元偏导与定积分，刻画自然与工程中的连续演化。",
                keyConcepts: ["极限与连续", "导数与梯度", "多元微积分", "级数展开"],
                estimatedHours: 40,
                prerequisiteIDs: ["fnd.number_algebra"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "fnd.linear_algebra",
                title: "线性代数与矩阵论",
                subtitle: "Linear Algebra & Matrix Theory",
                domain: .foundations,
                tier: .core,
                summary: "用向量空间、线性变换与特征分解表达高维数据、物理态与神经网络表示。",
                keyConcepts: ["向量空间", "矩阵分解", "特征值与SVD", "正交投影"],
                estimatedHours: 36,
                prerequisiteIDs: ["fnd.number_algebra", "fnd.critical_logic"],
                isMilestone: true,
                customOrder: 40
            ),
            TechTreeNode(
                id: "fnd.prob_stats",
                title: "概率论与数理统计",
                subtitle: "Probability & Mathematical Statistics",
                domain: .foundations,
                tier: .core,
                summary: "量化不确定性与随机规律，为机器学习、金融定价、实验设计与社会调研提供核心底座。",
                keyConcepts: ["条件概率", "贝叶斯定理", "中心极限定理", "假设检验"],
                estimatedHours: 34,
                prerequisiteIDs: ["fnd.number_algebra", "fnd.critical_logic"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "fnd.discrete_math",
                title: "离散数学与图论基础",
                subtitle: "Discrete Mathematics & Graph Theory",
                domain: .foundations,
                tier: .core,
                summary: "研究集合关系、组合计数、数论与图网络结构，支撑计算机算法与社会网络建模。",
                keyConcepts: ["集合论", "图与树", "组合计数", "数论同余"],
                estimatedHours: 30,
                prerequisiteIDs: ["fnd.critical_logic", "fnd.number_algebra"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "fnd.diff_equations",
                title: "常微分与偏微分方程",
                subtitle: "Ordinary & Partial Differential Equations",
                domain: .foundations,
                tier: .specialization,
                summary: "建模热传导、波动、流体与动力系统的时空演化规律。",
                keyConcepts: ["常微分动力系统", "拉普拉斯方程", "傅里叶级数", "稳定性分析"],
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
                summary: "研究大规模数值求解、梯度下降、拉格朗日对偶与工程最优设计方法。",
                keyConcepts: ["凸集与凸函数", "梯度算法", "KKT条件", "数值稳定性"],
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
                summary: "掌握马尔可夫链、布朗运动、极大似然与高维统计推断理论。",
                keyConcepts: ["马尔可夫链", "鞅与布朗运动", "MCMC采样", "非参数估计"],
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
                summary: "以香农熵、互信息与信道容量为尺，连接通信传输、压缩算法与统计学习。",
                keyConcepts: ["香农熵", "KL散度", "信道编码", "率失真理论"],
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
                summary: "分析多方理性互动、纳什均衡、拍卖激励与不确定环境下的最优决策。",
                keyConcepts: ["纳什均衡", "子博弈精炼", "机制设计", "期望效用"],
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
                summary: "探索混沌分岔、涌现现象、无标度网络与自组织临界性等跨学科统一规律。",
                keyConcepts: ["混沌与吸引子", "涌现行为", "网络级联", "多主体仿真"],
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
                summary: "超越相关性统计，利用结构因果图与潜在结果框架识别干预效应与政策因果链。",
                keyConcepts: ["有向无环因果图", "do算子", "工具变量", "双重稳健估计"],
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
                summary: "利用持续同调与流形几何提取高维复杂数据集中的稳健拓扑结构。",
                keyConcepts: ["持续同调", "单纯复形", "黎曼流形", "谱图几何"],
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
                summary: "融合变分推断、随机最优控制与信息理论，构建自适应不确定性决策体系。",
                keyConcepts: ["变分推断", "卡尔曼平滑", "HJB方程", "主动学习"],
                estimatedHours: 45,
                prerequisiteIDs: ["fnd.convex_opt", "fnd.information_theory", "fnd.stochastic_proc"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 2. 信息计算与人工智能 (computingAI, 15 nodes)

    private static func computingAINodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "cmp.computational_thinking",
                title: "计算思维与数字素养",
                subtitle: "Computational Thinking & Digital Literacy",
                domain: .computingAI,
                tier: .literacy,
                summary: "理解抽象分解、模式识别、二进制编码与现代信息社会的基础运作方式。",
                keyConcepts: ["问题分解", "抽象层次", "二进制编码", "自动化思维"],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "cmp.programming_basics",
                title: "程序设计基础与范式",
                subtitle: "Programming Fundamentals & Paradigms",
                domain: .computingAI,
                tier: .literacy,
                summary: "掌握变量控制流、函数递归、面向对象与函数式思维，能够编写模块化程序。",
                keyConcepts: ["类型系统", "递归与迭代", "模块化封装", "调试测试"],
                estimatedHours: 24,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "cmp.data_algo",
                title: "数据结构与经典算法",
                subtitle: "Data Structures & Algorithms",
                domain: .computingAI,
                tier: .core,
                summary: "掌握树图哈希、动态规划与复杂度分析，训练高效计算与问题建模能力。",
                keyConcepts: ["时空复杂度", "图遍历与最短路", "动态规划", "平衡树与索引"],
                estimatedHours: 45,
                prerequisiteIDs: ["cmp.programming_basics", "fnd.critical_logic", "fnd.number_algebra"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "cmp.arch_os",
                title: "计算机体系结构与操作系统",
                subtitle: "Computer Architecture & Operating Systems",
                domain: .computingAI,
                tier: .core,
                summary: "贯通指令流水线、内存层次、进程线程调度、并发锁与虚拟化底层机制。",
                keyConcepts: ["指令集与缓存", "虚拟内存", "并发调度", "文件系统"],
                estimatedHours: 48,
                prerequisiteIDs: ["cmp.computational_thinking", "cmp.programming_basics"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "cmp.databases",
                title: "数据库系统与事务处理",
                subtitle: "Database Systems & Transactions",
                domain: .computingAI,
                tier: .core,
                summary: "理解关系代数、B+树索引、查询优化、ACID 事务隔离与列式存储引擎。",
                keyConcepts: ["关系模型", "B+树索引", "MVCC隔离", "SQL查询优化"],
                estimatedHours: 36,
                prerequisiteIDs: ["cmp.programming_basics", "cmp.computational_thinking"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "cmp.networks",
                title: "计算机网络与通信协议",
                subtitle: "Computer Networks & Protocols",
                domain: .computingAI,
                tier: .core,
                summary: "剖析 TCP/IP 协议栈、拥塞控制、DNS/HTTP3 与现代加密网络传输。",
                keyConcepts: ["分层协议栈", "TCP拥塞控制", "路由转发", "TLS握手"],
                estimatedHours: 34,
                prerequisiteIDs: ["cmp.computational_thinking", "cmp.programming_basics"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "cmp.software_eng",
                title: "软件工程与系统架构",
                subtitle: "Software Engineering & Architecture",
                domain: .computingAI,
                tier: .specialization,
                summary: "掌握领域驱动设计、解耦边界、自动化测试矩阵与持续集成演进实践。",
                keyConcepts: ["领域建模", "异步并发架构", "契约测试", "可观测性"],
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
                summary: "解决多节点共识（Raft/Paxos）、分片容错、弹性伸缩与海量高并发存储。",
                keyConcepts: ["CAP与PACELC", "Raft共识算法", "分布式事务", "容器编排"],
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
                summary: "掌握对称非对称加密、零知识证明、内存安全防护与威胁建模攻防体系。",
                keyConcepts: ["公私钥密码", "零知识证明", "权限边界审计", "侧信道防御"],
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
                summary: "系统掌握监督/无监督学习、核方法、集成树模型、泛化界与特征工程。",
                keyConcepts: ["偏差方差权衡", "支持向量机", "梯度提升树", "交叉验证"],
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
                summary: "结合光栅化/光线追踪着色管线、Metal/GPU 计算与低延迟触控交互物理建模。",
                keyConcepts: ["PBR着色器", "几何变换", "GPU并行管线", "交互认知负荷"],
                estimatedHours: 42,
                prerequisiteIDs: ["cmp.data_algo", "fnd.linear_algebra"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "cmp.deep_learning_llm",
                title: "深度学习与大语言模型",
                subtitle: "Deep Learning & Foundation Models",
                domain: .computingAI,
                tier: .frontier,
                summary: "深入 Transformer 自注意力机制、分布式预训练、指令微调与长程推理扩展律。",
                keyConcepts: ["Transformer架构", "Scaling Law", "RLHF对齐", "端侧推理量化"],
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
                summary: "融合视觉语言表征、世界模型与物理环境闭环规划，赋予智能体真实世界行动力。",
                keyConcepts: ["视觉语言对齐", "世界模型", "强化学习规划", "Sim2Real迁移"],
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
                summary: "探索量子比特门电路、Shor/Grover 加速、量子纠错码与混合变分求解器。",
                keyConcepts: ["量子纠缠门", "Shor大数分解", "表面码纠错", "VQE算法"],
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
                summary: "研究机械可解释性、幻觉抑制、鲁棒对抗防御与人类价值观对齐工程。",
                keyConcepts: ["机械可解释性", "红队攻防", "价值对齐", "幻觉校验"],
                estimatedHours: 40,
                prerequisiteIDs: ["cmp.machine_learning", "cmp.cybersecurity", "hum.ethics_phil"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 3. 物理化学与地球宇宙 (naturalSciences, 15 nodes)

    private static func naturalSciencesNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "nat.scientific_method",
                title: "科学方法与自然观察",
                subtitle: "Scientific Method & Natural Inquiry",
                domain: .naturalSciences,
                tier: .literacy,
                summary: "理解假设-实验-证伪的科学范式、误差控制与自然现象的数量级估算。",
                keyConcepts: ["可证伪性", "对照实验", "误差传播", "数量级估算"],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "nat.matter_cosmos",
                title: "物质结构与宇宙尺度",
                subtitle: "Matter, Energy & Cosmic Scale",
                domain: .naturalSciences,
                tier: .literacy,
                summary: "建立从基本粒子、原子分子到恒星演化与能量守恒的宏观物理图景。",
                keyConcepts: ["守恒定律", "元素周期律", "电磁波谱", "时空尺度"],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "nat.classical_mech",
                title: "经典力学与分析力学",
                subtitle: "Classical & Analytical Mechanics",
                domain: .naturalSciences,
                tier: .core,
                summary: "从牛顿运动定律进阶到拉格朗日与哈密顿变分原理，统一描述机械与天体运动。",
                keyConcepts: ["动量角动量守恒", "拉格朗日量", "哈密顿正则方程", "刚体振动"],
                estimatedHours: 38,
                prerequisiteIDs: ["nat.matter_cosmos", "fnd.number_algebra"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "nat.electromagnetism",
                title: "电磁学与光学基础",
                subtitle: "Electromagnetism & Optics",
                domain: .naturalSciences,
                tier: .core,
                summary: "掌握麦克斯韦方程组、电磁波传播、干涉衍射与现代激光光子学基础。",
                keyConcepts: ["麦克斯韦方程组", "电磁感应", "波动光学", "偏振与衍射"],
                estimatedHours: 40,
                prerequisiteIDs: ["nat.matter_cosmos", "fnd.number_algebra"],
                isMilestone: true,
                customOrder: 40
            ),
            TechTreeNode(
                id: "nat.inorganic_chem",
                title: "无机化学与物理化学",
                subtitle: "Inorganic & Physical Chemistry",
                domain: .naturalSciences,
                tier: .core,
                summary: "剖析化学键本质、化学热力学平衡、电化学驱动与反应动力学速率方程。",
                keyConcepts: ["分子轨道理论", "吉布斯自由能", "化学平衡", "反应动力学"],
                estimatedHours: 36,
                prerequisiteIDs: ["nat.matter_cosmos", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "nat.earth_system",
                title: "地球系统与地质演变",
                subtitle: "Earth Systems & Geology",
                domain: .naturalSciences,
                tier: .core,
                summary: "理解板块构造、岩石循环、地球化学风化与古气候演化的深时尺度记录。",
                keyConcepts: ["板块构造", "矿物与岩石", "地质年代学", "地球碳循环"],
                estimatedHours: 28,
                prerequisiteIDs: ["nat.scientific_method", "nat.matter_cosmos"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "nat.quantum_mech",
                title: "量子力学与统计物理",
                subtitle: "Quantum & Statistical Physics",
                domain: .naturalSciences,
                tier: .specialization,
                summary: "揭示波函数叠加、算符本征态、玻尔兹曼分布与微观量子世界的统计法则。",
                keyConcepts: ["薛定谔方程", "算符与测不准", "费米与玻色分布", "配分函数"],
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
                summary: "研究碳骨架官能团反应机理、立体选择性与复杂天然产物逆合成路线设计。",
                keyConcepts: ["亲核亲电机理", "立体化学", "周环反应", "逆合成分析"],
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
                summary: "运用核磁共振、质谱、色谱与X射线衍射精准测定分子构型与痕量组分。",
                keyConcepts: ["核磁共振NMR", "高分辨质谱", "晶体X射线衍射", "痕量分离"],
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
                summary: "研究时空弯曲、黑洞引力波、恒星核合成与星系形成动力学。",
                keyConcepts: ["爱因斯坦场方程", "恒星演化轨迹", "引力波辐射", "黑洞热力学"],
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
                summary: "用地球流体动力方程与辐射传输模型模拟厄尔尼诺、季风环流与长期气候变化。",
                keyConcepts: ["大气环流", "海洋温盐环流", "辐射强迫", "地球系统模式"],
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
                summary: "探索能带拓扑绝缘体、非常规超导、二维莫尔超晶格与强关联电子态。",
                keyConcepts: ["能带与费米面", "超导配对", "拓扑物态", "量子霍尔效应"],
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
                summary: "结合密度泛函理论(DFT)与 AI 势能面，在原子尺度从头预测新催化与药物分子性质。",
                keyConcepts: ["密度泛函DFT", "分子力场", "增强采样", "AI力场生成"],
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
                summary: "结合微波背景辐射、暗能量巡天与光谱凌日法探索宜居系外行星大气特征。",
                keyConcepts: ["宇宙微波背景", "暗物质分布", "凌日光谱", "原初核合成"],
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
                summary: "研发地震层析成像、深部地热开采与玄武岩矿化封存二氧化碳的地球物理技术。",
                keyConcepts: ["地震波成像", "地质碳封存", "增强地热系统", "临界带监测"],
                estimatedHours: 40,
                prerequisiteIDs: ["nat.climate_atmos", "nat.analytical_chem", "fnd.diff_equations"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 4. 生命科学与现代医学 (lifeMedicine, 15 nodes)

    private static func lifeMedicineNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "lif.evolution_life",
                title: "生命演化与生物多样性",
                subtitle: "Evolution & Biodiversity",
                domain: .lifeMedicine,
                tier: .literacy,
                summary: "理解自然选择、物种谱系树、生态位适应与地球生命共同演化的宏大历史。",
                keyConcepts: ["自然选择", "系统发育树", "物种形成", "遗传漂变"],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "lif.human_health",
                title: "人体构造与健康素养",
                subtitle: "Human Body & Health Literacy",
                domain: .lifeMedicine,
                tier: .literacy,
                summary: "认识人体主要器官系统、代谢节律、循证医学常识与疾病一级预防。",
                keyConcepts: ["稳态调节", "循证健康", "营养代谢", "慢病预防"],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "lif.cell_biology",
                title: "细胞生物学与遗传学",
                subtitle: "Cell Biology & Genetics",
                domain: .lifeMedicine,
                tier: .core,
                summary: "深入细胞器分工、有丝减数分裂、孟德尔遗传规律与细胞周期信号转导。",
                keyConcepts: ["细胞膜转运", "细胞周期", "染色体遗传", "信号通路"],
                estimatedHours: 36,
                prerequisiteIDs: ["lif.evolution_life", "nat.scientific_method"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "lif.biochemistry",
                title: "生物化学与分子代谢",
                subtitle: "Biochemistry & Molecular Metabolism",
                domain: .lifeMedicine,
                tier: .core,
                summary: "解析蛋白质三维折叠、酶催化动力学、糖酵解与三羧酸能量代谢网络。",
                keyConcepts: ["蛋白折叠", "米氏动力学", "ATP合成", "代谢通路调控"],
                estimatedHours: 40,
                prerequisiteIDs: ["lif.evolution_life", "nat.matter_cosmos", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "lif.anatomy_physio",
                title: "人体解剖学与生理学",
                subtitle: "Human Anatomy & Physiology",
                domain: .lifeMedicine,
                tier: .core,
                summary: "系统掌握心血管、呼吸、神经内分泌与肾脏排泄的精密器官协作机制。",
                keyConcepts: ["动作电位", "血流动力学", "内分泌反馈", "酸碱平衡"],
                estimatedHours: 42,
                prerequisiteIDs: ["lif.human_health", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "lif.microbiology",
                title: "微生物学与免疫学基础",
                subtitle: "Microbiology & Immunology",
                domain: .lifeMedicine,
                tier: .core,
                summary: "认识细菌病毒复制机制以及先天免疫、适应性 T/B 细胞与抗体应答网络。",
                keyConcepts: ["病原体机制", "MHC抗原呈递", "抗体亲和成熟", "疫苗原理"],
                estimatedHours: 38,
                prerequisiteIDs: ["lif.evolution_life", "lif.human_health"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "lif.molecular_genetics",
                title: "分子生物学与基因组学",
                subtitle: "Molecular Biology & Genomics",
                domain: .lifeMedicine,
                tier: .specialization,
                summary: "剖析中心法则转录调控、表观遗传修饰、单细胞测序与功能基因组图谱。",
                keyConcepts: ["转录因子调控", "表观遗传学", "RNA剪接", "单细胞测序"],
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
                summary: "从突触可塑性、神经环路编码到记忆巩固、注意控制与意识研究。",
                keyConcepts: ["突触可塑性", "神经环路", "海马记忆编码", "计算神经科学"],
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
                summary: "研究疾病发生病理演变、药物构效关系、药代动力学(PK/PD)与临床试验设计。",
                keyConcepts: ["构效关系", "PK/PD模型", "随机对照试验", "耐药机制"],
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
                summary: "利用队列研究、生存分析与传染病动力学模型评估人群健康干预策略。",
                keyConcepts: ["队列与病例对照", "Cox生存分析", "SEIR传播模型", "Meta分析"],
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
                summary: "使用动态规划比对、隐马尔可夫模型与蛋白质结构预测算法解码生命大数据。",
                keyConcepts: ["序列比对", "蛋白结构预测", "多组学整合", "系统生物学"],
                estimatedHours: 42,
                prerequisiteIDs: ["lif.biochemistry", "cmp.data_algo", "fnd.prob_stats"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "lif.gene_editing",
                title: "基因编辑与合成生物学",
                subtitle: "Gene Editing & Synthetic Biology",
                domain: .lifeMedicine,
                tier: .frontier,
                summary: "结合 CRISPR 碱基/先导编辑与人工基因线路设计，重编程细胞功能与生物制造。",
                keyConcepts: ["CRISPR-Cas系统", "碱基与先导编辑", "人工基因线路", "生物安全锁"],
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
                summary: "融合 CAR-T 细胞疗法、mRNA 肿瘤疫苗与多组学伴随诊断实现个体化靶向治疗。",
                keyConcepts: ["CAR-T疗法", "免疫检查点", "液体活检", "AI药物发现"],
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
                summary: "连接柔性微电极阵列、神经信号解码算法与运动/语言假体重建技术。",
                keyConcepts: ["神经尖峰解码", "柔性电极", "闭环神经调控", "神经假体"],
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
                summary: "探索 iPSC 诱导多能干细胞、类器官构建、细胞重编程与长寿干预机制。",
                keyConcepts: ["iPSC重编程", "类器官模型", "端粒与衰老时钟", "衰老细胞清除"],
                estimatedHours: 44,
                prerequisiteIDs: ["lif.molecular_genetics", "lif.pharmacology", "lif.epidemiology"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 5. 工程制造与能源材料 (engineeringTech, 15 nodes)

    private static func engineeringTechNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "eng.design_thinking",
                title: "工程思维与系统设计入门",
                subtitle: "Engineering Design Thinking",
                domain: .engineeringTech,
                tier: .literacy,
                summary: "掌握约束权衡、失效模式分析(FMEA)、系统边界定义与原型快速迭代方法。",
                keyConcepts: ["约束与权衡", "安全系数", "原型迭代", "可靠性工程"],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "eng.workshop_cad",
                title: "工程制图、公差与测量常识",
                subtitle: "Technical Drawing, CAD & Metrology",
                domain: .engineeringTech,
                tier: .literacy,
                summary: "学习三维参数化建模、几何尺寸与公差(GD&T)及精密制造基础工艺。",
                keyConcepts: ["三视图投影", "GD&T公差", "参数化CAD", "精密量具"],
                estimatedHours: 16,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "eng.stat_dynamics",
                title: "工程力学与结构静动力学",
                subtitle: "Engineering Mechanics & Structures",
                domain: .engineeringTech,
                tier: .core,
                summary: "分析桁架梁板应力应变、疲劳断裂、结构模态与有限元数值仿真基础。",
                keyConcepts: ["应力应变张量", "屈曲与疲劳", "有限元FEA", "模态振动"],
                estimatedHours: 40,
                prerequisiteIDs: ["eng.design_thinking", "nat.matter_cosmos", "fnd.number_algebra"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "eng.thermo_fluid",
                title: "工程热力学与流体力学",
                subtitle: "Thermodynamics & Fluid Mechanics",
                domain: .engineeringTech,
                tier: .core,
                summary: "掌握热机循环、熵产分析、纳维-斯托克斯方程、湍流边界层与传热换热设计。",
                keyConcepts: ["卡诺循环", "伯努利与NS方程", "雷诺数与湍流", "对流传热"],
                estimatedHours: 44,
                prerequisiteIDs: ["eng.workshop_cad", "nat.matter_cosmos", "fnd.number_algebra"],
                isMilestone: true,
                customOrder: 40
            ),
            TechTreeNode(
                id: "eng.circuits_elec",
                title: "电路分析与电子系统基础",
                subtitle: "Circuits & Electronics Engineering",
                domain: .engineeringTech,
                tier: .core,
                summary: "理解基尔霍夫网络、运放滤波、MOSFET 开关器件、数字逻辑与嵌入式传感链路。",
                keyConcepts: ["拉普拉斯电路分析", "放大器与滤波", "CMOS数字逻辑", "PCB信号完整性"],
                estimatedHours: 42,
                prerequisiteIDs: ["eng.design_thinking", "nat.matter_cosmos", "cmp.computational_thinking"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "eng.materials_basis",
                title: "材料科学基础与晶体结构",
                subtitle: "Fundamentals of Materials Science",
                domain: .engineeringTech,
                tier: .core,
                summary: "关联晶体缺陷、相图热处理、金属陶瓷高分子微观组织与宏观力学/光电性能。",
                keyConcepts: ["晶体点阵与位错", "二元相图", "热处理强化", "高分子力学"],
                estimatedHours: 36,
                prerequisiteIDs: ["eng.workshop_cad", "nat.matter_cosmos", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "eng.signal_control",
                title: "信号系统与自动控制理论",
                subtitle: "Signals, Systems & Control Theory",
                domain: .engineeringTech,
                tier: .specialization,
                summary: "掌握频域响应、PID 与状态空间反馈、卡尔曼滤波与模型预测控制(MPC)。",
                keyConcepts: ["傅里叶与Z变换", "状态空间控制", "LQR/MPC", "鲁棒稳定性"],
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
                summary: "覆盖 RTL 硬件描述、静态时序收敛、光刻蚀刻前道工艺与先进 Chiplet 封装。",
                keyConcepts: ["Verilog/RTL", "时序与功耗收敛", "极紫外光刻", "Chiplet互连"],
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
                summary: "融合伺服驱动、柔顺机构、传感器融合与数控机床高精运动控制。",
                keyConcepts: ["伺服电机驱动", "机器人运动学", "闭环传感反馈", "精密减振"],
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
                summary: "研究高比例新能源并网逆变、固态锂钠电池电化学机制与微电网能量调度。",
                keyConcepts: ["电力电子逆变", "锂离子嵌入机制", "BMS状态估计", "风光储协同"],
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
                summary: "结合抗震韧性结构、BIM 数字孪生、绿色低碳建材与交通流协同调度。",
                keyConcepts: ["抗震韧性设计", "岩土边坡稳态", "BIM数字孪生", "交通流仿真"],
                estimatedHours: 36,
                prerequisiteIDs: ["eng.stat_dynamics", "eng.materials_basis", "nat.earth_system"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "eng.robotics_auto",
                title: "自主机器人与无人驾驶系统",
                subtitle: "Autonomous Robotics & Self-Driving",
                domain: .engineeringTech,
                tier: .frontier,
                summary: "打通 SLAM 建图定位、端到端轨迹规划与双足/灵巧手全身动力学控制。",
                keyConcepts: ["激光视觉SLAM", "轨迹优化", "端到端智驾", "灵巧操作"],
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
                summary: "深入可重复使用火箭液氧甲烷推进、高超声速气动热防护与深空轨道转移。",
                keyConcepts: ["可回收制导", "冲压与液体推进", "气动热防护", "深空引力助推"],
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
                summary: "聚焦托卡马克高温超导磁约束、等离子体稳态控制与跨洲智能零碳电网。",
                keyConcepts: ["磁约束托卡马克", "高温超导磁体", "氘氚氚增殖", "虚拟电厂"],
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
                summary: "结合原子层沉积(ALD)、超材料设计、金属增材制造与AI逆向材料合成。",
                keyConcepts: ["机械超材料", "原子层沉积", "金属3D打印", "高通量表征"],
                estimatedHours: 46,
                prerequisiteIDs: ["eng.vlsi_chip", "nat.quantum_mech", "nat.analytical_chem"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 6. 经济金融与商业管理 (economicsBusiness, 15 nodes)

    private static func economicsBusinessNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "eco.econ_intuition",
                title: "经济学直觉与稀缺性思维",
                subtitle: "Economic Intuition & Scarcity",
                domain: .economicsBusiness,
                tier: .literacy,
                summary: "理解机会成本、边际效用、比较优势与价格信号如何自发协调海量社会分工。",
                keyConcepts: ["机会成本", "边际分析", "比较优势", "激励相容"],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "eco.financial_literacy",
                title: "个人财务与商业运行常识",
                subtitle: "Financial Literacy & Business Basics",
                domain: .economicsBusiness,
                tier: .literacy,
                summary: "掌握复利贴现、风险分散、企业利润表基本结构与商业价值创造逻辑。",
                keyConcepts: ["复利与现值", "现金流意识", "风险收益比", "商业模式画布"],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "eco.microeconomics",
                title: "微观经济学与市场均衡",
                subtitle: "Microeconomics & Market Equilibrium",
                domain: .economicsBusiness,
                tier: .core,
                summary: "严密推导消费者选择、生产者成本、完全与不完全竞争及一般均衡福利定理。",
                keyConcepts: ["供需弹性", "一般均衡", "外部性与公共品", "信息不对称"],
                estimatedHours: 34,
                prerequisiteIDs: ["eco.econ_intuition", "fnd.number_algebra"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "eco.macroeconomics",
                title: "宏观经济学与货币政策",
                subtitle: "Macroeconomics & Monetary Policy",
                domain: .economicsBusiness,
                tier: .core,
                summary: "剖析国民收入核算、IS-LM 框架、菲利普斯曲线、央行利率工具与长期增长源泉。",
                keyConcepts: ["GDP与全要素生产率", "货币传导机制", "通胀与就业", "财政乘数"],
                estimatedHours: 34,
                prerequisiteIDs: ["eco.econ_intuition", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "eco.accounting_corp",
                title: "财务会计与公司金融基础",
                subtitle: "Accounting & Corporate Finance",
                domain: .economicsBusiness,
                tier: .core,
                summary: "精通三张财务报表勾稽关系、DCF 现金流估值、资本结构与并购资本配置。",
                keyConcepts: ["三表勾稽", "DCF自由现金流", "WACC资本成本", "营运资金效率"],
                estimatedHours: 36,
                prerequisiteIDs: ["eco.financial_literacy", "fnd.number_algebra"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "eco.org_strategy",
                title: "管理学原理与竞争战略",
                subtitle: "Management & Competitive Strategy",
                domain: .economicsBusiness,
                tier: .core,
                summary: "运用产业结构分析、核心壁垒构建、组织激励设计与创新者窘境破局思维。",
                keyConcepts: ["护城河理论", "组织架构演化", "OKR目标对齐", "第二曲线创新"],
                estimatedHours: 28,
                prerequisiteIDs: ["eco.financial_literacy", "eco.econ_intuition"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "eco.econometrics",
                title: "计量经济学与实证分析",
                subtitle: "Econometrics & Empirical Analysis",
                domain: .economicsBusiness,
                tier: .specialization,
                summary: "利用面板回归、双重差分(DID)、断点回归与时间序列检验真实经济政策效应。",
                keyConcepts: ["OLS与内生性", "双重差分DID", "断点回归RDD", "VAR时间序列"],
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
                summary: "掌握均值方差组合、多因子定价、Black-Scholes 期权衍生品与波动率建模。",
                keyConcepts: ["CAPM与多因子", "无套利定价", "期权希腊字母", "风险在险价值VaR"],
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
                summary: "使用线性规划、库存报童模型与全球韧性供应链网络优化降低牛鞭效应。",
                keyConcepts: ["线性整数规划", "随机库存控制", "牛鞭效应抑制", "精益六西格玛"],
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
                summary: "结合 A/B 实验归因、留存漏斗、用户生命周期价值(LTV)与品牌心智定位。",
                keyConcepts: ["A/B因果实验", "LTV/CAC平衡", "群组留存分析", "心智定位"],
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
                summary: "研究前景理论、有限理性偏差与助推(Nudge)政策，重塑真实场景激励规则。",
                keyConcepts: ["前景理论", "跨期贴现偏差", "显示偏好", "逆向激励设计"],
                estimatedHours: 32,
                prerequisiteIDs: ["eco.microeconomics", "soc.psychology_basis"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "eco.algo_trading",
                title: "算法交易与系统性金融风控",
                subtitle: "Algorithmic Finance & Systemic Risk",
                domain: .economicsBusiness,
                tier: .frontier,
                summary: "结合订单簿微结构建模、另类文本情绪因子与复杂网络宏观审慎压力测试。",
                keyConcepts: ["市场微结构", "高频做市策略", "金融网络传染", "反欺诈风控"],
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
                summary: "分析交叉网络效应、算法定价合规、开源生态商业化与数字资产治理规则。",
                keyConcepts: ["双边网络效应", "冷启动飞轮", "平台治理规则", "数据要素定价"],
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
                summary: "构建碳交易市场定价、产品全生命周期(LCA)核算与供应链脱碳转型金融方案。",
                keyConcepts: ["碳定价机制", "全生命周期LCA", "绿色债券评估", "闭环再生商业"],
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
                summary: "研判主权债务周期、汇率制度协调、关键技术供应链安全与现代产业政策。",
                keyConcepts: ["主权债务周期", "不可能三角", "产业集群演化", "跨国供应链韧性"],
                estimatedHours: 40,
                prerequisiteIDs: ["eco.econometrics", "soc.public_policy", "fnd.game_theory"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 7. 社会心理与法学治理 (societyLaw, 15 nodes)

    private static func societyLawNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "soc.civic_media",
                title: "公民素养、媒介识读与社会观察",
                subtitle: "Civic & Media Literacy",
                domain: .societyLaw,
                tier: .literacy,
                summary: "培养公共事务理解力、多源信息核查能力以及识别传播偏见与回音室效应的意识。",
                keyConcepts: ["信源交叉核验", "公共议题思辨", "传播偏见", "契约精神"],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "soc.psychology_intro",
                title: "心理认知与人际沟通基础",
                subtitle: "Introduction to Psychology & Communication",
                domain: .societyLaw,
                tier: .literacy,
                summary: "认识注意感知、情绪调节、动机习惯养成与非暴力高效共情沟通方法。",
                keyConcepts: ["情绪调节", "习惯回路", "非暴力沟通", "认知偏差觉察"],
                estimatedHours: 14,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "soc.psychology_basis",
                title: "认知心理学与实验研究法",
                subtitle: "Cognitive Psychology & Experimental Methods",
                domain: .societyLaw,
                tier: .core,
                summary: "系统掌握工作记忆模型、双加工思维、心理测量信效度与严谨行为实验设计。",
                keyConcepts: ["工作记忆容量", "认知负荷理论", "实验被试设计", "心理测量学"],
                estimatedHours: 34,
                prerequisiteIDs: ["soc.psychology_intro", "fnd.critical_logic"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "soc.sociology",
                title: "社会学理论与社会分层结构",
                subtitle: "Sociological Theory & Social Structure",
                domain: .societyLaw,
                tier: .core,
                summary: "剖析社会制度、阶层流动、城市化变迁、弱关系网络与群体集体行动逻辑。",
                keyConcepts: ["社会资本", "结构功能论", "社会流动", "定量问卷调查"],
                estimatedHours: 32,
                prerequisiteIDs: ["soc.civic_media", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "soc.jurisprudence",
                title: "法理学、宪法与民商法基础",
                subtitle: "Jurisprudence, Constitutional & Civil Law",
                domain: .societyLaw,
                tier: .core,
                summary: "建立权力制衡、正当程序、物权债权契约自由与侵权归责的现代法治思维。",
                keyConcepts: ["正当法律程序", "请求权基础", "违约与侵权", "法益权衡"],
                estimatedHours: 38,
                prerequisiteIDs: ["soc.civic_media", "fnd.critical_logic"],
                isMilestone: true,
                customOrder: 50
            ),
            TechTreeNode(
                id: "soc.pedagogy",
                title: "教育学原理与学习科学",
                subtitle: "Pedagogy & Learning Sciences",
                domain: .societyLaw,
                tier: .core,
                summary: "结合建构主义、间隔重复、提取练习与元认知监控，优化个体与组织学习效率。",
                keyConcepts: ["最近发展区", "间隔提取练习", "元认知脚手架", "迁移学习"],
                estimatedHours: 28,
                prerequisiteIDs: ["soc.psychology_intro", "soc.civic_media"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "soc.public_policy",
                title: "公共政策分析与政府治理",
                subtitle: "Public Policy & Governance",
                domain: .societyLaw,
                tier: .specialization,
                summary: "剖析政策议程设定、财政预算绩效、社会保障制度设计与多中心协同治理。",
                keyConcepts: ["政策成本收益", "多中心治理", "社会保障设计", "监管沙盒"],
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
                summary: "应对开源协议版权、专利布局、跨境数据合规与自动化决策法律责任界定。",
                keyConcepts: ["著作权与开源", "隐私计算合规", "反垄断规制", "算法问责"],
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
                summary: "研究群体极化、心理安全感、领导力演化与跨文化高绩效协作团队建设。",
                keyConcepts: ["心理安全感", "群体决策偏差", "内驱力理论", "变革管理"],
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
                summary: "运用项目反应理论(IRT)、知识追踪模型与形成性评价构建个性化学习路径。",
                keyConcepts: ["项目反应理论", "知识追踪", "逆向课程设计", "素养评价"],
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
                summary: "融合大规模社会图谱、传播动力学仿真与自然语言文本挖掘洞察社会趋势。",
                keyConcepts: ["中心性与社团", "信息级联传播", "主体建模ABM", "社会实验"],
                estimatedHours: 40,
                prerequisiteIDs: ["soc.sociology", "cmp.data_algo", "fnd.prob_stats"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "soc.ai_governance",
                title: "人工智能全球治理与算法规制",
                subtitle: "AI Governance & Algorithmic Regulation",
                domain: .societyLaw,
                tier: .frontier,
                summary: "探索大模型分级监管、算力合规审计、深度伪造水印法律框架与国际AI安全条约。",
                keyConcepts: ["风险分级监管", "算法审计标准", "数字水印溯源", "人权影响评估"],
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
                summary: "结合空间句法、多源城市感知数据与应急韧性调度打造以人为本的智慧城市。",
                keyConcepts: ["城市新陈代谢", "15分钟生活圈", "时空大数据治理", "韧性社区"],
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
                summary: "联结脑科学发展规律、双编码视觉记忆与 AI 导师系统实现终身深度自主学习。",
                keyConcepts: ["脑发育可塑性", "认知负荷自适应", "多模态助学", "终身学习图谱"],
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
                summary: "将随机田野实验(RCT)与结构因果评估嵌入减贫、医疗保障与教育公平改革实践。",
                keyConcepts: ["随机田野实验", "政策外推性", "异质性处理效应", "福利最大化"],
                estimatedHours: 40,
                prerequisiteIDs: ["soc.public_policy", "soc.org_psych", "eco.econometrics"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 8. 哲学历史与人文艺术 (humanitiesArts, 15 nodes)

    private static func humanitiesArtsNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "hum.world_history",
                title: "世界文明通史与文化视野",
                subtitle: "World Civilizations & Cultural Literacy",
                domain: .humanitiesArts,
                tier: .literacy,
                summary: "俯瞰轴心时代、丝绸之路、大航海与工业革命交汇下的人类跨文明演进脉络。",
                keyConcepts: ["文明比较视野", "贸易与迁徙", "制度变迁", "技术与社会"],
                estimatedHours: 16,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "hum.reading_rhetoric",
                title: "深度阅读、逻辑写作与修辞",
                subtitle: "Critical Reading, Writing & Rhetoric",
                domain: .humanitiesArts,
                tier: .literacy,
                summary: "训练文本细读、论证结构梳理、清晰准确写作以及跨语境共情表达基本功。",
                keyConcepts: ["文本细读", "论证结构", "修辞张力", "学术表达规范"],
                estimatedHours: 16,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "hum.ethics_phil",
                title: "哲学导论、认识论与伦理学",
                subtitle: "Philosophy, Epistemology & Ethics",
                domain: .humanitiesArts,
                tier: .core,
                summary: "探讨知识如何可能、心身问题以及功利主义、义务论与美德伦理的价值追问。",
                keyConcepts: ["认识论怀疑与确证", "义务与功利伦理", "语言哲学", "正义论"],
                estimatedHours: 34,
                prerequisiteIDs: ["hum.world_history", "fnd.critical_logic"],
                isMilestone: true,
                customOrder: 30
            ),
            TechTreeNode(
                id: "hum.historiography",
                title: "历史学方法与全球近代史",
                subtitle: "Historiography & Modern Global History",
                domain: .humanitiesArts,
                tier: .core,
                summary: "掌握一手档案考证、口述史与长时段史学观，理解现代世界格局的思想与经济根源。",
                keyConcepts: ["二重证据法", "年鉴学派长时段", "全球现代性", "档案批判"],
                estimatedHours: 32,
                prerequisiteIDs: ["hum.world_history", "hum.reading_rhetoric"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "hum.linguistics",
                title: "语言学概论与语义句法结构",
                subtitle: "General Linguistics & Semantics",
                domain: .humanitiesArts,
                tier: .core,
                summary: "揭示音系形态、生成句法树、形式语义学与语用隐含在人类自然语言中的普遍规律。",
                keyConcepts: ["语音与音系", "句法树结构", "组合语义", "语用合作原则"],
                estimatedHours: 32,
                prerequisiteIDs: ["hum.reading_rhetoric", "fnd.critical_logic"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "hum.art_aesthetics",
                title: "美学原理与中外艺术史",
                subtitle: "Aesthetics & History of Art",
                domain: .humanitiesArts,
                tier: .core,
                summary: "比较东方写意留白与西方透视光影演变，建立造型、建筑、音乐与电影形式审美鉴赏。",
                keyConcepts: ["形式与意境", "透视与空间", "风格史演变", "符号学图像志"],
                estimatedHours: 30,
                prerequisiteIDs: ["hum.world_history", "hum.reading_rhetoric"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "hum.comparative_lit",
                title: "比较文学与叙事学分析",
                subtitle: "Comparative Literature & Narratology",
                domain: .humanitiesArts,
                tier: .specialization,
                summary: "跨文化剖析史诗、现代主义小说与跨媒介叙事的时间视角、隐喻与互文结构。",
                keyConcepts: ["叙事聚焦", "互文性", "诗学隐喻", "世界文学脉络"],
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
                summary: "审视科学范式革命、还原论边界以及技术具身化对人类感知与社会秩序的塑造。",
                keyConcepts: ["范式转换", "科学实在论", "技术现象学", "算法主体性"],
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
                summary: "融合网格系统、中西文字体排印、纸张比例与精装书籍工艺设计克制优雅的阅读媒介。",
                keyConcepts: ["瑞士网格系统", "中西文字体配对", "黄金与白银比例", "书籍装帧工艺"],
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
                summary: "从包豪斯少即是多到可供性(Affordance)与物理质感反馈，打造顺手且克制的器物界面。",
                keyConcepts: ["可供性与心智模型", "空间比例尺", "材质与触感", "无障碍包容设计"],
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
                summary: "结合语料搭配统计、词形还原与功能对等翻译理论，实现精准而传神的跨语际转换。",
                keyConcepts: ["语料库搭配", "词义消歧", "功能对等理论", "术语库一致性"],
                estimatedHours: 34,
                prerequisiteIDs: ["hum.linguistics", "cmp.data_algo"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "hum.digital_humanities",
                title: "数字人文、古籍重构与知识考古",
                subtitle: "Digital Humanities & Archival Reconstruction",
                domain: .humanitiesArts,
                tier: .frontier,
                summary: "运用 OCR 古籍识别、历史地理信息系统(HGIS)与知识图谱活化沉睡的人类文献遗产。",
                keyConcepts: ["古籍版面分析", "历史GIS重建", "文本计量风格", "开放档案标准"],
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
                summary: "以参数化算法、Shader 光影与空间交互语言拓展当代视觉艺术与交互叙事疆界。",
                keyConcepts: ["参数化美学", "实时着色器艺术", "空间交互叙事", "人机共创边界"],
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
                summary: "回应基因增强、脑机融合与通用智能时代的人类尊严、责任归属与数字永生伦理难题。",
                keyConcepts: ["基因编辑伦理", "认知增强边界", "数字人格权", "代际公平"],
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
                summary: "构建低资源濒危语言数字保存与跨文化语境精准对齐的人文增强型翻译基础设施。",
                keyConcepts: ["跨语种词义对齐", "低资源语言保护", "文化隐喻保真", "词典知识工程"],
                estimatedHours: 40,
                prerequisiteIDs: ["hum.corpus_ling", "cmp.machine_learning"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }

    // MARK: - 9. 农林生态与现代服务 (agricultureServices, 15 nodes)

    private static func agricultureServicesNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "agr.ecology_food",
                title: "生态循环与现代食物体系常识",
                subtitle: "Ecology & Food Systems Literacy",
                domain: .agricultureServices,
                tier: .literacy,
                summary: "理解生态系统能量流动、水土资源约束以及从农田到餐桌的全球食物供应链。",
                keyConcepts: ["营养级流动", "生物地球化学循环", "粮食安全", "可持续饮食"],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 10
            ),
            TechTreeNode(
                id: "agr.service_culture",
                title: "服务科学、体验经济与职业伦理",
                subtitle: "Service Science & Experience Economy",
                domain: .agricultureServices,
                tier: .literacy,
                summary: "认识现代第三产业的价值共创特征、服务蓝图触点设计以及高信任专业服务素养。",
                keyConcepts: ["价值共创", "服务蓝图", "峰值体验", "服务质量模型"],
                estimatedHours: 12,
                prerequisiteIDs: [],
                isMilestone: false,
                customOrder: 20
            ),
            TechTreeNode(
                id: "agr.agronomy_soil",
                title: "植物生理、土壤学与作物栽培",
                subtitle: "Agronomy & Soil Science",
                domain: .agricultureServices,
                tier: .core,
                summary: "掌握光合固碳、土壤微生物肥力、水肥一体化调控与抗逆作物育种基础原理。",
                keyConcepts: ["土壤团粒结构", "植物矿质营养", "光合效率", "分子辅助育种"],
                estimatedHours: 34,
                prerequisiteIDs: ["agr.ecology_food", "lif.evolution_life", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 30
            ),
            TechTreeNode(
                id: "agr.forestry_conserv",
                title: "森林生态学与生物多样性保护",
                subtitle: "Forestry & Biodiversity Conservation",
                domain: .agricultureServices,
                tier: .core,
                summary: "研究群落演替、生态廊道规划、外来入侵物种防治与国家公园保护地管理。",
                keyConcepts: ["群落演替", "岛屿生物地理", "生态廊道", "濒危物种保护"],
                estimatedHours: 30,
                prerequisiteIDs: ["agr.ecology_food", "lif.evolution_life"],
                isMilestone: false,
                customOrder: 40
            ),
            TechTreeNode(
                id: "agr.food_science",
                title: "食品科学、发酵与营养工程",
                subtitle: "Food Science & Nutrition Engineering",
                domain: .agricultureServices,
                tier: .core,
                summary: "理解美拉德反应、益生菌发酵工程、食品风味化学与冷杀菌保鲜技术。",
                keyConcepts: ["食品物性学", "微生物发酵", "功能营养素", "非热杀菌工艺"],
                estimatedHours: 32,
                prerequisiteIDs: ["agr.ecology_food", "nat.scientific_method"],
                isMilestone: false,
                customOrder: 50
            ),
            TechTreeNode(
                id: "agr.service_ops",
                title: "现代服务运营与文旅管理",
                subtitle: "Service Operations & Hospitality",
                domain: .agricultureServices,
                tier: .core,
                summary: "掌握收益管理、排队调度、沉浸式文旅策划与多触点服务标准体系建设。",
                keyConcepts: ["动态收益管理", "排队系统优化", "目的地策划", "服务品控"],
                estimatedHours: 28,
                prerequisiteIDs: ["agr.service_culture", "eco.financial_literacy"],
                isMilestone: false,
                customOrder: 60
            ),
            TechTreeNode(
                id: "agr.agroecology",
                title: "生态农业与可持续流域治理",
                subtitle: "Agroecology & Watershed Management",
                domain: .agricultureServices,
                tier: .specialization,
                summary: "推行保护性耕作、生物天敌防控、林农复合经营与面源污染湿地生态拦截。",
                keyConcepts: ["轮作间作", "害虫综合防治", "流域生态补偿", "再生农业"],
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
                summary: "集成多光谱卫星/无人机遥感、土壤物联网传感器与变量精准施药施肥决策。",
                keyConcepts: ["NDVI光谱指数", "农田物联网", "变量作业处方图", "病虫害识别"],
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
                summary: "整合 HACCP 危害控制、高灵敏农残快检与温湿度全程可信数字溯源链条。",
                keyConcepts: ["HACCP体系", "冷链热力学控制", "全程可追溯码", "货架期预测"],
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
                summary: "发展多营养层次综合养殖(IMTA)、循环水高密度工厂化养殖与蓝色粮仓生态养护。",
                keyConcepts: ["循环水养殖RAS", "蓝碳海藻养殖", "渔业资源评估", "海洋牧场人工礁"],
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
                summary: "融合老年医学照护、森林自然疗愈、适老化空间设计以及慢性病长期生活支持。",
                keyConcepts: ["适老化交互", "自然疗愈处方", "长期照护评估", "多学科康养"],
                estimatedHours: 32,
                prerequisiteIDs: ["agr.service_ops", "lif.anatomy_physio", "soc.psychology_basis"],
                isMilestone: false,
                customOrder: 110
            ),
            TechTreeNode(
                id: "agr.smart_agritech",
                title: "无人农场、植物工厂与农业机器人",
                subtitle: "Autonomous Farms & Vertical Agriculture",
                domain: .agricultureServices,
                tier: .frontier,
                summary: "结合人工光环境精准配方、全自动采摘机械臂与农机无人集群协同作业。",
                keyConcepts: ["环控植物工厂", "光配方调控", "采摘视觉伺服", "无人农机协同"],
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
                summary: "突破精密发酵重组乳蛋白、细胞培养肉支架与低碳高效微生物蛋白制造。",
                keyConcepts: ["精密发酵", "细胞培养肉", "植物蛋白挤压", "生物反应器放大"],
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
                summary: "建立森林/农田/红树林蓝碳精确遥感核证(MRV)方法学与退化生态系重野化修复。",
                keyConcepts: ["数字MRV核证", "红树林蓝碳", "土壤固碳增汇", "生态重野化"],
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
                summary: "融合空间数字孪生导览、个性化行程智能编排与线上线下无缝协同的高品质服务交付。",
                keyConcepts: ["全域服务架构", "AR文化导览", "智能行程编排", "高信任服务闭环"],
                estimatedHours: 36,
                prerequisiteIDs: ["agr.health_tourism", "eco.marketing_growth", "hum.interaction_design", "cmp.distributed_sys"],
                isMilestone: false,
                customOrder: 150
            )
        ]
    }
}
