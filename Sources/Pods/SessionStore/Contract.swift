import Foundation
import NSpaceContracts

// SessionStore 胶囊唯一对外契约面（Axiom 3）：窗口/布局/窗格/标签会话快照的唯一 Commit Owner

public struct SessionTab: Sendable, Codable, Equatable {
    public var path: String
    public var sortKey: String
    public var sortAscending: Bool
    public var includeHidden: Bool
    /// 视图模式原始值（icons/list/columns 的 Int raw）；旧档案缺省 nil=列表
    public var viewMode: Int?
    /// 列宽（列 id → 宽）。nil = 尚未记录，按默认宽度；旧档案缺字段自动为 nil。
    /// 合成 Codable 对 Optional 走 decodeIfPresent，所以加字段不会让旧 session.json 解码失败。
    public var columnWidths: [String: Double]?
    /// 列表滚动位置（内容坐标 y）。nil = 顶部。恢复要等首帧布局完成，否则会夹到 0。
    public var scrollY: Double?

    public init(path: String, sortKey: String = "name", sortAscending: Bool = true,
                includeHidden: Bool = false, viewMode: Int? = nil,
                columnWidths: [String: Double]? = nil, scrollY: Double? = nil) {
        self.path = path
        self.sortKey = sortKey
        self.sortAscending = sortAscending
        self.includeHidden = includeHidden
        self.viewMode = viewMode
        self.columnWidths = columnWidths
        self.scrollY = scrollY
    }
}

/// 一个窗格 = 一个浏览上下文。
///
/// v0.19.26 起窗格内不再有多标签（M13 的「每窗格多标签」退役：产品定位只认窗口级工作区标签，
/// 而窗格标签栏默认隐藏、建出来的标签用户看不见，外部打开又一直往里堆——用户报告
/// 「⌥⌘T 没反应」「这个好像没什么作用」）。外部打开改落到工作区标签，那一层本来就可见可关。
public struct SessionPane: Sendable, Codable, Equatable {
    public var tab: SessionTab

    public init(tab: SessionTab) {
        self.tab = tab
    }

    private enum CodingKeys: String, CodingKey { case tab, tabs, activeTabIndex }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 先试新结构
        if let t = try? c.decode(SessionTab.self, forKey: .tab) {
            self.tab = t
            return
        }
        // 旧结构（窗格内多标签）一次性迁移：只留当时的**活动**标签，其余丢弃。
        // 不展开成多个工作区——用户会话里最多的一个窗格有 5 个标签，全展开会炸出二十几个
        // 工作区，那不是"删掉这层"该有的结果。
        let tabs = try c.decode([SessionTab].self, forKey: .tabs)
        let idx = (try? c.decode(Int.self, forKey: .activeTabIndex)) ?? 0
        // 空数组是不可能状态（旧实现保证每窗格至少一个标签）；真遇上给空路径，
        // 由上层「会话恢复时路径已消失 → 回退个人目录」接住（spec.md §风险表）。
        self.tab = tabs.indices.contains(idx) ? tabs[idx] : (tabs.first ?? SessionTab(path: ""))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tab, forKey: .tab)
    }
}

public struct SessionWindow: Sendable, Codable, Equatable {
    /// PaneLayout.rawValue（UI 层枚举不进胶囊契约）
    public var layoutRaw: Int
    public var panes: [SessionPane]
    public var activePaneIndex: Int
    /// 布局树（Q-1）：分叉/比例的唯一真源。缺省 nil = 旧档案，按 layoutRaw 派生。
    public var layoutTree: LayoutNode?

    public init(layoutRaw: Int, panes: [SessionPane], activePaneIndex: Int,
                layoutTree: LayoutNode? = nil) {
        self.layoutRaw = layoutRaw
        self.panes = panes
        self.activePaneIndex = activePaneIndex
        self.layoutTree = layoutTree
    }

    /// 恢复用的权威树：树有效用它；否则按预设派生；连预设都对不上（旧档案窗格数不匹配）则退化为等分线性树。
    /// 有效性判据是「叶索引恰好等于 0..<panes.count 各一次」——宁可退化成等分，也不让恢复期拿到悬空索引。
    public var resolvedTree: LayoutNode {
        if let t = layoutTree, t.isValid(forPaneCount: panes.count) { return t }
        if let p = LayoutPreset(rawValue: layoutRaw), p.tree.isValid(forPaneCount: panes.count) {
            return p.tree
        }
        return .linear(axis: .horizontal, count: max(1, panes.count))
    }
}

// MARK: - 布局树（Q-1：布局从"枚举 5 选 1"升级为"可嵌套的树"）

/// 布局节点：叶 = 一个窗格（索引对应窗格池），分叉 = 一次切分。
///
/// 为什么是树：QSpace 的 `.qs` 文档里就是 `rootNode{arrangement, children | paneData}` 递归结构，
/// 12 个预设只是这棵树的 12 种初始形态。枚举表达不了「左 30%，右侧再上下分」，
/// 也记不住用户拖过的分隔线比例（QSpace 的 `layoutFactors`）。
///
/// 轴的语义与 NSSplitView 对齐：`.horizontal` = 子视图左右并排（分隔线竖直）。
public indirect enum LayoutNode: Sendable, Equatable {
    case pane(Int)
    case split(axis: Axis, factors: [Double], children: [LayoutNode])

    public enum Axis: String, Sendable, Codable {
        /// 左右并排（NSSplitView.isVertical = true）
        case horizontal
        /// 上下堆叠（NSSplitView.isVertical = false）
        case vertical
    }
}

extension LayoutNode {
    /// 叶索引（按阅读顺序：先左后右 / 先上后下）
    public var paneIndices: [Int] {
        switch self {
        case .pane(let i): return [i]
        case .split(_, _, let children): return children.flatMap(\.paneIndices)
        }
    }

    public var paneCount: Int { paneIndices.count }

    /// 结构相同即视为同一预设（比例不同也算——用户拖过分隔线不该让甲板"认不出"当前布局）
    public func sameShape(as other: LayoutNode) -> Bool {
        switch (self, other) {
        case let (.pane(a), .pane(b)):
            return a == b
        case let (.split(ax, _, ac), .split(bx, _, bc)):
            guard ax == bx, ac.count == bc.count else { return false }
            return zip(ac, bc).allSatisfy { $0.sameShape(as: $1) }
        default:
            return false
        }
    }

    /// 合法 = 叶索引恰好是 0..<count 各一次（不重不漏、不越界）
    public func isValid(forPaneCount count: Int) -> Bool {
        let idx = paneIndices.sorted()
        return idx == Array(0..<count)
    }

    /// n 等分线性布局（旧档案兜底 / 新建窗格用）
    public static func linear(axis: Axis, count: Int) -> LayoutNode {
        let n = max(1, count)
        if n == 1 { return .pane(0) }
        return .split(axis: axis,
                      factors: Array(repeating: 1.0 / Double(n), count: n),
                      children: (0..<n).map { .pane($0) })
    }
}

extension LayoutNode: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, pane, axis, factors, children
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        switch kind {
        case "pane":
            self = .pane(try c.decode(Int.self, forKey: .pane))
        case "split":
            let axis = try c.decode(Axis.self, forKey: .axis)
            let children = try c.decode([LayoutNode].self, forKey: .children)
            // 缺比例/比例数与子节点数不符 → 退化成等分，不让坏数据把整份会话拖死
            let raw = try c.decodeIfPresent([Double].self, forKey: .factors) ?? []
            let factors = (raw.count == children.count && raw.allSatisfy { $0 > 0 })
                ? raw : Array(repeating: 1.0 / Double(max(1, children.count)), count: children.count)
            self = .split(axis: axis, factors: factors, children: children)
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c,
                                                   debugDescription: "未知布局节点类型：\(kind)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .pane(let i):
            try c.encode("pane", forKey: .kind)
            try c.encode(i, forKey: .pane)
        case let .split(axis, factors, children):
            try c.encode("split", forKey: .kind)
            try c.encode(axis, forKey: .axis)
            try c.encode(factors, forKey: .factors)
            try c.encode(children, forKey: .children)
        }
    }
}

/// 布局预设：与 QSpace 的 12 个布局对齐。
///
/// **rawValue 1..5 保持原义不变**——它同时是磁盘档案里的 `layoutRaw` 和 ⌃⌘1..5 的键位语义。
/// QSpace 的 12 个预设里，2×2 排在第 4 位（索引 3）、三列排在第 10 位（索引 9），
/// 若按它的顺序重排 rawValue，老档案会串位、用户按 ⌃⌘4 得到的布局也会变。所以新增的 7 个
/// 排在 6..12，菜单顺序随之是 1..12 而非 QSpace 的视觉顺序——键位稳定优先于序号一致。
public enum LayoutPreset: Int, Sendable, Codable, CaseIterable {
    case single = 1
    case dualH = 2
    case dualV = 3
    case tripleH = 4
    case quad = 5
    // QSpace 索引 4..7：1 对 2 的四种混合
    case leftOneRightTwo = 6
    case leftTwoRightOne = 7
    case topOneBottomTwo = 8
    case topTwoBottomOne = 9
    // QSpace 索引 8 / 10 / 11：三行、四列、四行
    case tripleV = 10
    case fourColumns = 11
    case fourRows = 12

    public var tree: LayoutNode {
        switch self {
        case .single:
            return .pane(0)
        case .dualH:
            return .linear(axis: .horizontal, count: 2)
        case .dualV:
            return .linear(axis: .vertical, count: 2)
        case .tripleH:
            return .linear(axis: .horizontal, count: 3)
        case .quad:
            let top = LayoutNode.linear(axis: .horizontal, count: 2)
            let bottom = LayoutNode.split(axis: .horizontal,
                                          factors: [0.5, 0.5],
                                          children: [.pane(2), .pane(3)])
            return .split(axis: .vertical, factors: [0.5, 0.5], children: [top, bottom])
        case .leftOneRightTwo:
            // 左一 + 右侧上下二
            return .split(axis: .horizontal, factors: [0.5, 0.5], children: [
                .pane(0),
                .split(axis: .vertical, factors: [0.5, 0.5], children: [.pane(1), .pane(2)]),
            ])
        case .leftTwoRightOne:
            // 左侧上下二 + 右一
            return .split(axis: .horizontal, factors: [0.5, 0.5], children: [
                .split(axis: .vertical, factors: [0.5, 0.5], children: [.pane(0), .pane(1)]),
                .pane(2),
            ])
        case .topOneBottomTwo:
            // 上一 + 下左右二
            return .split(axis: .vertical, factors: [0.5, 0.5], children: [
                .pane(0),
                .split(axis: .horizontal, factors: [0.5, 0.5], children: [.pane(1), .pane(2)]),
            ])
        case .topTwoBottomOne:
            // 上左右二 + 下一
            return .split(axis: .vertical, factors: [0.5, 0.5], children: [
                .split(axis: .horizontal, factors: [0.5, 0.5], children: [.pane(0), .pane(1)]),
                .pane(2),
            ])
        case .tripleV:
            return .linear(axis: .vertical, count: 3)
        case .fourColumns:
            return .linear(axis: .horizontal, count: 4)
        case .fourRows:
            return .linear(axis: .vertical, count: 4)
        }
    }

    /// 结构匹配（忽略比例）：甲板/菜单据此点亮当前预设
    public init?(matching tree: LayoutNode) {
        guard let hit = Self.allCases.first(where: { $0.tree.sameShape(as: tree) }) else { return nil }
        self = hit
    }
}

/// 一个 OS 窗口 = 一组工作区（M17：工作区标签迁出原生 NSWindow tabbing → 自管）。
/// 每个工作区复用 SessionWindow 编码（布局+窗格+标签+路径+排序+视图模式）。
public struct SessionWorkspaces: Sendable, Codable, Equatable {
    public var workspaces: [SessionWindow]
    public var activeWorkspace: Int

    public init(workspaces: [SessionWindow], activeWorkspace: Int) {
        self.workspaces = workspaces
        self.activeWorkspace = activeWorkspace
    }
}

/// 会话快照（M17 结构）：windows 每项 = 一个窗口内的工作区数组。
/// 旧格式（windows 每项直接是 SessionWindow，即"多窗口各存一份"）解码时一次性迁移：
/// 全部旧窗口包成【单个】窗口的工作区数组（保留 M13 平铺标签所见）。
public struct SessionSnapshot: Sendable, Codable, Equatable {
    public var windows: [SessionWorkspaces]

    public init(windows: [SessionWorkspaces]) {
        self.windows = windows
    }

    private enum CodingKeys: String, CodingKey { case windows }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // 先试新结构（元素含 workspaces 键）
        if let ws = try? container.decode([SessionWorkspaces].self, forKey: .windows) {
            self.windows = ws
            return
        }
        // 回退旧结构：windows 每项是 SessionWindow → 全部包成单窗口的工作区数组
        let legacy = try container.decode([SessionWindow].self, forKey: .windows)
        self.windows = legacy.isEmpty ? [] : [SessionWorkspaces(workspaces: legacy, activeWorkspace: 0)]
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(windows, forKey: .windows)
    }
}

public struct SessionError: ClassifiedError {
    public let errorClass: ErrorClass
    public let localizedDescription: String

    init(_ cls: ErrorClass, _ message: String) {
        self.errorClass = cls
        self.localizedDescription = message
    }
}

// MARK: - 树的纯变换（Q-5：切分 / 关闭 / 最大化都只是树的本地改写）

extension LayoutNode {
    /// 把 `index` 号叶就地一分为二：原叶留在前半，新叶用 `newIndex` 占后半。
    /// 找不到该叶返回 nil（调用方据此拒绝操作，不改树）。
    public func splitting(leaf index: Int, axis newAxis: Axis, newIndex: Int) -> LayoutNode? {
        let (result, found) = _splitting(leaf: index, axis: newAxis, newIndex: newIndex)
        return found ? result : nil
    }

    /// 返回 (改写后的树, 是否命中目标叶)。用返回值而非 inout 递归——
    /// inout 版本在 Debug 下调用即 SIGBUS（栈上 indirect enum 递归写回），Release 侥幸不复现。
    private func _splitting(leaf index: Int, axis newAxis: Axis,
                            newIndex: Int) -> (LayoutNode, Bool) {
        switch self {
        case .pane(let i) where i == index:
            return (.split(axis: newAxis, factors: [0.5, 0.5],
                           children: [.pane(i), .pane(newIndex)]), true)
        case .pane:
            return (self, false)
        case let .split(a, factors, children):
            var hit = false
            var newChildren: [LayoutNode] = []
            newChildren.reserveCapacity(children.count)
            for child in children {
                let (node, childHit) = child._splitting(leaf: index, axis: newAxis, newIndex: newIndex)
                hit = hit || childHit
                newChildren.append(node)
            }
            return (.split(axis: a, factors: factors, children: newChildren), hit)
        }
    }

    /// 移除某叶；父分叉只剩一个孩子时塌缩成那个孩子（不留单孩子分叉）。
    /// 若树只剩一个叶 → 返回 nil（关闭最后一个窗格应关窗，不是留空）。
    public func removing(leaf index: Int) -> LayoutNode? {
        var found = false
        let result = _removing(leaf: index, found: &found)
        guard found, let result, result.paneCount > 0 else { return nil }
        return result
    }

    private func _removing(leaf index: Int, found: inout Bool) -> LayoutNode? {
        switch self {
        case .pane(let i):
            if i == index { found = true; return nil }
            return self
        case let .split(axis, factors, children):
            var keptChildren: [LayoutNode] = []
            var keptFactors: [Double] = []
            for (child, factor) in zip(children, factors) {
                if let kept = child._removing(leaf: index, found: &found) {
                    keptChildren.append(kept)
                    keptFactors.append(factor)
                }
            }
            if keptChildren.isEmpty { return nil }
            if keptChildren.count == 1 { return keptChildren[0] }
            // 比例归一化：删掉一列后剩下的按原比例重新铺满
            let total = keptFactors.reduce(0, +)
            let normalized = total > 0 ? keptFactors.map { $0 / total }
                : Array(repeating: 1.0 / Double(keptChildren.count), count: keptChildren.count)
            return .split(axis: axis, factors: normalized, children: keptChildren)
        }
    }

    /// 把 `index` 号叶换成另一个叶（最大化用：树退化成单叶，返回时可整体还原）
    public func replacingWithSinglePane(_ index: Int) -> LayoutNode { .pane(index) }

    /// 该叶在树中的父分叉方向（决定「关闭后往哪塌」与菜单可用性）；根叶为 nil
    public func axisOfParent(of index: Int, inherited: Axis? = nil) -> Axis? {
        switch self {
        case .pane(let i):
            return i == index ? inherited : nil
        case let .split(axis, _, children):
            for child in children {
                if let hit = child.axisOfParent(of: index, inherited: axis) { return hit }
            }
            return nil
        }
    }
}

// MARK: - 翻轴与增量调占比（Q-5 第二批：对应 QSpace flip_* / increase|decrease_pane_*）

extension LayoutNode.Axis {
    /// 轴互换（转置用）
    public var opposite: LayoutNode.Axis {
        self == .horizontal ? .vertical : .horizontal
    }
}

extension LayoutNode {
    /// 同轴镜像：只反转指定轴上 children 的顺序（QSpace flip_horizontal / flip_vertical）。
    /// 镜像不是转置——左右布局执行「水平镜像」仍是左右布局，只是两列互换位置。
    public func mirrored(axis: LayoutNode.Axis) -> LayoutNode {
        switch self {
        case .pane:
            return self
        case let .split(a, factors, children):
            let mapped = children.map { $0.mirrored(axis: axis) }
            if a == axis {
                return .split(axis: a,
                              factors: Array(factors.reversed()),
                              children: Array(mapped.reversed()))
            }
            return .split(axis: a, factors: factors, children: mapped)
        }
    }

    /// 全树轴互换：左右 ⇄ 上下（每个分叉都换，比例保持不变）
    public func transposed() -> LayoutNode {
        switch self {
        case .pane:
            return self
        case let .split(a, factors, children):
            return .split(axis: a.opposite,
                          factors: factors,
                          children: children.map { $0.transposed() })
        }
    }

    /// 增量调整某叶在 `axis` 轴上的占比（QSpace increase/decrease_pane_width/height）。
    /// 从最近一个「轴匹配且子树含该叶」的分叉下手：目标叶 +delta，最近的邻接兄弟 -delta。
    /// 两侧都不得低于 `minFactor`，超出余量的部分自动截断（返回 nil 表示已到极限）。
    public func resizing(leaf index: Int, axis: LayoutNode.Axis, delta: Double,
                         minFactor: Double = 0.08) -> LayoutNode? {
        let (node, applied) = _resizing(leaf: index, axis: axis, delta: delta, minFactor: minFactor)
        return applied ? node : nil
    }

    private func _resizing(leaf index: Int, axis: LayoutNode.Axis, delta: Double,
                           minFactor: Double) -> (LayoutNode, Bool) {
        guard case let .split(a, factors, children) = self else { return (self, false) }

        // 本层就直接含目标叶，且轴匹配 → 就地调
        if a == axis, let pos = children.firstIndex(where: { $0.paneIndices.contains(index) }) {
            // 邻接兄弟：优先右边的，最右则用左边
            let nb: Int? = pos + 1 < factors.count ? pos + 1 : (pos > 0 ? pos - 1 : nil)
            guard let nbIndex = nb else { return (self, false) }
            var moved = delta
            if moved > 0 {
                moved = min(moved, factors[nbIndex] - minFactor)   // 兄弟不能被压穿
            } else {
                moved = -min(-moved, factors[pos] - minFactor)     // 自己不能被压穿
            }
            guard abs(moved) > 1e-9 else { return (self, false) }
            var f = factors
            f[pos] += moved
            f[nbIndex] -= moved
            return (.split(axis: a, factors: f, children: children), true)
        }

        // 否则往含该叶的子树里找下一层
        for (i, child) in children.enumerated() where child.paneIndices.contains(index) {
            let (newChild, hit) = child._resizing(leaf: index, axis: axis, delta: delta,
                                                  minFactor: minFactor)
            if hit {
                var cs = children
                cs[i] = newChild
                return (.split(axis: a, factors: factors, children: cs), true)
            }
            break
        }
        return (self, false)
    }
}

// MARK: - 叶的几何与移动（Q-5 收尾：对应 QSpace move_view_to_left/right/top/bottom）

/// 归一化矩形（0..1，左上原点，y 向下）。
/// 树本身只描述结构，不含几何；要判断「谁在谁的左边」必须把 factors 摊开算位置。
/// 用自定义结构而不是 CGRect：SessionStore 是纯数据胶囊，不引 CoreGraphics。
public struct LeafRect: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x; self.y = y; self.w = w; self.h = h
    }

    public var minX: Double { x }
    public var maxX: Double { x + w }
    public var minY: Double { y }
    public var maxY: Double { y + h }
}

extension LayoutNode {
    /// 移动方向（视觉方向，y 向下）
    public enum MoveDirection: String, Sendable, CaseIterable {
        case left, right, up, down
    }

    /// 每个叶的归一化矩形。比例摊开、递归累乘——只做算术，无副作用。
    public func leafRects() -> [Int: LeafRect] {
        _leafRects(in: LeafRect(x: 0, y: 0, w: 1, h: 1))
    }

    private func _leafRects(in rect: LeafRect) -> [Int: LeafRect] {
        switch self {
        case .pane(let i):
            return [i: rect]
        case let .split(axis, factors, children):
            var out: [Int: LeafRect] = [:]
            let total = factors.reduce(0, +)
            var offset = 0.0
            for (child, f) in zip(children, factors) {
                let share = total > 0 ? f / total : 1.0 / Double(children.count)
                let r: LeafRect = axis == .horizontal
                    ? LeafRect(x: rect.x + offset * rect.w, y: rect.y,
                               w: share * rect.w, h: rect.h)
                    : LeafRect(x: rect.x, y: rect.y + offset * rect.h,
                               w: rect.w, h: share * rect.h)
                out.merge(child._leafRects(in: r)) { a, _ in a }
                offset += share
            }
            return out
        }
    }

    /// 视觉上紧邻 `index` 那个方向上的叶。
    /// 判据：贴边（间隙最小）+ 垂直方向有重叠投影。只看贴边不看投影，会把斜对角的窗格
    /// 当成邻居；只看投影不看贴边，会越过中间那列。
    public func neighbor(of index: Int, direction: MoveDirection) -> Int? {
        let rects = leafRects()
        guard let me = rects[index] else { return nil }
        let eps = 1e-6
        var best: (idx: Int, gap: Double)?
        for (i, r) in rects where i != index {
            let overlap: Bool
            let gap: Double
            switch direction {
            case .left:
                guard r.maxX <= me.minX + eps else { continue }
                overlap = r.minY < me.maxY - eps && r.maxY > me.minY + eps
                gap = me.minX - r.maxX
            case .right:
                guard r.minX >= me.maxX - eps else { continue }
                overlap = r.minY < me.maxY - eps && r.maxY > me.minY + eps
                gap = r.minX - me.maxX
            case .up:
                guard r.maxY <= me.minY + eps else { continue }
                overlap = r.minX < me.maxX - eps && r.maxX > me.minX + eps
                gap = me.minY - r.maxY
            case .down:
                guard r.minY >= me.maxY - eps else { continue }
                overlap = r.minX < me.maxX - eps && r.maxX > me.minX + eps
                gap = r.minY - me.maxY
            }
            guard overlap else { continue }
            if best == nil || gap < best!.gap - eps { best = (i, gap) }
        }
        return best?.idx
    }

    /// 交换两个叶的位置（布局形状与比例全不变，只换内容归属）
    public func swapping(leaf a: Int, with b: Int) -> LayoutNode {
        switch self {
        case .pane(let i):
            if i == a { return .pane(b) }
            if i == b { return .pane(a) }
            return self
        case let .split(axis, factors, children):
            return .split(axis: axis, factors: factors,
                          children: children.map { $0.swapping(leaf: a, with: b) })
        }
    }

    /// 把 `index` 号叶朝 `direction` 移动到相邻位置。
    ///
    /// 语义取「与邻居换位」而非「移出再插入」：后者会改变树的形状（原位置塌缩、目标位置多分叉），
    /// 用户拖一次窗格却看见整个布局变形，与 QSpace 的 `move_view_to_*` 观感不符。
    /// 换位是可逆的（再移回去即还原），也不会产生单孩子分叉。
    /// 该方向没有邻居（已在最边上）→ 返回 nil，调用方据此禁用菜单。
    public func moving(leaf index: Int, direction: MoveDirection) -> LayoutNode? {
        guard let target = neighbor(of: index, direction: direction) else { return nil }
        return swapping(leaf: index, with: target)
    }
}
