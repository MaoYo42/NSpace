import Foundation
import Testing
@testable import SessionStore

/// G1：会话字段扩展的向后兼容。
///
/// 加字段最容易踩的坑不是新代码，而是**旧 session.json**——用户升级后第一次启动，
/// 档案里没有 `columnWidths` / `scrollY`。Swift 合成 Codable 对 Optional 走 decodeIfPresent，
/// 因此不会抛错；但这依赖「属性声明为 Optional」这一前提，改动时极易被无意破坏，
/// 所以用测试把这个契约钉住。
@Suite struct SessionTabMigrationTests {

    @Test func legacyTabWithoutNewFieldsDecodes() throws {
        // 升级前的真实形状：五个字段，没有 columnWidths / scrollY
        let json = """
        {"path":"/Users/me/Documents","sortKey":"name","sortAscending":true,
         "includeHidden":false,"viewMode":0}
        """.data(using: .utf8)!

        let tab = try JSONDecoder().decode(SessionTab.self, from: json)
        #expect(tab.path == "/Users/me/Documents")
        #expect(tab.viewMode == 0)
        #expect(tab.columnWidths == nil, "旧档案缺列宽必须是 nil，不能是空字典")
        #expect(tab.scrollY == nil, "旧档案缺滚动位置必须是 nil，不能是 0")
    }

    @Test func legacyTabWithoutViewModeStillDecodes() throws {
        // 更旧的档案（M11 早期）：连 viewMode 都没有
        let json = #"{"path":"/tmp","sortKey":"size","sortAscending":false,"includeHidden":true}"#
            .data(using: .utf8)!
        let tab = try JSONDecoder().decode(SessionTab.self, from: json)
        #expect(tab.viewMode == nil)
        #expect(tab.columnWidths == nil)
        #expect(tab.sortKey == "size")
    }

    @Test func newFieldsSurviveRoundTrip() throws {
        let tab = SessionTab(path: "/tmp", sortKey: "dateModified", sortAscending: false,
                             includeHidden: true, viewMode: 0,
                             columnWidths: ["name": 320, "size": 88, "kind": 92],
                             scrollY: 1480.5)
        let data = try JSONEncoder().encode(tab)
        let back = try JSONDecoder().decode(SessionTab.self, from: data)

        #expect(back == tab)
        #expect(back.columnWidths?["name"] == 320)
        #expect(back.scrollY == 1480.5)
    }

    @Test func nilAndEmptyAreDistinct() throws {
        // nil = 用户从未拖过列宽（回落默认宽）；[:] = 记过但没有列。
        // 两者若混同，恢复逻辑会拿空字典去覆盖默认宽，列会全塌到最小宽。
        let never = SessionTab(path: "/tmp")
        let recordedEmpty = SessionTab(path: "/tmp", columnWidths: [:])
        #expect(never.columnWidths == nil)
        #expect(recordedEmpty.columnWidths?.isEmpty == true)
        #expect(never != recordedEmpty)
    }

    @Test func zeroScrollIsTreatedAsTop() throws {
        // 顶部滚动的实际值是 0，写进档案后再读回来必须还是 0（不能变成 nil 又被别处当"未知"）
        let tab = SessionTab(path: "/tmp", scrollY: 0)
        let back = try JSONDecoder().decode(SessionTab.self, from:
            try JSONEncoder().encode(tab))
        #expect(back.scrollY == 0)
    }
}
