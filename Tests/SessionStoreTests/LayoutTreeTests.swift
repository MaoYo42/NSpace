import Testing
import Foundation
import SessionStore

/// Q-1 布局树：预设 ↔ 树的双向映射、比例持久化、旧档案迁移。
/// 这些断言都是纯值语义（不碰 AppKit），所以放在 SessionStore 的黑盒套件里。
@Suite struct LayoutTreeTests {

    // MARK: 预设

    @Test func everyPresetCoversPaneIndicesExactlyOnce() {
        for preset in LayoutPreset.allCases {
            let tree = preset.tree
            #expect(tree.isValid(forPaneCount: tree.paneCount),
                    "预设 \(preset) 的叶索引必须是 0..<n 各一次")
            #expect(tree.paneIndices == Array(0..<tree.paneCount),
                    "预设 \(preset) 的叶索引应按阅读顺序排列")
        }
    }

    @Test func presetPaneCounts() {
        #expect(LayoutPreset.single.tree.paneCount == 1)
        #expect(LayoutPreset.dualH.tree.paneCount == 2)
        #expect(LayoutPreset.dualV.tree.paneCount == 2)
        #expect(LayoutPreset.tripleH.tree.paneCount == 3)
        #expect(LayoutPreset.quad.tree.paneCount == 4)
    }

    @Test func quadIsTwoRowsOfTwo() {
        guard case let .split(axis, _, rows) = LayoutPreset.quad.tree else {
            Issue.record("四宫格根节点必须是分叉"); return
        }
        #expect(axis == .vertical, "四宫格先上下切")
        #expect(rows.count == 2)
        for row in rows {
            guard case let .split(rowAxis, _, cols) = row else {
                Issue.record("每行必须再左右切"); return
            }
            #expect(rowAxis == .horizontal)
            #expect(cols.count == 2)
        }
    }

    /// 匹配忽略比例：用户拖过分隔线，甲板仍应点亮「双列」
    @Test func presetMatchingIgnoresFactors() {
        let dragged: LayoutNode = .split(axis: .horizontal, factors: [0.28, 0.72],
                                        children: [.pane(0), .pane(1)])
        #expect(LayoutPreset(matching: dragged) == .dualH)
        // 结构不同就不该乱认
        let different: LayoutNode = .split(axis: .vertical, factors: [0.5, 0.5],
                                          children: [.pane(0), .pane(1)])
        #expect(LayoutPreset(matching: different) == .dualV)
        #expect(LayoutPreset(matching: .pane(0)) == .single)
    }

    // MARK: 编解码

    @Test func treeRoundTripsThroughJSON() throws {
        let tree = LayoutPreset.quad.tree
        let data = try JSONEncoder().encode(tree)
        let back = try JSONDecoder().decode(LayoutNode.self, from: data)
        #expect(back == tree)
        // JSON 里应能直读出 kind/axis/factors，便于人工排查会话文件
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("\"kind\":\"split\""))
        #expect(text.contains("\"axis\":\"vertical\""))
    }

    @Test func badFactorCountFallsBackToEqualShare() throws {
        // 比例数与子节点数不符 → 等分兜底，而不是让整份会话解码失败
        let json = """
        {"kind":"split","axis":"horizontal","factors":[0.9],
         "children":[{"kind":"pane","pane":0},{"kind":"pane","pane":1}]}
        """
        let node = try JSONDecoder().decode(LayoutNode.self, from: Data(json.utf8))
        guard case let .split(_, factors, _) = node else {
            Issue.record("应为分叉"); return
        }
        #expect(factors == [0.5, 0.5])
    }

    @Test func unknownKindThrows() {
        let json = #"{"kind":"hexagon"}"#
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(LayoutNode.self, from: Data(json.utf8))
        }
    }

    // MARK: 会话迁移

    @Test func sessionWindowCarriesTree() throws {
        let window = SessionWindow(
            layoutRaw: LayoutPreset.dualH.rawValue,
            panes: [SessionPane(tab: SessionTab(path: "/tmp")),
                    SessionPane(tab: SessionTab(path: "/usr"))],
            activePaneIndex: 1,
            layoutTree: .split(axis: .horizontal, factors: [0.35, 0.65],
                               children: [.pane(0), .pane(1)]))
        let data = try JSONEncoder().encode(window)
        let back = try JSONDecoder().decode(SessionWindow.self, from: data)
        #expect(back.layoutTree == window.layoutTree)
        #expect(back.resolvedTree == window.layoutTree)
    }

    /// 旧档案没有 layoutTree：按 layoutRaw 派生，比例等分
    @Test func legacyWindowWithoutTreeDerivesFromPreset() throws {
        let json = """
        {"layoutRaw":2,"activePaneIndex":0,"panes":[
          {"tab":{"path":"/tmp","sortKey":"name","sortAscending":true,"includeHidden":false}},
          {"tab":{"path":"/usr","sortKey":"name","sortAscending":true,"includeHidden":false}}]}
        """
        let window = try JSONDecoder().decode(SessionWindow.self, from: Data(json.utf8))
        #expect(window.layoutTree == nil)
        #expect(window.resolvedTree == LayoutPreset.dualH.tree)
    }

    /// 旧档案窗格数与预设对不上（四宫格却只有 2 个窗格）→ 退化成等分线性树，不许出现悬空索引
    @Test func legacyWindowWithMismatchedPaneCountFallsBackToLinear() throws {
        let json = """
        {"layoutRaw":5,"activePaneIndex":0,"panes":[
          {"tab":{"path":"/tmp","sortKey":"name","sortAscending":true,"includeHidden":false}},
          {"tab":{"path":"/usr","sortKey":"name","sortAscending":true,"includeHidden":false}}]}
        """
        let window = try JSONDecoder().decode(SessionWindow.self, from: Data(json.utf8))
        let tree = window.resolvedTree
        #expect(tree.paneCount == 2)
        #expect(tree.isValid(forPaneCount: 2))
        #expect(tree == .linear(axis: .horizontal, count: 2))
    }
}

/// Q-5 前置：树的三类纯变换（切分 / 移除 / 父轴查询）。
/// 这些是「就地切分、关闭窗格」的全部逻辑——没有 AppKit，可以穷举验证。
@Suite struct LayoutTreeOpsTests {

    @Test func splittingLeafReplacesItWithTwoPanes() throws {
        let tree = LayoutPreset.dualH.tree          // [0][1] 左右
        let split = try #require(tree.splitting(leaf: 0, axis: .vertical, newIndex: 2))
        #expect(split.paneCount == 3)
        #expect(split.isValid(forPaneCount: 3))
        // 原叶留在前半、新叶在后半，且是上下切（不被父轴带跑）
        guard case let .split(axis, _, children) = split else {
            Issue.record("根仍应是分叉"); return
        }
        #expect(axis == .horizontal, "根的方向不变")
        guard case let .split(innerAxis, _, innerChildren) = children[0] else {
            Issue.record("第 0 列应被就地切开"); return
        }
        #expect(innerAxis == .vertical)
        #expect(innerChildren == [.pane(0), .pane(2)])
    }

    @Test func splittingMissingLeafReturnsNil() {
        #expect(LayoutPreset.dualH.tree.splitting(leaf: 9, axis: .horizontal, newIndex: 2) == nil)
    }

    @Test func removingMiddleLeafKeepsIndicesAndNormalizes() throws {
        let tree = LayoutPreset.tripleH.tree        // [0][1][2]
        let after = try #require(tree.removing(leaf: 1))
        #expect(after.paneCount == 2)
        // 契约：移除**不重编号**——池下标只增不减（PaneGridController 用 paneIndices.max()
        // 补齐池），所以留下的叶保持原索引，出现空洞是预期行为，不能用 isValid 校验。
        #expect(after.paneIndices == [0, 2])
        // 三列去掉中间 → 两列，比例按原值归一（不是留下 0.33/0.33 让右侧空一块）
        guard case let .split(axis, factors, children) = after else {
            Issue.record("塌缩后仍应是分叉"); return
        }
        #expect(axis == .horizontal)
        #expect(children == [.pane(0), .pane(2)])
        #expect(abs(factors.reduce(0, +) - 1.0) < 1e-9, "比例必须归一")
        #expect(abs(factors[0] - 0.5) < 1e-9, "两列各 50%")
    }

    @Test func removingLastLeafReturnsNil() {
        #expect(LayoutPreset.single.tree.removing(leaf: 0) == nil)
    }

    @Test func removingFromQuadCollapsesItsRow() throws {
        let tree = LayoutPreset.quad.tree           // 上[0][1] 下[2][3]
        let after = try #require(tree.removing(leaf: 1))
        #expect(after.paneCount == 3)
        #expect(after.paneIndices == [0, 2, 3], "空洞允许，索引不重排")
        // 上排只剩 [0]，应塌成单叶而不是「单孩子分叉」
        guard case let .split(_, _, rows) = after else {
            Issue.record("根仍是上下分叉"); return
        }
        #expect(rows[0] == .pane(0))
    }

    @Test func parentAxisQuery() {
        #expect(LayoutPreset.dualH.tree.axisOfParent(of: 0) == .horizontal)
        #expect(LayoutPreset.dualV.tree.axisOfParent(of: 1) == .vertical)
        #expect(LayoutPreset.quad.tree.axisOfParent(of: 2) == .horizontal, "四宫格里每格父轴是左右")
        #expect(LayoutPreset.single.tree.axisOfParent(of: 0) == nil, "根叶没有父轴")
    }

    // MARK: 镜像 / 转置 / 增量占比

    @Test func mirrorHorizontalSwapsColumnsOnly() throws {
        let tree = LayoutPreset.dualH.tree           // [0][1]
        let mirrored = tree.mirrored(axis: .horizontal)
        guard case let .split(axis, factors, children) = mirrored else {
            Issue.record("应仍是分叉"); return
        }
        #expect(axis == .horizontal, "镜像不换轴")
        #expect(children == [.pane(1), .pane(0)], "两列互换")
        #expect(factors == [0.5, 0.5])
        // 幂等：镜像两次回到原树
        #expect(mirrored.mirrored(axis: .horizontal) == tree)
    }

    @Test func mirrorVerticalLeavesHorizontalSplitsAlone() {
        let tree = LayoutPreset.dualH.tree
        #expect(tree.mirrored(axis: .vertical) == tree, "纯左右布局垂直镜像应无变化")
    }

    @Test func transposeSwapsEveryAxis() throws {
        let tree = LayoutPreset.quad.tree            // 上[0][1] / 下[2][3]
        let t = tree.transposed()
        #expect(t.paneCount == 4)
        #expect(t.paneIndices == [0, 1, 2, 3])
        guard case let .split(rootAxis, _, cols) = t else {
            Issue.record("根应是分叉"); return
        }
        #expect(rootAxis == .horizontal, "四宫格转置后根变左右")
        guard case let .split(colAxis, _, firstCol) = cols[0] else {
            Issue.record("第一列应是上下分叉"); return
        }
        #expect(colAxis == .vertical)
        // 转置只换轴、不重排元素：原来的上排 [0][1] 变成左列上下堆叠
        #expect(firstCol == [.pane(0), .pane(1)], "顺序保持行优先")
        #expect(t.transposed() == tree, "转置两次回到原树")
    }

    @Test func resizeMovesFactorBetweenSiblings() throws {
        let tree = LayoutPreset.dualH.tree           // 50/50
        let widened = try #require(tree.resizing(leaf: 0, axis: .horizontal, delta: 0.05))
        guard case let .split(_, factors, _) = widened else {
            Issue.record("应仍是分叉"); return
        }
        #expect(abs(factors[0] - 0.55) < 1e-9, "目标 +5%")
        #expect(abs(factors[1] - 0.45) < 1e-9, "兄弟 -5%")
        #expect(abs(factors.reduce(0, +) - 1.0) < 1e-9, "总和守恒")
    }

    @Test func resizeClampsAtMinimum() throws {
        let tree = LayoutPreset.dualH.tree
        // 一路压到极限：每次都该成功，直到触底
        var current: LayoutNode? = tree
        var steps = 0
        while let t = current, let next = t.resizing(leaf: 0, axis: .horizontal, delta: -0.05) {
            current = next
            steps += 1
            #expect(steps < 100, "必须收敛，不能无限缩小")
        }
        let bottom = try #require(current)
        guard case let .split(_, factors, _) = bottom else {
            Issue.record("应仍是分叉"); return
        }
        #expect(factors[0] >= 0.08 - 1e-9, "不低于最小占比 8%")
        #expect(factors[0] < 0.15, "确实压到了底线附近")
        #expect(tree.resizing(leaf: 0, axis: .horizontal, delta: -0.05) != nil, "首次应可缩")
    }

    @Test func resizeOnWrongAxisReturnsNil() {
        // 纯左右布局调高度：没有垂直分叉可调
        #expect(LayoutPreset.dualH.tree.resizing(leaf: 0, axis: .vertical, delta: 0.05) == nil)
    }

    // MARK: 叶几何与移动（F1）

    @Test func quadLeafRectsAreQuarterSquares() throws {
        let rects = LayoutPreset.quad.tree.leafRects()
        #expect(rects.count == 4)
        let zero = try #require(rects[0])
        let three = try #require(rects[3])
        #expect(abs(zero.x) < 1e-9 && abs(zero.y) < 1e-9)
        #expect(abs(zero.w - 0.5) < 1e-9 && abs(zero.h - 0.5) < 1e-9)
        #expect(abs(three.x - 0.5) < 1e-9 && abs(three.y - 0.5) < 1e-9)
    }

    @Test func quadNeighborsFollowVisualDirections() {
        let tree = LayoutPreset.quad.tree      // 上[0][1] / 下[2][3]
        #expect(tree.neighbor(of: 0, direction: .right) == 1)
        #expect(tree.neighbor(of: 0, direction: .down) == 2)
        #expect(tree.neighbor(of: 3, direction: .up) == 1)
        #expect(tree.neighbor(of: 3, direction: .left) == 2)
        // 四个角都在最边上：往外的方向没有邻居
        #expect(tree.neighbor(of: 0, direction: .left) == nil)
        #expect(tree.neighbor(of: 0, direction: .up) == nil)
        #expect(tree.neighbor(of: 3, direction: .right) == nil)
        #expect(tree.neighbor(of: 3, direction: .down) == nil)
    }

    @Test func diagonalIsNotANeighbor() {
        // 0 号在左上，3 号在右下：斜对角不能算「下」或「右」
        let tree = LayoutPreset.quad.tree
        #expect(tree.neighbor(of: 0, direction: .down) != 3)
        #expect(tree.neighbor(of: 0, direction: .right) != 3)
    }

    @Test func tripleMiddleHasBothSides() {
        let tree = LayoutPreset.tripleH.tree
        #expect(tree.neighbor(of: 1, direction: .left) == 0)
        #expect(tree.neighbor(of: 1, direction: .right) == 2)
        #expect(tree.neighbor(of: 1, direction: .up) == nil)
    }

    @Test func movingSwapsLeavesKeepingShape() throws {
        let tree = LayoutPreset.quad.tree
        let moved = try #require(tree.moving(leaf: 0, direction: .right))
        // 形状与比例一个不差，只有叶编号换了位置
        #expect(moved.leafRects().count == 4)
        let rects = moved.leafRects()
        #expect(abs(try #require(rects[0]).x - 0.5) < 1e-9, "0 号跑到右边去了")
        #expect(abs(try #require(rects[1]).x) < 1e-9, "1 号跑到左边去了")
        // 再移回来必须还原（换位可逆）
        #expect(try #require(moved.moving(leaf: 0, direction: .left)) == tree)
    }

    @Test func movingAtEdgeReturnsNil() {
        let tree = LayoutPreset.quad.tree
        #expect(tree.moving(leaf: 0, direction: .left) == nil)
        #expect(tree.moving(leaf: 0, direction: .up) == nil)
    }

    @Test func movingAcrossDifferentSizesStillWorks() throws {
        // 左 30% / 右 70% 的两列：换位后比例仍在原处，只是内容对调
        let tree: LayoutNode = .split(axis: .horizontal, factors: [0.3, 0.7],
                                      children: [.pane(0), .pane(1)])
        let moved = try #require(tree.moving(leaf: 0, direction: .right))
        guard case let .split(axis, factors, children) = moved else {
            Issue.record("应仍是分叉"); return
        }
        #expect(axis == .horizontal)
        #expect(factors == [0.3, 0.7], "比例表不动")
        #expect(children == [.pane(1), .pane(0)], "内容对调")
    }
}

/// F2：12 个预设与 QSpace 对齐后的契约。
///
/// 取证来源：QSpace 布局面板截图（12 个图标，4 列 × 3 行）+ `JHSLayoutPickerViewController.nib`
/// 里的 `icon_layout_template_0..11` + 文案里的 7 个名称。索引 3/4/5/6/7 那五种混合型
/// 没有文字名，形态是从面板图标读出来的。
@Suite struct LayoutPresetCoverageTests {

    @Test func hasTwelvePresetsIncludingLegacyRawValues() {
        #expect(LayoutPreset.allCases.count == 12)
        // 1..5 是旧档案里的 layoutRaw，语义必须一字不变
        #expect(LayoutPreset(rawValue: 1) == .single)
        #expect(LayoutPreset(rawValue: 2) == .dualH)
        #expect(LayoutPreset(rawValue: 3) == .dualV)
        #expect(LayoutPreset(rawValue: 4) == .tripleH)
        #expect(LayoutPreset(rawValue: 5) == .quad)
        #expect(LayoutPreset(rawValue: 12) == .fourRows)
    }

    @Test func everyPresetTreeIsWellFormed() {
        for preset in LayoutPreset.allCases {
            let tree = preset.tree
            #expect(tree.isValid(forPaneCount: tree.paneCount),
                    "\(preset) 的叶索引必须恰好是 0..<n")
        }
    }

    @Test func presetPaneCountsMatchTheirShapes() {
        #expect(LayoutPreset.single.tree.paneCount == 1)
        for p in [LayoutPreset.dualH, .dualV] { #expect(p.tree.paneCount == 2) }
        for p in [LayoutPreset.tripleH, .tripleV, .leftOneRightTwo,
                  .leftTwoRightOne, .topOneBottomTwo, .topTwoBottomOne] {
            #expect(p.tree.paneCount == 3, "\(p) 应是三窗格")
        }
        for p in [LayoutPreset.quad, .fourColumns, .fourRows] {
            #expect(p.tree.paneCount == 4, "\(p) 应是四窗格")
        }
    }

    @Test func mixedLayoutsSplitInTheRightDirection() throws {
        // 左一右二：根是左右，右列里再上下分
        guard case let .split(axis, _, kids) = LayoutPreset.leftOneRightTwo.tree else {
            Issue.record("根应是分叉"); return
        }
        #expect(axis == .horizontal)
        #expect(kids[0] == .pane(0), "左边是单个窗格")
        guard case let .split(inner, _, right) = kids[1] else {
            Issue.record("右列应再分"); return
        }
        #expect(inner == .vertical, "右侧上下分")
        #expect(right == [.pane(1), .pane(2)])

        // 上二下一：根是上下，上排里再左右分
        guard case let .split(vAxis, _, vKids) = LayoutPreset.topTwoBottomOne.tree else {
            Issue.record("根应是分叉"); return
        }
        #expect(vAxis == .vertical)
        #expect(vKids[1] == .pane(2), "下边是单个窗格")
        guard case let .split(hAxis, _, top) = vKids[0] else {
            Issue.record("上排应再分"); return
        }
        #expect(hAxis == .horizontal)
        #expect(top == [.pane(0), .pane(1)])
    }

    @Test func allPresetsAreStructurallyDistinct() {
        // 结构重复会让 init?(matching:) 的命中变得不可预测（第一个匹配胜出），
        // 甲板与菜单点亮到错的预设。这里直接两两比。
        let all = LayoutPreset.allCases
        for i in all.indices {
            for j in all.indices where j > i {
                #expect(!all[i].tree.sameShape(as: all[j].tree),
                        "\(all[i]) 与 \(all[j]) 结构重复")
            }
        }
    }

    @Test func matchingFindsEachPresetByItsOwnTree() {
        for preset in LayoutPreset.allCases {
            #expect(LayoutPreset(matching: preset.tree) == preset,
                    "\(preset) 的树应能匹配回自己")
        }
    }

    @Test func matchingIgnoresProportions() {
        // 用户拖过分隔线后，甲板不该认不出当前布局
        let dragged: LayoutNode = .split(axis: .horizontal, factors: [0.23, 0.77],
                                         children: [.pane(0), .pane(1)])
        #expect(LayoutPreset(matching: dragged) == .dualH)
    }
}
