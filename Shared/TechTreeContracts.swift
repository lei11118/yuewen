import Foundation

/// 全人类完整一级学科星域（涵盖数学、自然科学、生命医学、计算工程、社会法政与人文艺术 24 大学科门类）。
/// 缩小至宏观视野时，每个学科星域及其内全部知识点严格统一呈现单一学科主色。
public enum TechTreeDomain: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case mathematics = "mathematics"
    case physics = "physics"
    case chemistry = "chemistry"
    case astronomy = "astronomy"
    case earthScience = "earth_science"
    case biology = "biology"
    case neuroscience = "neuroscience"
    case medicine = "medicine"
    case agricultureFood = "agriculture_food"
    case computerScience = "computer_science"
    case aiData = "ai_data"
    case electricalEngineering = "electrical_engineering"
    case mechanicalAerospace = "mechanical_aerospace"
    case materialsChemicalEng = "materials_chemical_eng"
    case civilArchitectureEnv = "civil_architecture_env"
    case economics = "economics"
    case managementFinance = "management_finance"
    case law = "law"
    case politicsSociology = "politics_sociology"
    case psychologyEducation = "psychology_education"
    case linguisticsLiterature = "linguistics_literature"
    case historyArchaeology = "history_archaeology"
    case philosophyLogic = "philosophy_logic"
    case artsDesign = "arts_design"

    // MARK: - 向后兼容旧版 9 大伞域静态别名（确保历史导入脚本与测试无缝衔接）

    public static let foundations: TechTreeDomain = .mathematics
    public static let computingAI: TechTreeDomain = .computerScience
    public static let naturalSciences: TechTreeDomain = .physics
    public static let lifeMedicine: TechTreeDomain = .biology
    public static let engineeringTech: TechTreeDomain = .mechanicalAerospace
    public static let economicsBusiness: TechTreeDomain = .economics
    public static let societyLaw: TechTreeDomain = .politicsSociology
    public static let humanitiesArts: TechTreeDomain = .linguisticsLiterature
    public static let agricultureServices: TechTreeDomain = .agricultureFood

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        if let matched = Self.fromString(raw) {
            self = matched
        } else {
            throw DecodingError.dataCorruptedError(
                in: c,
                debugDescription: "Unrecognized TechTreeDomain: \(raw)"
            )
        }
    }

    public static func fromString(_ raw: String) -> TechTreeDomain? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if let direct = TechTreeDomain(rawValue: lower) {
            return direct
        }
        for dom in TechTreeDomain.allCases where dom.title == trimmed || dom.shortTitle == trimmed {
            return dom
        }
        let compact = lower
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
        switch compact {
        case "mathematics", "math", "foundations", "logic", "数学", "数理通识", "基础数学", "数理统计":
            return .mathematics
        case "physics", "naturalsciences", "物质科学", "物理学", "物理", "自然科学":
            return .physics
        case "chemistry", "化学", "应用化学":
            return .chemistry
        case "astronomy", "astrophysics", "天文学", "天体物理":
            return .astronomy
        case "earthscience", "geoscience", "geography", "地球科学", "地质", "大气科学", "海洋科学":
            return .earthScience
        case "biology", "lifesciences", "lifemedicine", "生物学", "生命科学", "生命医学", "生态学":
            return .biology
        case "neuroscience", "brainscience", "神经科学", "脑科学":
            return .neuroscience
        case "medicine", "clinicalmedicine", "pharmacy", "publichealth", "医学", "临床医学", "药学", "公共卫生":
            return .medicine
        case "agriculturefood", "agricultureservices", "agriculture", "forestry", "foodscience", "农学", "林学", "农林科学", "农林服务", "食品科学":
            return .agricultureFood
        case "computerscience", "computingai", "computing", "cs", "软件工程", "计算机科学", "计算机", "计算与ai":
            return .computerScience
        case "aidata", "ai", "artificialintelligence", "datascience", "control", "人工智能", "数据科学", "控制科学":
            return .aiData
        case "electricalengineering", "ee", "electronics", "电子信息", "电气工程", "通信工程":
            return .electricalEngineering
        case "mechanicalaerospace", "engineeringtech", "mechanical", "aerospace", "mechanics", "机械工程", "航空航天", "工程制造", "能源动力":
            return .mechanicalAerospace
        case "materialschemicaleng", "materials", "chemicalengineering", "材料科学", "化学工程", "冶金":
            return .materialsChemicalEng
        case "civilarchitectureenv", "civil", "architecture", "environmental", "土木工程", "建筑学", "水利工程", "环境科学":
            return .civilArchitectureEnv
        case "economics", "economicsbusiness", "econ", "经济学", "经管金融", "计量经济学":
            return .economics
        case "managementfinance", "finance", "business", "management", "accounting", "金融学", "工商管理", "会计学", "管理学":
            return .managementFinance
        case "law", "jurisprudence", "legal", "法学", "法律":
            return .law
        case "politicssociology", "societylaw", "politics", "sociology", "communication", "政治学", "社会学", "新闻传播", "社科法学":
            return .politicsSociology
        case "psychologyeducation", "psychology", "education", "心理学", "教育学":
            return .psychologyEducation
        case "linguisticsliterature", "humanitiesarts", "linguistics", "literature", "语言学", "文学", "人文艺术":
            return .linguisticsLiterature
        case "historyarchaeology", "history", "archaeology", "历史学", "考古学":
            return .historyArchaeology
        case "philosophylogic", "philosophy", "religion", "ethics", "哲学", "逻辑学", "宗教学":
            return .philosophyLogic
        case "artsdesign", "arts", "music", "design", "艺术学", "音乐学", "设计学":
            return .artsDesign
        default:
            return nil
        }
    }

    public var sortIndex: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    public static var spectralRingOrder: [TechTreeDomain] {
        allCases
    }

    public var spectralRingIndex: Int {
        sortIndex
    }

    public var title: String {
        switch self {
        case .mathematics: return "数学与数理统计"
        case .physics: return "物理学与量子科学"
        case .chemistry: return "化学与分子合成"
        case .astronomy: return "天文学与天体物理"
        case .earthScience: return "地球与行星科学"
        case .biology: return "生物学与进化生态"
        case .neuroscience: return "神经与脑科学"
        case .medicine: return "医学、药学与公卫"
        case .agricultureFood: return "农林水产与食品科学"
        case .computerScience: return "计算机科学"
        case .aiData: return "人工智能与控制论"
        case .electricalEngineering: return "电子电气与通信工程"
        case .mechanicalAerospace: return "机械航空与能源动力"
        case .materialsChemicalEng: return "材料与化学工程"
        case .civilArchitectureEnv: return "土木建筑与环境工程"
        case .economics: return "经济学"
        case .managementFinance: return "金融会计与管理学"
        case .law: return "法学与法理学"
        case .politicsSociology: return "政治、社会与传播"
        case .psychologyEducation: return "心理学与教育科学"
        case .linguisticsLiterature: return "语言学与比较文学"
        case .historyArchaeology: return "历史学与考古学"
        case .philosophyLogic: return "哲学、逻辑与宗教学"
        case .artsDesign: return "艺术学、音乐与设计"
        }
    }

    public var shortTitle: String {
        switch self {
        case .mathematics: return "数学"
        case .physics: return "物理学"
        case .chemistry: return "化学"
        case .astronomy: return "天文学"
        case .earthScience: return "地球科学"
        case .biology: return "生物学"
        case .neuroscience: return "神经科学"
        case .medicine: return "医学"
        case .agricultureFood: return "农林食品"
        case .computerScience: return "计算机"
        case .aiData: return "人工智能"
        case .electricalEngineering: return "电子电气"
        case .mechanicalAerospace: return "机械航空"
        case .materialsChemicalEng: return "材料化工"
        case .civilArchitectureEnv: return "土木建筑"
        case .economics: return "经济学"
        case .managementFinance: return "金融管理"
        case .law: return "法学"
        case .politicsSociology: return "政治社会"
        case .psychologyEducation: return "心理教育"
        case .linguisticsLiterature: return "语言文学"
        case .historyArchaeology: return "历史考古"
        case .philosophyLogic: return "哲学"
        case .artsDesign: return "艺术设计"
        }
    }

    public var englishSubtitle: String {
        switch self {
        case .mathematics: return "Mathematics & Statistics"
        case .physics: return "Physics"
        case .chemistry: return "Chemistry"
        case .astronomy: return "Astronomy & Astrophysics"
        case .earthScience: return "Earth & Planetary Sciences"
        case .biology: return "Biological Sciences & Ecology"
        case .neuroscience: return "Neuroscience & Brain Science"
        case .medicine: return "Medicine & Public Health"
        case .agricultureFood: return "Agriculture, Forestry & Food"
        case .computerScience: return "Computer Science"
        case .aiData: return "AI, Data Science & Control"
        case .electricalEngineering: return "Electrical & Electronic Eng."
        case .mechanicalAerospace: return "Mechanical & Aerospace Eng."
        case .materialsChemicalEng: return "Materials & Chemical Eng."
        case .civilArchitectureEnv: return "Civil, Architecture & Env."
        case .economics: return "Economics"
        case .managementFinance: return "Finance & Management"
        case .law: return "Law & Jurisprudence"
        case .politicsSociology: return "Politics, Sociology & Media"
        case .psychologyEducation: return "Psychology & Education"
        case .linguisticsLiterature: return "Linguistics & Literature"
        case .historyArchaeology: return "History & Archaeology"
        case .philosophyLogic: return "Philosophy, Logic & Religion"
        case .artsDesign: return "Arts, Music & Design"
        }
    }

    public var symbolName: String {
        switch self {
        case .mathematics: return "function"
        case .physics: return "atom"
        case .chemistry: return "flask"
        case .astronomy: return "sparkles"
        case .earthScience: return "globe.asia.australia"
        case .biology: return "dna"
        case .neuroscience: return "brain.head.profile"
        case .medicine: return "cross.case"
        case .agricultureFood: return "leaf"
        case .computerScience: return "cpu"
        case .aiData: return "network"
        case .electricalEngineering: return "waveform.path.ecg"
        case .mechanicalAerospace: return "gearshape.2"
        case .materialsChemicalEng: return "cube.transparent"
        case .civilArchitectureEnv: return "building.2"
        case .economics: return "chart.line.uptrend.xyaxis"
        case .managementFinance: return "briefcase"
        case .law: return "scale.3d"
        case .politicsSociology: return "person.3"
        case .psychologyEducation: return "eye"
        case .linguisticsLiterature: return "text.book.closed"
        case .historyArchaeology: return "clock.arrow.circlepath"
        case .philosophyLogic: return "lightbulb"
        case .artsDesign: return "paintpalette"
        }
    }

    /// 宇宙科技极简天文纯色阶（宏观视野下全学科板块与全点云严格统一此单一主色，缩放进入后再揭示研究方向次级色块）。
    public var accentHex: String {
        switch self {
        case .mathematics: return "#38BDF8"          // 天枢天蓝
        case .physics: return "#6366F1"              // 深空靛紫
        case .chemistry: return "#14B8A6"            // 离子碧青
        case .astronomy: return "#8B5CF6"            // 深宙星紫
        case .earthScience: return "#0EA5E9"         // 行星海蓝
        case .biology: return "#22C55E"              // 生命翠绿
        case .neuroscience: return "#EC4899"         // 突触玫红
        case .medicine: return "#F43F5E"             // 生医绯红
        case .agricultureFood: return "#84CC16"      // 生态苔绿
        case .computerScience: return "#06B6D4"      // 算力青曜
        case .aiData: return "#A855F7"               // 矩阵电紫
        case .electricalEngineering: return "#F59E0B"// 信号琥珀
        case .mechanicalAerospace: return "#F97316"  // 推进炽橙
        case .materialsChemicalEng: return "#EA580C" // 晶格铜橙
        case .civilArchitectureEnv: return "#10B981" // 构筑苍翠
        case .economics: return "#EAB308"            // 均衡鎏金
        case .managementFinance: return "#D97706"    // 资本古铜
        case .law: return "#C084FC"                  // 法度紫晶
        case .politicsSociology: return "#818CF8"    // 群落矢车菊
        case .psychologyEducation: return "#FB7185"  // 心智珊瑚
        case .linguisticsLiterature: return "#34D399"// 辞章玉绿
        case .historyArchaeology: return "#FBBF24"   // 纪年琥珀
        case .philosophyLogic: return "#94A3B8"      // 思辨钛银
        case .artsDesign: return "#F472B6"           // 韵律绯粉
        }
    }

    public var colorRoleDescription: String {
        "\(shortTitle)星域"
    }
}

/// 学科大星域内部的「研究方向 / 次级分支子星域」元数据（覆盖经典二级学科与现代前沿高阶方向）。
public struct TechTreeSubfieldSpec: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let discipline: TechTreeDomain
    public let title: String
    public let englishTitle: String
    public let accentHex: String
    public let classificationCode: String
    public let gbCode: String
    public let parentDisciplineTitle: String
    public let unsolvedFrontierSummary: String
    public let order: Int

    private enum CodingKeys: String, CodingKey {
        case id, discipline, title, englishTitle, accentHex, classificationCode, gbCode, parentDisciplineTitle, unsolvedFrontierSummary, order
    }

    public init(
        id: String,
        discipline: TechTreeDomain,
        title: String,
        englishTitle: String = "",
        accentHex: String? = nil,
        classificationCode: String = "",
        gbCode: String = "",
        parentDisciplineTitle: String = "",
        unsolvedFrontierSummary: String = "",
        order: Int = 0
    ) {
        self.id = id
        self.discipline = discipline
        self.title = title
        self.englishTitle = englishTitle
        self.accentHex = accentHex ?? discipline.accentHex
        self.classificationCode = classificationCode
        self.gbCode = gbCode.isEmpty ? classificationCode : gbCode
        self.parentDisciplineTitle = parentDisciplineTitle
        self.unsolvedFrontierSummary = unsolvedFrontierSummary
        self.order = order
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        discipline = try c.decode(TechTreeDomain.self, forKey: .discipline)
        title = try c.decode(String.self, forKey: .title)
        englishTitle = try c.decodeIfPresent(String.self, forKey: .englishTitle) ?? ""
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? discipline.accentHex
        let clsCode = try c.decodeIfPresent(String.self, forKey: .classificationCode) ?? ""
        classificationCode = clsCode
        gbCode = try c.decodeIfPresent(String.self, forKey: .gbCode) ?? clsCode
        parentDisciplineTitle = try c.decodeIfPresent(String.self, forKey: .parentDisciplineTitle) ?? ""
        unsolvedFrontierSummary = try c.decodeIfPresent(String.self, forKey: .unsolvedFrontierSummary) ?? ""
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
    }
}

/// 大学本科专业培养方案规格（去行政化全人类学术与工程专业目录，按通用培养结构去重收敛至 800+ 核心专业）。
public struct TechTreeMajorSpec: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let title: String
    public let englishTitle: String
    public let source: String
    public let gateCode: String
    public let gateTitle: String
    public let groupCode: String
    public let groupTitle: String
    public let primaryDomain: TechTreeDomain
    public let undergraduateNodeIDs: [String]
    public let unlockableDirectionIDs: [String]

    public init(
        id: String,
        code: String,
        title: String,
        englishTitle: String = "",
        source: String = "universal",
        gateCode: String,
        gateTitle: String,
        groupCode: String,
        groupTitle: String,
        primaryDomain: TechTreeDomain,
        undergraduateNodeIDs: [String],
        unlockableDirectionIDs: [String]
    ) {
        self.id = id
        self.code = code
        self.title = title
        self.englishTitle = englishTitle
        self.source = source
        self.gateCode = gateCode
        self.gateTitle = gateTitle
        self.groupCode = groupCode
        self.groupTitle = groupTitle
        self.primaryDomain = primaryDomain
        self.undergraduateNodeIDs = undergraduateNodeIDs
        self.unlockableDirectionIDs = unlockableDirectionIDs
    }
}

/// 门类 / 专业类分组摘要模型（用于引导页 12 门类 × 93 专业类极速浏览筛选）。
public struct TechTreeMajorCategoryGroup: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { code }
    public let code: String
    public let title: String
    public let gateCode: String
    public let count: Int
}

/// 全球大学本科专业培养方案目录（三层解耦知识本体的第一层专业索引）。
public struct TechTreeMajorCatalog: Codable, Equatable, Hashable, Sendable {
    public let schemaVersion: Int
    public let title: String
    public let gateCount: Int
    public let groupCount: Int
    public let majors: [TechTreeMajorSpec]

    private let majorIndex: [String: TechTreeMajorSpec]
    private let cachedGates: [TechTreeMajorCategoryGroup]
    private let cachedAllGroups: [TechTreeMajorCategoryGroup]
    private let cachedGroupsByGate: [String: [TechTreeMajorCategoryGroup]]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, title, gateCount, groupCount, majors
    }

    public static let empty = TechTreeMajorCatalog(
        schemaVersion: 6,
        title: "人类学科专业目录",
        gateCount: 0,
        groupCount: 0,
        majors: []
    )

    public init(
        schemaVersion: Int = 6,
        title: String = "人类学科专业与专精课程目录",
        gateCount: Int? = nil,
        groupCount: Int? = nil,
        majors: [TechTreeMajorSpec]
    ) {
        self.schemaVersion = schemaVersion
        self.title = title
        self.gateCount = gateCount ?? Set(majors.map(\.gateCode)).count
        self.groupCount = groupCount ?? Set(majors.map(\.groupCode)).count
        self.majors = majors
        let built = Self.buildIndices(majors: majors)
        self.majorIndex = built.majorIndex
        self.cachedGates = built.gates
        self.cachedAllGroups = built.allGroups
        self.cachedGroupsByGate = built.groupsByGate
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let sv = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 6
        let t = try c.decodeIfPresent(String.self, forKey: .title) ?? "人类学科专业目录"
        let mj = try c.decode([TechTreeMajorSpec].self, forKey: .majors)
        let gc = try c.decodeIfPresent(Int.self, forKey: .gateCount)
        let grpc = try c.decodeIfPresent(Int.self, forKey: .groupCount)
        self.init(schemaVersion: sv, title: t, gateCount: gc, groupCount: grpc, majors: mj)
    }

    public static func == (lhs: TechTreeMajorCatalog, rhs: TechTreeMajorCatalog) -> Bool {
        lhs.schemaVersion == rhs.schemaVersion
            && lhs.title == rhs.title
            && lhs.gateCount == rhs.gateCount
            && lhs.groupCount == rhs.groupCount
            && lhs.majors == rhs.majors
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(schemaVersion)
        hasher.combine(title)
        hasher.combine(gateCount)
        hasher.combine(groupCount)
        hasher.combine(majors)
    }

    private static func buildIndices(majors: [TechTreeMajorSpec]) -> (
        majorIndex: [String: TechTreeMajorSpec],
        gates: [TechTreeMajorCategoryGroup],
        allGroups: [TechTreeMajorCategoryGroup],
        groupsByGate: [String: [TechTreeMajorCategoryGroup]]
    ) {
        var idx: [String: TechTreeMajorSpec] = [:]
        idx.reserveCapacity(majors.count)
        var gateBucket: [String: (title: String, count: Int)] = [:]
        var grpBucket: [String: (title: String, gate: String, count: Int)] = [:]
        for m in majors {
            idx[m.id] = m
            var gCur = gateBucket[m.gateCode] ?? (m.gateTitle, 0)
            gCur.count += 1
            gateBucket[m.gateCode] = gCur
            var cCur = grpBucket[m.groupCode] ?? (m.groupTitle, m.gateCode, 0)
            cCur.count += 1
            grpBucket[m.groupCode] = cCur
        }
        let sortedGates = gateBucket
            .sorted { $0.key < $1.key }
            .map { TechTreeMajorCategoryGroup(code: $0.key, title: $0.value.title, gateCode: $0.key, count: $0.value.count) }
        let sortedGroups = grpBucket
            .sorted { $0.key < $1.key }
            .map { TechTreeMajorCategoryGroup(code: $0.key, title: $0.value.title, gateCode: $0.value.gate, count: $0.value.count) }
        var byGate: [String: [TechTreeMajorCategoryGroup]] = [:]
        for grp in sortedGroups {
            byGate[grp.gateCode, default: []].append(grp)
        }
        return (idx, sortedGates, sortedGroups, byGate)
    }

    public func major(for id: String) -> TechTreeMajorSpec? {
        majorIndex[id]
    }

    public func gates() -> [TechTreeMajorCategoryGroup] {
        cachedGates
    }

    public func groups(inGate gateCode: String?) -> [TechTreeMajorCategoryGroup] {
        guard let gateCode, !gateCode.isEmpty else { return cachedAllGroups }
        return cachedGroupsByGate[gateCode] ?? []
    }

    public func filteredMajors(
        gateCode: String? = nil,
        groupCode: String? = nil,
        query: String = ""
    ) -> [TechTreeMajorSpec] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return majors.filter { m in
            if let gateCode, !gateCode.isEmpty, m.gateCode != gateCode { return false }
            if let groupCode, !groupCode.isEmpty, m.groupCode != groupCode { return false }
            guard !q.isEmpty else { return true }
            return m.title.localizedCaseInsensitiveContains(q)
                || m.englishTitle.localizedCaseInsensitiveContains(q)
                || m.groupTitle.localizedCaseInsensitiveContains(q)
                || m.gateTitle.localizedCaseInsensitiveContains(q)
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

/// 人类通识与专业课程角色定位（用于区隔通修基础、分流先修与高阶专精）。
public enum TechTreeCurriculumRole: String, Codable, CaseIterable, Hashable, Sendable {
    case nationalExamCore = "national_exam_core"
    case culturalSelective = "cultural_selective"
    case literacyExtension = "literacy_extension"
    case higherEducation = "higher_education"

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        switch raw {
        case "foundation_core", "national_exam_core":
            self = .nationalExamCore
        case "branch_prerequisite", "cultural_selective":
            self = .culturalSelective
        case "literacy_extension":
            self = .literacyExtension
        case "higher_education":
            self = .higherEducation
        default:
            self = .higherEducation
        }
    }

    public var displayTitle: String {
        switch self {
        case .nationalExamCore: return "基础通修核心"
        case .culturalSelective: return "学科分流先修"
        case .literacyExtension: return "素养与技艺拓展"
        case .higherEducation: return "专业与研究阶梯"
        }
    }
}

/// 中小学核心主干分科方向（物理理化生导向 或 历史文史政地导向）。
public enum TechTreeHighSchoolPrimaryTrack: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case physics = "物理"
    case history = "历史"

    public var id: String { rawValue }
}

/// 基础教育学段认领配置（精准认领小学/初中/高中核心主干学科，绝不误认领无关拓展课程）。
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
        case .domainNebula: return "24域星海"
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

/// 学习星云知识节点模型：全体图谱仅此唯一节点形态（知识专题模块级），
/// 学科与研究方向皆表现为星域（Territory），节点通过先修链与跨星域连接体现知识流向，边缘空洞表示可教极限。
public struct TechTreeNode: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let domain: TechTreeDomain
    public let subfieldID: String
    public let tier: TechTreeTier
    public let stage: TechTreeTextbookStage
    public let subjectTag: String
    public let disciplineCode: String
    public let firstLevelDiscipline: String
    public let researchDirection: String
    public let primaryTextbookCN: String
    public let primaryTextbookGlobal: String
    public let canonicalTextbooks: [String]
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
    public let isTeachableFrontierEdge: Bool
    public let frontierVoidTopic: String
    public let customOrder: Int

    private enum RawKnowledgeUnit: Decodable {
        case object(TechTreeKnowledgeUnit)
        case compactTitle(String)

        init(from decoder: Decoder) throws {
            if let c = try? decoder.singleValueContainer(), let title = try? c.decode(String.self) {
                self = .compactTitle(title)
            } else {
                self = .object(try TechTreeKnowledgeUnit(from: decoder))
            }
        }
    }

    public var primaryTextbook: String {
        if !canonicalTextbooks.isEmpty {
            return canonicalTextbooks.joined(separator: " ｜ ")
        }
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
        case id, title, subtitle, domain, subfieldID, tier, stage, subjectTag
        case disciplineCode, firstLevelDiscipline, researchDirection
        case primaryTextbookCN, primaryTextbookGlobal, canonicalTextbooks
        case curriculumRole, summary, keyConcepts, knowledgeUnits, estimatedHours
        case prerequisiteIDs, isMilestone, isDirectionApex, apexOpenProblemHint, milestoneEpitaph
        case isTeachableFrontierEdge, frontierVoidTopic, customOrder
    }

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        domain: TechTreeDomain,
        subfieldID: String? = nil,
        tier: TechTreeTier,
        stage: TechTreeTextbookStage? = nil,
        subjectTag: String? = nil,
        disciplineCode: String? = nil,
        firstLevelDiscipline: String? = nil,
        researchDirection: String? = nil,
        primaryTextbookCN: String? = nil,
        primaryTextbookGlobal: String? = nil,
        canonicalTextbooks: [String]? = nil,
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
        isTeachableFrontierEdge: Bool? = nil,
        frontierVoidTopic: String? = nil,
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
        let resolvedDirection = researchDirection?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? researchDirection!
            : fallbackDisc.direction
        let resolvedSubfieldID = subfieldID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? subfieldID!
            : "\(domain.rawValue)::\(resolvedDirection)"
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.domain = domain
        self.subfieldID = resolvedSubfieldID
        self.tier = tier
        self.stage = resolvedStage
        self.subjectTag = resolvedTag
        self.disciplineCode = disciplineCode?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? disciplineCode!
            : fallbackDisc.code
        self.firstLevelDiscipline = firstLevelDiscipline?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? firstLevelDiscipline!
            : fallbackDisc.discipline
        self.researchDirection = resolvedDirection
        self.primaryTextbookCN = primaryTextbookCN ?? ""
        self.primaryTextbookGlobal = primaryTextbookGlobal ?? ""
        self.canonicalTextbooks = canonicalTextbooks ?? [primaryTextbookCN, primaryTextbookGlobal]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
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
        self.isTeachableFrontierEdge = isTeachableFrontierEdge ?? isDirectionApex
        self.frontierVoidTopic = (frontierVoidTopic?.isEmpty == false) ? frontierVoidTopic! : apexOpenProblemHint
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
        let resolvedDir = (decodedDir?.isEmpty == false) ? decodedDir! : fallbackDisc.direction
        let decodedSubID = try c.decodeIfPresent(String.self, forKey: .subfieldID)
        disciplineCode = (decodedCode?.isEmpty == false) ? decodedCode! : fallbackDisc.code
        firstLevelDiscipline = (decodedDisc?.isEmpty == false) ? decodedDisc! : fallbackDisc.discipline
        researchDirection = resolvedDir
        subfieldID = (decodedSubID?.isEmpty == false) ? decodedSubID! : "\(domain.rawValue)::\(resolvedDir)"
        let decodedCN = try c.decodeIfPresent(String.self, forKey: .primaryTextbookCN) ?? ""
        let decodedGL = try c.decodeIfPresent(String.self, forKey: .primaryTextbookGlobal) ?? ""
        primaryTextbookCN = decodedCN
        primaryTextbookGlobal = decodedGL
        let decodedCanonical = try c.decodeIfPresent([String].self, forKey: .canonicalTextbooks) ?? []
        if !decodedCanonical.isEmpty {
            canonicalTextbooks = decodedCanonical
        } else {
            canonicalTextbooks = [decodedCN, decodedGL]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        curriculumRole = decodedRole ?? inferred.role
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        keyConcepts = try c.decodeIfPresent([String].self, forKey: .keyConcepts) ?? []
        let decodedHours = max(1, try c.decodeIfPresent(Int.self, forKey: .estimatedHours) ?? 12)
        estimatedHours = decodedHours
        let rawUnits = try c.decodeIfPresent([RawKnowledgeUnit].self, forKey: .knowledgeUnits) ?? []
        let perUnitXP = max(12, min(40, (decodedHours * 10) / max(1, rawUnits.count)))
        let defaultRef = !canonicalTextbooks.isEmpty ? canonicalTextbooks.joined(separator: " ｜ ") : (!decodedCN.isEmpty ? decodedCN : (!decodedGL.isEmpty ? decodedGL : subtitle))
        var resolvedUnits: [TechTreeKnowledgeUnit] = []
        resolvedUnits.reserveCapacity(rawUnits.count)
        for (idx, item) in rawUnits.enumerated() {
            switch item {
            case .object(let unit):
                resolvedUnits.append(unit)
            case .compactTitle(let unitTitle):
                resolvedUnits.append(
                    TechTreeKnowledgeUnit(
                        id: "\(id).u\(idx + 1)",
                        title: unitTitle,
                        textbookRef: defaultRef,
                        xp: perUnitXP
                    )
                )
            }
        }
        knowledgeUnits = resolvedUnits
        prerequisiteIDs = try c.decodeIfPresent([String].self, forKey: .prerequisiteIDs) ?? []
        isMilestone = try c.decodeIfPresent(Bool.self, forKey: .isMilestone) ?? false
        let decodedApex = try c.decodeIfPresent(Bool.self, forKey: .isDirectionApex) ?? false
        let decodedHint = try c.decodeIfPresent(String.self, forKey: .apexOpenProblemHint) ?? ""
        let decodedVoid = try c.decodeIfPresent(String.self, forKey: .frontierVoidTopic)
        let decodedFrontierEdge = try c.decodeIfPresent(Bool.self, forKey: .isTeachableFrontierEdge)
        isDirectionApex = decodedApex
        apexOpenProblemHint = decodedHint
        milestoneEpitaph = try c.decodeIfPresent(String.self, forKey: .milestoneEpitaph) ?? ""
        isTeachableFrontierEdge = decodedFrontierEdge ?? decodedApex
        frontierVoidTopic = (decodedVoid?.isEmpty == false) ? decodedVoid! : decodedHint
        customOrder = try c.decodeIfPresent(Int.self, forKey: .customOrder) ?? 0
    }

    public static func inferDisciplineFallback(
        domain: TechTreeDomain,
        stage: TechTreeTextbookStage,
        subjectTag: String
    ) -> (code: String, discipline: String, direction: String) {
        if stage <= .highSchool {
            return ("K12-\(subjectTag)", domain.shortTitle, "\(domain.shortTitle)基础与先导")
        }
        let codeMap: [TechTreeDomain: String] = [
            .mathematics: "0701",
            .physics: "0702",
            .chemistry: "0703",
            .astronomy: "0704",
            .earthScience: "0705",
            .biology: "0710",
            .neuroscience: "0710N",
            .medicine: "1002",
            .agricultureFood: "0901",
            .computerScience: "0812",
            .aiData: "0811A",
            .electricalEngineering: "0808",
            .mechanicalAerospace: "0802",
            .materialsChemicalEng: "0805",
            .civilArchitectureEnv: "0814",
            .economics: "0201",
            .managementFinance: "1202",
            .law: "0301",
            .politicsSociology: "0302",
            .psychologyEducation: "0402",
            .linguisticsLiterature: "0501",
            .historyArchaeology: "0602",
            .philosophyLogic: "0101",
            .artsDesign: "1301"
        ]
        return (codeMap[domain] ?? "0000", domain.shortTitle, "\(domain.shortTitle)核心分支")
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
    public let subfields: [TechTreeSubfieldSpec]
    public let createdAt: Date

    private let nodesByID: [String: TechTreeNode]
    private let subfieldsByID: [String: TechTreeSubfieldSpec]
    private let subfieldsByDomain: [TechTreeDomain: [TechTreeSubfieldSpec]]
    private let childrenIDsByID: [String: [String]]
    private let nodesByDomainIndex: [TechTreeDomain: [TechTreeNode]]
    private let nodesBySubfieldIndex: [String: [TechTreeNode]]
    private let k12NodesCache: [TechTreeNode]

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, sourceFormat, revision, nodes, subfields, createdAt
    }

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        sourceFormat: String = "built-in",
        revision: Int = 1,
        nodes: [TechTreeNode],
        subfields: [TechTreeSubfieldSpec] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.sourceFormat = sourceFormat
        self.revision = max(1, revision)
        self.nodes = nodes
        self.subfields = subfields
        self.createdAt = createdAt

        let idx = Self.buildGraphIndices(nodes: nodes, subfields: subfields)
        self.nodesByID = idx.nodesByID
        self.subfieldsByID = idx.subfieldsByID
        self.subfieldsByDomain = idx.subfieldsByDomain
        self.childrenIDsByID = idx.childrenIDsByID
        self.nodesByDomainIndex = idx.nodesByDomain
        self.nodesBySubfieldIndex = idx.nodesBySubfield
        self.k12NodesCache = idx.k12Nodes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let title = try c.decode(String.self, forKey: .title)
        let subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        let sourceFormat = try c.decodeIfPresent(String.self, forKey: .sourceFormat) ?? "built-in"
        let revision = max(1, try c.decodeIfPresent(Int.self, forKey: .revision) ?? 1)
        let nodes = try c.decode([TechTreeNode].self, forKey: .nodes)
        let subfields = try c.decodeIfPresent([TechTreeSubfieldSpec].self, forKey: .subfields) ?? []
        let createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        self.init(
            id: id,
            title: title,
            subtitle: subtitle,
            sourceFormat: sourceFormat,
            revision: revision,
            nodes: nodes,
            subfields: subfields,
            createdAt: createdAt
        )
    }

    public static func == (lhs: TechTreeGraph, rhs: TechTreeGraph) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.subtitle == rhs.subtitle
            && lhs.sourceFormat == rhs.sourceFormat
            && lhs.revision == rhs.revision
            && lhs.nodes == rhs.nodes
            && lhs.subfields == rhs.subfields
            && lhs.createdAt == rhs.createdAt
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
        hasher.combine(subtitle)
        hasher.combine(sourceFormat)
        hasher.combine(revision)
        hasher.combine(nodes)
        hasher.combine(subfields)
        hasher.combine(createdAt)
    }

    private static func buildGraphIndices(
        nodes: [TechTreeNode],
        subfields: [TechTreeSubfieldSpec]
    ) -> (
        nodesByID: [String: TechTreeNode],
        subfieldsByID: [String: TechTreeSubfieldSpec],
        subfieldsByDomain: [TechTreeDomain: [TechTreeSubfieldSpec]],
        childrenIDsByID: [String: [String]],
        nodesByDomain: [TechTreeDomain: [TechTreeNode]],
        nodesBySubfield: [String: [TechTreeNode]],
        k12Nodes: [TechTreeNode]
    ) {
        var nMap: [String: TechTreeNode] = [:]
        nMap.reserveCapacity(nodes.count)
        var byDom: [TechTreeDomain: [TechTreeNode]] = [:]
        var bySF: [String: [TechTreeNode]] = [:]
        var k12: [TechTreeNode] = []

        for n in nodes {
            nMap[n.id] = n
            byDom[n.domain, default: []].append(n)
            if !n.subfieldID.isEmpty {
                bySF[n.subfieldID, default: []].append(n)
            }
            if n.stage <= .highSchool {
                k12.append(n)
            }
        }

        var sfMap: [String: TechTreeSubfieldSpec] = [:]
        sfMap.reserveCapacity(subfields.count)
        var sfByDom: [TechTreeDomain: [TechTreeSubfieldSpec]] = [:]
        for sf in subfields {
            sfMap[sf.id] = sf
            sfByDom[sf.discipline, default: []].append(sf)
        }
        for dom in sfByDom.keys {
            sfByDom[dom]?.sort { $0.order < $1.order }
        }

        var rawChildren: [String: [TechTreeNode]] = [:]
        for n in nodes {
            for prereq in Set(n.prerequisiteIDs) {
                rawChildren[prereq, default: []].append(n)
            }
        }
        var cIDs: [String: [String]] = [:]
        cIDs.reserveCapacity(rawChildren.count)
        for (pid, kids) in rawChildren {
            cIDs[pid] = kids.sorted { lhs, rhs in
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }.map(\.id)
        }

        return (nMap, sfMap, sfByDom, cIDs, byDom, bySF, k12)
    }

    public func node(for id: String) -> TechTreeNode? {
        nodesByID[id]
    }

    public func subfield(for id: String) -> TechTreeSubfieldSpec? {
        subfieldsByID[id]
    }

    public func subfields(for discipline: TechTreeDomain) -> [TechTreeSubfieldSpec] {
        subfieldsByDomain[discipline] ?? []
    }

    public func nodes(in domain: TechTreeDomain) -> [TechTreeNode] {
        nodesByDomainIndex[domain] ?? []
    }

    public func nodes(inSubfield subfieldID: String) -> [TechTreeNode] {
        nodesBySubfieldIndex[subfieldID] ?? []
    }

    public func k12Nodes() -> [TechTreeNode] {
        k12NodesCache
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

    /// 获取指定节点的直接下一步节点 ID 列表（稳定排序，O(1) 查表）。
    public func nextStepIDs(for nodeID: String) -> [String] {
        childrenIDsByID[nodeID] ?? []
    }

    /// 获取指定节点的直接下一步节点列表（按层级、领域、自定义顺序与标题稳定排序）。
    public func nextStepNodes(for nodeID: String) -> [TechTreeNode] {
        (childrenIDsByID[nodeID] ?? []).compactMap { nodesByID[$0] }
    }

    /// 计算节点在给定掌握集合与学习中集合下的解锁状态。
    public func unlockState(
        for nodeID: String,
        masteredIDs: Set<String>,
        inProgressIDs: Set<String>
    ) -> TechTreeNodeStatus {
        guard let target = nodesByID[nodeID] else {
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

    /// 追溯指定节点的全部上游前置祖先 ID（不含自身，带防环保护，使用 O(1) 节点索引）。
    public func ancestors(of nodeID: String) -> [String] {
        guard let start = nodesByID[nodeID] else { return [] }

        var visited = Set<String>([nodeID])
        var queue = start.prerequisiteIDs
        var result: [String] = []
        var cursor = 0

        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            guard visited.insert(current).inserted else { continue }
            result.append(current)
            if let prereqNode = nodesByID[current] {
                queue.append(contentsOf: prereqNode.prerequisiteIDs)
            }
        }
        return result
    }

    /// 追溯指定节点的全部下游后继节点 ID（不含自身，带防环保护，使用 O(1) 子节点索引）。
    public func descendants(of nodeID: String) -> [String] {
        guard nodesByID[nodeID] != nil else { return [] }

        var visited = Set<String>([nodeID])
        var queue = childrenIDsByID[nodeID] ?? []
        var result: [String] = []
        var cursor = 0

        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            guard visited.insert(current).inserted else { continue }
            result.append(current)
            queue.append(contentsOf: childrenIDsByID[current] ?? [])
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

    /// 返回每个节点的度数与跨域连接数（使用 O(1) 节点索引）。
    public func nodeDegreeStats() -> [String: (inDeg: Int, outDeg: Int, crossDomainLinks: Int)] {
        var stats: [String: (inDeg: Int, outDeg: Int, crossDomainLinks: Int)] = [:]
        stats.reserveCapacity(nodes.count)
        for n in nodes {
            stats[n.id] = (0, 0, 0)
        }
        for n in nodes {
            let uniq = Set(n.prerequisiteIDs)
            for p in uniq where nodesByID[p] != nil {
                let isCross = nodesByID[p]?.domain != n.domain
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

/// 跨学科前置显影策略：默认直接先修 + 核心 1 跳跨学科前置（清爽不臃肿），可选完整传递闭包。
public enum TechTreePrereqVisibilityPolicy: String, CaseIterable, Codable, Hashable, Sendable {
    case coreOneHop = "core_one_hop"
    case fullClosure = "full_closure"
}

/// 技能树双视图模式：纵梯视图与同心圆视图。
public enum TechTreeDisplayMode: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case verticalLadder = "vertical_ladder"
    case concentricRing = "concentric_ring"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .verticalLadder: return "纵梯视图"
        case .concentricRing: return "同心圆视图"
        }
    }

    public var symbolName: String {
        switch self {
        case .verticalLadder: return "square.stack.3d.down.right"
        case .concentricRing: return "circle.circle"
        }
    }
}

/// 多技能树画布中每棵技能树的角色定位。
public enum TechTreeTreeRole: String, Codable, Hashable, Sendable {
    case primaryMajor = "primary_major"
    case prerequisiteWing = "prerequisite_wing"
    case learnedWing = "learned_wing"
}

/// 多技能树对称排布所在方位（主树固定居中，先修伴随树向左对称展开，已学伴随树向右对称展开）。
public enum TechTreeWingSide: String, Codable, Hashable, Sendable {
    case center = "center"
    case left = "left"
    case right = "right"
}

/// 多技能树画布单棵技能树分栏/扇区元数据。
public struct TechTreeSkillTreeColumnSpec: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let domain: TechTreeDomain
    public let role: TechTreeTreeRole
    public let wingSide: TechTreeWingSide
    public let nodeIDs: [String]
    public let masteredCount: Int
    public let inProgressCount: Int
    public let totalCount: Int

    public init(
        id: String,
        title: String,
        domain: TechTreeDomain,
        role: TechTreeTreeRole,
        wingSide: TechTreeWingSide,
        nodeIDs: [String],
        masteredCount: Int,
        inProgressCount: Int,
        totalCount: Int
    ) {
        self.id = id
        self.title = title
        self.domain = domain
        self.role = role
        self.wingSide = wingSide
        self.nodeIDs = nodeIDs
        self.masteredCount = masteredCount
        self.inProgressCount = inProgressCount
        self.totalCount = totalCount
    }
}

/// 学习者个人学籍档案（记录基础前置已修课、所选人类专业、专精研究方向及多树视图偏好）。
public struct TechTreeLearnerProfile: Codable, Equatable, Hashable, Sendable {
    public var hasCompletedOnboarding: Bool
    public var claimedK12NodeIDs: Set<String>
    public var selectedMajorIDs: [String]
    public var selectedSpecializationIDs: [String]
    public var collapseMasteredFoundation: Bool
    public var prereqPolicy: TechTreePrereqVisibilityPolicy
    public var preferredDisplayMode: TechTreeDisplayMode

    private enum CodingKeys: String, CodingKey {
        case hasCompletedOnboarding, claimedK12NodeIDs, selectedMajorIDs, selectedSpecializationIDs, collapseMasteredFoundation, prereqPolicy, preferredDisplayMode
    }

    public init(
        hasCompletedOnboarding: Bool = false,
        claimedK12NodeIDs: Set<String> = [],
        selectedMajorIDs: [String] = [],
        selectedSpecializationIDs: [String] = [],
        collapseMasteredFoundation: Bool = true,
        prereqPolicy: TechTreePrereqVisibilityPolicy = .coreOneHop,
        preferredDisplayMode: TechTreeDisplayMode = .verticalLadder
    ) {
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.claimedK12NodeIDs = claimedK12NodeIDs
        self.selectedMajorIDs = selectedMajorIDs
        self.selectedSpecializationIDs = selectedSpecializationIDs
        self.collapseMasteredFoundation = collapseMasteredFoundation
        self.prereqPolicy = prereqPolicy
        self.preferredDisplayMode = preferredDisplayMode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        claimedK12NodeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .claimedK12NodeIDs) ?? []
        selectedMajorIDs = try c.decodeIfPresent([String].self, forKey: .selectedMajorIDs) ?? []
        selectedSpecializationIDs = try c.decodeIfPresent([String].self, forKey: .selectedSpecializationIDs) ?? []
        collapseMasteredFoundation = try c.decodeIfPresent(Bool.self, forKey: .collapseMasteredFoundation) ?? true
        prereqPolicy = try c.decodeIfPresent(TechTreePrereqVisibilityPolicy.self, forKey: .prereqPolicy) ?? .coreOneHop
        preferredDisplayMode = try c.decodeIfPresent(TechTreeDisplayMode.self, forKey: .preferredDisplayMode) ?? .verticalLadder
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
    public var learnerProfile: TechTreeLearnerProfile
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case graphID, masteredNodeIDs, inProgressNodeIDs, bookmarkedGoalNodeIDs, personalNotes, completedUnitIDsByNode, customUnitsByNode, lastReviewedAtByNode, loggedMinutesByNode, learnerProfile, updatedAt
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
        learnerProfile: TechTreeLearnerProfile = TechTreeLearnerProfile(),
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
        self.learnerProfile = learnerProfile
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
        learnerProfile = try c.decodeIfPresent(TechTreeLearnerProfile.self, forKey: .learnerProfile) ?? TechTreeLearnerProfile()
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
        computeQuantifiedMetrics(for: nodes, progress: progress)
    }

    /// 针对指定可见子图（迷雾显影后节点集）计算精准量化学习进展与等级。
    public func computeQuantifiedMetrics(
        for subsetNodes: [TechTreeNode],
        progress: TechTreeProgressState
    ) -> TechTreeQuantifiedMetrics {
        let totalNodes = subsetNodes.count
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
        for n in subsetNodes {
            for p in Set(n.prerequisiteIDs) {
                outgoingCounts[p, default: 0] += 1
            }
        }

        for node in subsetNodes {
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

            if node.stage >= .undergraduate || !subfields.isEmpty {
                let dirKey = node.subfieldID.isEmpty ? "\(node.domain.rawValue)::\(node.researchDirection)" : node.subfieldID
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

    /// 学科关键节点科学本质寄语（覆盖全部 24 大学科）。
    public static func defaultSingularityQuote(for node: TechTreeNode) -> String {
        if !node.milestoneEpitaph.isEmpty { return node.milestoneEpitaph }
        switch node.domain {
        case .mathematics:
            return "无穷小、极限与抽象结构在这里收束为通用语言——所有定量科学与计算系统的根基都坐落于此。"
        case .physics:
            return "对称性、守恒律与最小作用量贯穿尺度；宏观经典直觉在这里被量子场与时空曲率重构。"
        case .chemistry:
            return "从价键轨道、热力学势垒到动态反应机理，物质转化的全部规律在分子尺度接上了齿轮。"
        case .astronomy:
            return "核聚变、引力塌缩与宇宙膨胀共同书写着从恒星演化到原初微波背景的尺度史诗。"
        case .earthScience:
            return "地幔对流、板块俯冲与海气耦合以千万年和秒为双钟表，维持着行星表层的动态平衡。"
        case .biology:
            return "中心法则、代谢网络与自然选择演化共同解释了生命如何在熵增宇宙里自我复制与分化。"
        case .neuroscience:
            return "离子通道的毫秒脉冲与大规模突触可塑性一起，把物理电信号编织成感知、记忆与意识基础。"
        case .medicine:
            return "从分子病理机制、免疫应答平衡到循证临床决策，认识疾病与守护生命的防线在这里打通。"
        case .agricultureFood:
            return "光照合成、土壤微生态与遗传育种连成一张生命支持网，支撑人类生存所需的物质循环。"
        case .computerScience:
            return "在图灵可计算边界与晶体管开关之间，形式语言、算法复杂度与并发架构建起了精密计算世界。"
        case .aiData:
            return "高维统计推断、表征优化与反馈控制交汇成自主学习框架，在不确定性环境中完成近似理性决策。"
        case .electricalEngineering:
            return "麦克斯韦波导、模拟反馈与香农信道编码一起，解决了能量与比特在高噪声媒介中的可靠传输。"
        case .mechanicalAerospace:
            return "连续体应力、流体边界层与控制推力共同决定人造装置如何在极端机械与气动载荷下稳定服役。"
        case .materialsChemicalEng:
            return "原子微缺陷、相变动力学与传递过程耦合起来，让你学会按需设计结构强度与电光功能材料。"
        case .civilArchitectureEnv:
            return "静定超静定骨架、水土渗流力学与生态承载力协同平衡，塑造出安全耐久的人居建造体系。"
        case .economics:
            return "稀缺性、激励相容、一般均衡与因果识别串成解释框架，看清市场表象背后的制度逻辑。"
        case .managementFinance:
            return "跨期贴现、无套利定价与组织激励把风险度量与资源配置变成可精确建模的决策科学。"
        case .law:
            return "在权利界定、程序正义与法益衡平之间，成文法与判例传统构建起复杂社会的冲突解决尺度。"
        case .politicsSociology:
            return "你学会区分应然价值与制度实际运行机制，拥有剖析集体行动、分层结构与国际秩序的分析尺度。"
        case .psychologyEducation:
            return "实验设计、心理测量与学习迁移模型把内隐认知活动转化成可检验的行为科学与教育规律。"
        case .linguisticsLiterature:
            return "音系句法规则与跨越时空的文学传统交织，为你提供了透视人类符号意义构造的清晰坐标。"
        case .historyArchaeology:
            return "田野器物地层与文献考据互证，揭示长时段社会经济与制度变迁中真实可考的因果脉络。"
        case .philosophyLogic:
            return "形式推理严密性与存在论、认识论的根本追问并立，为你标出科学公理之外的概念地基。"
        case .artsDesign:
            return "造型比例、声学和声规律与材料媒介约束彼此呼应，在秩序与感知张力之间完成创造性表达。"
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

        // 3) 第三重：研究方向 / 子星域登顶（已修毕〔方向名〕可授之学）
        let prevCompletedDirs = Set(previousMetrics.directionBreakdowns.filter(\.isCompleted).map(\.id))
        if let completedDir = nextMetrics.directionBreakdowns.first(where: { $0.isCompleted && !prevCompletedDirs.contains($0.id) }) {
            let dirNodes = nodes.filter {
                $0.domain == completedDir.domain
                    && ($0.subfieldID == completedDir.id || $0.researchDirection == completedDir.researchDirection)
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

// MARK: - 量化教学迷雾显影投影引擎（Visible Subgraph Projection）

/// 可见子图有向边模型。
public struct TechTreeVisibleEdge: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(from)->\(to)" }
    public let from: String
    public let to: String

    public init(from: String, to: String) {
        self.from = from
        self.to = to
    }
}

/// 迷雾技能树中节点承载的教学职责角色。
public enum TechTreeVisibleNodeRole: String, Codable, Equatable, Hashable, Sendable {
    /// 已掌握的基础学段或过往已修知识点
    case foundationMastered = "foundation_mastered"
    /// 所选专业/专精从迷雾自动拉出的前置依赖节点（常跨学科）
    case prereqBridge = "prereq_bridge"
    /// 当前选中大学专业的本科核心/专业阶层节点
    case majorCore = "major_core"
    /// 本科达标后选定的高阶研究方向专精节点
    case specialization = "specialization"

    public var badgeTitle: String {
        switch self {
        case .foundationMastered: return "已修基石"
        case .prereqBridge: return "先修前置"
        case .majorCore: return "专业本科"
        case .specialization: return "方向专精"
        }
    }
}

/// 单个大学专业当前本科修习与专精解锁态势。
public struct TechTreeMajorProgressionSummary: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { major.id }
    public let major: TechTreeMajorSpec
    public let totalNodes: Int
    public let masteredNodes: Int
    public let progressRatio: Double
    public let isSpecializationUnlocked: Bool
    public let isUndergraduateComplete: Bool
    public let remainingNodesToUnlockSpec: Int
}

/// 严格按用户个人学籍档案、已掌握节点与晋升门槛投影出的多技能树子图（居中主树 + 左翼先修 + 右翼已学）。
public struct TechTreeVisibilityProjection: Equatable, Hashable, Sendable {
    public let visibleNodes: [TechTreeNode]
    public let visibleNodeIDs: Set<String>
    public let visibleEdges: [TechTreeVisibleEdge]
    public let roleByNodeID: [String: TechTreeVisibleNodeRole]
    public let prereqBridgeSourceDomainByNodeID: [String: TechTreeDomain]
    public let collapsedFoundationNodeIDs: Set<String>
    public let displayedCanvasNodes: [TechTreeNode]
    public let majorProgressions: [TechTreeMajorProgressionSummary]
    public let canUnlockAnySpecialization: Bool
    public let availableSpecializationSpecs: [TechTreeSubfieldSpec]
    public let visibleMetrics: TechTreeQuantifiedMetrics
    public let primaryTreeColumn: TechTreeSkillTreeColumnSpec?
    public let companionTreeColumns: [TechTreeSkillTreeColumnSpec]
    public let treeIDByNodeID: [String: String]

    public init(
        visibleNodes: [TechTreeNode],
        visibleNodeIDs: Set<String>,
        visibleEdges: [TechTreeVisibleEdge],
        roleByNodeID: [String: TechTreeVisibleNodeRole],
        prereqBridgeSourceDomainByNodeID: [String: TechTreeDomain],
        collapsedFoundationNodeIDs: Set<String>,
        displayedCanvasNodes: [TechTreeNode],
        majorProgressions: [TechTreeMajorProgressionSummary],
        canUnlockAnySpecialization: Bool,
        availableSpecializationSpecs: [TechTreeSubfieldSpec],
        visibleMetrics: TechTreeQuantifiedMetrics,
        primaryTreeColumn: TechTreeSkillTreeColumnSpec? = nil,
        companionTreeColumns: [TechTreeSkillTreeColumnSpec] = [],
        treeIDByNodeID: [String: String] = [:]
    ) {
        self.visibleNodes = visibleNodes
        self.visibleNodeIDs = visibleNodeIDs
        self.visibleEdges = visibleEdges
        self.roleByNodeID = roleByNodeID
        self.prereqBridgeSourceDomainByNodeID = prereqBridgeSourceDomainByNodeID
        self.collapsedFoundationNodeIDs = collapsedFoundationNodeIDs
        self.displayedCanvasNodes = displayedCanvasNodes
        self.majorProgressions = majorProgressions
        self.canUnlockAnySpecialization = canUnlockAnySpecialization
        self.availableSpecializationSpecs = availableSpecializationSpecs
        self.visibleMetrics = visibleMetrics
        self.primaryTreeColumn = primaryTreeColumn
        self.companionTreeColumns = companionTreeColumns
        self.treeIDByNodeID = treeIDByNodeID
    }

    public var hasHigherSelection: Bool {
        !majorProgressions.isEmpty
    }

    public var primaryMajorProgression: TechTreeMajorProgressionSummary? {
        majorProgressions.first
    }

    /// 按对称排布顺序返回全部可见技能树：左翼先修树 -> 居中主树 -> 右翼已学树。
    public var orderedTreeColumns: [TechTreeSkillTreeColumnSpec] {
        let left = companionTreeColumns.filter { $0.wingSide == .left }
        let right = companionTreeColumns.filter { $0.wingSide == .right }
        if let primaryTreeColumn {
            return left + [primaryTreeColumn] + right
        }
        return left + right
    }

    public static let empty = TechTreeVisibilityProjection(
        visibleNodes: [],
        visibleNodeIDs: [],
        visibleEdges: [],
        roleByNodeID: [:],
        prereqBridgeSourceDomainByNodeID: [:],
        collapsedFoundationNodeIDs: [],
        displayedCanvasNodes: [],
        majorProgressions: [],
        canUnlockAnySpecialization: false,
        availableSpecializationSpecs: [],
        visibleMetrics: TechTreeGraph(id: "empty", title: "", nodes: []).computeQuantifiedMetrics(
            for: [],
            progress: TechTreeProgressState(graphID: "empty")
        ),
        primaryTreeColumn: nil,
        companionTreeColumns: [],
        treeIDByNodeID: [:]
    )
}

extension TechTreeGraph {
    /// 按严格「迷雾显影 + 多树对称伴随」原则生成个人可见技能树子图（使用 $O(1)$ 预索引，零全量扫描）：
    /// 1. 居中主技能树：当前主修专业 Stage 3 + 已解锁选修专精 Stage 4 + 主域先修骨架；
    /// 2. 左侧先修伴随树：跨学科先修支撑节点按 `TechTreeDomain` 分组（至多 3 棵，按连接强度排序）；
    /// 3. 右侧已学伴随树：其余学科中已有掌握或研习中节点及其直接已解锁后续（至多 3 棵）；
    /// 4. 未选专业且无高阶学习时，严格仅显示 `masteredNodeIDs`，绝不泄露未掌握高阶课程。
    public func projectVisibleSubgraph(
        profile: TechTreeLearnerProfile,
        progress: TechTreeProgressState,
        majorCatalog: TechTreeMajorCatalog
    ) -> TechTreeVisibilityProjection {
        let masteredSet = progress.masteredNodeIDs.filter { nodesByID[$0] != nil }
        let inProgressSet = progress.inProgressNodeIDs.filter { nodesByID[$0] != nil && !masteredSet.contains($0) }

        let selectedMajors = profile.selectedMajorIDs.compactMap { majorCatalog.major(for: $0) }
        var majorNodeIDs = Set<String>()
        var majorProgressions: [TechTreeMajorProgressionSummary] = []
        var allowedDirIDSet = Set<String>()

        for major in selectedMajors {
            let validUG = major.undergraduateNodeIDs.filter { nodesByID[$0] != nil }
            let ugSet = Set(validUG)
            majorNodeIDs.formUnion(ugSet)

            let doneCount = ugSet.filter { masteredSet.contains($0) }.count
            let totalCount = ugSet.count
            let ratio = totalCount > 0 ? Double(doneCount) / Double(totalCount) : 0
            let unlockThreshold = totalCount > 0 ? Int((Double(totalCount) * 0.80).rounded(.up)) : 0
            let ratioUnlocked = totalCount > 0 && (ratio >= 0.80 || doneCount >= unlockThreshold)

            var prereqReadyDirs = Set<String>()
            for dirID in major.unlockableDirectionIDs {
                let dirStage4 = nodes(inSubfield: dirID).filter { $0.stage == .graduateResearch }
                guard !dirStage4.isEmpty else { continue }
                let requiredS3Prereqs = Set(dirStage4.flatMap(\.prerequisiteIDs)).filter {
                    if let pn = nodesByID[$0] { return pn.stage <= .undergraduate }
                    return false
                }
                if !requiredS3Prereqs.isEmpty && requiredS3Prereqs.isSubset(of: masteredSet) {
                    prereqReadyDirs.insert(dirID)
                }
            }

            let unlocked = ratioUnlocked || !prereqReadyDirs.isEmpty
            if ratioUnlocked {
                allowedDirIDSet.formUnion(major.unlockableDirectionIDs)
            } else {
                allowedDirIDSet.formUnion(prereqReadyDirs)
            }

            majorProgressions.append(
                TechTreeMajorProgressionSummary(
                    major: major,
                    totalNodes: totalCount,
                    masteredNodes: doneCount,
                    progressRatio: ratio,
                    isSpecializationUnlocked: unlocked,
                    isUndergraduateComplete: totalCount > 0 && doneCount >= totalCount,
                    remainingNodesToUnlockSpec: max(0, unlockThreshold - doneCount)
                )
            )
        }

        let selectedSpecIDs = Set(profile.selectedSpecializationIDs).intersection(allowedDirIDSet)
        var specNodeIDs = Set<String>()
        for dirID in selectedSpecIDs {
            for n in nodes(inSubfield: dirID) where n.stage == .graduateResearch {
                specNodeIDs.insert(n.id)
            }
        }

        let higherSeed = majorNodeIDs.union(specNodeIDs)
        var prereqBridgeIDs = Set<String>()
        if !higherSeed.isEmpty {
            switch profile.prereqPolicy {
            case .coreOneHop:
                var directPrereqs = Set<String>()
                for sid in higherSeed {
                    for pid in nodesByID[sid]?.prerequisiteIDs ?? [] where nodesByID[pid] != nil {
                        directPrereqs.insert(pid)
                    }
                }
                for sid in specNodeIDs {
                    for aid in ancestors(of: sid) {
                        if let an = nodesByID[aid], an.stage == .graduateResearch, selectedSpecIDs.contains(an.subfieldID) {
                            directPrereqs.insert(aid)
                        }
                    }
                }
                prereqBridgeIDs = directPrereqs.subtracting(higherSeed)
            case .fullClosure:
                var closure = Set<String>()
                for sid in higherSeed {
                    closure.formUnion(ancestors(of: sid))
                }
                prereqBridgeIDs = closure.subtracting(higherSeed)
            }
        }

        let effectiveInProgress = higherSeed.isEmpty ? Set<String>() : inProgressSet

        let primaryDomain: TechTreeDomain = {
            if let majorDom = selectedMajors.first?.primaryDomain {
                return majorDom
            }
            var counts: [TechTreeDomain: Int] = [:]
            for nid in masteredSet {
                if let dom = nodesByID[nid]?.domain {
                    counts[dom, default: 0] += 1
                }
            }
            return counts.max(by: { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value < rhs.value }
                return lhs.key.sortIndex > rhs.key.sortIndex
            })?.key ?? .mathematics
        }()

        // 统计左侧跨学科先修域（按跨入主树的连接数量降序，至多取前 3 域）
        var prereqLinksByDomain: [TechTreeDomain: Int] = [:]
        var prereqNodesByDomain: [TechTreeDomain: Set<String>] = [:]
        if !higherSeed.isEmpty {
            for pid in prereqBridgeIDs {
                guard let pn = nodesByID[pid], pn.domain != primaryDomain else { continue }
                prereqNodesByDomain[pn.domain, default: []].insert(pid)
                let linksIntoPrimary = (childrenIDsByID[pid] ?? []).filter { higherSeed.contains($0) }.count
                prereqLinksByDomain[pn.domain, default: 0] += max(1, linksIntoPrimary)
            }
        }
        let leftPrereqDomains = prereqLinksByDomain
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                let lCount = prereqNodesByDomain[lhs.key]?.count ?? 0
                let rCount = prereqNodesByDomain[rhs.key]?.count ?? 0
                if lCount != rCount { return lCount > rCount }
                return lhs.key.sortIndex < rhs.key.sortIndex
            }
            .prefix(3)
            .map(\.key)
        let leftDomainSet = Set(leftPrereqDomains)

        // 统计右侧已学/研习中伴随域（排除主域与左翼先修域，按已学+研习数量降序取前 3 域）
        var learnedScoreByDomain: [TechTreeDomain: Int] = [:]
        var learnedSeedsByDomain: [TechTreeDomain: Set<String>] = [:]
        for nid in masteredSet.union(effectiveInProgress) {
            guard let nd = nodesByID[nid] else { continue }
            guard nd.domain != primaryDomain, !leftDomainSet.contains(nd.domain) else { continue }
            if higherSeed.isEmpty || nd.stage >= .undergraduate || effectiveInProgress.contains(nid) {
                learnedSeedsByDomain[nd.domain, default: []].insert(nid)
                learnedScoreByDomain[nd.domain, default: 0] += effectiveInProgress.contains(nid) ? 3 : 2
            }
        }
        let rightLearnedDomains = learnedScoreByDomain
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key.sortIndex < rhs.key.sortIndex
            }
            .prefix(3)
            .map(\.key)

        var rightWingExtraNodes = Set<String>()
        var rightWingNodesByDomain: [TechTreeDomain: Set<String>] = [:]
        for dom in rightLearnedDomains {
            let seeds = learnedSeedsByDomain[dom] ?? []
            var bucket = seeds
            let hasHigherSeedInDomain = seeds.contains {
                let st = nodesByID[$0]?.stage ?? .elementary
                return st >= .undergraduate
            }
            if !higherSeed.isEmpty && hasHigherSeedInDomain {
                // 仅当用户在伴随域已进入大学及以上阶段时，展开至多 4 个直接已解锁同域下一步（体现清晰虚线待修对比）
                var added = 0
                for sid in seeds where bucket.count < 10 && added < 4 {
                    for cid in (childrenIDsByID[sid] ?? []) {
                        guard let cn = nodesByID[cid],
                              cn.domain == dom,
                              cn.stage == .undergraduate,
                              !bucket.contains(cid) else { continue }
                        let prereqsMet = cn.prerequisiteIDs.allSatisfy { masteredSet.contains($0) }
                        if prereqsMet || effectiveInProgress.contains(cid) {
                            bucket.insert(cid)
                            rightWingExtraNodes.insert(cid)
                            added += 1
                            if bucket.count >= 10 || added >= 4 { break }
                        }
                    }
                }
            }
            rightWingNodesByDomain[dom] = bucket
        }

        let visibleSet = masteredSet
            .union(effectiveInProgress)
            .union(majorNodeIDs)
            .union(specNodeIDs)
            .union(prereqBridgeIDs)
            .union(rightWingExtraNodes)
        let visibleNodes = nodes.filter { visibleSet.contains($0.id) }

        var roleByID: [String: TechTreeVisibleNodeRole] = [:]
        var bridgeDomainByID: [String: TechTreeDomain] = [:]
        for node in visibleNodes {
            if specNodeIDs.contains(node.id) {
                roleByID[node.id] = .specialization
            } else if majorNodeIDs.contains(node.id) {
                roleByID[node.id] = .majorCore
            } else if prereqBridgeIDs.contains(node.id) {
                roleByID[node.id] = .prereqBridge
                if !masteredSet.contains(node.id) {
                    bridgeDomainByID[node.id] = node.domain
                }
            } else {
                roleByID[node.id] = .foundationMastered
            }
        }

        var visibleEdges: [TechTreeVisibleEdge] = []
        var seenEdges = Set<String>()
        for node in visibleNodes {
            for pid in node.prerequisiteIDs where visibleSet.contains(pid) {
                let key = "\(pid)->\(node.id)"
                if seenEdges.insert(key).inserted {
                    visibleEdges.append(TechTreeVisibleEdge(from: pid, to: node.id))
                }
            }
        }

        // 若开启「折叠已修基础层」且已选定专业，仅收纳已掌握且不参与当前主/先修/高阶伴随树的基础通识节点（保留研习中及高阶伴随树）
        var collapsedFoundationIDs = Set<String>()
        if profile.collapseMasteredFoundation && !higherSeed.isEmpty {
            for node in visibleNodes
            where masteredSet.contains(node.id)
                && node.stage <= .highSchool
                && !higherSeed.contains(node.id)
                && !prereqBridgeIDs.contains(node.id)
                && !rightWingExtraNodes.contains(node.id) {
                collapsedFoundationIDs.insert(node.id)
            }
        }
        let displayedCanvasNodes = visibleNodes.filter { !collapsedFoundationIDs.contains($0.id) }

        // 将所有画布节点分配到：左翼先修树 / 居中主技能树 / 右翼已学伴随树
        let primaryTreeID = "tree.primary.\(selectedMajors.first?.id ?? primaryDomain.rawValue)"
        var treeIDByNodeID: [String: String] = [:]
        var nodesByTreeID: [String: [String]] = [:]

        for dom in leftPrereqDomains {
            nodesByTreeID["tree.prereq.\(dom.rawValue)"] = []
        }
        nodesByTreeID[primaryTreeID] = []
        for dom in rightLearnedDomains {
            nodesByTreeID["tree.learned.\(dom.rawValue)"] = []
        }

        for node in displayedCanvasNodes {
            let tid: String
            if higherSeed.contains(node.id) || node.domain == primaryDomain {
                tid = primaryTreeID
            } else if leftDomainSet.contains(node.domain) && (prereqNodesByDomain[node.domain]?.contains(node.id) == true || prereqBridgeIDs.contains(node.id)) {
                tid = "tree.prereq.\(node.domain.rawValue)"
            } else if let rSet = rightWingNodesByDomain[node.domain], rSet.contains(node.id) {
                tid = "tree.learned.\(node.domain.rawValue)"
            } else if leftDomainSet.contains(node.domain) {
                tid = "tree.prereq.\(node.domain.rawValue)"
            } else {
                tid = primaryTreeID
            }
            treeIDByNodeID[node.id] = tid
            nodesByTreeID[tid, default: []].append(node.id)
        }

        func makeColumnSpec(
            id: String,
            title: String,
            domain: TechTreeDomain,
            role: TechTreeTreeRole,
            wingSide: TechTreeWingSide
        ) -> TechTreeSkillTreeColumnSpec? {
            let nids = nodesByTreeID[id] ?? []
            guard !nids.isEmpty || role == .primaryMajor else { return nil }
            let mCount = nids.filter { masteredSet.contains($0) }.count
            let ipCount = nids.filter { effectiveInProgress.contains($0) }.count
            return TechTreeSkillTreeColumnSpec(
                id: id,
                title: title,
                domain: domain,
                role: role,
                wingSide: wingSide,
                nodeIDs: nids,
                masteredCount: mCount,
                inProgressCount: ipCount,
                totalCount: nids.count
            )
        }

        let primaryTitle = selectedMajors.first?.title ?? (higherSeed.isEmpty ? "通识基础主脉" : primaryDomain.shortTitle)
        let primaryColumn = makeColumnSpec(
            id: primaryTreeID,
            title: primaryTitle,
            domain: primaryDomain,
            role: .primaryMajor,
            wingSide: .center
        )

        var companions: [TechTreeSkillTreeColumnSpec] = []
        for dom in leftPrereqDomains {
            if let col = makeColumnSpec(
                id: "tree.prereq.\(dom.rawValue)",
                title: "\(dom.shortTitle) · 先修",
                domain: dom,
                role: .prerequisiteWing,
                wingSide: .left
            ) {
                companions.append(col)
            }
        }
        for dom in rightLearnedDomains {
            if let col = makeColumnSpec(
                id: "tree.learned.\(dom.rawValue)",
                title: "\(dom.shortTitle) · 已修",
                domain: dom,
                role: .learnedWing,
                wingSide: .right
            ) {
                companions.append(col)
            }
        }

        let availableSpecSpecs: [TechTreeSubfieldSpec] = allowedDirIDSet
            .compactMap { subfieldsByID[$0] }
            .sorted { lhs, rhs in
                if lhs.discipline != rhs.discipline { return lhs.discipline.sortIndex < rhs.discipline.sortIndex }
                if lhs.order != rhs.order { return lhs.order < rhs.order }
                return lhs.title < rhs.title
            }

        let visibleMetrics = computeQuantifiedMetrics(for: visibleNodes, progress: progress)

        return TechTreeVisibilityProjection(
            visibleNodes: visibleNodes,
            visibleNodeIDs: visibleSet,
            visibleEdges: visibleEdges,
            roleByNodeID: roleByID,
            prereqBridgeSourceDomainByNodeID: bridgeDomainByID,
            collapsedFoundationNodeIDs: collapsedFoundationIDs,
            displayedCanvasNodes: displayedCanvasNodes,
            majorProgressions: majorProgressions,
            canUnlockAnySpecialization: !availableSpecSpecs.isEmpty,
            availableSpecializationSpecs: availableSpecSpecs,
            visibleMetrics: visibleMetrics,
            primaryTreeColumn: primaryColumn,
            companionTreeColumns: companions,
            treeIDByNodeID: treeIDByNodeID
        )
    }
}
