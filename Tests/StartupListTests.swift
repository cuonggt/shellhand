import Testing

@testable import Shellhand

// No `import Foundation`: it makes `Host` ambiguous.

/// What the startup snippet dialog says, and the one spelling its row shares
/// with the host editor's menu.
@Suite("What the startup snippet dialog says")
nonisolated struct StartupListTests {

    private let runIt = Snippet(id: "s-1", name: "attach", script: "tmux attach")

    // MARK: the row's words, shared by the menu and the button

    @Test("nothing of its own reads as what the groups above give")
    func inherits() {
        #expect(StartupList.shown(
            choice: "", snippets: [runIt],
            inherited: "attach", inheritedFrom: "Production", inheritedOptsOut: false)
            .contains("attach"))
    }

    @Test("a snippet it names reads as that snippet")
    func named() {
        #expect(StartupList.shown(
            choice: "s-1", snippets: [runIt],
            inherited: "", inheritedFrom: "", inheritedOptsOut: false) == "attach")
    }

    @Test("the opt-out reads as Nothing, whatever the groups above say")
    func optsOut() {
        #expect(StartupList.shown(
            choice: Snippets.nothing, snippets: [runIt],
            inherited: "attach", inheritedFrom: "Production", inheritedOptsOut: false)
            == Snippets.nothingTitle)
    }

    /// The resolver hands an id nothing answers to straight through, and the
    /// row has to read the same way or it would claim a snippet that is not
    /// there. **The control is the line above**: a known id really does come
    /// back as its name, so this is not passing because `shown` always says
    /// the inherited thing.
    @Test("an id nothing answers to falls through to what is inherited")
    func unknownId() {
        #expect(StartupList.shown(
            choice: "s-1", snippets: [runIt],
            inherited: "", inheritedFrom: "", inheritedOptsOut: false) == "attach")
        let inheritTitle = Snippets.inheritedTitle("attach", from: "Production", optsOut: false)
        #expect(StartupList.shown(
            choice: "s-gone", snippets: [runIt],
            inherited: "attach", inheritedFrom: "Production", inheritedOptsOut: false)
            == inheritTitle)
    }

    // MARK: the first row's caption

    @Test("the caption says which of the three empty means")
    func caption() {
        #expect(StartupList.inheritCaption(inherited: "", optsOut: false)
            == "No group above names one")
        #expect(StartupList.inheritCaption(inherited: "attach", optsOut: false)
            == "Taken from the groups above")
        // A group above saying its hosts run nothing is a third state, and
        // not the same as no group saying anything.
        #expect(StartupList.inheritCaption(inherited: "", optsOut: true)
            != StartupList.inheritCaption(inherited: "", optsOut: false))
    }

    // MARK: the line that tells two snippets apart

    @Test("a row shows the first line the script does anything on")
    func opening() {
        #expect(StartupList.opening(of: "tmux attach") == "tmux attach")
        // Blank lines and comments are skipped, or every script opening with
        // a shebang and a comment block reads as the same snippet.
        #expect(StartupList.opening(of: "#!/bin/sh\n# set up\n\ntmux attach\nls")
            == "tmux attach")
        #expect(StartupList.opening(of: "   \n  tmux attach  ") == "tmux attach")
    }

    @Test("a script that is only comments says so rather than coming back empty")
    func onlyComments() {
        let said = StartupList.opening(of: "#!/bin/sh\n# nothing yet\n")
        #expect(!said.isEmpty)
        #expect(said == "Nothing but comments")
    }

    // MARK: the title and the empty list

    @Test("the title names the record where it has a name")
    func title() {
        #expect(StartupList.title(for: "Production") == "Startup snippet for Production")
        #expect(StartupList.title(for: "") == "Startup snippet")
    }

    @Test("an empty list says where snippets are made")
    func noSnippets() {
        #expect(StartupList.nothingToShow.contains("Snippets"))
    }
}
