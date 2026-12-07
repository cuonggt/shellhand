import SwiftUI

/// Which identity a host or a group logs in as, on a row of its own above
/// the user.
///
/// **A row again, at the owner's word (2026-12-07)**, reversing the
/// 2026-11-08 decision that folded it into the User field as a token. What
/// that bought was Termius's shape; what it cost was that the thing filling
/// in the user, the key and the password was a glyph at the end of one of
/// them. A row says it once, above the three rows it supplies.
///
/// **It is a pop-up at the trailing edge**, with Group's and Colours', since
/// the rule these editors keep is that what takes text is a field and what
/// chooses from a list is a pop-up.
///
/// Picking one that names a user clears a user typed here — picking it is
/// asking for its login, and the typed user would quietly win
/// (`UserField.picking`). One that names none leaves it, since it is then
/// the only user there is.
struct IdentityRow: View {
    @Binding var identityId: String
    /// The user beside it, which picking an identity may clear.
    @Binding var user: String
    let identities: [Identity]

    /// What the row says when nothing is picked. Not "—", which reads as a
    /// value: this is a choice nobody has made.
    static let none = "None"

    var body: some View {
        Picker("", selection: choice) {
            Text(Self.none).tag("")
            if !identities.isEmpty {
                Divider()
                ForEach(identities) { identity in
                    Text(identity.name).tag(identity.id)
                }
            }
        }
        .labelsHidden()
        .fixedSize()
        .disabled(identities.isEmpty)
        .help(identities.isEmpty
            ? "No identities yet: File ▸ Identities… makes one"
            : "A user and a key written once, pointed at from every host that uses it")
    }

    /// Writing through the picker rather than binding it straight to the id,
    /// so picking one can take the user with it.
    private var choice: Binding<String> {
        Binding(
            get: { identityId },
            set: { now in
                guard let identity = identities.first(where: { $0.id == now }) else {
                    identityId = ""
                    return
                }
                (identityId, user) = UserField.picking(identity, over: user)
            })
    }
}
