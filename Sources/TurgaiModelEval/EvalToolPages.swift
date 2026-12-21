import Hail
import TurgaiPeople
import TurgaiSpaces

/// Changes only the introduction of the objects page; its links and every other page remain identical.
struct EvalPages: ToolPages {
    let base: ObjectSession
    let introduction: String?

    func open(_ address: ToolPageAddress) async throws(ToolPageUnavailable) -> ToolPage {
        var page = try await base.open(address)
        if address == ObjectTools.link.address, let introduction,
            case .text(let text) = page.output, text.hasPrefix(ObjectTools.description)
        {
            page.output = .text(introduction + text.dropFirst(ObjectTools.description.count))
        }
        return page
    }

    /// Where a tool not shown is, as the objects say: the eval changes no more than the
    /// introduction.
    func page(linking name: String) async -> ToolPageAddress? {
        await base.page(linking: name)
    }

    func unfinished() async -> [String] {
        await base.unfinished()
    }
}
