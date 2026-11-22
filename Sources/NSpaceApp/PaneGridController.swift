import AppKit
import SessionStore

/// 布局预设的 UI 门面（Q-1）：数据真源是 `PaneGridController.tree`，
/// 但菜单 / 甲板 / 键位 / 设置仍按「5 个预设」枚举渲染，沿用旧类型名以免全仓改签名。
typealias PaneLayout = LayoutPreset

extension LayoutPreset {
    var paneCount: Int { tree.paneCount }

    /// 本地化名键（菜单/设置窗/注册表共用，避免键散落）
    var titleKey: String {
        switch self {
        case .single: "layout.single"
        case .dualH: "layout.dualH"
        case .dualV: "layout.dualV"
        case .tripleH: "layout.tripleH"
        case .quad: "layout.quad"
        case .leftOneRightTwo: "layout.leftOneRightTwo"
        case .leftTwoRightOne: "layout.leftTwoRightOne"
        case .topOneBottomTwo: "layout.topOneBottomTwo"
        case .topTwoBottomOne: "layout.topTwoBottomOne"
        case .tripleV: "layout.tripleV"
        case .fourColumns: "layout.fourColumns"
        case .fourRows: "layout.fourRows"
        }
    }

    var localizedName: String { L10n.t(titleKey) }

    var symbolName: String {
        switch self {
        case .single: "rectangle"
        case .dualH: "rectangle.split.2x1"
        case .dualV: "rectangle.split.1x2"
        case .tripleH: "rectangle.split.3x1"
        case .quad: "rectangle.split.2x2"
        case .leftOneRightTwo: "rectangle.lefthalf.inset.filled"
        case .leftTwoRightOne: "rectangle.righthalf.inset.filled"
        case .topOneBottomTwo: "rectangle.tophalf.inset.filled"
        case .topTwoBottomOne: "rectangle.bottomhalf.inset.filled"
        case .tripleV: "rectangle.split.1x2"
        case .fourColumns: "rectangle.split.3x1"
        case .fourRows: "rectangle.split.1x2"
        }
    }
}

/// 窗格网格 + 焦点协调：窗格池懒建、切布局保状态、Tab 循环焦点、活动窗格高亮。
/// 切走的窗格 hidden-not-destroyed（浏览上下文/历史/滚动位置全保留）
///
/// Q-1 起布局是**树**（`LayoutNode`）而不是枚举：预设只是树的初始形态，
/// 分隔线比例写回树并落盘，为「任意切分 / 翻转 / 最大化」留出结构空间。
@MainActor
final class PaneGridController: NSViewController {
    /// 当前预设门面（树形结构与某个预设同构时同步；自定义树保持上一个预设）
    private(set) var preset: PaneLayout = .single
    /// 布局树：唯一真源（叶索引 = 窗格池下标）
    private(set) var tree: LayoutNode = .pane(0)

    /// 兼容旧调用点：`grid.layout` 仍是「当前预设」
    var layout: PaneLayout { preset }

    /// 窗格池：懒创建，切布局不销毁
    private var pool: [PaneViewController] = []
    private(set) var activePaneIndex = 0
    private let initialDirectory: URL

    /// 文件操作桥（由 MainWindowController 注入后下传各窗格）
    var coordinator: FileOpsCoordinator? {
        didSet { pool.forEach { $0.coordinator = coordinator } }
    }

    var onActiveLocationChange: ((URL) -> Void)?
    /// 活动窗格计数/选中变化上抛（甲板动作按钮 enabled 重验；M17）
    var onActiveStatusChange: (() -> Void)?
    /// 分隔线被拖动 → 比例已写回树，上层应标脏落盘（Q-1）
    var onLayoutGeometryChange: (() -> Void)?
    /// 结构变成另一个预设（预设同构时）→ 甲板刷新
    var onPresetChanged: ((PaneLayout) -> Void)?

    var activePane: PaneViewController { pool[min(activePaneIndex, max(0, pool.count - 1))] }

    /// 可见窗格（按树的中序，即阅读顺序）
    var visiblePanes: [PaneViewController] {
        tree.paneIndices.compactMap { pool.indices.contains($0) ? pool[$0] : nil }
    }

    init(initialDirectory: URL) {
        self.initialDirectory = initialDirectory
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("代码构建 UI，无 xib") }

    override func loadView() {
        view = NSView()
        ensurePanes(upTo: tree.paneIndices.max() ?? 0)
        rebuildGrid()
    }

    // MARK: 布局切换（⌃⌘1..5 / 工具栏）

    func apply(layout newLayout: PaneLayout) {
        apply(tree: newLayout.tree, preset: newLayout)
    }

    /// 树入口：预设也用树表达（Q-5 的就地切分/翻转直接走这里）
    func apply(tree newTree: LayoutNode, preset newPreset: PaneLayout?) {
        let effectivePreset = newPreset ?? PaneLayout(matching: newTree)
        guard newTree != tree || effectivePreset != preset else { return }

        tree = newTree
        if let p = effectivePreset { preset = p }

        // 池下标只增不减：切分/关闭会让叶索引出现空洞，按「最大叶索引」补齐而不是按叶数
        ensurePanes(upTo: tree.paneIndices.max() ?? 0)

        // 北极星：布局切走的窗格整体挂起（watcher 真停），切回的恢复（mtime 变才重载）
        let visible = Set(tree.paneIndices)
        for (i, pane) in pool.enumerated() {
            if visible.contains(i) { pane.resumePane() } else { pane.suspendPane() }
        }
        if !visible.contains(activePaneIndex) {
            activePaneIndex = tree.paneIndices.first ?? 0
        }
        rebuildGrid()
        // rebuildGrid 会 removeFromSuperview 掉旧层级：挂在被移除视图上的 firstResponder 会被
        // AppKit 打回窗口本身（不是任何 NSView）——从此键盘全哑，用户得先随便点一下才恢复。
        // 地址栏正在编辑时（firstResponder 是 field editor）最容易撞上。重建后显式把焦点收口。
        view.window?.makeFirstResponder(activePane.focusTarget)
    }

    private func ensurePanes(upTo maxIndex: Int) {
        while pool.count <= maxIndex {
            // 新窗格开在活动窗格的当前位置（QSpace 惯例），首个开初始目录
            let dir = pool.isEmpty ? initialDirectory : activePane.activeTab.browser.current
            let pane = PaneViewController(directory: dir)
            pane.coordinator = coordinator
            pane.onRequestFocus = { [weak self, weak pane] in
                guard let self, let pane, let i = self.pool.firstIndex(where: { $0 === pane }) else { return }
                self.setActivePane(i)
            }
            pane.onLocationChange = { [weak self, weak pane] url in
                guard let self, let pane else { return }
                if pane === self.activePane { self.onActiveLocationChange?(url) }
            }
            pane.onStatusChange = { [weak self, weak pane] in
                guard let self, let pane else { return }
                if pane === self.activePane { self.onActiveStatusChange?() }
            }
            // G1：列宽这类只影响「重启后长相」的改动走几何口标脏（与拖分隔线同一出口）
            pane.onStateDirty = { [weak self] in self?.onLayoutGeometryChange?() }
            addChild(pane)
            pool.append(pane)
        }
    }

    private var currentGrid: NSView?
    /// 最大化前的整棵树（nil = 未最大化）。最大化只是临时视图，不写进会话
    private var restoreTree: LayoutNode?
    /// 比例尚未套用（新建/切布局/恢复）→ 此期间不采信 resize 回报，避免把刚恢复的比例冲掉
    private var needsProportionApply = false
    /// 程序化改分隔线期间置位：NSSplitView 会发 resize 通知，不能当成用户拖动
    private var isApplyingProportions = false

    private func rebuildGrid() {
        view.subviews.forEach { $0.removeFromSuperview() }
        let nominal = NSSize(width: 1200, height: 800)
        let grid = buildView(for: tree, rect: NSRect(origin: .zero, size: nominal))
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: view.topAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        currentGrid = grid
        needsProportionApply = true
        refreshActiveHighlight()
        view.needsLayout = true
    }

    /// 递归建视图：叶 = 窗格 view，分叉 = NSSplitView。
    /// 子视图先按目标比例给一个名义 frame 再加入——NSSplitView 按现有 frame 比例分配空间，
    /// 复用窗格带着旧 frame 进来会让某行/列塌陷（旧实装的教训）。
    private func buildView(for node: LayoutNode, rect: NSRect) -> NSView {
        switch node {
        case .pane(let index):
            let pane = pool[min(max(0, index), max(0, pool.count - 1))]
            let v = pane.view
            v.translatesAutoresizingMaskIntoConstraints = true
            // 必设 [.width,.height]：默认 none 会把残留 frame 转成必需固定尺寸约束，
            // 经约束引擎反推窗口坍缩（视图/布局切换后窗口被改尺寸的真凶，探针点名）
            v.autoresizingMask = [.width, .height]
            v.frame = rect
            return v

        case let .split(axis, factors, children):
            let split = NSSplitView()
            split.isVertical = (axis == .horizontal)
            split.dividerStyle = .thin
            split.delegate = self
            split.frame = rect

            let total = axis == .horizontal ? rect.width : rect.height
            let dividers = CGFloat(max(0, children.count - 1)) * split.dividerThickness
            let usable = max(0, total - dividers)
            var cursor: CGFloat = 0
            for (i, child) in children.enumerated() {
                let f = CGFloat(factors.indices.contains(i) ? factors[i] : 1.0 / Double(max(1, children.count)))
                let length = usable * f
                let childRect = axis == .horizontal
                    ? NSRect(x: rect.minX + cursor, y: rect.minY, width: length, height: rect.height)
                    : NSRect(x: rect.minX, y: rect.minY + cursor, width: rect.width, height: length)
                cursor += length + split.dividerThickness
                split.addArrangedSubview(buildView(for: child, rect: childRect))
            }
            return split
        }
    }

    /// 尺寸就绪后按树的 factors 落分隔线。
    /// 必须在真实布局尺寸就绪后执行；窗口尺寸未稳定前持续重放（只跑一次会在尺寸后续增长时
    /// 把空间全给末窗格 → 首行/首列塌陷）。
    private var lastLayoutSize: NSSize = .zero

    /// 窗口尺寸变化后必须重放比例。
    ///
    /// `viewDidLayout` 用「连续两帧 grid 尺寸相同」判定布局已稳定，但窗口从恢复中的中间尺寸
    /// 跳到最终尺寸时，可能只布局一帧就判稳定——比例按旧尺寸算完就锁死，分隔线位置整体偏。
    /// 实测（从磁盘恢复 factors=[0.3,0.7]）：窗口 1639pt 宽时左窗格渲染成 43%，不是 30%。
    /// 这里在窗口真实 resize 后重新进入 apply 阶段，让最终那次布局用最终尺寸重算。
    /// 用户拖分隔线不改窗口尺寸，所以不会干扰「拖拽自由」。
    private var resizeObserverInstalled = false

    private func installResizeObserverIfNeeded() {
        guard !resizeObserverInstalled, let window = view.window else { return }
        resizeObserverInstalled = true
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidResize(_:)),
                                               name: NSWindow.didResizeNotification,
                                               object: window)
    }

    @objc private func windowDidResize(_ note: Notification) {
        guard currentGrid != nil else { return }
        needsProportionApply = true
        lastLayoutSize = .zero
        view.needsLayout = true
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        installResizeObserverIfNeeded()
        super.viewDidLayout()
        guard needsProportionApply, let grid = currentGrid,
              grid.bounds.height > 1, grid.bounds.width > 1 else { return }
        isApplyingProportions = true
        applyProportions(in: tree, view: grid)
        isApplyingProportions = false
        if grid.bounds.size == lastLayoutSize {
            needsProportionApply = false  // 连续两次布局尺寸一致 = 稳定，交还用户拖拽自由
        }
        lastLayoutSize = grid.bounds.size
    }

    private func applyProportions(in node: LayoutNode, view: NSView) {
        guard case let .split(axis, factors, children) = node,
              let split = view as? NSSplitView else { return }
        let count = split.arrangedSubviews.count
        guard count > 1 else { return }
        let total = axis == .horizontal ? split.bounds.width : split.bounds.height
        guard total > 1 else { return }
        let usable = max(0, total - CGFloat(count - 1) * split.dividerThickness)

        var cursor: CGFloat = 0
        for i in 0..<(count - 1) {
            let f = CGFloat(factors.indices.contains(i) ? factors[i] : 1.0 / Double(count))
            cursor += usable * f
            split.setPosition(cursor, ofDividerAt: i)
            cursor += split.dividerThickness
        }
        for (childNode, childView) in zip(children, split.arrangedSubviews) {
            applyProportions(in: childNode, view: childView)
        }
    }

    /// 从真实视图读回比例写进树（用户拖完分隔线）
    private func captureFactors(in node: LayoutNode, view: NSView) -> LayoutNode {
        guard case let .split(axis, _, children) = node,
              let split = view as? NSSplitView else { return node }
        let subviews = split.arrangedSubviews
        guard subviews.count == children.count, subviews.count > 1 else { return node }

        let sizes = subviews.map { axis == .horizontal ? $0.frame.width : $0.frame.height }
        let total = sizes.reduce(0, +)
        guard total > 0 else { return node }
        let factors = sizes.map { Double($0 / total) }
        let newChildren = zip(children, subviews).map { captureFactors(in: $0, view: $1) }
        return .split(axis: axis, factors: factors, children: newChildren)
    }

    // MARK: 焦点协调

    func setActivePane(_ index: Int) {
        guard tree.paneIndices.contains(index), pool.indices.contains(index) else { return }
        let sameAsActive = (index == activePaneIndex)
        activePaneIndex = index
        refreshActiveHighlight()                         // 幂等且廉价：多窗格 restore/首布局着色须恒执行
        view.window?.makeFirstResponder(activePane.focusTarget)
        // 同窗格点击：不重推位置/状态。窗格内选中变化本就经 pane.onStatusChange 更新甲板，
        // 此处再推一次是"改选中前的旧值" → 双刷卡顿（I-33）；跨窗格切换才需要这一推。
        guard !sameAsActive else { return }
        onActiveLocationChange?(activePane.activeTab.browser.current)
        onActiveStatusChange?()
    }

    private func refreshActiveHighlight() {
        // 单窗格不描色（无歧义时不加视觉噪声）；非活动窗格仅多窗格时暗化
        let multi = tree.paneCount > 1
        let visible = Set(tree.paneIndices)
        for (i, pane) in pool.enumerated() {
            let active = multi && i == activePaneIndex && visible.contains(i)
            pane.setActive(active, dimmed: visible.contains(i) && !active)
        }
    }

    /// 外观变更后重刷各窗格描色/暗化（强调色/高亮开关/暗化 alpha 即时生效）
    func refreshTheme() {
        refreshActiveHighlight()
    }

    /// Tab 键循环窗格焦点（按树的阅读顺序走）
    func cycleFocus(backward: Bool = false) {
        let order = tree.paneIndices
        guard order.count > 1, let pos = order.firstIndex(of: activePaneIndex) else { return }
        let next = backward ? (pos - 1 + order.count) % order.count : (pos + 1) % order.count
        setActivePane(order[next])
    }

    // MARK: Q-5 树操作（切分 / 关闭 / 最大化 —— 都只是对树的本地改写）

    /// 最大化态下做结构操作：先展开，免得「切一刀」把其它窗格的位置弄丢
    private func expandIfMaximized() {
        if let saved = restoreTree {
            restoreTree = nil
            tree = saved
        }
    }

    /// 就地切分活动窗格：新窗格开在同一目录，切完即成为活动窗格
    @discardableResult
    func splitActivePane(axis: LayoutNode.Axis) -> Bool {
        expandIfMaximized()
        let newIndex = pool.count          // 池下标只增不减：避免已有窗格的索引漂移
        guard let newTree = tree.splitting(leaf: activePaneIndex, axis: axis, newIndex: newIndex) else {
            return false
        }
        apply(tree: newTree, preset: nil)
        setActivePane(newIndex)
        return true
    }

    /// 同轴镜像整个布局（QSpace flip_horizontal / flip_vertical）
    @discardableResult
    func flipLayout(axis: LayoutNode.Axis) -> Bool {
        guard tree.paneCount > 1 else { return false }
        let mirrored = tree.mirrored(axis: axis)
        guard mirrored != tree else { return false }   // 该轴没有可翻转的分叉
        // 镜像后活动窗格仍是同一个叶，无需改 activePaneIndex
        apply(tree: mirrored, preset: nil)
        return true
    }

    /// 增量调整活动窗格占比（QSpace increase/decrease_pane_width/height）
    @discardableResult
    func resizeActivePane(axis: LayoutNode.Axis, delta: Double) -> Bool {
        guard tree.paneCount > 1 else { return false }
        guard let resized = tree.resizing(leaf: activePaneIndex, axis: axis, delta: delta) else {
            return false   // 已到最小占比或该轴无分叉
        }
        apply(tree: resized, preset: nil)
        return true
    }

    /// 该轴是否还有可翻转的分叉（菜单可用性用）
    func canFlip(axis: LayoutNode.Axis) -> Bool {
        tree.paneCount > 1 && tree.mirrored(axis: axis) != tree
    }

    /// 该轴上活动窗格是否还能增/减（到最小占比后菜单项应灰掉）
    func canResize(axis: LayoutNode.Axis, delta: Double) -> Bool {
        tree.paneCount > 1
            && tree.resizing(leaf: activePaneIndex, axis: axis, delta: delta) != nil
    }

    /// 朝某方向是否还有相邻窗格可换位（F1：边上时菜单项灰掉，而不是点了没反应）
    func canMoveActivePane(direction: LayoutNode.MoveDirection) -> Bool {
        tree.paneCount > 1 && tree.neighbor(of: activePaneIndex, direction: direction) != nil
    }

    /// 把活动窗格与指定方向的邻居换位（布局形状与比例不变，只换内容归属）
    @discardableResult
    func moveActivePane(direction: LayoutNode.MoveDirection) -> Bool {
        guard tree.paneCount > 1,
              let moved = tree.moving(leaf: activePaneIndex, direction: direction) else { return false }
        // 活动窗格索引不变：它还是同一个叶（携带同一套浏览状态），只是换了位置
        apply(tree: moved, preset: nil)
        return true
    }

    /// 关闭窗格（最后一个不关——那是关窗的事）
    @discardableResult
    func closePane(_ index: Int) -> Bool {
        expandIfMaximized()
        guard tree.paneCount > 1, let newTree = tree.removing(leaf: index) else { return false }
        let survivors = newTree.paneIndices
        let closingActive = (index == activePaneIndex)
        // 后继活动窗格：优先「同位置的下一个」，没有则最后一个
        // （关掉最右列不该跳回最左——QSpace 也是往邻近塌）
        let next: Int = {
            guard closingActive else { return activePaneIndex }
            if let hit = survivors.first(where: { $0 > index }) { return hit }
            return survivors.last ?? survivors[0]
        }()
        apply(tree: newTree, preset: PaneLayout(matching: newTree))
        setActivePane(next)
        return true
    }

    /// 最大化 / 还原活动窗格：最大化只是把树临时收成单叶，还原用保存的整棵树
    func toggleMaximizeActivePane() {
        if let saved = restoreTree {
            let target = activePaneIndex
            restoreTree = nil
            apply(tree: saved, preset: PaneLayout(matching: saved))
            setActivePane(target)
            return
        }
        guard tree.paneCount > 1 else { return }
        restoreTree = tree
        apply(tree: .pane(activePaneIndex), preset: .single)
    }

    var isPaneMaximized: Bool { restoreTree != nil }
    var treePaneCount: Int { tree.paneCount }

    // MARK: 会话快照/恢复（M11 / Q-1 加树）

    func sessionWindow() -> SessionWindow {
        // 最大化是临时视图：落盘用最大化前的整棵树，否则「最大化状态下退出」会把布局永久压成单窗格
        let savedTree = restoreTree ?? tree
        return SessionWindow(layoutRaw: (PaneLayout(matching: savedTree) ?? preset).rawValue,
                             panes: savedTree.paneIndices.compactMap {
                                 pool.indices.contains($0) ? pool[$0].sessionPane() : nil
                             },
                             activePaneIndex: activePaneIndex,
                             layoutTree: savedTree)
    }

    func restoreSession(_ w: SessionWindow) {
        _ = view  // 先强制 loadView（窗格池就位）
        let restoredTree = w.resolvedTree
        apply(tree: restoredTree, preset: PaneLayout(rawValue: w.layoutRaw))

        for index in restoredTree.paneIndices
        where pool.indices.contains(index) && w.panes.indices.contains(index) {
            let pane = pool[index]
            let sp = w.panes[index]
            // 目标态与窗格现态**逐字段相同** → 不重建：保住浏览历史 / 选中 / 滚动位置。
            // 「新建工作区 = 复制当前工作区」会拿现态原样造快照，只有活动窗格可能换路径；
            // 无条件 installTab 会把用户根本没碰的那些窗格连 BrowserState 一起换新——
            // 切回去 ⌘[ 后退失灵、选中消失、列表滚回顶部。外部打开默认走这条，每次都中。
            guard pane.sessionPane() != sp else { continue }
            pane.restoreSession(sp)
        }
        setActivePane(min(max(0, w.activePaneIndex), max(0, restoredTree.paneCount - 1)))
    }

    // MARK: 菜单命令

    @objc func applyLayout(_ sender: NSMenuItem) {
        guard let layout = PaneLayout(rawValue: sender.tag) else { return }
        apply(layout: layout)
    }
}

extension PaneGridController: NSSplitViewDelegate {
    /// 用户拖动分隔线 → 把真实比例写回树（Q-1：比例可持久化）
    func splitViewDidResizeSubviews(_ notification: Notification) {
        guard !isApplyingProportions, !needsProportionApply,
              let grid = currentGrid,
              let split = notification.object as? NSSplitView,
              split.isDescendant(of: grid) else { return }

        let updated = captureFactors(in: tree, view: grid)
        guard updated != tree else { return }
        let before = preset
        tree = updated
        if let matched = PaneLayout(matching: updated), matched != before {
            preset = matched
            onPresetChanged?(matched)
        }
        onLayoutGeometryChange?()
    }
}

extension PaneGridController: @preconcurrency NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(applyLayout(_:)) {
            menuItem.state = menuItem.tag == preset.rawValue ? .on : .off
        }
        return true
    }
}
