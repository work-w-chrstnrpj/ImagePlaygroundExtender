import Foundation
import Testing
@testable import ImagePlaygroundExtender

@MainActor
@Suite("image-playground-extender/03 Pack screen model")
struct PackDocumentModelTests {

    @Test("image-playground-extender/03#AC6 after opening a valid Pack the screen model exposes its Assets and no error")
    func validPackShowsAssets() throws {
        let url = try PackFixture().write("""
        { "stylePrompt": "neon", "sizes": [64], "assets": [
          { "name": "home", "prompt": "a house" }, { "name": "gear", "prompt": "a gear", "sizes": [32, 16] } ] }
        """)
        let model = PackDocumentModel()

        model.load(url: url)

        #expect(model.errorMessage == nil)
        #expect(model.pack?.assets.map(\.name) == ["home", "gear"])
        #expect(model.pack?.stylePrompt == "neon")
    }

    @Test("image-playground-extender/03#AC6 after opening an invalid Pack the screen model exposes the error text and no Pack")
    func invalidPackShowsError() throws {
        let fixture = try PackFixture()
        let good = try fixture.write(#"{ "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#, named: "good.json")
        let bad = try fixture.write(#"{ "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#, named: "bad.json")
        let model = PackDocumentModel()
        model.load(url: good)

        model.load(url: bad)

        #expect(model.pack == nil)
        #expect(model.errorMessage == "stylePrompt is missing or empty")
    }

    // Smoke test only: proves the view constructs in each state. The rendered list is a manual check.
    @Test("image-playground-extender/03#AC6 smoke: the Pack screen view constructs in each state")
    func viewBuilds() throws {
        let model = PackDocumentModel()
        _ = PackScreen(model: model).body
        model.load(url: try PackFixture().write(#"{ "stylePrompt": "s", "sizes": [64], "assets": [ { "name": "a", "prompt": "b" } ] }"#))
        _ = PackScreen(model: model).body
    }
}
