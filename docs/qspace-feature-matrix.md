# QSpace Pro 功能矩阵 × NSpace 现状

> 2026-11-22。数据来源：`~/QSpace-RE/inventory/`（`strings-zh.tsv` 1722 条词汇、`settings-zh.md` 25 个设置页 850 条选项）+ 二进制里的 287 条命令 ID + 运行时配置文件。
> 本表按「用户能不能感知」排序，不按代码模块。✅ 对齐 / 🟡 部分或有取舍 / 🚧 进行中 / ❌ 缺。

## 一、窗口与布局

| 能力 | QSpace 证据 | NSpace 现状 | 判定 |
|---|---|---|---|
| 多工作区标签（一窗多工作区、独立快捷键、自动保存恢复） | `JHSWorkspaceTabData` / `workspaces()` / `workspace_list` | `WorkspaceManager` + 甲板标签条，MRU 回退、上限淘汰 | ✅ |
| 工作区克隆 / 存为标签 / 删除 | `clone_current_workspace` `clone_current_workspace_to_tab` `delete_current_workspace` | 新建=复制现态 | 🟡 缺「克隆到新标签」「删除」显式入口 |
| 12 个布局预设 | `apply_layout_0..11` | F2 已落地，12 个齐全（形态按面板截图逐一确认，见 `qspace-ui-inventory.md` §1） | ✅ 新增 |
| 12 预设的**序号顺序** | 面板按 4×3 网格：单/2列/2行/2×2/四种混合/3行/3列/4列/4行 | rawValue 1..5 保持旧义，新增 6..12 排在后面 | 🟡 键位稳定优先，序号与 QSpace 不同 |
| 任意嵌套切分（树） | `.qs` 的 `rootNode{arrangement,children}` | Q-1 已落地（`LayoutNode`） | ✅ 新增 |
| 分隔线比例持久化 | `layoutFactors` | Q-1 已落地（拖拽写回树 + 标脏落盘） | ✅ 新增（端到端断言待补） |
| 就地切分 / 关闭窗格 / 最大化 | `layout_split_*` `maximize_pane` `close` | Q-5 已落地（⌃⌘D / ⌃⌘⇧D / ⌃⌘M / ⌃⌘W） | ✅ 新增 |
| 镜像（左右/上下互换）与增量调宽 | `flip_horizontal` `flip_vertical` `increase/decrease_pane_width/height` | Q-5 第二批已落地（⌃⌥⌘H / ⌃⌥⌘V / ⌃⌘←→↑↓，5% 步长，8% 下限） | ✅ 新增 |
| 移动窗格到另一位置 | `move_view_to_left/right/top/bottom` | Q-5 收尾已落地（⌃⌘⇧←→↑↓，与相邻窗格换位） | ✅ 新增 |
| 每窗格多标签（钉住、跨窗格拖、⌘1..9 直达） | `JHSPaneTabBarView` `paneData.tabs[]` `show_tab_1..9` | v0.19.26 主动退役 | ❌ 待决策 D-1 |

## 二、浏览与视图

| 能力 | QSpace 证据 | NSpace 现状 | 判定 |
|---|---|---|---|
| 三视图（列表/图标/分栏） | `as_list_view` `as_icons_view` `as_columns_view` | 三视图齐（列表 1224 行 / 图标 974 / 分栏 856） | ✅ |
| 列显隐 + 列宽持久化 | `visibleColumns` `columnWidths` | 列宽已进会话（G1，弹性首列除外）；列显隐仍是全局偏好 | 🟡 列宽 ✅ / 显隐待下沉 |
| 分组（9 种：类型/应用/日期×4/大小/标签/无） | `group_by_*` 9 条命令 | 9 种里 7 种：种类/应用程序/上次打开/添加/修改/创建/大小/扩展名 + 不分组；维度与排序解耦（v0.23.0） | 🟡 缺「标签」（无标签体系）与「管理种类」自定义规则 |
| 图标大小档位（lod） | `lod` / `zoom_in` `zoom_out` | `DisplayZoom` + ⌘滚轮 | ✅ |
| 侧预览（每列可开、宽度记忆） | `sidePreviews` `sidePreviewWidths` `right_preview` `bottom_preview` | 无 | ❌ |
| 列表「简要信息」行 | `showBriefInfos` `showBriefInfoSizes` | 无 | ❌ |
| 视图样式保存/切换 | `view_styles.conf` `JHSViewStyleManagerPanel` | 无 | ❌ |
| 浏览历史（含滚动位置、按视图类型记忆排序） | `histories[{vt,scr_y,u,visited_at}]` `historyIndex` | 滚动位置已落地（Q-4：路径级记忆，前进/后退/重入都回到原处）；排序未按视图类型分记 | 🟡 只差按视图分记 |
| 锁定当前位置 | `lockedLocation` | 无 | ❌ |
| 起始位置折叠 | `startPathCollapsed` | 无 | ❌ |

## 三、导航与侧栏

| 能力 | QSpace 证据 | NSpace 现状 | 判定 |
|---|---|---|---|
| 面包屑 + 可编辑地址栏 + 补全 | `JHSAddressBarSettingsView` 22 项 | `BreadcrumbBar` 513 行 + `PathEditorField` + PathComplete | ✅ |
| 前往菜单（家/桌面/文稿/下载/应用/iCloud/上层/路径） | `go_*` 8 条 | 齐 | ✅ |
| 侧栏四类分组（位置/服务器/卷/标签） | `sidebar.conf` `type` 1..4 | 三类（书签/iCloud/卷） | 🟡 缺服务器、标签 |
| 双栏侧栏 | `sidebar2Width` `sidebar2` | 无 | ❌ |
| 侧栏自定义（排序/别名/强调色/搜索框） | `aliasName` `filter_sidebar` | 可排序、可重命名 | 🟡 |
| 快速位置（Quick Locations） | `JHSQuickLocationSettingsView` 33 项 | 无 | ❌ |

## 四、文件操作

| 能力 | QSpace 证据 | NSpace 现状 | 判定 |
|---|---|---|---|
| 复制/移动/粘贴/剪切/副本/删除 | 基础命令 | OperationKernel + 11 种 OperationSpec | ✅ |
| 跨窗格方向操作（到左/右/上/下窗格） | `copy_item_to_left_view` 等 8 条 | F5/F6 到「另一窗格」 | 🟡 只有双向，没有四向 |
| 冲突裁决（替换/跳过/保留/合并/重命名 + 应用全部） | `JHSFileOperationConflict*` | 五选一 + 自源冲突安全收敛（M27） | ✅ 更强 |
| 部分成功如实汇报 | — | `OperationReceipt.failures` | ✅ 独有 |
| 扁平化文件夹 / 合并窗口 | `flatten_folder` `merge_all_windows` | 无 | ❌ |
| 文件锁 / 提权操作 | `JHSFileOperationLockManager` `JHSAdminAuthorizationController` | 无（无特权 helper） | ❌ |
| 拖拽（同卷移动/跨卷复制、spring-loaded、拖到面包屑） | 行为页「同磁盘时移动，跨磁盘时复制」 | 已实现 | ✅ |
| 撤销 / 放回原处 | `undo` `put_back` | TrashLedger + ⌘Z | ✅ |

## 五、暂存架 / 搜索 / 归档

| 能力 | QSpace 证据 | NSpace 现状 | 判定 |
|---|---|---|---|
| 暂存架（面板 + 浮窗 + 批量落地 + 分享 + AirDrop） | `JHSStashShelf*` `floating_stash_shelf` | 面板 + 浮窗 + 批移动/复制/AirDrop | ✅ |
| 暂存架自动隐藏 / 网页图片拖入 | 行为页「自动隐藏暂存浮窗」 | 无自动隐藏 | 🟡 |
| 全局搜索 / 工作区搜索 / 当前目录搜索 | `spotlight_search(_in_current_location/_workspace)` | ⌘F / ⇧⌘F + 2000 上限 + frecency 排序 | ✅ 排序更强，覆盖面略窄 |
| 保存搜索 / 搜索过滤器 | `JHSSavedSearchEntry` `JHSSearchFilter` | 无 | ❌ |
| 自建索引（非 Spotlight） | `JHSAppIndexPolicy` `JHSAppIndexData` | 无 | ❌ 待验（是否真落盘索引） |
| 归档浏览（把压缩包当文件夹） | `folder_quickview` `JHSArchivePreviewExtractUnit` | 无 | ❌ |
| 归档格式（zip/7z/rar/20+，加密、分卷） | `JHSArchive7z` `JHSArchiveRar` + 功能页「可解压 20 多种」 | zip/tar/gz/bz2/xz | 🟡 缺 7z/rar/lzma/lz4，且无加密与分卷 |
| 压缩后删除源 | 归档页选项 | `archiveKeepOriginal` | ✅ |

## 六、系统集成与增强

| 能力 | QSpace 证据 | NSpace 现状 | 判定 |
|---|---|---|---|
| 网络卷 **16 种**（FTP/SFTP/WebDAV/Dropbox/OneDrive/GoogleDrive/SMB/NFS/AFP/S3/阿里OSS/华为OBS/腾讯COS/京东OSS/七牛KODO/又拍云） | `*Conn` 类组 + 功能页原文 | 无 | ❌ 阶梯做：SMB → SFTP/WebDAV → 其余 |
| Finder 标签（7 色、按标签分组/筛选） | `add_tag_1..7` `tags` | 无 | ❌ |
| 文件颜色规则 | `JHSFileColorRule` `JHSFileMatchRule` | 无 | ❌ |
| 自定义图标 / 文件夹样式 | `JHSCustomIcon*` `JHSFolderStyleSettingsViewController` | 无 | ❌ |
| 批量重命名（实时预览/正则/预设/日志） | `JHSBatchRename*` | 无 | ❌ |
| 文件夹同步（预设/过滤/进度） | `JHSFolderSync*` | 无 | ❌ |
| 桌面即窗格（桌面图标/壁纸/隐藏桌面） | `JHSDesktopWindow` `show_desktop` `set_as_desktop_background` | 无 | ❌ |
| 快速启动器 / 调色板 | `JHSQuickLauncherSettingsView` `JHSPaletteSettingsView` | 无 | ❌ |
| 终端 / 编辑器 / 其他打开方式 | `open_in_terminal` `open_in_editor` `open_with` | 终端 ✅、打开方式 ✅、编辑器 ❌ | 🟡 |
| 文件哈希 / 图片转换 / 转 PDF / 幻灯片 | `file_hash` `convert_image` `convert_to_pdf` `instant_slideshow` | 无 | ❌ |
| 命令面（287 条 + 右键配置 + URL scheme + Services + 触控栏） | `com.jinghaoshe.qspace.*` / `context_menu/conf.json` | 46 条，菜单/右键/键位三处手写 | 🟡 Q-3 待做 |
| 设置页 | 25 个（行为页 251 项） | 4 个 | 🟡 |
| 多语言 | 14 语言 | 2 | 🟡 开源后再扩 |

## 七、QSpace「行为」页里最值得抄的 12 项

抽样自 `JHSBehaviorSettingsView`（251 条）。这些是密度感与「顺手」的来源，成本却都不高：

1. 单击文件名直接重命名（不用先选中再回车）
2. 滑动选择（拖过即选）
3. 拖拽晃动手势（拖到边缘抖动触发某动作）
4. 粘贴剪贴板图像/文本为新文件
5. 记住隐藏文件开关（跨窗口）
6. 自动隐藏暂存浮窗
7. 退出应用时确认 / 超 10 项操作确认
8. 双击空白处行为可选
9. 「首选标签页」策略（新打开落在哪个标签）
10. 展开包内容作为独立开关
11. 按打开时间关闭最早标签（标签数上限策略）
12. 名称列区域 vs 图标区域的不同点击语义

> NSpace 已有同类：`enterAction` `backspaceAction` `doubleClickBlank` `dragBehavior`。缺 1/2/3/4/6/11。

## 八、结论：三档推进

- **A 档（把树吃完）**：翻转 / 增量调宽 / 移动窗格 / 12 预设 → 全部是纯树变换，`LayoutNode` 已有 `splitting` `removing` `axisOfParent`，加 `flipping` `resizing` 即可。
- **B 档（把会话补厚）**：Q-2 列宽/分组/侧栏宽/UI 带开关 + Q-4 历史滚动位置 → 决定「重启后像不像上次」。
- **C 档（把命令面立起来）**：Q-3 命令注册表 → 287 条不必全做，但「一份表生成五套入口」这个结构必须先有，否则后面每加一个功能都要改三处。

**不要抄**：13 族连接器、25 个设置页平铺、ObjC 混编大泥球、12 预设一次性全铺。

---

## 九、落到 NSpace 后的实现记录（2026-11-22）

### 9.1 A 档已完成：树长出操作面

`LayoutNode` 现在的纯变换全集（都在 `SessionStore/Contract.swift`，无 AppKit 依赖，可穷举测试）：

| 变换 | 签名 | 对应 QSpace 命令 | NSpace 入口 |
|---|---|---|---|
| 切分 | `splitting(leaf:axis:newIndex:)` | `layout_split_horizontally/vertically` | ⌃⌘D / ⌃⌘⇧D |
| 关闭 | `removing(leaf:)` | （窗口管理内建） | ⌃⌘W |
| 最大化 | `replacingWithSinglePane(_:)` | `maximize_pane` / `minimize_pane` | ⌃⌘M |
| 镜像 | `mirrored(axis:)` | `flip_horizontal` / `flip_vertical` | ⌃⌥⌘H / ⌃⌥⌘V |
| 转置 | `transposed()` | （QSpace 无对应命令） | 未挂菜单 |
| 增量占比 | `resizing(leaf:axis:delta:minFactor:)` | `increase/decrease_pane_width/height` | ⌃⌘←→↑↓（5% 步长） |
| 父轴查询 | `axisOfParent(of:)` | — | 菜单可用性判断 |

三条设计决定：

1. **递归一律返回值，不用 `inout`**。`_splitting` 最初写成 `found: inout Bool` 递归，Debug 下**调用即 SIGBUS**（`Release` 侥幸不复现，所以极易漏网）。改成返回 `(LayoutNode, Bool)` 后消失。这是踩过的坑，后续树递归照此办理。
2. **移除不重编号**。池下标只增不减（`paneIndices.max()` 补齐），所以删中间窗格会留下索引空洞（`[0,2]`），这是契约的一部分——`isValid(forPaneCount:)` 只适用于「按预设新建的连续树」，不能用它校验移除结果。
3. **镜像不是转置**。QSpace 的 `flip_*` 是镜像（左右布局翻完仍是左右，只是两列互换）；`transposed()` 才是轴互换。两者都实现，但只有镜像挂菜单——因为「把左右布局变成上下布局」在 QSpace 里是通过换预设达成的，不是独立命令。

### 9.2 平台约束：废纸篓必须「完全磁盘访问」

这是复现过程中撞出来的硬约束，直接决定废纸篓相关功能能不能用：

```
$ python3 -c "import os; os.listdir(os.path.expanduser('~/.Trash'))"
PermissionError: [Errno 1] Operation not permitted: '/Users/<user>/.Trash'
```

`~/.Trash` 受 macOS TCC 保护，未授权进程连**枚举**都不行（与签名方式无关，adhoc 与 Developer ID 一样被拒）。影响面：

| 操作 | 是否需要 FDA | 原因 |
|---|---|---|
| 移入废纸篓（拖到垃圾桶钮 / ⌘⌫） | ❌ 不需要 | 走 `NSWorkspace.recycle`，系统代劳 |
| 列出废纸篓内容 | ✅ 需要 | `contentsOfDirectory` 被 TCC 拒 |
| 放回原处 | ✅ 需要 | 得先能列出条目，才点得到右键菜单 |
| 清倒废纸篓 | ✅ 需要 | 读不到内容 → 判空 → 按钮禁用 |

**对比 QSpace**：它要 FDA 是众所周知的前提（全盘浏览、卷管理都依赖它），所以废纸篓这块它从来不是问题。NSpace 若只做「移入」不做「浏览」，可以完全绕开 FDA；一旦要做完整废纸篓，FDA 就是必选项。

工程处理（已落地）：`UISelfTest` 用 `trashEnumerationAllowed` 探测，未授权时把 5 条断言降级为 `SKIP`（带原因），授权后自动回到真判定——**既不让 CI 永远红，也不把「没验证」伪装成「通过」**。冒烟脚本每次结束都单独列出跳过的条目。

### 9.3 G1 第一批 + F1（2026-11-22 晚）

**会话几何（G1 第一批）**：`SessionTab` 增 `columnWidths: [String: Double]?` 与 `scrollY: Double?`，两处都是 Optional——旧 `session.json` 缺这两键时合成 Codable 走 `decodeIfPresent`，不会解码失败（`SessionTabMigrationTests` 5 条把这条契约钉住，含"nil 与空字典必须可区分"）。

两个坑，都是"看着能跑但用户会觉得坏了"：

1. **弹性首列不能记忆**。表格用 `firstColumnOnlyAutoresizingStyle`，名称列随窗口宽度拉伸。第一版把 name 宽度也存了，恢复后立刻被下一次布局冲成 379（存的是 260），用户感受是"列宽记忆失效"。改成跳过首列——与 Finder 一致：名称列吃剩余空间，其余列是用户定的固定宽。
2. **滚动恢复必须等异步目录加载**。直接 `scroll(to:)` 时表格还没量出内容高度，会被夹到 0，表现为"重启后回到顶部"。改成 50ms 间隔最多重试 30 次（1.5s），等内容到位再落点；内容本来就不够一屏则放弃（记 SKIP 而不是 FAIL）。

**移动窗格（F1）**：`LayoutNode.leafRects()` 把 factors 摊成归一化矩形（左上原点、y 向下），`neighbor(of:direction:)` 用「贴边 + 垂直投影重叠」判定视觉邻居——只看贴边会把斜对角当邻居，只看投影会越过中间那列。`moving(leaf:direction:)` 取**换位**语义而非「移出再插入」：后者会让布局形状变形（原位塌缩、目标多分叉），与 QSpace `move_view_to_*` 的观感不符；换位可逆，也不产生单孩子分叉。

入口：⌃⌘⇧←→↑↓（与增量调宽的 ⌃⌘←→ 区分），边上方向菜单项自动灰掉。端到端断言实测「0 号窗格移到右边后落在 x=0.50」。

**验证**：`swift test` 199 条全绿；ui-smoke 260 PASS + 5 SKIP，exit=0。新增断言三条（列宽往返、滚动往返、会话往返不改窗口尺寸）都做了「先破坏现场再恢复」，不是读回自己刚写的值。

### 9.4 Q-4 浏览历史带滚动位置

实现取「旁路记忆」而不是把历史栈换成带 `scr_y` 的记录：栈结构一动，二十多处拿 URL 的调用点全要改；而用户真正感知的是「退回上一级 / 再前进回来，视野还在原来那段」，路径级记忆已经覆盖这个体感（同一目录在链上出现多次时，用户期望的往往就是上次看的那段）。

`BrowserState` 一个字没改，只在 `PaneViewController.applyLocation(from:)` 这一个出口做两件事：离开前记当前滚动，进入后按目标路径取回。四个导航入口（`navigate` / `goBack` / `goForward` / `goUpFolder`）与两个历史菜单跳转都汇到这里。

一个坑值得记：**「能滚动」不等于「能滚到目标位置」**。第一版判断 `maxY > 1` 就落点，结果 330 落成 26——因为刚切目录时表格还挂着上一个目录的行数，旧高度也 > 1。改成等 `maxY + 2 >= 目标`，按 50ms 重试最多 40 次；真等不到（内容本来不够高）才退让到最大值，至少不跳回顶部。

实测：离开 /usr/lib 时 y=330，后退回来 y=330。
