import Foundation

/// 全行业全知识科技树 9 大核心领域（对标 UNESCO ISCED-F 2013 与 OpenAlex 全学科脉络，完全独立于文档系统）。
public enum TechTreeDomain: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case foundations = "foundations"
    case computingAI = "computing_ai"
    case naturalSciences = "natural_sciences"
    case lifeMedicine = "life_medicine"
    case engineeringTech = "engineering_tech"
    case economicsBusiness = "economics_business"
    case societyLaw = "society_law"
    case humanitiesArts = "humanities_arts"
    case agricultureServices = "agriculture_services"

    public var id: String { rawValue }

    public var sortIndex: Int {
        switch self {
        case .foundations: return 0
        case .computingAI: return 1
        case .naturalSciences: return 2
        case .lifeMedicine: return 3
        case .engineeringTech: return 4
        case .economicsBusiness: return 5
        case .societyLaw: return 6
        case .humanitiesArts: return 7
        case .agricultureServices: return 8
        }
    }

    /// 跨学科边耦合度最小交叉闭环顺位（数理 <-> 计科 <-> 工程 <-> 物化 <-> 生医 <-> 农林 <-> 文史 <-> 社科 <-> 经管 <-> 数理）。
    public static let spectralRingOrder: [TechTreeDomain] = [
        .foundations,
        .computingAI,
        .engineeringTech,
        .naturalSciences,
        .lifeMedicine,
        .agricultureServices,
        .humanitiesArts,
        .societyLaw,
        .economicsBusiness
    ]

    public var spectralRingIndex: Int {
        Self.spectralRingOrder.firstIndex(of: self) ?? sortIndex
    }

    public var title: String {
        switch self {
        case .foundations: return "数理逻辑与通识基础"
        case .computingAI: return "信息计算与人工智能"
        case .naturalSciences: return "物理化学与地球宇宙"
        case .lifeMedicine: return "生命科学与现代医学"
        case .engineeringTech: return "工程制造与能源材料"
        case .economicsBusiness: return "经济金融与商业管理"
        case .societyLaw: return "社会心理与法学治理"
        case .humanitiesArts: return "哲学历史与人文艺术"
        case .agricultureServices: return "农林生态与现代服务"
        }
    }

    public var shortTitle: String {
        switch self {
        case .foundations: return "数理通识"
        case .computingAI: return "计算与 AI"
        case .naturalSciences: return "物质科学"
        case .lifeMedicine: return "生命医学"
        case .engineeringTech: return "工程制造"
        case .economicsBusiness: return "经管金融"
        case .societyLaw: return "社科法学"
        case .humanitiesArts: return "人文艺术"
        case .agricultureServices: return "农林服务"
        }
    }

    public var englishSubtitle: String {
        switch self {
        case .foundations: return "Mathematics, Logic & General Literacy"
        case .computingAI: return "Computing, Systems & Artificial Intelligence"
        case .naturalSciences: return "Physics, Chemistry, Earth & Cosmos"
        case .lifeMedicine: return "Biology, Genetics & Clinical Medicine"
        case .engineeringTech: return "Engineering, Energy & Advanced Materials"
        case .economicsBusiness: return "Economics, Finance & Management"
        case .societyLaw: return "Society, Psychology, Education & Law"
        case .humanitiesArts: return "Philosophy, History, Literature & Arts"
        case .agricultureServices: return "Agriculture, Ecology & Modern Services"
        }
    }

    public var symbolName: String {
        switch self {
        case .foundations: return "function"
        case .computingAI: return "cpu"
        case .naturalSciences: return "atom"
        case .lifeMedicine: return "cross.case"
        case .engineeringTech: return "gearshape.2"
        case .economicsBusiness: return "chart.line.uptrend.xyaxis"
        case .societyLaw: return "scale.3d"
        case .humanitiesArts: return "books.vertical"
        case .agricultureServices: return "leaf"
        }
    }

    /// 遵循天文星图分区星云色阶（9 大领域在深色宇宙底布与暖杏纸面上皆清晰可辨）。
    public var accentHex: String {
        switch self {
        case .foundations: return "#3ECF8E"       // 翠玉星辉
        case .computingAI: return "#2CD4D9"       // 青瓷星云
        case .naturalSciences: return "#5B9EFF"   // 天枢星蓝
        case .lifeMedicine: return "#FF786B"      // 朱砂丹辉
        case .engineeringTech: return "#F59E3F"   // 琥珀铜辉
        case .economicsBusiness: return "#E5C158" // 珀金天秤
        case .societyLaw: return "#A78BFA"        // 紫微星纬
        case .humanitiesArts: return "#E879A6"    // 茜红文脉
        case .agricultureServices: return "#84CC5C"// 竹青生息
        }
    }

    public var colorRoleDescription: String {
        switch self {
        case .foundations: return "翡翠主脉"
        case .computingAI: return "青瓷算力"
        case .naturalSciences: return "松翠格物"
        case .lifeMedicine: return "丹朱生命"
        case .engineeringTech: return "日晖造物"
        case .economicsBusiness: return "珀金经世"
        case .societyLaw: return "苍苔法度"
        case .humanitiesArts: return "朱砂文脉"
        case .agricultureServices: return "竹青生息"
        }
    }
}

/// 科技树 4 个纵深能力阶梯。
public enum TechTreeTier: Int, CaseIterable, Comparable, Codable, Identifiable, Hashable, Sendable {
    case literacy = 0
    case core = 1
    case specialization = 2
    case frontier = 3

    public var id: Int { rawValue }

    public static func < (lhs: TechTreeTier, rhs: TechTreeTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .literacy: return "通识启蒙"
        case .core: return "学科基石"
        case .specialization: return "专业精深"
        case .frontier: return "交叉前沿"
        }
    }

    public var englishLabel: String {
        switch self {
        case .literacy: return "Tier 0 · Literacy"
        case .core: return "Tier 1 · Core"
        case .specialization: return "Tier 2 · Specialization"
        case .frontier: return "Tier 3 · Frontier"
        }
    }
}

/// 真实教科书教育学段分阶（100% 立足国内外定型课标教材与权威学术专著，不设虚构学段）。
public enum TechTreeTextbookStage: Int, CaseIterable, Comparable, Codable, Identifiable, Hashable, Sendable {
    case elementary = 0
    case middleSchool = 1
    case highSchool = 2
    case undergraduate = 3
    case graduateResearch = 4

    public var id: Int { rawValue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(Int.self)
        if raw >= 4 {
            self = .graduateResearch
        } else if let matched = TechTreeTextbookStage(rawValue: max(0, raw)) {
            self = matched
        } else {
            self = .undergraduate
        }
    }

    public static func < (lhs: TechTreeTextbookStage, rhs: TechTreeTextbookStage) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .elementary: return "小学基础 · K1–K6"
        case .middleSchool: return "初中分科 · 初一至初三"
        case .highSchool: return "高中与先修 · 课标 / AP·IB"
        case .undergraduate: return "大学本科 · 中外核心教程"
        case .graduateResearch: return "硕博专著 · 定型权威体系"
        }
    }

    public var shortTitle: String {
        switch self {
        case .elementary: return "小学"
        case .middleSchool: return "初中"
        case .highSchool: return "高中"
        case .undergraduate: return "本科"
        case .graduateResearch: return "硕博专著"
        }
    }

    public var englishLabel: String {
        switch self {
        case .elementary: return "Stage I · Primary"
        case .middleSchool: return "Stage II · Middle School"
        case .highSchool: return "Stage III · High School & Pre-College"
        case .undergraduate: return "Stage IV · Undergraduate"
        case .graduateResearch: return "Stage V · Graduate & Monograph"
        }
    }

    public var defaultTier: TechTreeTier {
        switch self {
        case .elementary: return .literacy
        case .middleSchool, .highSchool: return .core
        case .undergraduate: return .specialization
        case .graduateResearch: return .frontier
        }
    }

    public static func fallbackStage(for tier: TechTreeTier) -> TechTreeTextbookStage {
        switch tier {
        case .literacy: return .elementary
        case .core: return .highSchool
        case .specialization: return .undergraduate
        case .frontier: return .graduateResearch
        }
    }
}

/// 单个具体教科书知识点/章回单元（挂在某知识类别节点下，支持逐条打勾积累 XP 与通关率）。
public struct TechTreeKnowledgeUnit: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let textbookRef: String
    public let xp: Int

    public init(
        id: String,
        title: String,
        textbookRef: String = "",
        xp: Int = 20
    ) {
        self.id = id
        self.title = title
        self.textbookRef = textbookRef
        self.xp = max(5, xp)
    }
}

/// 单个知识节点的当前解锁与掌握状态。
public enum TechTreeNodeStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case locked = "locked"
    case available = "available"
    case inProgress = "in_progress"
    case mastered = "mastered"

    public var title: String {
        switch self {
        case .locked: return "未解锁"
        case .available: return "可开启"
        case .inProgress: return "研习中"
        case .mastered: return "已掌握"
        }
    }
}

/// 国民基础教育课程定位角色（用于「认领国内学段主科」时精准隔离主科与拓展选修课，避免误点亮非主科）。
public enum TechTreeCurriculumRole: String, Codable, CaseIterable, Hashable, Sendable {
    /// 国内义务教育与中高考绝对文化核心主科（语、数、英，以及中考物化）
    case nationalExamCore = "national_exam_core"
    /// 国内统考/会考/新高考选考文化主干科目（道法/政治、历史、地理、生物、高中物理/历史选科）
    case culturalSelective = "cultural_selective"
    /// 综合素养/劳技/烹饪/财经/信息编程/机器人/现代农林服务拓展课（不可随学段一键认领点亮）
    case literacyExtension = "literacy_extension"
    /// 大学核心专业课、研博前沿与人类未知边界（不参与 K-12 学段认领）
    case higherEducation = "higher_education"

    public var displayTitle: String {
        switch self {
        case .nationalExamCore: return "统考主科"
        case .culturalSelective: return "选考文化科"
        case .literacyExtension: return "素养拓展"
        case .higherEducation: return "高阶专业"
        }
    }
}

/// 国内新高考「3+1+2」首选科目。
public enum TechTreeHighSchoolPrimaryTrack: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case physics = "物理"
    case history = "历史"

    public var id: String { rawValue }
}

/// 国内基础教育学段认领配置（严格贴合国内中小学、新高考选科，绝不误认领劳技/财经/农耕/信息机器人等拓展课程）。
public struct TechTreeChinaStageClaimProfile: Codable, Equatable, Hashable, Sendable {
    public var maxStage: TechTreeTextbookStage
    /// 严格仅三大主科（语文、数学、英语）
    public var onlyBigThreeSubjects: Bool
    /// 初中是否包含小四门文化课（历史、道法/政治、地理、生物；默认初中含语数英物化）
    public var includeMiddleMinorExamSubjects: Bool
    /// 高中 3+1+2 首选主科（物理 或 历史）
    public var highSchoolPrimaryChoice: TechTreeHighSchoolPrimaryTrack
    /// 高中 3+1+2 再选两科（从 化学 / 生物 / 政治 / 地理 中选定）
    public var highSchoolSecondaryChoices: Set<String>

    public init(
        maxStage: TechTreeTextbookStage,
        onlyBigThreeSubjects: Bool = false,
        includeMiddleMinorExamSubjects: Bool = false,
        highSchoolPrimaryChoice: TechTreeHighSchoolPrimaryTrack = .physics,
        highSchoolSecondaryChoices: Set<String> = ["化学", "生物"]
    ) {
        self.maxStage = maxStage
        self.onlyBigThreeSubjects = onlyBigThreeSubjects
        self.includeMiddleMinorExamSubjects = includeMiddleMinorExamSubjects
        self.highSchoolPrimaryChoice = highSchoolPrimaryChoice
        self.highSchoolSecondaryChoices = highSchoolSecondaryChoices
    }

    public static func recommendedDefault(for stage: TechTreeTextbookStage) -> TechTreeChinaStageClaimProfile {
        switch stage {
        case .elementary:
            return TechTreeChinaStageClaimProfile(maxStage: .elementary, onlyBigThreeSubjects: true)
        case .middleSchool:
            return TechTreeChinaStageClaimProfile(
                maxStage: .middleSchool,
                onlyBigThreeSubjects: false,
                includeMiddleMinorExamSubjects: false
            )
        case .highSchool:
            return TechTreeChinaStageClaimProfile(
                maxStage: .highSchool,
                onlyBigThreeSubjects: false,
                includeMiddleMinorExamSubjects: true,
                highSchoolPrimaryChoice: .physics,
                highSchoolSecondaryChoices: ["化学", "生物"]
            )
        default:
            return TechTreeChinaStageClaimProfile(maxStage: .highSchool, onlyBigThreeSubjects: true)
        }
    }
}

/// 星云画布观察棱镜模式（同一图谱秒切多种分析视野）。
public enum TechTreeAtlasLens: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case domainNebula = "domain_nebula"
    case questFrontier = "quest_frontier"
    case crossDomainHub = "cross_domain_hub"
    case memoryRetention = "memory_retention"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .domainNebula: return "九域星云"
        case .questFrontier: return "开荒前线"
        case .crossDomainHub: return "枢纽桥梁"
        case .memoryRetention: return "温故热力"
        }
    }

    public var symbolName: String {
        switch self {
        case .domainNebula: return "sparkles"
        case .questFrontier: return "flame.fill"
        case .crossDomainHub: return "point.3.connected.trianglepath.dotted"
        case .memoryRetention: return "waveform.path.ecg"
        }
    }
}

/// 编年史成就勋章。
public struct TechTreeAchievementBadge: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let iconName: String
    public let accentHex: String
    public let unlocked: Bool
}

/// 学习科技树节点模型：代表一个包含具体国内外权威教材章节单元的课程类别，
/// 明确刻画学段 (`stage`)、一级学科 (`firstLevelDiscipline`)、研究方向 (`researchDirection`) 与前置依赖 (`prerequisiteIDs`)。
public struct TechTreeNode: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let domain: TechTreeDomain
    public let tier: TechTreeTier
    public let stage: TechTreeTextbookStage
    public let subjectTag: String
    public let disciplineCode: String
    public let firstLevelDiscipline: String
    public let researchDirection: String
    public let primaryTextbookCN: String
    public let primaryTextbookGlobal: String
    public let curriculumRole: TechTreeCurriculumRole
    public let summary: String
    public let keyConcepts: [String]
    public let knowledgeUnits: [TechTreeKnowledgeUnit]
    public let estimatedHours: Int
    public let prerequisiteIDs: [String]
    public let isMilestone: Bool
    public let isDirectionApex: Bool
    public let apexOpenProblemHint: String
    public let milestoneEpitaph: String
    public let customOrder: Int

    public var primaryTextbook: String {
        let cn = primaryTextbookCN.trimmingCharacters(in: .whitespacesAndNewlines)
        let gl = primaryTextbookGlobal.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (cn.isEmpty, gl.isEmpty) {
        case (false, false): return "\(cn) ｜ \(gl)"
        case (false, true): return cn
        case (true, false): return gl
        case (true, true): return knowledgeUnits.first?.textbookRef ?? subtitle
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, domain, tier, stage, subjectTag
        case disciplineCode, firstLevelDiscipline, researchDirection
        case primaryTextbookCN, primaryTextbookGlobal
        case curriculumRole, summary, keyConcepts, knowledgeUnits, estimatedHours
        case prerequisiteIDs, isMilestone, isDirectionApex, apexOpenProblemHint, milestoneEpitaph, customOrder
    }

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        domain: TechTreeDomain,
        tier: TechTreeTier,
        stage: TechTreeTextbookStage? = nil,
        subjectTag: String? = nil,
        disciplineCode: String? = nil,
        firstLevelDiscipline: String? = nil,
        researchDirection: String? = nil,
        primaryTextbookCN: String? = nil,
        primaryTextbookGlobal: String? = nil,
        curriculumRole: TechTreeCurriculumRole? = nil,
        summary: String = "",
        keyConcepts: [String] = [],
        knowledgeUnits: [TechTreeKnowledgeUnit] = [],
        estimatedHours: Int = 12,
        prerequisiteIDs: [String] = [],
        isMilestone: Bool = false,
        isDirectionApex: Bool = false,
        apexOpenProblemHint: String = "",
        milestoneEpitaph: String = "",
        customOrder: Int = 0
    ) {
        let resolvedStage = stage ?? TechTreeTextbookStage.fallbackStage(for: tier)
        let inferred = Self.inferChinaSubjectAndRole(
            id: id,
            title: title,
            domain: domain,
            stage: resolvedStage
        )
        let resolvedTag = subjectTag?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? subjectTag!
            : inferred.subjectTag
        let fallbackDisc = Self.inferDisciplineFallback(domain: domain, stage: resolvedStage, subjectTag: resolvedTag)
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.domain = domain
        self.tier = tier
        self.stage = resolvedStage
        self.subjectTag = resolvedTag
        self.disciplineCode = disciplineCode?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? disciplineCode!
            : fallbackDisc.code
        self.firstLevelDiscipline = firstLevelDiscipline?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? firstLevelDiscipline!
            : fallbackDisc.discipline
        self.researchDirection = researchDirection?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? researchDirection!
            : fallbackDisc.direction
        self.primaryTextbookCN = primaryTextbookCN ?? ""
        self.primaryTextbookGlobal = primaryTextbookGlobal ?? ""
        self.curriculumRole = curriculumRole ?? inferred.role
        self.summary = summary
        self.keyConcepts = keyConcepts
        self.knowledgeUnits = knowledgeUnits
        self.estimatedHours = max(1, estimatedHours)
        self.prerequisiteIDs = prerequisiteIDs
        self.isMilestone = isMilestone
        self.isDirectionApex = isDirectionApex
        self.apexOpenProblemHint = apexOpenProblemHint
        self.milestoneEpitaph = milestoneEpitaph
        self.customOrder = customOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        domain = try c.decode(TechTreeDomain.self, forKey: .domain)
        tier = try c.decode(TechTreeTier.self, forKey: .tier)
        stage = try c.decodeIfPresent(TechTreeTextbookStage.self, forKey: .stage)
            ?? TechTreeTextbookStage.fallbackStage(for: tier)
        let decodedTag = try c.decodeIfPresent(String.self, forKey: .subjectTag)
        let decodedRole = try c.decodeIfPresent(TechTreeCurriculumRole.self, forKey: .curriculumRole)
        let inferred = Self.inferChinaSubjectAndRole(id: id, title: title, domain: domain, stage: stage)
        let resolvedTag = (decodedTag?.isEmpty == false) ? decodedTag! : inferred.subjectTag
        let fallbackDisc = Self.inferDisciplineFallback(domain: domain, stage: stage, subjectTag: resolvedTag)
        subjectTag = resolvedTag
        let decodedCode = try c.decodeIfPresent(String.self, forKey: .disciplineCode)
        let decodedDisc = try c.decodeIfPresent(String.self, forKey: .firstLevelDiscipline)
        let decodedDir = try c.decodeIfPresent(String.self, forKey: .researchDirection)
        disciplineCode = (decodedCode?.isEmpty == false) ? decodedCode! : fallbackDisc.code
        firstLevelDiscipline = (decodedDisc?.isEmpty == false) ? decodedDisc! : fallbackDisc.discipline
        researchDirection = (decodedDir?.isEmpty == false) ? decodedDir! : fallbackDisc.direction
        primaryTextbookCN = try c.decodeIfPresent(String.self, forKey: .primaryTextbookCN) ?? ""
        primaryTextbookGlobal = try c.decodeIfPresent(String.self, forKey: .primaryTextbookGlobal) ?? ""
        curriculumRole = decodedRole ?? inferred.role
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        keyConcepts = try c.decodeIfPresent([String].self, forKey: .keyConcepts) ?? []
        knowledgeUnits = try c.decodeIfPresent([TechTreeKnowledgeUnit].self, forKey: .knowledgeUnits) ?? []
        estimatedHours = max(1, try c.decodeIfPresent(Int.self, forKey: .estimatedHours) ?? 12)
        prerequisiteIDs = try c.decodeIfPresent([String].self, forKey: .prerequisiteIDs) ?? []
        isMilestone = try c.decodeIfPresent(Bool.self, forKey: .isMilestone) ?? false
        isDirectionApex = try c.decodeIfPresent(Bool.self, forKey: .isDirectionApex) ?? false
        apexOpenProblemHint = try c.decodeIfPresent(String.self, forKey: .apexOpenProblemHint) ?? ""
        milestoneEpitaph = try c.decodeIfPresent(String.self, forKey: .milestoneEpitaph) ?? ""
        customOrder = try c.decodeIfPresent(Int.self, forKey: .customOrder) ?? 0
    }

    public static func inferDisciplineFallback(
        domain: TechTreeDomain,
        stage: TechTreeTextbookStage,
        subjectTag: String
    ) -> (code: String, discipline: String, direction: String) {
        if stage <= .highSchool {
            let groupLabel: String
            switch stage {
            case .elementary: groupLabel = "义务教育小学阶段"
            case .middleSchool: groupLabel = "义务教育初中分科"
            default: groupLabel = "高中必修与选择性必修"
            }
            return ("K12-\(subjectTag)", subjectTag, groupLabel)
        }
        let codeMap: [TechTreeDomain: String] = [
            .foundations: "0701",
            .computingAI: "0812",
            .naturalSciences: "0702",
            .lifeMedicine: "0710",
            .engineeringTech: "0802",
            .economicsBusiness: "0201",
            .societyLaw: "0301",
            .humanitiesArts: "0501",
            .agricultureServices: "0901"
        ]
        return (codeMap[domain] ?? "0000", domain.shortTitle, "\(domain.shortTitle)专业核心")
    }

    /// 兼容旧版节点的国内学科名称与主科/拓展分类推导。
    public static func inferChinaSubjectAndRole(
        id: String,
        title: String,
        domain: TechTreeDomain,
        stage: TechTreeTextbookStage
    ) -> (subjectTag: String, role: TechTreeCurriculumRole) {
        if stage == .undergraduate || stage == .graduateResearch {
            return (domain.shortTitle, .higherEducation)
        }
        let combined = "\(id) \(title)".lowercased()
        // 非主科拓展显式排除（财经、信息/编程、通用技术/劳动/机器人、烹饪/农耕/服务、心理/阅读通识杂项）
        if combined.contains("财经") || combined.contains("理财") || combined.contains("money") || combined.contains("finance")
            || combined.contains("trade") || combined.contains("经济生活") || combined.contains("political_econ")
            || combined.contains("信息") || combined.contains("python") || combined.contains("digital") || combined.contains("algo")
            || combined.contains("programming") || combined.contains("通用技术") || combined.contains("handcraft")
            || combined.contains("电工") || combined.contains("机器人") || combined.contains("制图") || combined.contains("workshop")
            || combined.contains("design_thinking") || combined.contains("农耕") || combined.contains("烹饪") || combined.contains("生态")
            || combined.contains("服务") || combined.contains("hospitality") || combined.contains("ecology")
            || combined.contains("健康与生命") || combined.contains("human_health") || combined.contains("科学方法")
            || combined.contains("小学科学") || combined.contains("k6_nature") || combined.contains("心理") || combined.contains("公民素养")
            || combined.contains("critical_logic") || combined.contains("matter_cosmos") || combined.contains("evolution_life") {
            return ("拓展素养", .literacyExtension)
        }
        if combined.contains("英语") || combined.contains("english") {
            return ("英语", .nationalExamCore)
        }
        if combined.contains("语文") || combined.contains("chinese") || combined.contains("reading_rhetoric") || combined.contains("文言") {
            return ("语文", .nationalExamCore)
        }
        if combined.contains("数学") || combined.contains("arithmetic") || combined.contains("algebra") || combined.contains("geometry") || combined.contains("comb_prob") || combined.contains("functions_calc") {
            return ("数学", .nationalExamCore)
        }
        if combined.contains("物理") || combined.contains("physics") {
            return ("物理", stage == .middleSchool ? .nationalExamCore : .culturalSelective)
        }
        if combined.contains("化学") || combined.contains("chemistry") {
            return ("化学", stage == .middleSchool ? .nationalExamCore : .culturalSelective)
        }
        if combined.contains("生物") || combined.contains("cell_ecology") || combined.contains("physio_health") || combined.contains("genetics") || combined.contains("homeostasis") {
            return ("生物", .culturalSelective)
        }
        if combined.contains("历史") || combined.contains("history") || combined.contains("civilization") {
            return ("历史", .culturalSelective)
        }
        if combined.contains("地理") || combined.contains("geography") {
            return ("地理", .culturalSelective)
        }
        if combined.contains("道德与法治") || combined.contains("政治") || combined.contains("politics") || combined.contains("哲学") {
            return ("政治", .culturalSelective)
        }
        return ("拓展素养", .literacyExtension)
    }

    /// 实际参与量化统计的具体教科书知识点条目（优先使用显式 `knowledgeUnits`，导入图谱自动按核心概念生成可勾选单元）。
    public var resolvedKnowledgeUnits: [TechTreeKnowledgeUnit] {
        resolvedKnowledgeUnits(includingCustom: [:])
    }

    public func resolvedKnowledgeUnits(includingCustom customUnitsByNode: [String: [TechTreeKnowledgeUnit]]) -> [TechTreeKnowledgeUnit] {
        var base: [TechTreeKnowledgeUnit]
        if !knowledgeUnits.isEmpty {
            base = knowledgeUnits
        } else if !keyConcepts.isEmpty {
            let eachXP = max(12, (estimatedHours * 10) / max(1, keyConcepts.count))
            base = keyConcepts.enumerated().map { idx, concept in
                TechTreeKnowledgeUnit(
                    id: "\(id)::u\(idx)",
                    title: concept,
                    textbookRef: subtitle.isEmpty ? stage.shortTitle : subtitle,
                    xp: eachXP
                )
            }
        } else {
            base = [
                TechTreeKnowledgeUnit(
                    id: "\(id)::u0",
                    title: title,
                    textbookRef: stage.shortTitle,
                    xp: max(20, estimatedHours * 10)
                )
            ]
        }
        if let custom = customUnitsByNode[id], !custom.isEmpty {
            base.append(contentsOf: custom)
        }
        return base
    }

    public var totalXP: Int {
        totalXP(includingCustom: [:])
    }

    public func totalXP(includingCustom customUnitsByNode: [String: [TechTreeKnowledgeUnit]]) -> Int {
        resolvedKnowledgeUnits(includingCustom: customUnitsByNode).reduce(0) { $0 + $1.xp } + (isMilestone ? 60 : 0)
    }
}

/// DAG 校验模式：内置图谱执行全链路严格连通校验，用户导入图谱允许分支叶子与多起点并对孤立点给警告。
public enum TechTreeValidationMode: String, Codable, Hashable, Sendable {
    case builtInStrict = "built_in_strict"
    case userImported = "user_imported"
}

public struct TechTreeDanglingPrerequisite: Codable, Equatable, Hashable, Sendable {
    public let nodeID: String
    public let missingPrerequisiteID: String

    public init(nodeID: String, missingPrerequisiteID: String) {
        self.nodeID = nodeID
        self.missingPrerequisiteID = missingPrerequisiteID
    }
}

public enum TechTreeValidationError: LocalizedError, Equatable, Hashable, Sendable {
    case emptyGraph
    case duplicateNodeIDs([String])
    case danglingPrerequisites([TechTreeDanglingPrerequisite])
    case cycleDetected(cyclePath: [String])
    case isolatedNodesInStrictMode([String])
    case missingPrerequisitesInStrictMode([String])
    case missingNextStepsInStrictMode([String])

    public var errorDescription: String? {
        switch self {
        case .emptyGraph:
            return "科技树节点列表为空，至少需要包含 1 个有效知识节点。"
        case .duplicateNodeIDs(let ids):
            return "存在重复的节点标识符：\(ids.joined(separator: "、"))。"
        case .danglingPrerequisites(let refs):
            let desc = refs.prefix(5).map { "\($0.nodeID) -> 缺失前置「\($0.missingPrerequisiteID)」" }.joined(separator: "；")
            return "存在悬空前置依赖（引用的前置节点不存在）：\(desc)。"
        case .cycleDetected(let cyclePath):
            return "科技树必须是无环有向图（DAG），检测到依赖环路：\(cyclePath.joined(separator: " -> "))。"
        case .isolatedNodesInStrictMode(let ids):
            return "严格模式校验失败：发现孤立节点（无前置也无下一步路线）：\(ids.joined(separator: "、"))。"
        case .missingPrerequisitesInStrictMode(let ids):
            return "严格模式校验失败：非通识启蒙层级节点缺少前置依赖：\(ids.joined(separator: "、"))。"
        case .missingNextStepsInStrictMode(let ids):
            return "严格模式校验失败：非交叉前沿层级节点缺少下一步推进路线：\(ids.joined(separator: "、"))。"
        }
    }
}

public struct TechTreeValidationReport: Codable, Equatable, Hashable, Sendable {
    public let isValid: Bool
    public let isolatedNodeIDs: [String]
    public let warnings: [String]
    public let rootNodeIDs: [String]
    public let frontierNodeIDs: [String]
    public let edgeCount: Int

    public init(
        isValid: Bool,
        isolatedNodeIDs: [String] = [],
        warnings: [String] = [],
        rootNodeIDs: [String] = [],
        frontierNodeIDs: [String] = [],
        edgeCount: Int = 0
    ) {
        self.isValid = isValid
        self.isolatedNodeIDs = isolatedNodeIDs
        self.warnings = warnings
        self.rootNodeIDs = rootNodeIDs
        self.frontierNodeIDs = frontierNodeIDs
        self.edgeCount = edgeCount
    }
}

/// 完整学习科技树有向无环图（DAG）。
public struct TechTreeGraph: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let sourceFormat: String
    public let revision: Int
    public let nodes: [TechTreeNode]
    public let createdAt: Date

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        sourceFormat: String = "built-in",
        revision: Int = 1,
        nodes: [TechTreeNode],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.sourceFormat = sourceFormat
        self.revision = max(1, revision)
        self.nodes = nodes
        self.createdAt = createdAt
    }

    public func node(for id: String) -> TechTreeNode? {
        nodes.first { $0.id == id }
    }

    /// 校验科技树图结构（重复 ID、悬空前置、Kahn 环路检测 + 模式专属连通性检查）。
    @discardableResult
    public func validateDAG(mode: TechTreeValidationMode = .userImported) throws -> TechTreeValidationReport {
        guard !nodes.isEmpty else {
            throw TechTreeValidationError.emptyGraph
        }

        // 1. 重复 ID 检测
        var seenIDs = Set<String>()
        var duplicateIDs: [String] = []
        for node in nodes {
            if !seenIDs.insert(node.id).inserted, !duplicateIDs.contains(node.id) {
                duplicateIDs.append(node.id)
            }
        }
        if !duplicateIDs.isEmpty {
            throw TechTreeValidationError.duplicateNodeIDs(duplicateIDs)
        }

        // 2. 悬空前置依赖检测
        var dangling: [TechTreeDanglingPrerequisite] = []
        for node in nodes {
            for prereqID in node.prerequisiteIDs where !seenIDs.contains(prereqID) {
                dangling.append(TechTreeDanglingPrerequisite(nodeID: node.id, missingPrerequisiteID: prereqID))
            }
        }
        if !dangling.isEmpty {
            throw TechTreeValidationError.danglingPrerequisites(dangling)
        }

        // 3. 构建规范邻接表与入度表（去重边）
        var adjacency: [String: [String]] = [:]
        var uniquePrereqs: [String: [String]] = [:]
        var inDegree: [String: Int] = [:]
        var edgeCount = 0

        for node in nodes {
            adjacency[node.id] = []
            inDegree[node.id] = 0
        }

        for node in nodes {
            var deduped: [String] = []
            var seenPrereq = Set<String>()
            for prereq in node.prerequisiteIDs where seenPrereq.insert(prereq).inserted {
                deduped.append(prereq)
                adjacency[prereq, default: []].append(node.id)
                inDegree[node.id, default: 0] += 1
                edgeCount += 1
            }
            uniquePrereqs[node.id] = deduped
        }

        // 4. Kahn 拓扑排序与环路检测
        var queue: [String] = nodes.compactMap { (inDegree[$0.id] ?? 0) == 0 ? $0.id : nil }
        var queueCursor = 0
        var visitedCount = 0
        var remainingInDegree = inDegree

        while queueCursor < queue.count {
            let current = queue[queueCursor]
            queueCursor += 1
            visitedCount += 1

            for next in adjacency[current] ?? [] {
                let updated = (remainingInDegree[next] ?? 0) - 1
                remainingInDegree[next] = updated
                if updated == 0 {
                    queue.append(next)
                }
            }
        }

        if visitedCount < nodes.count {
            let cycleNodes = nodes.map(\.id).filter { (remainingInDegree[$0] ?? 0) > 0 }
            let cyclePath = findRepresentativeCycle(among: Set(cycleNodes), prerequisites: uniquePrereqs)
            throw TechTreeValidationError.cycleDetected(cyclePath: cyclePath)
        }

        // 5. 拓扑统计：起点、终点与真正孤立节点
        let rootNodeIDs = nodes.compactMap { (uniquePrereqs[$0.id]?.isEmpty ?? true) ? $0.id : nil }
        let frontierNodeIDs = nodes.compactMap { (adjacency[$0.id]?.isEmpty ?? true) ? $0.id : nil }
        let isolatedNodeIDs = nodes.compactMap { node -> String? in
            let hasIn = !(uniquePrereqs[node.id]?.isEmpty ?? true)
            let hasOut = !(adjacency[node.id]?.isEmpty ?? true)
            return (!hasIn && !hasOut) ? node.id : nil
        }

        var warnings: [String] = []

        switch mode {
        case .builtInStrict:
            if nodes.count > 1 && !isolatedNodeIDs.isEmpty {
                throw TechTreeValidationError.isolatedNodesInStrictMode(isolatedNodeIDs)
            }
            let nonRootMissingPrereq = nodes.compactMap { node -> String? in
                guard node.tier != .literacy else { return nil }
                return (uniquePrereqs[node.id]?.isEmpty ?? true) ? node.id : nil
            }
            if !nonRootMissingPrereq.isEmpty {
                throw TechTreeValidationError.missingPrerequisitesInStrictMode(nonRootMissingPrereq)
            }
            let nonFrontierMissingNext = nodes.compactMap { node -> String? in
                guard node.tier != .frontier else { return nil }
                return (adjacency[node.id]?.isEmpty ?? true) ? node.id : nil
            }
            if !nonFrontierMissingNext.isEmpty {
                throw TechTreeValidationError.missingNextStepsInStrictMode(nonFrontierMissingNext)
            }

        case .userImported:
            if nodes.count > 1 && !isolatedNodeIDs.isEmpty {
                let preview = isolatedNodeIDs.prefix(6).joined(separator: "、")
                warnings.append("检测到 \(isolatedNodeIDs.count) 个孤立节点（既无前置依赖也无下一步路线）：\(preview)")
            }
            if rootNodeIDs.isEmpty {
                warnings.append("图谱未检测到无前置依赖的起点节点。")
            }
        }

        return TechTreeValidationReport(
            isValid: true,
            isolatedNodeIDs: isolatedNodeIDs,
            warnings: warnings,
            rootNodeIDs: rootNodeIDs,
            frontierNodeIDs: frontierNodeIDs,
            edgeCount: edgeCount
        )
    }

    /// 获取指定节点的直接下一步节点 ID 列表（稳定排序）。
    public func nextStepIDs(for nodeID: String) -> [String] {
        nextStepNodes(for: nodeID).map(\.id)
    }

    /// 获取指定节点的直接下一步节点列表（按层级、领域、自定义顺序与标题稳定排序）。
    public func nextStepNodes(for nodeID: String) -> [TechTreeNode] {
        nodes
            .filter { $0.prerequisiteIDs.contains(nodeID) }
            .sorted { lhs, rhs in
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
    }

    /// 计算节点在给定掌握集合与学习中集合下的解锁状态。
    public func unlockState(
        for nodeID: String,
        masteredIDs: Set<String>,
        inProgressIDs: Set<String>
    ) -> TechTreeNodeStatus {
        guard let target = node(for: nodeID) else {
            return .locked
        }
        if masteredIDs.contains(nodeID) {
            return .mastered
        }
        let allPrerequisitesMastered = target.prerequisiteIDs.allSatisfy { masteredIDs.contains($0) }
        guard allPrerequisitesMastered else {
            return .locked
        }
        if inProgressIDs.contains(nodeID) {
            return .inProgress
        }
        return .available
    }

    /// 追溯指定节点的全部上游前置祖先 ID（不含自身，带防环保护）。
    public func ancestors(of nodeID: String) -> [String] {
        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        guard let start = nodeByID[nodeID] else { return [] }

        var visited = Set<String>([nodeID])
        var queue = start.prerequisiteIDs
        var result: [String] = []
        var cursor = 0

        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            guard visited.insert(current).inserted else { continue }
            result.append(current)
            if let prereqNode = nodeByID[current] {
                queue.append(contentsOf: prereqNode.prerequisiteIDs)
            }
        }
        return result
    }

    /// 追溯指定节点的全部下游后继节点 ID（不含自身，带防环保护）。
    public func descendants(of nodeID: String) -> [String] {
        var outgoing: [String: [String]] = [:]
        for node in nodes {
            for prereq in node.prerequisiteIDs {
                outgoing[prereq, default: []].append(node.id)
            }
        }
        guard nodes.contains(where: { $0.id == nodeID }) else { return [] }

        var visited = Set<String>([nodeID])
        var queue = outgoing[nodeID] ?? []
        var result: [String] = []
        var cursor = 0

        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            guard visited.insert(current).inserted else { continue }
            result.append(current)
            queue.append(contentsOf: outgoing[current] ?? [])
        }
        return result
    }

    /// 国内学段认领精准筛选器：严格按国家基础教育主科口径返回可一键点亮的节点 ID（绝不误点亮财经、信息机器人、劳动农耕等拓展课程）。
    public func eligibleChinaMainSubjectNodeIDs(for profile: TechTreeChinaStageClaimProfile) -> [String] {
        let clampedStage = min(TechTreeTextbookStage.highSchool, max(TechTreeTextbookStage.elementary, profile.maxStage))
        return nodes.compactMap { node -> String? in
            guard node.stage <= clampedStage else { return nil }
            guard node.curriculumRole != .literacyExtension && node.curriculumRole != .higherEducation else {
                return nil
            }
            let tag = node.subjectTag
            let isBigThree = (tag == "语文" || tag == "数学" || tag == "英语")
            if profile.onlyBigThreeSubjects {
                return isBigThree ? node.id : nil
            }

            switch node.stage {
            case .elementary:
                return isBigThree ? node.id : nil
            case .middleSchool:
                if isBigThree { return node.id }
                if tag == "物理" || tag == "化学" { return node.id }
                if profile.includeMiddleMinorExamSubjects && (tag == "历史" || tag == "地理" || tag == "生物" || tag == "政治") {
                    return node.id
                }
                return nil
            case .highSchool:
                if isBigThree { return node.id }
                if tag == profile.highSchoolPrimaryChoice.rawValue { return node.id }
                if profile.highSchoolSecondaryChoices.contains(tag) { return node.id }
                return nil
            default:
                return nil
            }
        }
    }

    /// 列出同一学段区间内因“非主科素养拓展”而被明确保留不自动认领的节点 ID，供确认窗向用户展示。
    public func excludedNonCoreExtensionNodeIDs(for maxStage: TechTreeTextbookStage) -> [String] {
        let clampedStage = min(TechTreeTextbookStage.highSchool, max(TechTreeTextbookStage.elementary, maxStage))
        return nodes.filter { $0.stage <= clampedStage && $0.curriculumRole == .literacyExtension }.map(\.id)
    }

    /// 目标晋升捷径规划：计算从当前已掌握节点集合出发，解锁 `targetNodeID` 仍缺少的最短拓扑前置节点列表及学时/单元缺口。
    public func missingPrerequisiteChain(
        to targetNodeID: String,
        masteredIDs: Set<String>,
        customUnitsByNode: [String: [TechTreeKnowledgeUnit]] = [:]
    ) -> (orderedMissingNodes: [TechTreeNode], totalMissingUnits: Int, totalMissingHours: Int) {
        let missingSet = Set(ancestors(of: targetNodeID)).subtracting(masteredIDs)
        guard !missingSet.isEmpty else {
            return ([], 0, 0)
        }
        let ordered = topologicalOrder().filter { missingSet.contains($0.id) }
        let units = ordered.reduce(0) { $0 + $1.resolvedKnowledgeUnits(includingCustom: customUnitsByNode).count }
        let hours = ordered.reduce(0) { $0 + $1.estimatedHours }
        return (ordered, units, hours)
    }

    /// Obsidian 局部星图子集：获取以 `centerNodeID` 为核心、`depth` 跳以内的上下游关联节点集合。
    public func subgraphNeighborhood(around centerNodeID: String, depth: Int = 2) -> Set<String> {
        guard nodes.contains(where: { $0.id == centerNodeID }) else { return [] }
        var neighbors: [String: Set<String>] = [:]
        for n in nodes {
            for p in n.prerequisiteIDs {
                neighbors[n.id, default: []].insert(p)
                neighbors[p, default: []].insert(n.id)
            }
        }
        var visited = Set<String>([centerNodeID])
        var frontier = [centerNodeID]
        let clampedDepth = max(1, min(3, depth))
        for _ in 0..<clampedDepth {
            var nextFrontier: [String] = []
            for cur in frontier {
                for nb in neighbors[cur] ?? [] where visited.insert(nb).inserted {
                    nextFrontier.append(nb)
                }
            }
            frontier = nextFrontier
            if frontier.isEmpty { break }
        }
        return visited
    }

    /// 全量穿透搜索（包含课程节点本身与下属所有微知识点标题、教材出处）。
    public func matchingKnowledgeNodes(
        query: String,
        customUnitsByNode: [String: [TechTreeKnowledgeUnit]] = [:]
    ) -> [(node: TechTreeNode, matchedUnitIDs: Set<String>, matchedUnitTitle: String?)] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var matches: [(node: TechTreeNode, matchedUnitIDs: Set<String>, matchedUnitTitle: String?)] = []
        for node in nodes {
            let units = node.resolvedKnowledgeUnits(includingCustom: customUnitsByNode)
            var matchedUIDs = Set<String>()
            var firstUnitTitle: String?
            for u in units {
                if u.title.localizedCaseInsensitiveContains(q) || u.textbookRef.localizedCaseInsensitiveContains(q) {
                    matchedUIDs.insert(u.id)
                    if firstUnitTitle == nil { firstUnitTitle = u.title }
                }
            }
            let nodeHit = node.title.localizedCaseInsensitiveContains(q)
                || node.subtitle.localizedCaseInsensitiveContains(q)
                || node.summary.localizedCaseInsensitiveContains(q)
                || node.id.localizedCaseInsensitiveContains(q)
                || node.subjectTag.localizedCaseInsensitiveContains(q)
                || node.firstLevelDiscipline.localizedCaseInsensitiveContains(q)
                || node.researchDirection.localizedCaseInsensitiveContains(q)
                || node.disciplineCode.localizedCaseInsensitiveContains(q)
                || node.primaryTextbookCN.localizedCaseInsensitiveContains(q)
                || node.primaryTextbookGlobal.localizedCaseInsensitiveContains(q)
                || node.keyConcepts.contains(where: { $0.localizedCaseInsensitiveContains(q) })
            if nodeHit || !matchedUIDs.isEmpty {
                matches.append((node, matchedUIDs, firstUnitTitle))
            }
        }
        return matches
    }

    /// 返回每个节点的度数与跨域连接数（用于「跨学科枢纽棱镜」计算节点权重）。
    public func nodeDegreeStats() -> [String: (inDeg: Int, outDeg: Int, crossDomainLinks: Int)] {
        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var stats: [String: (inDeg: Int, outDeg: Int, crossDomainLinks: Int)] = [:]
        for n in nodes {
            stats[n.id] = (0, 0, 0)
        }
        for n in nodes {
            let uniq = Set(n.prerequisiteIDs)
            for p in uniq where nodeByID[p] != nil {
                let isCross = nodeByID[p]?.domain != n.domain
                var curTo = stats[n.id] ?? (0, 0, 0)
                curTo.inDeg += 1
                if isCross { curTo.crossDomainLinks += 1 }
                stats[n.id] = curTo

                var curFrom = stats[p] ?? (0, 0, 0)
                curFrom.outDeg += 1
                if isCross { curFrom.crossDomainLinks += 1 }
                stats[p] = curFrom
            }
        }
        return stats
    }

    /// 返回 Kahn 拓扑有序的节点序列（若存在环则附加剩余节点）。
    public func topologicalOrder() -> [TechTreeNode] {
        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var adjacency: [String: [String]] = [:]
        var inDegree: [String: Int] = [:]

        for node in nodes {
            adjacency[node.id] = []
            inDegree[node.id] = 0
        }
        for node in nodes {
            var seen = Set<String>()
            for prereq in node.prerequisiteIDs where nodeByID[prereq] != nil && seen.insert(prereq).inserted {
                adjacency[prereq, default: []].append(node.id)
                inDegree[node.id, default: 0] += 1
            }
        }

        var queue = nodes
            .filter { (inDegree[$0.id] ?? 0) == 0 }
            .sorted { lhs, rhs in
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.id < rhs.id
            }
            .map(\.id)

        var ordered: [TechTreeNode] = []
        var seenOut = Set<String>()
        var cursor = 0
        while cursor < queue.count {
            let id = queue[cursor]
            cursor += 1
            if let n = nodeByID[id], seenOut.insert(id).inserted {
                ordered.append(n)
            }
            for next in adjacency[id] ?? [] {
                let d = (inDegree[next] ?? 0) - 1
                inDegree[next] = d
                if d == 0 {
                    queue.append(next)
                }
            }
        }

        if ordered.count < nodes.count {
            for node in nodes where !seenOut.contains(node.id) {
                ordered.append(node)
            }
        }
        return ordered
    }

    private func findRepresentativeCycle(
        among candidates: Set<String>,
        prerequisites: [String: [String]]
    ) -> [String] {
        // 沿着前置边逆向/正向在环子图中 DFS 提取闭合环路 [A -> B -> ... -> A]
        var forward: [String: [String]] = [:]
        for nodeID in candidates {
            for prereq in prerequisites[nodeID] ?? [] where candidates.contains(prereq) {
                forward[prereq, default: []].append(nodeID)
            }
        }

        var state: [String: Int] = [:] // 0/nil: unvisited, 1: visiting, 2: done
        var stack: [String] = []

        func dfs(_ u: String) -> [String]? {
            state[u] = 1
            stack.append(u)
            for v in forward[u] ?? [] {
                if state[v] == 1 {
                    if let idx = stack.firstIndex(of: v) {
                        return Array(stack[idx...]) + [v]
                    }
                    return [u, v, u]
                }
                if state[v] == nil, let found = dfs(v) {
                    return found
                }
            }
            stack.removeLast()
            state[u] = 2
            return nil
        }

        for id in candidates.sorted() {
            if state[id] == nil, let cycle = dfs(id) {
                return cycle
            }
        }
        return candidates.sorted()
    }
}

/// 单棵科技树独立学习进度状态（完全独立于文档/生词/书签，支持原子持久化、个人追加知识点与心流专注计时）。
public struct TechTreeProgressState: Codable, Equatable, Hashable, Sendable {
    public var graphID: String
    public var masteredNodeIDs: Set<String>
    public var inProgressNodeIDs: Set<String>
    public var bookmarkedGoalNodeIDs: Set<String>
    public var personalNotes: [String: String]
    public var completedUnitIDsByNode: [String: Set<String>]
    public var customUnitsByNode: [String: [TechTreeKnowledgeUnit]]
    public var lastReviewedAtByNode: [String: Date]
    public var loggedMinutesByNode: [String: Int]
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case graphID, masteredNodeIDs, inProgressNodeIDs, bookmarkedGoalNodeIDs, personalNotes, completedUnitIDsByNode, customUnitsByNode, lastReviewedAtByNode, loggedMinutesByNode, updatedAt
    }

    public init(
        graphID: String,
        masteredNodeIDs: Set<String> = [],
        inProgressNodeIDs: Set<String> = [],
        bookmarkedGoalNodeIDs: Set<String> = [],
        personalNotes: [String: String] = [:],
        completedUnitIDsByNode: [String: Set<String>] = [:],
        customUnitsByNode: [String: [TechTreeKnowledgeUnit]] = [:],
        lastReviewedAtByNode: [String: Date] = [:],
        loggedMinutesByNode: [String: Int] = [:],
        updatedAt: Date = Date()
    ) {
        self.graphID = graphID
        self.masteredNodeIDs = masteredNodeIDs
        self.inProgressNodeIDs = inProgressNodeIDs
        self.bookmarkedGoalNodeIDs = bookmarkedGoalNodeIDs
        self.personalNotes = personalNotes
        self.completedUnitIDsByNode = completedUnitIDsByNode
        self.customUnitsByNode = customUnitsByNode
        self.lastReviewedAtByNode = lastReviewedAtByNode
        self.loggedMinutesByNode = loggedMinutesByNode
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        graphID = try c.decode(String.self, forKey: .graphID)
        masteredNodeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .masteredNodeIDs) ?? []
        inProgressNodeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .inProgressNodeIDs) ?? []
        bookmarkedGoalNodeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .bookmarkedGoalNodeIDs) ?? []
        personalNotes = try c.decodeIfPresent([String: String].self, forKey: .personalNotes) ?? [:]
        completedUnitIDsByNode = try c.decodeIfPresent([String: Set<String>].self, forKey: .completedUnitIDsByNode) ?? [:]
        customUnitsByNode = try c.decodeIfPresent([String: [TechTreeKnowledgeUnit]].self, forKey: .customUnitsByNode) ?? [:]
        lastReviewedAtByNode = try c.decodeIfPresent([String: Date].self, forKey: .lastReviewedAtByNode) ?? [:]
        loggedMinutesByNode = try c.decodeIfPresent([String: Int].self, forKey: .loggedMinutesByNode) ?? [:]
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    public func completedUnitIDs(for node: TechTreeNode) -> Set<String> {
        let validIDs = Set(node.resolvedKnowledgeUnits(includingCustom: customUnitsByNode).map(\.id))
        if masteredNodeIDs.contains(node.id) {
            return validIDs
        }
        return (completedUnitIDsByNode[node.id] ?? []).intersection(validIDs)
    }

    /// 节点记忆保持度（0.15 ~ 1.0）：长期未复习的已掌握课程缓慢回落以在「温故热力」模式中提醒巩固。
    public func retentionScore(for nodeID: String, now: Date = Date()) -> Double {
        if let lastDate = lastReviewedAtByNode[nodeID] {
            let elapsedDays = max(0.0, now.timeIntervalSince(lastDate) / 86_400.0)
            return max(0.22, exp(-elapsedDays / 45.0))
        }
        guard masteredNodeIDs.contains(nodeID)
            || inProgressNodeIDs.contains(nodeID)
            || (loggedMinutesByNode[nodeID] ?? 0) > 0 else {
            return 0
        }
        return masteredNodeIDs.contains(nodeID) ? 0.72 : 0.55
    }
}

/// 分学段进度汇总。
public struct TechTreeStageBreakdown: Identifiable, Equatable, Hashable, Sendable {
    public var id: TechTreeTextbookStage { stage }
    public let stage: TechTreeTextbookStage
    public let totalNodes: Int
    public let masteredNodes: Int
    public let totalUnits: Int
    public let completedUnits: Int

    public var ratio: Double {
        guard totalUnits > 0 else { return 0 }
        return Double(completedUnits) / Double(totalUnits)
    }
}

/// 分领域进度汇总。
public struct TechTreeDomainBreakdown: Identifiable, Equatable, Hashable, Sendable {
    public var id: TechTreeDomain { domain }
    public let domain: TechTreeDomain
    public let totalNodes: Int
    public let masteredNodes: Int
    public let totalUnits: Int
    public let completedUnits: Int

    public var ratio: Double {
        guard totalUnits > 0 else { return 0 }
        return Double(completedUnits) / Double(totalUnits)
    }
}

/// 研究方向星座簇汇总（按一级学科 × 研究方向统计达标情况、信标顶点与教材清单）。
public struct TechTreeDirectionBreakdown: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let domain: TechTreeDomain
    public let disciplineCode: String
    public let firstLevelDiscipline: String
    public let researchDirection: String
    public let totalNodes: Int
    public let masteredNodes: Int
    public let totalUnits: Int
    public let completedUnits: Int
    public let totalHours: Int
    public let completedHours: Int
    public let apexNodeIDs: [String]
    public let apexMasteredCount: Int
    public let apexOpenProblemHint: String
    public let apexEpitaph: String
    public let featuredTextbooks: [String]

    public var isCompleted: Bool {
        totalNodes > 0 && masteredNodes == totalNodes
    }

    public var ratio: Double {
        guard totalUnits > 0 else { return 0 }
        return Double(completedUnits) / Double(totalUnits)
    }
}

/// 学阶跃迁与学科突破事件分级模型（支持四重专属动画与寄语）。
public enum TechTreeBreakthroughKind: String, Codable, Hashable, Sendable {
    case stageTransition
    case singularity
    case directionApex
    case humanCanonComplete
}

public struct TechTreeBreakthroughEvent: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let kind: TechTreeBreakthroughKind
    public let domain: TechTreeDomain
    public let anchorNodeID: String
    public let relatedNodeIDs: [String]
    public let disciplineName: String
    public let directionName: String
    public let title: String
    public let subtitle: String
    public let epitaph: String
    public let openProblemHint: String
    public let completedTextbooks: [String]
    public let totalDirectionHours: Int
    public let accentHex: String

    public init(
        id: String,
        kind: TechTreeBreakthroughKind,
        domain: TechTreeDomain,
        anchorNodeID: String,
        relatedNodeIDs: [String] = [],
        disciplineName: String = "",
        directionName: String = "",
        title: String,
        subtitle: String,
        epitaph: String,
        openProblemHint: String = "",
        completedTextbooks: [String] = [],
        totalDirectionHours: Int = 0,
        accentHex: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.domain = domain
        self.anchorNodeID = anchorNodeID
        self.relatedNodeIDs = relatedNodeIDs
        self.disciplineName = disciplineName
        self.directionName = directionName
        self.title = title
        self.subtitle = subtitle
        self.epitaph = epitaph
        self.openProblemHint = openProblemHint
        self.completedTextbooks = completedTextbooks
        self.totalDirectionHours = totalDirectionHours
        self.accentHex = accentHex ?? domain.accentHex
    }
}

/// 推荐下一步先修任务。
public struct TechTreeQuestRecommendation: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { node.id }
    public let node: TechTreeNode
    public let status: TechTreeNodeStatus
    public let completedUnits: Int
    public let totalUnits: Int
    public let remainingXP: Int
    public let isBookmarked: Bool
    public let reason: String
}

/// 可量化技能学习系统总览模型。
public struct TechTreeQuantifiedMetrics: Equatable, Hashable, Sendable {
    public let totalNodes: Int
    public let masteredNodes: Int
    public let inProgressNodes: Int
    public let availableNodes: Int
    public let lockedNodes: Int
    public let totalKnowledgeUnits: Int
    public let completedKnowledgeUnits: Int
    public let totalHours: Int
    public let completedHours: Int
    public let loggedStudyMinutes: Int
    public let customKnowledgeUnitsTotal: Int
    public let earnedXP: Int
    public let totalXP: Int
    public let level: Int
    public let xpIntoCurrentLevel: Int
    public let xpNeededForNextLevel: Int
    public let rankTitle: String
    public let rankEnglishTitle: String
    public let directionApexNodesTotal: Int
    public let directionApexNodesMastered: Int
    public let stageBreakdowns: [TechTreeStageBreakdown]
    public let domainBreakdowns: [TechTreeDomainBreakdown]
    public let directionBreakdowns: [TechTreeDirectionBreakdown]
    public let recommendedQuests: [TechTreeQuestRecommendation]
    public let achievements: [TechTreeAchievementBadge]

    public var masteryRatio: Double {
        guard totalKnowledgeUnits > 0 else { return 0 }
        return Double(completedKnowledgeUnits) / Double(totalKnowledgeUnits)
    }

    public var levelProgressRatio: Double {
        guard xpNeededForNextLevel > 0 else { return 1.0 }
        return min(1.0, max(0.0, Double(xpIntoCurrentLevel) / Double(xpNeededForNextLevel)))
    }

    /// 当国内外全学段既定教材与经典专著 100% 修毕，即达至「已修毕人类可授之学」。
    public var isAllKnowledgeConquered: Bool {
        totalNodes > 0 && masteredNodes == totalNodes && completedKnowledgeUnits == totalKnowledgeUnits
    }
}

extension TechTreeGraph {
    /// 计算整棵科技树的精确可量化升级数据、分学段/分学科/分研究方向分布与下一步先修推荐。
    public func computeQuantifiedMetrics(progress: TechTreeProgressState) -> TechTreeQuantifiedMetrics {
        let totalNodes = nodes.count
        var masteredNodes = 0
        var inProgressNodes = 0
        var availableNodes = 0
        var lockedNodes = 0

        var totalUnits = 0
        var completedUnits = 0
        var totalHours = 0
        var completedHours = 0
        var earnedXP = 0
        var totalXP = 0

        var apexTotal = 0
        var apexMastered = 0

        var stageAgg: [TechTreeTextbookStage: (tn: Int, mn: Int, tu: Int, cu: Int)] = [:]
        var domainAgg: [TechTreeDomain: (tn: Int, mn: Int, tu: Int, cu: Int)] = [:]
        struct DirBucket {
            var domain: TechTreeDomain
            var code: String
            var discipline: String
            var direction: String
            var tn: Int = 0
            var mn: Int = 0
            var tu: Int = 0
            var cu: Int = 0
            var th: Int = 0
            var ch: Int = 0
            var apexIDs: [String] = []
            var apexDone: Int = 0
            var problemHint: String = ""
            var epitaph: String = ""
            var books: [String] = []
            var minOrder: Int = Int.max
        }
        var dirAgg: [String: DirBucket] = [:]
        var quests: [(score: Int, rec: TechTreeQuestRecommendation)] = []

        var outgoingCounts: [String: Int] = [:]
        for n in nodes {
            for p in Set(n.prerequisiteIDs) {
                outgoingCounts[p, default: 0] += 1
            }
        }

        for node in nodes {
            let status = unlockState(
                for: node.id,
                masteredIDs: progress.masteredNodeIDs,
                inProgressIDs: progress.inProgressNodeIDs
            )
            switch status {
            case .mastered: masteredNodes += 1
            case .inProgress: inProgressNodes += 1
            case .available: availableNodes += 1
            case .locked: lockedNodes += 1
            }

            let units = node.resolvedKnowledgeUnits(includingCustom: progress.customUnitsByNode)
            let completedSet = progress.completedUnitIDs(for: node)
            let nodeTotalUnits = units.count
            let nodeDoneUnits = (status == .mastered) ? nodeTotalUnits : completedSet.count

            totalUnits += nodeTotalUnits
            completedUnits += nodeDoneUnits
            totalHours += node.estimatedHours

            let nodeUnitTotalXP = units.reduce(0) { $0 + $1.xp }
            let milestoneBonus = node.isMilestone ? 60 : 0
            let nodeTotalXP = nodeUnitTotalXP + milestoneBonus
            totalXP += nodeTotalXP

            let nodeDoneHours: Int
            let nodeEarnedXP: Int
            if status == .mastered {
                nodeEarnedXP = nodeTotalXP
                nodeDoneHours = node.estimatedHours
            } else {
                nodeEarnedXP = units.reduce(0) { partial, unit in
                    completedSet.contains(unit.id) ? (partial + unit.xp) : partial
                }
                if nodeTotalUnits > 0 {
                    nodeDoneHours = Int((Double(node.estimatedHours) * Double(nodeDoneUnits) / Double(nodeTotalUnits)).rounded(.down))
                } else {
                    nodeDoneHours = 0
                }
            }
            completedHours += nodeDoneHours
            earnedXP += nodeEarnedXP

            if node.isDirectionApex {
                apexTotal += 1
                if status == .mastered { apexMastered += 1 }
            }

            var sCur = stageAgg[node.stage] ?? (0, 0, 0, 0)
            sCur.tn += 1
            if status == .mastered { sCur.mn += 1 }
            sCur.tu += nodeTotalUnits
            sCur.cu += nodeDoneUnits
            stageAgg[node.stage] = sCur

            var dCur = domainAgg[node.domain] ?? (0, 0, 0, 0)
            dCur.tn += 1
            if status == .mastered { dCur.mn += 1 }
            dCur.tu += nodeTotalUnits
            dCur.cu += nodeDoneUnits
            domainAgg[node.domain] = dCur

            if node.stage >= .undergraduate {
                let dirKey = "\(node.domain.rawValue)::\(node.researchDirection)"
                var db = dirAgg[dirKey] ?? DirBucket(
                    domain: node.domain,
                    code: node.disciplineCode,
                    discipline: node.firstLevelDiscipline,
                    direction: node.researchDirection
                )
                db.tn += 1
                if status == .mastered { db.mn += 1 }
                db.tu += nodeTotalUnits
                db.cu += nodeDoneUnits
                db.th += node.estimatedHours
                db.ch += nodeDoneHours
                db.minOrder = min(db.minOrder, node.customOrder)
                if node.isDirectionApex {
                    db.apexIDs.append(node.id)
                    if status == .mastered { db.apexDone += 1 }
                    if db.problemHint.isEmpty && !node.apexOpenProblemHint.isEmpty {
                        db.problemHint = node.apexOpenProblemHint
                    }
                    if db.epitaph.isEmpty && !node.milestoneEpitaph.isEmpty {
                        db.epitaph = node.milestoneEpitaph
                    }
                }
                let book = node.primaryTextbook
                if !book.isEmpty && !db.books.contains(book) && db.books.count < 6 {
                    db.books.append(book)
                }
                dirAgg[dirKey] = db
            }

            if status == .inProgress || status == .available {
                let isBookmarked = progress.bookmarkedGoalNodeIDs.contains(node.id)
                let impact = outgoingCounts[node.id] ?? 0
                let score =
                    (isBookmarked ? 10_000 : 0)
                    + (status == .inProgress ? 2_500 : 0)
                    + (5 - node.stage.rawValue) * 300
                    + min(6, impact) * 60
                    + (nodeDoneUnits * 40)
                let reason: String
                if isBookmarked {
                    reason = "研习计划 · 已解锁可修读"
                } else if status == .inProgress {
                    reason = "研习推进中（\(nodeDoneUnits)/\(nodeTotalUnits) 单元）"
                } else if node.isDirectionApex {
                    reason = "\(node.researchDirection) · 顶点教材"
                } else if impact >= 2 {
                    reason = "\(node.firstLevelDiscipline)奇点 · 解锁 \(impact) 门课程"
                } else {
                    reason = "前置已齐 · \(node.stage.shortTitle)推荐"
                }
                quests.append((
                    score,
                    TechTreeQuestRecommendation(
                        node: node,
                        status: status,
                        completedUnits: nodeDoneUnits,
                        totalUnits: nodeTotalUnits,
                        remainingXP: max(0, nodeTotalXP - nodeEarnedXP),
                        isBookmarked: isBookmarked,
                        reason: reason
                    )
                ))
            }
        }

        let ratio = totalUnits > 0 ? min(1.0, max(0.0, Double(completedUnits) / Double(totalUnits))) : 0.0
        let isAllConquered = totalNodes > 0 && masteredNodes == totalNodes && completedUnits == totalUnits

        let level: Int
        let xpInto: Int
        let xpNeeded: Int
        if isAllConquered {
            level = 100
            xpInto = 0
            xpNeeded = 0
        } else {
            let scaledLevel = min(99, max(1, 1 + Int((pow(ratio, 0.78) * 98.0).rounded(.down))))
            let prevRatio = scaledLevel <= 1 ? 0.0 : pow(Double(scaledLevel - 1) / 98.0, 1.0 / 0.78)
            let nextRatio = scaledLevel >= 99 ? 1.0 : pow(Double(scaledLevel) / 98.0, 1.0 / 0.78)
            let floorXP = Int((prevRatio * Double(max(1, totalXP))).rounded(.down))
            let ceilXP = max(floorXP + 50, Int((nextRatio * Double(max(1, totalXP))).rounded(.up)))
            level = scaledLevel
            xpInto = max(0, earnedXP - floorXP)
            xpNeeded = max(1, ceilXP - floorXP)
        }

        let (rankTitle, rankEnglishTitle): (String, String) = {
            if isAllConquered {
                return ("已修毕人类可授之学", "All Teachable Human Knowledge Completed")
            }
            if ratio >= 0.85 {
                return ("专著深研者", "Monograph Scholar")
            }
            if ratio >= 0.62 {
                return ("跨学科研究者", "Interdisciplinary Researcher")
            }
            if ratio >= 0.38 {
                return ("大学专业研习者", "Disciplinary Scholar")
            }
            if ratio >= 0.18 {
                return ("高中通识完备者", "Pre-College Completer")
            }
            if ratio >= 0.05 {
                return ("基础分科研习者", "Foundation Learner")
            }
            return ("初具工具 · 启程者", "Knowledge Seeker")
        }()

        let stageBreakdowns = TechTreeTextbookStage.allCases.compactMap { st -> TechTreeStageBreakdown? in
            guard let agg = stageAgg[st], agg.tn > 0 else { return nil }
            return TechTreeStageBreakdown(stage: st, totalNodes: agg.tn, masteredNodes: agg.mn, totalUnits: agg.tu, completedUnits: agg.cu)
        }

        let domainBreakdowns = TechTreeDomain.spectralRingOrder.compactMap { dom -> TechTreeDomainBreakdown? in
            guard let agg = domainAgg[dom], agg.tn > 0 else { return nil }
            return TechTreeDomainBreakdown(domain: dom, totalNodes: agg.tn, masteredNodes: agg.mn, totalUnits: agg.tu, completedUnits: agg.cu)
        }

        let directionBreakdowns: [TechTreeDirectionBreakdown] = dirAgg
            .sorted { lhs, rhs in
                if lhs.value.domain.spectralRingIndex != rhs.value.domain.spectralRingIndex {
                    return lhs.value.domain.spectralRingIndex < rhs.value.domain.spectralRingIndex
                }
                if lhs.value.minOrder != rhs.value.minOrder {
                    return lhs.value.minOrder < rhs.value.minOrder
                }
                return lhs.key < rhs.key
            }
            .map { key, b in
                TechTreeDirectionBreakdown(
                    id: key,
                    domain: b.domain,
                    disciplineCode: b.code,
                    firstLevelDiscipline: b.discipline,
                    researchDirection: b.direction,
                    totalNodes: b.tn,
                    masteredNodes: b.mn,
                    totalUnits: b.tu,
                    completedUnits: b.cu,
                    totalHours: b.th,
                    completedHours: b.ch,
                    apexNodeIDs: b.apexIDs,
                    apexMasteredCount: b.apexDone,
                    apexOpenProblemHint: b.problemHint,
                    apexEpitaph: b.epitaph,
                    featuredTextbooks: b.books
                )
            }

        let topQuests = quests.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.rec.node.customOrder < $1.rec.node.customOrder
        }.prefix(5).map(\.rec)

        let customUnitsTotal = progress.customUnitsByNode.values.reduce(0) { $0 + $1.count }
        let totalLoggedMinutes = progress.loggedMinutesByNode.values.reduce(0, +)
        let masteredDomainCount = domainBreakdowns.filter { $0.masteredNodes > 0 }.count
        let anyDirectionComplete = directionBreakdowns.contains(where: \.isCompleted)
        let achievements: [TechTreeAchievementBadge] = [
            TechTreeAchievementBadge(
                id: "ach.first_spark",
                title: "第一把尺子",
                subtitle: "点亮首个知识节点或单元",
                iconName: "sparkle",
                accentHex: "#3ECF8E",
                unlocked: completedUnits >= 1
            ),
            TechTreeAchievementBadge(
                id: "ach.china_core",
                title: "基教筑基",
                subtitle: "累计修满 50 条教科书知识点",
                iconName: "book.closed.fill",
                accentHex: "#2CD4D9",
                unlocked: completedUnits >= 50
            ),
            TechTreeAchievementBadge(
                id: "ach.polymath",
                title: "跨学科视野",
                subtitle: "涉猎至少 5 大不同学科星域",
                iconName: "atom",
                accentHex: "#A78BFA",
                unlocked: masteredDomainCount >= 5
            ),
            TechTreeAchievementBadge(
                id: "ach.direction_apex",
                title: "方向登顶",
                subtitle: "修毕任一研究方向全部可教教材至顶点",
                iconName: "scope",
                accentHex: "#F59E3F",
                unlocked: anyDirectionComplete || apexMastered >= 1
            ),
            TechTreeAchievementBadge(
                id: "ach.human_canon_complete",
                title: "已修毕人类可授之学",
                subtitle: "全图谱定型教材与经典专著 100% 修毕",
                iconName: "crown.fill",
                accentHex: "#FACC15",
                unlocked: isAllConquered
            )
        ]

        return TechTreeQuantifiedMetrics(
            totalNodes: totalNodes,
            masteredNodes: masteredNodes,
            inProgressNodes: inProgressNodes,
            availableNodes: availableNodes,
            lockedNodes: lockedNodes,
            totalKnowledgeUnits: totalUnits,
            completedKnowledgeUnits: completedUnits,
            totalHours: totalHours,
            completedHours: completedHours,
            loggedStudyMinutes: totalLoggedMinutes,
            customKnowledgeUnitsTotal: customUnitsTotal,
            earnedXP: earnedXP,
            totalXP: totalXP,
            level: level,
            xpIntoCurrentLevel: xpInto,
            xpNeededForNextLevel: xpNeeded,
            rankTitle: rankTitle,
            rankEnglishTitle: rankEnglishTitle,
            directionApexNodesTotal: apexTotal,
            directionApexNodesMastered: apexMastered,
            stageBreakdowns: stageBreakdowns,
            domainBreakdowns: domainBreakdowns,
            directionBreakdowns: directionBreakdowns,
            recommendedQuests: topQuests,
            achievements: achievements
        )
    }

    /// 学科「理论奇点」默认科学本质寄语（若节点未提供定制词时按星域精准匹配）。
    public static func defaultSingularityQuote(for node: TechTreeNode) -> String {
        if !node.milestoneEpitaph.isEmpty { return node.milestoneEpitaph }
        switch node.domain {
        case .foundations:
            return "无穷小、极限与线性空间在这里收束成统一语言——后面整个工科、物理和现代计算的大厦，都坐落在这几块承重墙上。"
        case .computingAI:
            return "在抽象逻辑和硅片电流之间，你搭通了那座桥。从这以后，任何复杂系统在你眼里都可以拆解。"
        case .naturalSciences:
            return "经典直觉在这里被打破又重建。宏观的场、微观的波与分子热力学方向，开始在同一套框架里自洽运转。"
        case .lifeMedicine:
            return "几亿年演化出的细胞工厂、基因编码与稳态网络，第一次在你心里按因果逻辑接上了电线。"
        case .engineeringTech:
            return "真实世界的材料会弯折、信号会有噪声、系统会有延迟——你学会了在约束条件里造出能稳定运行的造物。"
        case .agricultureServices:
            return "阳光、土壤养分、微生物与群落循环连成了一张生命网，人类安身立命与养活自己的秘密都在这里。"
        case .humanitiesArts:
            return "几千年的语言流变、造型规律与思想交锋有了清晰的坐标，你读书时再也不只是在看单篇零碎的词句。"
        case .societyLaw:
            return "你学会了区分‘愿望应该怎样’和‘社会制度实际上如何运转’，有了分析复杂人群与法理的冷峻尺度。"
        case .economicsBusiness:
            return "稀缺、激励、风险与跨期选择串成了一条逻辑链，现实里零散的经济波动在你面前显现出背后的机制。"
        }
    }

    /// 检测两次进度状态之间新跨越的最高优先级突破事件（全谱系巅峰 > 方向登顶 > 学科奇点 > 学阶跃迁）。
    public func detectHighestBreakthrough(
        from previousMetrics: TechTreeQuantifiedMetrics,
        to nextMetrics: TechTreeQuantifiedMetrics,
        previousMasteredIDs: Set<String>,
        nextMasteredIDs: Set<String>,
        anchorNodeID: String?
    ) -> TechTreeBreakthroughEvent? {
        let anchorNode = anchorNodeID.flatMap { node(for: $0) }
        let fallbackAnchor = anchorNode ?? nodes.first

        // 4) 第四重：全谱系修毕（最巅峰 · 已修毕人类可授之学）
        if !previousMetrics.isAllKnowledgeConquered, nextMetrics.isAllKnowledgeConquered, let node = fallbackAnchor {
            return TechTreeBreakthroughEvent(
                id: "bt.canon.\(Date().timeIntervalSince1970)",
                kind: .humanCanonComplete,
                domain: node.domain,
                anchorNodeID: node.id,
                relatedNodeIDs: Array(nodes.map(\.id).prefix(48)),
                disciplineName: "全学科门类",
                directionName: "全部研究方向",
                title: "已修毕人类可授之学",
                subtitle: "All Teachable Human Knowledge Completed",
                epitaph: "从识字算数、中学分科，到各国大学与专著里能讲授给后人的全部定论，你都已经走完了。\n\n读过人类几千年整理好的书，才算真正看清书架的尽头在哪里。此刻身后再无待补的课本，身前也没有现成的标准答案——欢迎站在书页之外的真实世界里：你终于够格去问没有答案的问题了。\n\n巨人肩上，再往前一步。",
                openProblemHint: "人类知识边界之外的每一个未知课题",
                completedTextbooks: nextMetrics.directionBreakdowns.flatMap(\.featuredTextbooks).prefix(8).map { $0 },
                totalDirectionHours: nextMetrics.completedHours,
                accentHex: "#FACC15"
            )
        }

        // 3) 第三重：研究方向 / 一级学科登顶（已修毕〔方向名〕可授之学）
        let prevCompletedDirs = Set(previousMetrics.directionBreakdowns.filter(\.isCompleted).map(\.id))
        if let completedDir = nextMetrics.directionBreakdowns.first(where: { $0.isCompleted && !prevCompletedDirs.contains($0.id) }) {
            let dirNodes = nodes.filter {
                $0.stage >= .undergraduate
                    && $0.domain == completedDir.domain
                    && $0.researchDirection == completedDir.researchDirection
            }
            let apexID = anchorNode?.id ?? completedDir.apexNodeIDs.first ?? dirNodes.last?.id ?? ""
            let chainIDs = dirNodes.sorted { $0.stage < $1.stage }.map(\.id)
            let defaultDirQuote = "在「\(completedDir.researchDirection)」这一路上，人类目前能编进课本与专著的定论，你已经走完了。这一隅的灯塔已经点亮——在这片方向里，你已经够格去直面尚未被写进书里的问题了。"
            return TechTreeBreakthroughEvent(
                id: "bt.dir.\(completedDir.id)",
                kind: .directionApex,
                domain: completedDir.domain,
                anchorNodeID: apexID,
                relatedNodeIDs: chainIDs,
                disciplineName: completedDir.firstLevelDiscipline,
                directionName: completedDir.researchDirection,
                title: "已修毕「\(completedDir.researchDirection)」可授之学",
                subtitle: "\(completedDir.firstLevelDiscipline) · 前方再无现成教材",
                epitaph: completedDir.apexEpitaph.isEmpty ? defaultDirQuote : completedDir.apexEpitaph,
                openProblemHint: completedDir.apexOpenProblemHint,
                completedTextbooks: completedDir.featuredTextbooks,
                totalDirectionHours: completedDir.totalHours
            )
        }

        // 2) 第二重：学科「奇点」突破
        let newlyMastered = nextMasteredIDs.subtracting(previousMasteredIDs)
        if let sigNode = nodes.first(where: { newlyMastered.contains($0.id) && $0.isMilestone && !$0.isDirectionApex && $0.stage >= .undergraduate }) {
            let nextIDs = nextStepIDs(for: sigNode.id)
            return TechTreeBreakthroughEvent(
                id: "bt.singularity.\(sigNode.id)",
                kind: .singularity,
                domain: sigNode.domain,
                anchorNodeID: sigNode.id,
                relatedNodeIDs: nextIDs,
                disciplineName: sigNode.firstLevelDiscipline,
                directionName: sigNode.researchDirection,
                title: "\(sigNode.firstLevelDiscipline)理论奇点 · \(sigNode.title)",
                subtitle: "已解锁 \(nextIDs.count) 门下游专业方向课程",
                epitaph: Self.defaultSingularityQuote(for: sigNode),
                completedTextbooks: [sigNode.primaryTextbook].filter { !$0.isEmpty },
                totalDirectionHours: sigNode.estimatedHours
            )
        }

        // 1) 第一重：知识层级跃迁
        let prevStages = Dictionary(uniqueKeysWithValues: previousMetrics.stageBreakdowns.map { ($0.stage, $0) })
        let nextStages = Dictionary(uniqueKeysWithValues: nextMetrics.stageBreakdowns.map { ($0.stage, $0) })

        if let s4 = nextStages[.graduateResearch], (prevStages[.graduateResearch]?.masteredNodes ?? 0) == 0, s4.masteredNodes > 0, let node = anchorNode ?? fallbackAnchor {
            return TechTreeBreakthroughEvent(
                id: "bt.stage.grad.\(node.id)",
                kind: .stageTransition,
                domain: node.domain,
                anchorNodeID: node.id,
                disciplineName: node.firstLevelDiscipline,
                title: "进入高阶专著",
                subtitle: "硕博经典专著阶梯已开启",
                epitaph: "通用本科教材已经走完，从这里起，直接读各领域奠基人与研究者的专著课本。"
            )
        }
        if let s3 = nextStages[.undergraduate], (prevStages[.undergraduate]?.masteredNodes ?? 0) == 0, s3.masteredNodes > 0, let node = anchorNode ?? fallbackAnchor {
            return TechTreeBreakthroughEvent(
                id: "bt.stage.ug.\(node.id)",
                kind: .stageTransition,
                domain: node.domain,
                anchorNodeID: node.id,
                disciplineName: node.firstLevelDiscipline,
                title: "进入「\(node.firstLevelDiscipline)」专业体系",
                subtitle: "从公共通识迈入大学专业研习",
                epitaph: "合上通识概论，你开始研读人类在「\(node.firstLevelDiscipline)」领域系统写就的专业教材。"
            )
        }
        for (stage, title, subtitle, quote) in [
            (TechTreeTextbookStage.highSchool, "通识完备", "高中全学段基础课程已修毕", "中小学共有的基础课已经修完。前面分出许多方向，你可以挑一条真正往深处走了。"),
            (TechTreeTextbookStage.middleSchool, "分科成形", "初中阶段主要学科已修毕", "物理、化学、生物与历史各自立起了门户，知识第一次分成清晰的支流。"),
            (TechTreeTextbookStage.elementary, "第一把尺子", "小学基础识读与算术已修毕", "文字与算术已经趁手，你拿到了认识世界的第一组基本工具。")
        ] {
            if let ns = nextStages[stage], ns.totalNodes > 0, ns.masteredNodes == ns.totalNodes,
               (prevStages[stage]?.masteredNodes ?? 0) < ns.totalNodes,
               let node = anchorNode ?? fallbackAnchor {
                return TechTreeBreakthroughEvent(
                    id: "bt.stage.\(stage.rawValue)",
                    kind: .stageTransition,
                    domain: node.domain,
                    anchorNodeID: node.id,
                    title: title,
                    subtitle: subtitle,
                    epitaph: quote
                )
            }
        }
        return nil
    }
}
