import AppKit
import Foundation
import NSpaceContracts
import UniformTypeIdentifiers

/// 分组维度（QSpace 语义）：分组是**独立选择**，不绑定排序键。
///
/// 旧实现把分组做成「排序键为日期类时的附属开关」——只能按日期分，且用户改排序键分组会
/// 莫名消失。QSpace 的做法是工具栏一个独立菜单，维度与排序互不干扰（可以按名称排序、
/// 同时按扩展名分组），这里对齐它。
enum GroupDimension: String, CaseIterable, Sendable {
    case none
    case automatic
    case kind
    case application
    case lastOpened
    case dateAdded
    case dateModified
    case dateCreated
    case size
    case ext

    var titleKey: String { "group.dim.\(rawValue)" }

    /// 日期类维度（共用相对时间分桶：今天/昨天/本周/…）
    var isDateLike: Bool {
        self == .lastOpened || self == .dateAdded || self == .dateModified || self == .dateCreated
    }

    /// 菜单里此项之前画一条分隔线
    var startsMenuSection: Bool { self == .kind }
}

/// 分组纯逻辑：分组键格式、组日期取用、桶划分集中于此，杜绝 index 算术与键格式在各视图散落。
/// 列表与图标视图共用唯一真源。
@MainActor
enum FileGrouping {
    /// 该排序键是否为日期类（`automatic` 维度据此决定生不生效）
    static func isDateKey(_ k: SortSpec.Key) -> Bool {
        k == .dateModified || k == .created || k == .added
    }

    /// 分组是否生效：维度非「不分组」，且 automatic 下要求排序键为日期类。
    static func active(dimension: GroupDimension, sort: SortSpec) -> Bool {
        switch dimension {
        case .none:
            return false
        case .automatic:
            return isDateKey(sort.key)
        default:
            return true
        }
    }

    /// 兼容入口（设置页等领域不关心排序键，只问"开没开"）
    static func active(_ sort: SortSpec) -> Bool {
        active(dimension: Preferences.groupingDimension, sort: sort)
    }

    /// 当前时刻注入点：产品用真实 Date；测试注入固定时钟以确定性验证相对桶落位。
    static var nowProvider: () -> Date = { Date() }

    /// 「上次打开」数据源。
    ///
    /// NSpace 没有 Spotlight 级别的 `kMDItemLastUsedDate`，只有自己记的 frecency 访问记录
    /// （`FrecencyStore` 是 actor，同步分组读不到）。所以启动时把快照 prime 进内存映射，
    /// 每次记账再同步 note 一次——分组因此能反映当次会话内新打开的文件。
    /// 从未打开过的项归「从未打开」，语义是"NSpace 记录的最近访问"，不是系统级最后使用时间。
    private static var accessMap: [String: Date] = [:]

    static func primeAccess(_ map: [String: Date]) { accessMap = map }

    static func noteAccess(_ url: URL, at date: Date) {
        accessMap[url.standardizedFileURL.path] = date
    }

    static var lastAccess: (URL) -> Date? = { FileGrouping.accessMap[$0.standardizedFileURL.path] }

    /// 应用程序维度：默认走 LaunchServices（按内容类型缓存），测试可替换。
    static var applicationNameProvider: ((FileItem) -> String)?

    private static var appNameCache: [String: String] = [:]

    private static func applicationName(for item: FileItem) -> String {
        if let custom = applicationNameProvider { return custom(item) }
        // 目录一律由访达打开，不必查
        if item.isDirectory { return L10n.t("group.app.finder") }
        let key = item.contentTypeID ?? "public.data"
        if let cached = appNameCache[key] { return cached }
        var name = L10n.t("group.app.unknown")
        if let appURL = NSWorkspace.shared.urlForApplication(toOpen: item.url) {
            name = appURL.deletingPathExtension().lastPathComponent
        }
        appNameCache[key] = name
        return name
    }

    /// 非本年分桶标题：zh→2025年 / en→2025
    private static func yearTitle(_ year: Int) -> String {
        String(format: L10n.t("group.year"), year)
    }

    // MARK: 各维度的组键 + 组标题

    private static func dateKeyTitle(_ date: Date?, missingKey: String, missingTitle: String)
        -> (key: String, title: String) {
        guard let date else { return (missingKey, missingTitle) }
        let cal = Calendar.current
        let now = nowProvider()
        if cal.isDate(date, inSameDayAs: now) { return ("g0-today", L10n.t("group.today")) }
        if let yst = cal.date(byAdding: .day, value: -1, to: now),
           cal.isDate(date, inSameDayAs: yst) { return ("g1-yesterday", L10n.t("group.yesterday")) }
        if cal.isDate(date, equalTo: now, toGranularity: .weekOfYear) {
            return ("g2-week", L10n.t("group.thisWeek"))
        }
        if cal.isDate(date, equalTo: now, toGranularity: .month) {
            return ("g3-month", L10n.t("group.thisMonth"))
        }
        if cal.isDate(date, equalTo: now, toGranularity: .year) {
            return ("g4-year-earlier", L10n.t("group.earlierThisYear"))
        }
        let year = cal.component(.year, from: date)
        return (String(format: "g5-%04d", year), yearTitle(year))
    }

    private static func date(for item: FileItem, key: SortSpec.Key) -> Date? {
        switch key {
        case .dateModified: return item.modified
        case .created: return item.created
        case .added: return item.added
        default: return nil
        }
    }

    /// 种类大类：文件夹 / 应用程序 / 图像 / 音频 / 视频 / 压缩包 / 文档 / 其他。
    /// 用 UTType 的 conformance 判定而不是扩展名白名单——后者永远缺格式。
    private static func kindBucket(for item: FileItem) -> (rank: Int, title: String) {
        if item.isDirectory { return (0, L10n.t("group.kind.folder")) }
        guard let id = item.contentTypeID, let type = UTType(id) else {
            return (7, L10n.t("group.kind.other"))
        }
        if type.conforms(to: .application) { return (1, L10n.t("group.kind.application")) }
        if type.conforms(to: .image) { return (2, L10n.t("group.kind.image")) }
        if type.conforms(to: .audio) { return (3, L10n.t("group.kind.audio")) }
        if type.conforms(to: .movie) || type.conforms(to: .video) {
            return (4, L10n.t("group.kind.video"))
        }
        if type.conforms(to: .archive) { return (5, L10n.t("group.kind.archive")) }
        if type.conforms(to: .text) || type.conforms(to: .pdf) || type.conforms(to: .spreadsheet)
            || type.conforms(to: .presentation) || type.conforms(to: .rtf) {
            return (6, L10n.t("group.kind.document"))
        }
        return (7, L10n.t("group.kind.other"))
    }

    /// 大小档位（对齐 Finder 的分档习惯）。目录的 size 为 nil → 单列「未计算」，
    /// 不并进「零字节」——那会让用户以为目录是空文件。
    private static func sizeBucket(for item: FileItem) -> (rank: Int, title: String) {
        guard let s = item.size else { return (6, L10n.t("group.size.unknown")) }
        switch s {
        case 0: return (0, L10n.t("group.size.zero"))
        case ..<100_000: return (1, L10n.t("group.size.tiny"))
        case ..<1_000_000: return (2, L10n.t("group.size.small"))
        case ..<10_000_000: return (3, L10n.t("group.size.medium"))
        case ..<100_000_000: return (4, L10n.t("group.size.large"))
        default: return (5, L10n.t("group.size.huge"))
        }
    }

    private static func keyTitle(for item: FileItem, dimension: GroupDimension)
        -> (key: String, title: String) {
        switch dimension {
        case .none, .automatic:
            return ("__all__", "")
        case .dateAdded:
            return dateKeyTitle(item.added, missingKey: "__nodate__", missingTitle: L10n.t("group.noDate"))
        case .dateModified:
            return dateKeyTitle(item.modified, missingKey: "__nodate__", missingTitle: L10n.t("group.noDate"))
        case .dateCreated:
            return dateKeyTitle(item.created, missingKey: "__nodate__", missingTitle: L10n.t("group.noDate"))
        case .lastOpened:
            return dateKeyTitle(lastAccess(item.url), missingKey: "__noopen__",
                                missingTitle: L10n.t("group.neverOpened"))
        case .kind:
            let b = kindBucket(for: item)
            return ("k\(b.rank)", b.title)
        case .size:
            let b = sizeBucket(for: item)
            return ("s\(b.rank)", b.title)
        case .ext:
            let ext = item.isDirectory ? "" : item.url.pathExtension.lowercased()
            return ext.isEmpty ? ("e:\u{FFFF}", L10n.t("group.ext.none"))
                               : ("e:" + ext, ext.uppercased())
        case .application:
            let name = applicationName(for: item)
            return ("a:" + name, name)
        }
    }

    /// 旧签名保留（自测按日期键校验分桶用）
    static func keyTitle(for item: FileItem, key: SortSpec.Key) -> (key: String, title: String) {
        switch key {
        case .dateModified: return keyTitle(for: item, dimension: .dateModified)
        case .created: return keyTitle(for: item, dimension: .dateCreated)
        case .added: return keyTitle(for: item, dimension: .dateAdded)
        case .name, .size, .kind:
            return dateKeyTitle(nil, missingKey: "__nodate__", missingTitle: L10n.t("group.noDate"))
        }
    }

    struct Group: Equatable {
        let key: String
        let title: String
        /// 组内项在原 items 数组中的下标（保持排序后的相对顺序）
        let indices: [Int]
    }

    /// 相对桶的"新近度"秩（越新越小）：今天0<昨天1<本周2<本月3<今年更早4<往年(按年)<无日期/从未打开。
    /// 组顺序据此排（I-49）——不再靠"首次出现"，因「文件夹置顶」使 items 非全局单调，
    /// 会把只含文件的桶挤到文件夹建立的桶序之后。
    static func recencyRank(ofKey key: String) -> Int {
        switch key {
        case "g0-today": return 0
        case "g1-yesterday": return 1
        case "g2-week": return 2
        case "g3-month": return 3
        case "g4-year-earlier": return 4
        case "__nodate__", "__noopen__": return Int.max
        default:
            if key.hasPrefix("g5-"), let y = Int(key.dropFirst(3)) { return 5 + (9999 - y) }
            return Int.max - 1
        }
    }

    /// `automatic` 归位到具体日期维度；不可分组时返回 nil
    private static func resolved(_ dimension: GroupDimension, sort: SortSpec) -> GroupDimension? {
        switch dimension {
        case .none:
            return nil
        case .automatic:
            switch sort.key {
            case .dateModified: return .dateModified
            case .created: return .dateCreated
            case .added: return .dateAdded
            case .name, .size, .kind: return nil
            }
        default:
            return dimension
        }
    }

    private static func rankNumber(_ key: String) -> Int {
        Int(key.dropFirst()) ?? 99
    }

    private static func orderedKeys(_ keys: [String], dimension: GroupDimension,
                                    titles: [String: String], ascending: Bool,
                                    sortKey: SortSpec.Key) -> [String] {
        switch dimension {
        case .kind, .size:
            // 语义序固定：文件夹在前、小的在前（不随排序方向翻转——那不是用户期望的"反向分类"）
            return keys.sorted { rankNumber($0) < rankNumber($1) }
        case .ext:
            return keys.sorted { a, b in
                let ea = String(a.dropFirst(2)), eb = String(b.dropFirst(2))
                if ea == eb { return false }
                if ea == "\u{FFFF}" { return false }   // 无扩展名恒最后
                if eb == "\u{FFFF}" { return true }
                return ea.localizedStandardCompare(eb) == .orderedAscending
            }
        case .application:
            return keys.sorted {
                (titles[$0] ?? "").localizedStandardCompare(titles[$1] ?? "") == .orderedAscending
            }
        default:
            // 日期类：只有**排序键本身就是该日期**时才跟随排序方向（旧行为：按修改日期升序
            // → 今天在最后）。维度独立于排序时（比如按名称排序、按扩展名分组）方向对日期无意义，
            // 固定「新近在前」——否则组序会跟着一个不相干的排序键乱跳。
            let followsSort: Bool
            switch dimension {
            case .dateModified: followsSort = (sortKey == .dateModified)
            case .dateAdded: followsSort = (sortKey == .added)
            case .dateCreated: followsSort = (sortKey == .created)
            default: followsSort = false          // lastOpened 没有对应排序键
            }
            let newestFirst = followsSort ? !ascending : true
            return keys.sorted {
                let ra = recencyRank(ofKey: $0), rb = recencyRank(ofKey: $1)
                return newestFirst ? ra < rb : ra > rb
            }
        }
    }

    /// 已按 sort 排序的 items → 有序分组。纯函数（除注入的时钟/数据源），可黑盒验证。
    static func buckets(_ items: [FileItem], dimension: GroupDimension, sort: SortSpec,
                        ascending: Bool) -> [Group] {
        guard let dim = resolved(dimension, sort: sort) else {
            return [Group(key: "__all__", title: "", indices: Array(items.indices))]
        }
        var indexBuckets: [String: [Int]] = [:]
        var titles: [String: String] = [:]
        for (i, item) in items.enumerated() {
            let (key, title) = keyTitle(for: item, dimension: dim)
            if indexBuckets[key] == nil {
                indexBuckets[key] = []
                titles[key] = title
            }
            indexBuckets[key]?.append(i)
        }
        let ordered = orderedKeys(Array(indexBuckets.keys), dimension: dim,
                                 titles: titles, ascending: ascending, sortKey: sort.key)
        return ordered.map { Group(key: $0, title: titles[$0] ?? $0, indices: indexBuckets[$0] ?? []) }
    }
}
