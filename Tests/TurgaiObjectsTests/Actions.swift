import Foundation
import Hail
import ScopedEffect
import TurgaiCalls
import TurgaiSpaces

/// Actions as tests ask for them: each is what its own tool says a call is.
enum Actions {
    /// The HTTP tool sending a request to `url`.
    static func http(_ url: String, _ method: HttpMethod = .get, body: String? = nil) -> Action {
        let request = HttpRequest(method: method, url: url, headers: nil, body: body)
        // The tool's own command makes the effect, and names it.
        let effect = try! Http().send(request)
        return Action(Http.SendTool.command, at: effect.place)
    }
}
