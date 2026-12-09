// `Foundation` for `FileManager` and `UUID`. Nothing here names `Host`,
// which is the type that would go ambiguous with it.
import Foundation
import Testing
@testable import Shellhand

/// Which files in a folder are offered as keys, and which of the three a
/// typed path is.
@Suite("SSH keys")
nonisolated struct SSHKeysTests {
    /// A folder of this test's own, under `TestScratch` as every scratch path
    /// here is — and never `~/.ssh`, which the suite stays out of.
    private func folder(_ files: [String]) -> String {
        let dir = TestScratch.directory("ssh-keys-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for name in files {
            FileManager.default.createFile(atPath: dir + "/" + name, contents: Data())
        }
        return dir
    }

    @Test("a key is a file with a .pub beside it, and the rest of the folder is not")
    func pairsOnly() {
        let dir = folder(["id_ed25519", "id_ed25519.pub",
                          "config", "known_hosts", "authorized_keys", "notes.txt"])
        #expect(SSHKeys.found(in: dir) == [SSHKeys.shortened(dir + "/id_ed25519")])
    }

    @Test("a key with no .pub, and a .pub with no key, are both left out")
    func halvesAreNotKeys() {
        #expect(SSHKeys.found(in: folder(["lonely"])).isEmpty)
        #expect(SSHKeys.found(in: folder(["lonely.pub"])).isEmpty)
    }

    @Test("several come back sorted")
    func sortedKeys() {
        let dir = folder(["id_rsa", "id_rsa.pub", "id_ed25519", "id_ed25519.pub"])
        let found = SSHKeys.found(in: dir)
        #expect(found.count == 2)
        #expect(found == found.sorted())
        #expect(found.first?.hasSuffix("id_ed25519") == true)
    }

    @Test("a folder that is not there is no keys rather than a throw")
    func missingFolder() {
        #expect(SSHKeys.found(in: "/nowhere/at/all/.ssh").isEmpty)
    }

    @Test("a path under home is written with a tilde, and one elsewhere is left alone")
    func shortensHome() {
        #expect(SSHKeys.shortened(NSHomeDirectory() + "/.ssh/id_ed25519") == "~/.ssh/id_ed25519")
        #expect(SSHKeys.shortened("/etc/keys/id_ed25519") == "/etc/keys/id_ed25519")
    }

    // MARK: which of the three a path is

    @Test("a path is matched with both sides settled, so one key is not three")
    func settledMatching() {
        let keys = ["~/.ssh/id_ed25519", "~/.ssh/id_rsa"]
        #expect(KeyChoice.of("", among: keys) == .none)
        #expect(KeyChoice.of("~/.ssh/id_ed25519", among: keys) == .key("~/.ssh/id_ed25519"))
        // Expanded, and named by its public half: the same key, spelled two
        // other ways, which comparing the strings would have made two others.
        #expect(KeyChoice.of(NSHomeDirectory() + "/.ssh/id_ed25519", among: keys)
            == .key("~/.ssh/id_ed25519"))
        #expect(KeyChoice.of("~/.ssh/id_ed25519.pub", among: keys) == .key("~/.ssh/id_ed25519"))
        // The control: without it the readings above would hold over a
        // function that answered `.key` for anything at all.
        #expect(KeyChoice.of("~/keys/work", among: keys) == .other)
    }

    @Test("the field is drawn for a key that is none of these, and once Other is asked for")
    func showsTheField() {
        let keys = ["~/.ssh/id_ed25519"]
        #expect(KeyChoice.showsField("~/.ssh/id_ed25519", among: keys, asked: false) == false)
        #expect(KeyChoice.showsField("~/keys/work", among: keys, asked: false))
        // Nothing typed yet but Other… chosen, which is the state `of` cannot
        // see on its own and the reason `asked` is held at all.
        #expect(KeyChoice.showsField("", among: keys, asked: true))
    }
}
