import Foundation

public struct PoetryQuote: Identifiable, Equatable, Sendable {
    public let id: String
    public let lines: [String]
    public let source: String

    public init(id: String, lines: [String], source: String) {
        self.id = id
        self.lines = lines
        self.source = source
    }

    public var singleLineText: String {
        lines.joined()
    }
}

public enum PoetryLibrary {
    public static let all: [PoetryQuote] = [
        PoetryQuote(id: "q01", lines: ["雄关漫道真如铁，", "而今迈步从头越。"], source: "忆秦娥·娄山关"),
        PoetryQuote(id: "q02", lines: ["世上无难事，", "只要肯登攀。"], source: "水调歌头·重上井冈山"),
        PoetryQuote(id: "q03", lines: ["踏遍青山人未老，", "风景这边独好。"], source: "清平乐·会昌"),
        PoetryQuote(id: "q04", lines: ["俱往矣，", "数风流人物，还看今朝。"], source: "沁园春·雪"),
        PoetryQuote(id: "q05", lines: ["问苍茫大地，", "谁主沉浮？"], source: "沁园春·长沙"),
        PoetryQuote(id: "q06", lines: ["红军不怕远征难，", "万水千山只等闲。"], source: "七律·长征"),
        PoetryQuote(id: "q07", lines: ["更喜岷山千里雪，", "三军过后尽开颜。"], source: "七律·长征"),
        PoetryQuote(id: "q08", lines: ["不到长城非好汉，", "屈指行程二万。"], source: "清平乐·六盘山"),
        PoetryQuote(id: "q09", lines: ["待到山花烂漫时，", "她在丛中笑。"], source: "卜算子·咏梅"),
        PoetryQuote(id: "q10", lines: ["天若有情天亦老，", "人间正道是沧桑。"], source: "七律·人民解放军占领南京"),
        PoetryQuote(id: "q11", lines: ["一万年太久，", "只争朝夕。"], source: "满江红·和郭沫若同志"),
        PoetryQuote(id: "q12", lines: ["多少事，从来急；", "天地转，光阴迫。"], source: "满江红·和郭沫若同志"),
        PoetryQuote(id: "q13", lines: ["不管风吹浪打，", "胜似闲庭信步。"], source: "水调歌头·游泳"),
        PoetryQuote(id: "q14", lines: ["为有牺牲多壮志，", "敢教日月换新天。"], source: "七律·到韶山"),
        PoetryQuote(id: "q15", lines: ["天生一个仙人洞，", "无限风光在险峰。"], source: "七绝·为李进同志题所摄庐山仙人洞照"),
        PoetryQuote(id: "q16", lines: ["孩儿立志出乡关，", "学不成名誓不还。"], source: "七绝·改西乡隆盛诗赠父亲"),
        PoetryQuote(id: "q17", lines: ["自信人生二百年，", "会当水击三千里。"], source: "七古·残句"),
        PoetryQuote(id: "q18", lines: ["山高路远坑深，", "大军纵横驰奔。"], source: "六言诗·给彭德怀同志"),
        PoetryQuote(id: "q19", lines: ["牢骚太盛防肠断，", "风物长宜放眼量。"], source: "七律·和柳亚子先生"),
        PoetryQuote(id: "q20", lines: ["坐地日行八万里，", "巡天遥看一千河。"], source: "七律二首·送瘟神"),
        PoetryQuote(id: "q21", lines: ["人生易老天难老，", "岁岁重阳。"], source: "采桑子·重阳"),
        PoetryQuote(id: "q22", lines: ["春来我不先开口，", "哪个虫儿敢作声。"], source: "七绝·咏蛙"),
        PoetryQuote(id: "q23", lines: ["江山如此多娇，", "引无数英雄竞折腰。"], source: "沁园春·雪"),
        PoetryQuote(id: "q24", lines: ["指点江山，激扬文字，", "粪土当年万户侯。"], source: "沁园春·长沙"),
        PoetryQuote(id: "q25", lines: ["恰同学少年，风华正茂；", "书生意气，挥斥方遒。"], source: "沁园春·长沙"),
        PoetryQuote(id: "q26", lines: ["久有凌云志，", "重上井冈山。"], source: "水调歌头·重上井冈山"),
        PoetryQuote(id: "q27", lines: ["可上九天揽月，", "可下五洋捉鳖。"], source: "水调歌头·重上井冈山"),
        PoetryQuote(id: "q28", lines: ["宜将剩勇追穷寇，", "不可沽名学霸王。"], source: "七律·人民解放军占领南京"),
        PoetryQuote(id: "q29", lines: ["苍山如海，", "残阳如血。"], source: "忆秦娥·娄山关"),
        PoetryQuote(id: "q30", lines: ["东方欲晓，", "莫道君行早。"], source: "清平乐·会昌"),
        PoetryQuote(id: "q31", lines: ["前途是光明的，", "道路是曲折的。"], source: "关于重庆谈判"),
        PoetryQuote(id: "q32", lines: ["没有调查，", "就没有发言权。"], source: "反对本本主义"),
        PoetryQuote(id: "q33", lines: ["星星之火，", "可以燎原。"], source: "毛泽东选集"),
        PoetryQuote(id: "q34", lines: ["下定决心，不怕牺牲，", "排除万难，去争取胜利。"], source: "毛泽东选集"),
        PoetryQuote(id: "q35", lines: ["我们的同志在困难的时候，", "要看到成绩，要看到光明。"], source: "为人民服务"),
        PoetryQuote(id: "q36", lines: ["战略上要藐视敌人，", "战术上要重视敌人。"], source: "毛泽东选集"),
    ]

    public static func quote(forDateKey dateKey: String, offset: Int = 0) -> PoetryQuote {
        let count = all.count
        // Deterministic FNV-1a 64-bit hash so the same date yields the same quote across launches.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in dateKey.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        let base = Int(hash % UInt64(count))
        let index = ((base + (offset % count)) % count + count) % count
        return all[index]
    }
}
