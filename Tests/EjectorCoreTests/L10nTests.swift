import Testing
@testable import EjectorCore

@Suite(.serialized)
struct L10nTests {
    @Test func translatesBothDirections() {
        let original = L10n.language
        defer { L10n.language = original }

        L10n.language = .zh
        #expect(L10n.t("中文", "English") == "中文")

        L10n.language = .en
        #expect(L10n.t("中文", "English") == "English")
    }

    @Test func commandLineOverridesLanguage() {
        let original = L10n.language
        defer { L10n.language = original }

        L10n.resolveCommandLine(["Ejector", "--lang", "en"])
        #expect(L10n.language == .en)

        L10n.resolveCommandLine(["Ejector", "--lang=zh"])
        #expect(L10n.language == .zh)
    }
}
