# QSpace Pro 7.0.4 逆向推演 × NSpace 对照

> 2026-11-22 · 对象 `/Applications/QSpace Pro.app`（7.0.4 / build 536，SDK macosx26.1，实测运行于 macOS 27.2.1）
> 目的：把 QSpace 的实现结构还原到「可以直接照着做决策」的粒度，与 NSpace 0.21.0 逐层对照，产出可排队的差距清单。
> 配套待办：`TODO.md` 文末「QSpace 对齐待办」节。

---

## 0. 方法与证据分级

**做法（纯静态，不注入目标进程、不反汇编逐函数）**

| 步 | 手段 | 拿到什么 |
|---|---|---|
| 1 | `lipo -thin arm64` + `strings` | `__objc_classname` 的 1134 个 `JHS*` 类名、`_TtC10QSpace_Pro*` 的 758 个 Swift 类型名 |
| 2 | `otool -L` / `nm -u` | 依赖框架；`FSEventStreamCreate`、`dispatch_source` vnode 等导入符号 |
| 3 | `Contents/Resources` 清单 | 50 个 nib 名、24 张设置页图标、14 个本地化包、模板文件 |
| 4 | 运行时数据 | `~/Library/Application Support/com.jinghaoshe.qspace.pro/` 下 JSON 配置、`guest/spaces/*.qs` 工作区文档、偏好 plist |
| 5 | `vmmap` | 活动进程的内存区与所加载的库 |

**证据分级**

- **A 级**：二进制/资源/数据文件里直接读到（类名、命令 ID、字段名、文件格式）
- **B 级**：命名 + 依赖 + 数据形状三者互证（例：由 `.qs` 的 `rootNode.children/arrangement` 判定布局是递归树）
- **C 级**：行为推断，尚未验证（文中标「待验」）

**没做的**：逐函数反汇编、动态 hook、Instruments 采样。所以本文没有「某函数第几行」的粒度，需要的话见 §8 的升级路径。

> ⚠️ 前置事实：本机当时那份是 macked 重打包版（adhoc 签名、无 hardened runtime、`Alamofire.framework` 被改链注入 7 MB `macked.app.dylib`）。类名、资源、数据文件不受影响；但注入库会额外 hook AppKit/Security，凡涉及「窗口生命周期 / 收据校验」的运行时观察都要打折。**结构结论不受影响。**
>
> 2026-11-22 晚已拿到官方 DMG 版并做逐字节对照（见 §10）：**主程序 `__text` / `__objc_classname` / `__objc_methname` 与正版逐字节相同**，破解版没有改动任何功能代码——差异集中在签名、注入库、伪造收据与一处 helper 校验要求。另修正一处早期判断：**QSpace 官方构建本身就是非沙盒的**（`app-sandbox = false`，Developer ID 分发，非 MAS），破解版剥掉的不是沙盒，而是 team identifier / application-identifier / App Group。

---

## 1. 规模对照（先看数字，再看结构）

| 维度 | QSpace Pro 7.0.4 | NSpace 0.21.0 | 倍数 |
|---|---|---|---|
| 类型总量 | 1134 个 `JHS*` ObjC 类 + 758 个 Swift 类型 | 49 个 App 文件 + 17 个胶囊（50 文件） | ~40× |
| 命令 ID（可绑定/可配菜单/可走 URL scheme） | **287** | 46（KeyBindings 注册表运行时条目） | 6× |
| 设置页 | **24**（`icon_prefs_*` 24 张） | 4（外观/归档/行为/权限） | 6× |
| 本地化 | 14 语言 + Base | 2（zh-Hans / en） | 7× |
| 资源文件 | 191 | 6 | — |
| 主二进制 | 34 MB（arm64 切片） | — | — |
| 第三方框架 | 16：AMSMB2 / Alamofire / AliyunOSSOSX / AppAuth / CryptoSwift / GTMAppAuth / GTMSessionFetcher / GoogleAPIClientForREST / KeychainSwift / MSAL / ObjectiveDropboxOfficial / Reachability / ShortcutRecorder / SnapKit / Vita7 / Vitar | 0（纯系统框架 + Foundation） | — |
| 布局预设 | 12（`apply_layout_0..11`） | 5（单/双列/双行/三列/四宫格） | 2.4× |
| 原生连接器 | 13 族：SMB、SFTP(SSH)、FTP、WebDAV、S3、阿里 OSS、阿里 AS3、阿里云盘、百度网盘、Box、Dropbox、Google Drive、OneDrive（+ 又拍云） | 0 | — |

这张表就把差距的**性质**说清楚了：不是「功能少几个」，而是 QSpace 在**命令层、连接层、本地化层**各多一个数量级。NSpace 少的是**层**，不是**点**。

---

## 2. 架构分层（按类名归纳，B 级）

```
L1 应用壳    JHSApp / JHSAppDelegate / JHSMacWindowManager / JHSWindowManagerConf
L2 窗口·工作区 JHSWorkspaceWindow(Controller) / JHSWorkspaceViewController / JHSWorkspaceMainViewController
             JHSWorkspaceLayout / JHSWorkspaceLayoutNodeData / JHSWorkspaceNodeArrangement / JHSWorkspacePaneData / JHSWorkspaceTabData
             → 落盘为 guest/spaces/<名>.qs（JSON 文档）
L3 窗格      JHSPaneContainerView / JHSPaneStripChromeView / JHSPaneMinimizedStripView
             JHSPaneTabBarView / JHSPaneTabItemView / JHSPaneTabRuntime / JHSPaneTabDragPayload
             JHSSpaceListView（Miller 分栏）/ JHSSpaceIconsView / JHSSpaceGroupListView
L4 数据抽象   FileObject（协议）→ LocalFileObject / WebDavFileObject / VolumeObject
             FileProvider → LocalFileProvider / WebDAVFileProvider / HTTPFileProvider
             *Conn → *ConnManager → *Task（List/Deep/CalcFolderSize/Upload/Download）
L5 操作层    JHSFileOperationBatch / JHSFileOperationLockManager / JHSFileOperationConflict* 
             JHSSpaceNodeOperationQueue / JHSFileQueueManager / JHSFileProviderTransferCenter
L6 支撑      JHSFileThumbLoader + JHSLRUCache / JHSFileMonitor(FSEventStream) / JHSAppIndexPolicy
             JHSFileTagManager / JHSFileColorRule / JHSFileMatchRule / JHSUTINameCache
L7 扩展面    FinderExtension.appex / StashShelfShareExtension.appex / NSServices / qspace:// URL scheme / 287 个命令 ID
```

读法：**L2 是数据（可序列化的文档），L3 是视图（可丢弃可重建），L4 是「把什么当文件系统」的抽象，L5 是唯一写盘通道，L7 是所有外部入口。** 这几条恰好也是 NSpace 的骨架，差别在每一层的**表达力**。

---

## 3. 数据模型（A 级，最值得直接借鉴）

### 3.1 工作区文档 `guest/spaces/<名>.qs`（JSON）

顶层字段（实测本机 `默认.qs`）：

| 字段 | 值示例 | 含义 |
|---|---|---|
| `name` | `默认` | 工作区名（可保存多份，对应菜单 workspace_list） |
| `frame` | `[[0,0],[1997,1122]]` | 窗口位置尺寸 |
| `layoutFactors` | `[0.4997, 0.4997]` | **每根分隔线的比例**（不是等分重算） |
| `layoutId` | `1` | 用的是第几号预设 |
| `rootNode` | 见下 | 布局树根 |
| `sidebarWidth` / `sidebar2Width` | `320` / `0` | 左右侧栏宽（双栏侧栏） |
| `toolbarVisible` / `addressBarVisible` / `statusBarVisible` / `paneTabBarVisible` | `true`… | 四条 UI 带独立开关 |
| `sidePreview` / `previewPosition` | `false` / — | 侧预览与位置 |
| `pinTop` / `fullscreen` | `false` | 置顶、全屏 |
| `vd1` / `vd2` | 大对象 | 版本兼容快照（旧结构兜底） |

布局树节点：

```json
{"arrangement": 0, "children": [
   {"paneData": {"tabs": [ {...} ], "selectedTabId": "6A91F803-…"}},
   {"paneData": {"tabs": [ {...} ], "selectedTabId": "66668756-…"}}
]}
```

- `arrangement`：切分方向（0 = 左右，另有上下；`JHSWorkspaceNodeArrangement` 对应）
- 有 `children` = 分叉节点；有 `paneData` = 叶节点。**可以任意嵌套**，不是固定网格
- `JHSWorkspaceNodeType` / `JHSWorkspaceLayoutId` 是这两件事的枚举

### 3.2 一个标签（`space` 对象，20 个字段）

| 字段 | 说明 | NSpace 对应 |
|---|---|---|
| `root` | 当前路径 | `SessionTab.path` ✅ |
| `histories` | 历史数组，每条 `{"vt":2,"scr_y":-28,"u":"/path","visited_at":…}` | ❌ 只有内存栈，且不存滚动位置 |
| `historyIndex` | 历史游标（前进/后退共用一条数组） | ❌ 双栈实现 |
| `viewType` | 视图类型（2 = 列表；图标/分栏另有值） | `SessionTab.viewMode` ✅ |
| `sortModes` | **按 viewType 分键**保存排序：`{"2":{"column":"Name","ascend":true,"foldersOnTop":false}}` | ❌ 只有单一 `sortKey/sortAscending` |
| `sortColumn` / `sortAscend` / `sortFoldersOnTop` / `sortFoldersOnTopByName` | 当前排序快照（冗余但便于旧版读） | 部分 ✅ |
| `columnWidths` | 每列宽 `{"Name":348.5,"Size":119,…}` | ❌ |
| `visibleColumns` | `["Name","Date Modified","Size","Kind"]` | ✅ `Preferences.visibleColumns`（但存全局，不是 per-tab） |
| `groupby` | `file_extension`（另有 kind/date/size/tags/none） | ✅ 部分（M26 只按日期分组） |
| `lod` | level of detail（图标大小档位） | ✅ `DisplayZoom` |
| `sidePreviews` / `sidePreviewWidths` | 每列是否开侧预览及其宽 | ❌ |
| `showBriefInfos` / `showBriefInfoSizes` | 每列「简要信息」开关 | ❌ |
| `lockedLocation` | 锁定当前位置（浏览时不被外部跳转带走） | ❌ |
| `startPathCollapsed` | 起始路径折叠态 | ❌ |
| `paneTabPinned` | 该标签在窗格标签条上钉住 | ❌ |
| `chosedActive` | 该标签曾被激活（用于「最近使用标签」） | ❌ |
| `alternatingRowBackgroundColors` | 隔行底色 | ✅ 偏好里全局开关 |

**结论**：QSpace 的「标签」= 一份完整的、可独立恢复的浏览态（20 字段）。NSpace 的 `SessionTab` 只有 5 字段。这不是字段缺失，是**「恢复精度」差一个档位**：QSpace 重开能回到上次的滚动位置、上次在列表视图里的排序、上次的列宽；NSpace 只能回到路径 + 排序 + 视图类型。

### 3.3 其余配置文件（A 级）

| 文件 | 格式 | 结构要点 |
|---|---|---|
| `sidebar.conf` | JSON | 分组数组，`type` 1=位置/2=服务器/3=卷/4=标签；每项 `{"url":"…"}`，支持 `qspace://trash`、`tag:红色` 伪 URL、`aliasName` 重命名 |
| `bookmarks.conf` | JSON | 同上，带 `isExpanded`（侧栏展开态持久化） |
| `kind_groups.conf` | JSON | 「种类分组」定义：`id` + `utis[]` + `extensions[]`（用户可改哪些 UTI 归到「文档」） |
| `search.conf` | JSON | 搜索窗列宽、窗口框、`viewLod` |
| `context_menu/conf.json` | JSON | **右键菜单项的完整有序列表**，每项 `{"cmd":"com.jinghaoshe.qspace.show_in_new_tab","type":"function","id":"UUID"}` |
| `newfile/conf.json` | JSON | 新建文件模板列表（`未命名.txt`），配合 Resources 里的 `.pages/.numbers/.key/.ppt` 模板 |
| `Account.db` | 二进制 | 账号/授权 |

`context_menu/conf.json` 是关键设计：**右键菜单不是代码里拼的，是配置里排的，每项指向一个命令 ID。** 这一条直接把「菜单 / 快捷键 / URL scheme / Services / 触控栏」五套入口统一到一张命令表上——这就是 287 条命令 ID 能立住的原因。

---

## 4. 六个关键机制的还原

### 4.1 布局 = 递归树 + 比例数组（A/B 级）

- 证据：`.qs` 的 `rootNode.children` + `arrangement`；`layoutFactors` 与分隔线数量对应；`JHSWorkspaceLayoutNodeData` / `JHSWorkspaceNodeArrangement` / `JHSWorkspaceNodeType`
- 命令佐证：`layout_split_horizontally` / `layout_split_vertically`（就地切分当前窗格）、`flip_horizontal` / `flip_vertical`、`move_view_to_left/right/above/below`、`maximize_pane` / `minimize_pane`、`increase/decrease_pane_width/height`、`apply_layout_0..11`
- 推论：**布局不是「选一个模板」，而是「维护一棵树」**。12 个预设只是树的 12 种初始形态；用户切分/翻转/拖分隔线都在改这棵树，最后把 `layoutFactors` 存下来。

NSpace 现状（`PaneGridController.swift`）：`enum PaneLayout` 5 个 case，切布局 = 重建 `NSSplitView` 并**等分**（`equalizeSplits`），比例不持久化。这是最硬的一处结构差距：**枚举无法表达「左 30% 上下再分」「四宫格左上再切一刀」**，也不能记住用户拖过的分隔线。

### 4.2 窗格内多标签 + 标签可跨窗格拖（A/B 级）

- 类：`JHSPaneTabBarView` / `JHSPaneTabItemView` / `JHSPaneTabRuntime` / `JHSPaneTabDragPayload` / `JHSPaneTabDragHoverKind`
- 数据：`paneData.tabs[]` + `selectedTabId` + 每标签 `paneTabPinned`
- 命令：`show_tab_1..9`（窗格标签直达）、`show_next_tab` / `show_previous_tab`、`cycle_recently_used_tabs(_reverse)`、`move_tab_to_new_window`、`tab_overview`
- 推论：拖拽时用 `Payload + HoverKind` 表达「拖到标签条的第几个位置 / 拖到另一个窗格」，是标准 drag session 数据 + 目标侧落点枚举。

NSpace 现状：**已主动退役**（`SessionStore/Contract.swift` 注释：v0.19.26 起窗格内不再有多标签，理由是「窗格标签栏默认隐藏、建出来的标签用户看不见」）。所以这不是 bug，是取舍。要不要回归，得先解决「可见性」——QSpace 的解法是窗格标签条常驻 + `paneTabBarVisible` 可关。

### 4.3 历史 = 单数组 + 游标 + 滚动位置（A 级）

`histories` 是字符串化 JSON 的数组，每条带 `vt`（视图类型）、`scr_y`（滚动偏移）、`visited_at`（时间戳）。`historyIndex` 是游标。推论：后退/前进是**同一个数组上移动游标**，不是双栈；并且切换视图类型时历史仍然有效（`vt` 用来判断能不能复用滚动位置）。

NSpace 现状（`BrowserState.swift`）：双栈 + 纯 `URL`。没有滚动位置、没有时间戳、没有视图类型维度。差距体现在体感上：后退回来，列表回到顶部。

### 4.4 文件监控与缩略图（B 级）

- 监控：导入 `FSEventStreamCreate/SetDispatchQueue/Invalidate` + `dispatch_source` 的 vnode 事件 → 双通道。`JHSFileMonitor` 是封装。
- 缩略图：`JHSFileThumbLoader` + `JHSLRUCache` + `JHSFileThumbLoadOperation` + `JHSQuickLookThumbRequest` + `JHSRemoteThumb`（远程盘单独的缩略通道）+ `JHSThumbFailureState`（失败态缓存，防重试风暴）

NSpace 现状：`DirectoryWatch/InternalFSEvents.swift` + `IconThumb`（含 LRU 与失败态）。**这一层 NSpace 是对齐的**，甚至更克制（窗格挂起时真停 watcher，北极星 0.0% CPU）。QSpace 没有「挂起」概念，这正是它闲置还在烧 CPU 的结构原因之一。

### 4.5 远程卷 = 三层（Provider / Conn / Task）+ 统一传输中心（A/B 级）

- 抽象：`FileObject` 协议 + `LocalFileObject` / `WebDavFileObject` / `VolumeObject`；`FileProvider` 派 `LocalFileProvider` / `WebDAVFileProvider` / `HTTPFileProvider`
- 每协议一套：`XxxConn`（连接/凭证）→ `XxxConnManager`（多连接池 + `JHSXxxConnMiddleware`）→ `XxxTask`（List / DeepList / CalcFolderSize / Upload / Download / Create / Remove）
- 每云盘一套 `Res_*` / `Req_*` 结构体做 API 映射（例：`JHSAliDriveRes_ListItem`、`JHSBoxDriveReq_UploadPart`）
- 统一出口：`JHSFileProviderTransferCenter` + `JHSCloudStorageTransferCenter`（双向、可观察、快照）
- 覆盖：SMB、SSH/SFTP、FTP、WebDAV、S3、阿里 OSS、阿里 AS3、阿里云盘、百度网盘、Box、Dropbox、Google Drive、OneDrive、又拍云

NSpace 现状：**零**。`FileItem`/`URL` 直连 `FileManager`，胶囊全部是本地语义（`LocalOps`、`Transfer` 只做本地/跨卷）。这不是「缺功能」，是**缺一层抽象**——没有 `FileObject` 这层，接任何网络盘都要在每个视图里开分支。

### 4.6 命令注册表 = 287 条（A 级）

`com.jinghaoshe.qspace.<id>` 全量 287 条，按语义分组（摘录）：

- 布局：`apply_layout_0..11`、`layout_split_*`、`flip_*`、`move_view_to_*`、`maximize_pane`、`increase/decrease_pane_*`
- 导航：`go_home/desktop/documents/downloads/applications/icloud_drive/enclosing_folder`、`go_back/forward`、`go_to_path`、`go_to_start_location(_all_panes)`、`finder_go_current_location`
- 视图：`as_icons_view/as_list_view/as_columns_view`、`viewtypes`、`visible_columns`、`view_options`、`layouts(_expanded)`、`zoom_in/out`、`fullscreen`
- 选择：`select_all`、`invert_selection`、`select_by_condition`、`select_same_type`、`select_sync`
- 文件操作：`copy/move/paste/duplicate/trash/put_back`、`copy_item_to_{left,right,above,below}_view`、`move_item_to_*`、`flatten_folder`、`merge_all_windows`、`clone_current_workspace(_to_tab)`
- 暂存架：`add_stash`、`clear_stash`、`copy_stash_items_here`、`move_stash_items_here`、`floating_stash_shelf`
- 归档：`archive`、`compress(_separately)`、`decompress(_to)`、`folder_quickview`
- 标签：`add_tag_1..7`、`edit_tag`、`tags`
- 同步：`folder_sync`、`folder_sync_presets`
- 服务端：`connect_to_server`、`disconnect(_all_servers)`、`download_now`、`keep_downloaded`、`remove_download`
- 桌面集成：`show_desktop`、`hide_desktop`、`remove_from_desktop`、`set_as_desktop_background`、`change_desktop_background`
- 工具：`convert_image`、`convert_to_pdf`、`create_pdf`、`file_hash`、`batch rename`（`JHSBatchRename*`）、`print`、`instant_slideshow`、`rotate_left/right`

NSpace 现状：`KeyBindings.swift` 静态 32 条 + 数字直达 9 + 布局 5 = 46 条；菜单是 `MainMenu.swift` 里逐项 `addItem` 手写的（~67 处调用），右键菜单 `FileContextMenuBuilder.swift` 另拼一份。**三套入口三份清单**，与 QSpace 的「一份命令表生成五套入口」是两种工程范式。

---

## 5. 与 NSpace 逐层对比

| # | 维度 | QSpace 做法 | NSpace 现状（证据位置） | 判定 |
|---|---|---|---|---|
| 1 | 窗口模型 | 一窗 = 一份 `.qs` 工作区文档，可另存/复制/多份切换 | 一窗 = 工作区标签数组，`WorkspaceManager` 管快照（M17 自管） | **方向不同但都成立**；NSpace 更轻，QSpace 更「文档化」 |
| 2 | 布局 | 递归树 + `layoutFactors` 比例 + 12 预设 | `enum PaneLayout` 5 值 + 切布局等分重建（`PaneGridController.swift:5`） | 🔴 **结构性差距** |
| 3 | 分隔线比例 | 持久化 | 不持久化（`equalizeSplits` 每次等比） | 🔴 |
| 4 | 窗格标签 | 每窗格多标签、可钉住、可跨窗格/跨窗口拖 | 已退役（`SessionStore/Contract.swift:24` 注释） | 🟡 取舍，需用户决策 |
| 5 | 浏览历史 | 单数组 + 游标 + 滚动位置 + 视图类型 | 双栈 + 纯 URL（`BrowserState.swift`） | 🟠 体感差距 |
| 6 | 会话字段 | 标签 20 字段 | `SessionTab` 5 字段（`SessionStore/Contract.swift:6`） | 🔴 恢复精度 |
| 7 | 窗口几何持久化 | `frame` / 侧栏宽 / 四条 UI 带开关全存 | 窗口 frame 存（I-41/I-46 修过），侧栏宽/带开关未进会话 | 🟠 |
| 8 | 数据抽象 | `FileObject` + `FileProvider` 三层 | `FileItem`（struct）+ URL 直连 | 🔴 缺一层 |
| 9 | 远程卷 | 13 族连接器 + 传输中心 | 无 | 🔴 能力空缺（也是最大差异化空间） |
| 10 | 操作执行 | `FileOperationBatch` + `LockManager` + `Conflict*` 全体系 | `OperationKernel` 状态机 + `OperationNode` 契约 + `ConflictArbiter` | 🟢 **NSpace 更干净**（契约化、单一提交点、部分成功可表达） |
| 11 | 冲突裁决 | 替换/跳过/保留/合并 + 「应用到全部」 | 同左 + 新增「重命名」+ 自源冲突安全收敛（M27） | 🟢 **NSpace 更强** |
| 12 | 归档 | zip/7z/rar + 包内预览解压 | zip/tar/gz/bz2/xz（系统工具）+ 无 rar/7z | 🟠 |
| 13 | 搜索 | Spotlight + 自建索引（`JHSAppIndexPolicy`）+ 保存搜索 | Spotlight 单通道 + 2000 上限 + frecency 排序（M28） | 🟡 各有取舍：NSpace 排序更强，QSpace 覆盖面更广 |
| 14 | 侧栏分组 | 位置 / 服务器 / 卷 / 标签 四类 + 双栏侧栏 | 书签 / iCloud / 卷 三类（`SidebarModel.swift:11`） | 🟠 缺「服务器」「标签」分组 |
| 15 | 暂存架 | 面板 + 浮动窗 + 批量落地 + 与云盘互通 | 面板 + 浮动 + 批量移动/复制/AirDrop（`StashShelfViewController.swift`） | 🟢 基本对齐 |
| 16 | 标签系统 | Finder 标签全覆盖（`add_tag_1..7` + 标签分组 + 按标签筛选） | 无 | 🔴 |
| 17 | 文件颜色规则 | `JHSFileColorRule` + `JHSFileMatchRule`（按规则着色） | 无 | 🟠 |
| 18 | 自定义图标/文件夹样式 | `JHSCustomIcon*` + `JHSFolderStyleSettingsViewController` | 无 | 🟠 |
| 19 | 批量重命名 | 完整子系统（预设/日志/正则表达式提示/预览） | 无 | 🟠 |
| 20 | 文件夹同步 | `JHSFolderSync*` + 预设 + 过滤器 + 进度 | 无 | 🟡 可延后（低频） |
| 21 | 命令面 | 287 条 + 配置化右键菜单 | 46 条 + 三处手写 | 🔴 **工程范式差距** |
| 22 | 设置体系 | 24 页 + 导入导出 + 侧栏导航 | 4 页 + 已实现设置搜索（`SettingsSearch.swift`） | 🟠 页数少但骨架对 |
| 23 | 外部入口 | Finder 扩展 + 分享扩展 + Services + URL scheme + 桌面窗 | Finder 服务 + `nspace://` + Reveal 接管（`FinderIntegration.swift`），无 .appex | 🟡 |
| 24 | 性能策略 | 无挂起概念，闲置仍耗电 | 窗格挂起 + watcher 真停（北极星 0.0%） | 🟢 **NSpace 结构性优势** |
| 25 | 本地化 | 14 语言 | 2 语言 | 🟡 开源后再扩 |
| 26 | 代码组织 | 1134 ObjC 类 + 758 Swift 类型混编，模块边界靠命名前缀 | 3 模块 + 17 胶囊 + 契约隔离 + meta 门禁 | 🟢 **NSpace 更可维护** |

---

## 6. 三条架构分歧（判断，不是清单）

**① 布局：树 vs 枚举。**
QSpace 用 `rootNode` 树 + `layoutFactors`，代价是每个操作都要区分「叶/分叉」，收益是无限布局 + 记住拖拽比例 + 就地切分/翻转。NSpace 用枚举，代码短、容易测（`PaneGridController` 287 行管 5 种布局），但上限锁死在 5 种。**这条不补，后面「任意切分」「记住比例」「把某个窗格最大化」全都做不了**——它们都要求「布局」是个可变数据结构，而不是一个 case。

**② 数据抽象：FileObject/Provider vs URL。**
NSpace 的 `FileItem` 是 struct + URL，所有胶囊直接吃 URL。接一个 WebDAV 就要在 `DirectoryReader`/`Transfer`/`LocalOps`/`SearchEngine` 里各开一次分支。QSpace 花 13 族连接器换来的，是**视图层完全不知道对面是本地还是云**。NSpace 如果要做远程，正确顺序是先在 `NSpaceContracts` 立 `FileObject` 协议 + 一个 `LocalFileObject` 适配（把现有 `FileItem` 包一层），**再**谈协议实现——否则会变成 13 个 if。

**③ 命令面：一份表 vs 三份清单。**
287 条能立住，不是因为写了 287 个函数，而是因为 `context_menu/conf.json` 证明**右键菜单是从命令表渲染的**。NSpace 现在菜单、右键、快捷键各一份，新增一个命令要改三处，还容易漏（历史 issue 里多次出现「菜单有、右键没有」）。**这层是做「可定制化」的前置条件**，也是最容易被低估的一处——它决定了后续 20 个功能的接入成本。

反过来说，NSpace 有三件事是 QSpace 结构上做不到的，不该在「对齐」的名义下丢掉：**胶囊契约 + 单一提交点（BG-1/可信写盘）**、**窗格挂起（闲置零成本）**、**可自动化的 UI 自测矩阵（UISelfTest 3575 行）**。QSpace 的 1134 个类里没有对应物。

---

## 7. QSpace 的代价（不要照抄的部分）

1. **12 布局 × 20 字段标签 × 13 连接器 = 状态组合爆炸**。`.qs` 里 `vd1/vd2` 两个全量冗余快照就是兼容债的化石：每加一个字段，都要想旧文件怎么读。
2. **1134 个 ObjC 类混编**，模块边界靠 `JHS` 前缀和命名约定，没有编译期隔离。NSpace 的胶囊 + 契约是更好的答案，别为了「像 QSpace」退回大泥球。
3. **云盘矩阵是负资产**：13 族连接器意味着 13 套 OAuth、13 套分片上传、13 套限流。开源项目做这个必死。真要做，只做 **SMB + SFTP + WebDAV** 三族（协议稳定、无 OAuth、企业用户刚需），云盘交给系统「网络位置」。
4. **设置 24 页**是「功能全上」的副作用。NSpace 现在 4 页 + 设置搜索，密度不够但可读，扩展时按「行为/外观/集成」三个维度收，不要按功能名铺页。

---

## 8. 把 B/C 级推断升级为实证（可选）

| 目标 | 手段 | 成本 |
|---|---|---|
| 确认布局树的操作语义（切分后旧窗格去哪） | 对 `JHSWorkspaceLayout` 相关符号反汇编（Hopper/`otool -tv`） | 中 |
| 确认标签拖拽落点规则 | 观察 `.qs` 在拖拽前后的 diff（只需读写文档） | 低 |
| 确认索引是否真自建（`JHSAppIndexPolicy`） | 检查是否落盘索引文件；`fs_usage` 观察启动读盘 | 低 |
| 确认缩略图失败态策略 | 拔掉网络卷后看 `JHSThumbFailureState` 行为 | 低 |
| 确认挂起/唤醒（QSpace 有无） | Instruments 采 10 分钟闲置 CPU，对比 NSpace 0.0% | 低 |

> 注：`.qs` diff 这条最划算——不用反汇编就能把「一个操作怎么改状态」看全，前提是拿一份可写副本做实验。

---

## 9. 附录：可复用的提取命令

```bash
# 类名（ObjC）
strings -a -n 4 "…/MacOS/QSpace Pro" | grep -E "^JHS[A-Za-z0-9_]{2,60}$" | sort -u
# Swift 类型
strings -a "…/MacOS/QSpace Pro" | grep -oE "_TtC10QSpace_Pro[0-9]+[A-Za-z0-9_]+" | sort -u
# 命令 ID
strings -a "…/MacOS/QSpace Pro" | grep -oE "com\.jinghaoshe\.qspace\.[a-z_0-9]+" | sort -u
# 布局/工作区文档
python3 -m json.tool ~/Library/Application\ Support/com.jinghaoshe.qspace.pro/guest/spaces/默认.qs
# 偏好键全集
plutil -convert xml1 -o - ~/Library/Preferences/com.jinghaoshe.qspace.pro.plist | grep -oE "<key>[^<]+</key>"
```

---

## 10. 正版 vs 破解版：逐字节对照（2026-11-22 实测）

> 方法：官方 DMG（`~/Downloads/QSpace Pro_V7.0.4.dmg`）装出第二份副本，与原有副本各自出结构快照（`~/QSpace-RE/extract.sh`），再差分（`diff.sh`）。全程只读。

**结论先说**：两份是**同一个二进制**。破解版没有改一行功能代码——`__text`（机器码）、`__objc_classname`、`__objc_methname` 三个段逐字节哈希相同，1134 个类 / 287 条命令 / 164 个资源 / 15 种语言 / 1725 条中文字符串**零差异**。破解只动了四件事：签名、注入、收据、特权 helper 的校验条件。

| 项 | 正版（Developer ID 分发） | 破解版 |
|---|---|---|
| `Signature` | `Developer ID Application: Wenda Tian (6JAT6A85B6)` | `adhoc` |
| CodeDirectory flags | `0x10000(runtime)`（启用 hardened runtime） | 无 runtime 位 |
| `TeamIdentifier` | `6JAT6A85B6` | 未设置 |
| `application-identifier` | `6JAT6A85B6.com.jinghaoshe.qspace.pro` | 无 |
| `application-groups` | `group.com.jinghaoshe.qspace.pro.shared` | **无** |
| `app-sandbox` | `false`（官方本来就不沙盒） | `false`（相同） |
| `Frameworks/macked.app.dylib` | 不存在 | 7 MB 注入库 |
| `Alamofire.framework` 二进制 | 原厂 | 被改 load command 指向注入库 |
| `_MASReceipt/receipt` | 不存在（本就不是 MAS 版） | 20 字节文本 `https://macked.app/` |
| 特权 helper 签名 | Developer ID | `adhoc` 重签 |
| helper 校验要求（`__cstring` 内） | `anchor apple generic and identifier "com.jinghaoshe.qspace.pro.helper" and certificate leaf[subject.OU] = "6JAT6A85B6"` | `identifier "com.jinghaoshe.qspace.pro.helper"` + 空格填充 |
| 主程序 `__text` 哈希 | `6df706267edd7e3e` | `6df706267edd7e3e`（相同） |
| 主程序 `__cstring` 哈希 | `973e90b4a25e7f64` | `f8493179bd4a455f`（仅上面那一处不同） |

**补丁手法**：`__cstring` 段大小两份都是 `0xd1ebc`、偏移都是 `28935392`——破解者把那条代码签名要求**等长替换**（后半截用空格 `0x20` 填满），于是段内后续字符串偏移全部不变，`__text` 一个字节都不用改。这是教科书式的外科手术补丁。

**四条推论**

1. **「闪退是破解改坏了代码」这个猜想不成立。** 功能代码与官方逐字节相同，之前那次窗口闪退更可能来自注入库（依赖 AppKit + Security，接管窗口与收据校验）或 QSpace 自身 bug。正版装好后若仍复现，就坐实是后者——这才是对 NSpace 有用的信息。
2. **App Group 缺失被证实。** 正版有 `group.com.jinghaoshe.qspace.pro.shared`，破解版没有。两个 `.appex` 与主 App 之间没有共享容器，Finder 扩展「闪一下就没」有了实证基础。
3. **hardened runtime 被去掉是注入的前提。** 副作用不止是失去运行时保护：adhoc 重签每次改动都换指纹，TCC/FDA 会把同一个 App 当陌生程序——和 NSpace 在 I-29 踩的坑是同一类。
4. **helper 校验被削是安全面的真实削弱，不只是版权问题。** 原版要求「Apple 签名 + 同 Team OU」，破解版只查 bundle identifier —— 意味着任何自签的、名字叫 `com.jinghaoshe.qspace.pro.helper` 的程序都能通过校验。这条 helper 是提权通道（`PrivilegedHelperManager`、`JHSAdminAuthorizationController`）。

**对 NSpace 的一条硬约束（建议进 PRODUCT.md）**：QSpace 官方构建**不是沙盒应用**。它的全盘浏览、卷管理、终端跳转、桌面集成，都建立在「非沙盒 + FDA + Developer ID 分发」之上。NSpace 若走 Mac App Store，这套能力**结构上不可能等价**；若走 Developer ID 直发，则要自己承担分发与更新的全部成本（NSpace 现在走的是 GitHub Release + 自签，方向一致）。

> 快照与差分产物留在 `~/QSpace-RE/`：`snapshot-7.0.4/`（破解）、`snapshot-7.0.4-genuine/`（正版）、`diff-cracked-vs-genuine.txt`。下次官方发新版，把新版跑一遍 `extract.sh` 再 `diff.sh` 就能看出这版在做什么。
