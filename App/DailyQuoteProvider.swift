import Foundation

/// 每日清晨刷新的双语文雅金句（用于首页右侧留白处典藏展示）。
public struct DailyQuoteEntry: Identifiable, Hashable, Sendable {
    public let id: Int
    public let quoteCN: String
    public let quoteEN: String?
    public let author: String
    public let source: String
    public let botanicalNote: String

    public init(
        id: Int,
        quoteCN: String,
        quoteEN: String? = nil,
        author: String,
        source: String,
        botanicalNote: String
    ) {
        self.id = id
        self.quoteCN = quoteCN
        self.quoteEN = quoteEN
        self.author = author
        self.source = source
        self.botanicalNote = botanicalNote
    }
}

public enum DailyQuoteProvider {
    public static let anthology: [DailyQuoteEntry] = [
        DailyQuoteEntry(
            id: 0,
            quoteCN: "一朵向阳葵的弧度里，藏着整座花园对光的耐心与秩序。",
            quoteEN: "In the curve of a single sunflower lies a garden's patient geometry toward light.",
            author: "跃文札记",
            source: "素瓷植物志 · 第一页",
            botanicalNote: "斐波那契叶序 137.5°"
        ),
        DailyQuoteEntry(
            id: 1,
            quoteCN: "我一直认为天堂的模样，应当是一座安静的图书馆。",
            quoteEN: "I have always imagined that Paradise will be a kind of library.",
            author: "豪尔赫·路易斯·博尔赫斯",
            source: "《关于天赐的诗》",
            botanicalNote: "林下静读"
        ),
        DailyQuoteEntry(
            id: 2,
            quoteCN: "万物皆有裂隙，而光照进来的地方，草木自会抽芽。",
            quoteEN: "Every quiet margin leaves room for a second reading.",
            author: "莱昂纳德·科恩 / 诗意化用",
            source: "《光与页边》",
            botanicalNote: "晨露清音"
        ),
        DailyQuoteEntry(
            id: 3,
            quoteCN: "好书是跨越时光与语言迷雾，仍能彼此握手的另一颗心灵。",
            quoteEN: "Reading is a conversation across solitude with the finest minds of every century.",
            author: "勒内·笛卡尔",
            source: "《谈谈方法》",
            botanicalNote: "青瓷映卷"
        ),
        DailyQuoteEntry(
            id: 4,
            quoteCN: "深处种菱浅种稻，不深不浅种荷花。",
            quoteEN: "Plant each thought where its true depth rests.",
            author: "阮元",
            source: "《吴兴杂诗》",
            botanicalNote: "松烟墨浅"
        ),
        DailyQuoteEntry(
            id: 5,
            quoteCN: "耐心面对心中一切未解的段落，总有一天你会活进那个答案。",
            quoteEN: "Live the questions now. Perhaps you will then gradually live along into the answer.",
            author: "赖内·马利亚·里尔克",
            source: "《给青年诗人的信》",
            botanicalNote: "金葵初绽"
        ),
        DailyQuoteEntry(
            id: 6,
            quoteCN: "读书之乐，在于慢下来，听见字句之间微风拂过纸背。",
            quoteEN: "To read well is to linger where a sentence turns like a leaf in morning air.",
            author: "弗吉尼亚·伍尔夫",
            source: "《普通读者》札记",
            botanicalNote: "素宣清风"
        ),
        DailyQuoteEntry(
            id: 7,
            quoteCN: "山中何事？松花酿酒，春水煎茶，与一册未竟之书。",
            quoteEN: "Pine pollen, spring water brewed to tea, and an unhurried page.",
            author: "张可久",
            source: "《人月圆·山中书事》化意",
            botanicalNote: "春水煎茶"
        ),
        DailyQuoteEntry(
            id: 8,
            quoteCN: "当目光在一枚陌生词汇上停驻，世界的边界便随之拓宽半寸。",
            quoteEN: "Every unfamiliar word paused upon widens the map of thought.",
            author: "路德维希·维特根斯坦",
            source: "《哲学研究》启示",
            botanicalNote: "词境消歧"
        ),
        DailyQuoteEntry(
            id: 9,
            quoteCN: "在喧嚣之外保有一方素绿纸页，便是在时间洪流里自筑孤岛。",
            quoteEN: "To keep an unhurried desk is to build a quiet harbour inside busy days.",
            author: "亨利·大卫·梭罗",
            source: "《瓦尔登湖 · 阅读篇》",
            botanicalNote: "瓦尔登晨曦"
        ),
        DailyQuoteEntry(
            id: 10,
            quoteCN: "竹影扫阶尘不动，月穿潭底水无痕。",
            quoteEN: "Bamboo shadows sweep the steps without stirring a speck of dust.",
            author: "《菜根谭》",
            source: "清心静观集",
            botanicalNote: "竹影清阶"
        ),
        DailyQuoteEntry(
            id: 11,
            quoteCN: "笔记并非为了复刻原文，而是为下一次重逢埋下发光的路标。",
            quoteEN: "Marginalia are lanterns left along a trail for your future self.",
            author: "塞缪尔·泰勒·柯勒律治",
            source: "《边注集》",
            botanicalNote: "金毫轻注"
        ),
        DailyQuoteEntry(
            id: 12,
            quoteCN: "春有百花秋有月，夏有凉风冬有雪；若无闲事挂心头，便是人间好时节。",
            quoteEN: "When nothing crowds the mind, every season opens like a clear page.",
            author: "无门慧开",
            source: "《颂古》",
            botanicalNote: "四季常青"
        ),
        DailyQuoteEntry(
            id: 13,
            quoteCN: "真正优美的论证，应当像植物生长那样自然、克制而毫不费力。",
            quoteEN: "Lucidity is nothing less than thought shaped with botanical economy.",
            author: "西蒙娜·韦伊",
            source: "《重负与神恩》",
            botanicalNote: "澄明秩序"
        ),
        DailyQuoteEntry(
            id: 14,
            quoteCN: "雨滴尚未落入纸页，光影先替文字留白；静心处，万籁自成韵脚。",
            quoteEN: "Silence frames the page before a single ink stroke touches it.",
            author: "木心",
            source: "《文学回忆录》延展",
            botanicalNote: "雨后绿苔"
        ),
        DailyQuoteEntry(
            id: 15,
            quoteCN: "草木有本心，何求美人折。独坐窗前展卷时，青翠自来入怀。",
            quoteEN: "Herbs and trees keep their own quiet integrity in open air.",
            author: "张九龄",
            source: "《感遇》",
            botanicalNote: "草木本心"
        ),
        DailyQuoteEntry(
            id: 16,
            quoteCN: "外语的魅力，在于令我们重新以孩童般的惊奇，打量早已习惯的事物。",
            quoteEN: "Another tongue teaches us to see familiar worlds in newly minted light.",
            author: "伊塔洛·卡尔维诺",
            source: "《未来千年文学备忘录》",
            botanicalNote: "双语互照"
        ),
        DailyQuoteEntry(
            id: 17,
            quoteCN: "纸寿千年，墨香半寸；一笔落定，便是此刻与思想的契约。",
            quoteEN: "Fine paper endures; a single steady stroke seals an insight in time.",
            author: "跃文 · 书房录",
            source: "矢量手迹集",
            botanicalNote: "松墨留痕"
        )
    ]

    /// 基于公历年份与年内序日计算每日轮换索引，保证每天打开都焕然一新。
    public static func quote(for date: Date = Date(), manualStep: Int = 0) -> DailyQuoteEntry {
        let cal = Calendar.current
        let year = cal.component(.year, from: date)
        let dayOfYear = cal.ordinality(of: .day, in: .year, for: date) ?? 1
        let baseIndex = (year * 31 + dayOfYear - 1 + manualStep)
        let count = max(1, anthology.count)
        let normalized = ((baseIndex % count) + count) % count
        return anthology[normalized]
    }

    public static func formattedDateSeal(for date: Date = Date()) -> (dayNumber: String, monthLabel: String, weekdayLabel: String) {
        let cal = Calendar.current
        let day = cal.component(.day, from: date)
        let month = cal.component(.month, from: date)
        let weekday = cal.component(.weekday, from: date)

        let monthNames = ["", "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        let weekdaysCN = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]

        let dayStr = String(format: "%02d", day)
        let monthStr = (1...12).contains(month) ? "\(monthNames[month]) · \(month)月" : "\(month)月"
        let weekdayStr = (1...7).contains(weekday) ? weekdaysCN[weekday] : "今日"
        return (dayStr, monthStr, weekdayStr)
    }
}
