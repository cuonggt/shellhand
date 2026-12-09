import Foundation

/// The keys this Mac already has, so that naming one is picking rather than
/// typing a path correctly from memory.
///
/// **Names only — nothing here opens a key.** A private key is taken to be a
/// file with a `.pub` of the same name beside it, which separates keys from
/// `config`, `known_hosts`, `authorized_keys` and whatever else lives in that
/// directory without reading a byte of any of them. It is also why a key kept
/// without its public half is not listed: Other… is there for those, and
/// guessing at them would mean reading them.
///
/// This is the third thing in this app that touches `~/.ssh`, and the
/// shallowest: the importer reads `config`, `KnownHosts` copies the file once
/// and then leaves it alone, and this reads a list of names. The suite stays
/// out of the directory altogether — `found(in:)` takes the folder so a test
/// hands it one of its own, and only the view calls the version that does not.
nonisolated enum SSHKeys {
    /// Where ssh keeps them.
    static var folder: String { NSString(string: "~/.ssh").expandingTildeInPath }

    /// The private keys in a folder, spelled the way somebody would type
    /// them — `~/.ssh/id_ed25519`, not the expanded path — since that is how
    /// they are stored, shown and exported everywhere else here.
    static func found(in folder: String = SSHKeys.folder) -> [String] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder)
        else { return [] }
        // The stem of every `.pub`, which is the name its private half has.
        let halves = Set(names.filter { $0.hasSuffix(".pub") }.map { String($0.dropLast(4)) })
        return names
            .filter { halves.contains($0) }
            .sorted()
            .map { shortened(folder + "/" + $0) }
    }

    /// A path with the home directory written as `~`, as `PathRow` writes one
    /// and as the examples in both editors are spelled.
    static func shortened(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
