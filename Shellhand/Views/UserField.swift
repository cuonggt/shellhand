import SwiftUI

/// Who a host logs in as — or the hosts beneath a group — on a line of its
/// own above the key: a user typed, or one of your identities picked from
/// the menu at its end, which then stands in the field as a token. That is
/// where Termius puts the same choice, and both editors took it at the
/// owner's word (2026-11-08): the identity was a row of its own above the
/// user, which in the host editor was squeezed into `user@host:port` with
/// its caption under the row for want of room beside it.
///
/// The field is the resolver made visible — a host's own user first, then
/// the identity it points at, then whatever the groups above give. So beside
/// a token the field still takes a user, typed to log in in the identity's
/// place while the identity goes on supplying the key; and left empty it
/// says in grey what it would log in as, as every field in the editors
/// does: the identity's own user, or where the identity names none, the one
/// from above — except where that is the token's own name, which would say
/// one word twice (`typingPrompt`).
///
/// Picking an identity that names a user clears a user typed here: picking
/// it is asking for its login, and the typed user would quietly win. One that
/// names none leaves it, since it is then the only user there is.
struct UserField: View {
    @Binding var user: String
    /// What leaving the field empty gives: the user inherited, the identity's
    /// own, or an example where there is none — never `—`.
    let prompt: String

    /// The mark an identity wears here, in its menu and on its token — the
    /// one File ▸ Identities… draws.
    static let symbol = "person.badge.key"

    var body: some View {
        // **The plain field, since 2026-12-07.** The identity moved to a row
        // of its own (`IdentityRow`), so this is a user and nothing else: no
        // token standing in it, no menu at its end. What it still does is say
        // in grey what leaving it empty would log in as — the identity's own
        // user, or the one from above.
        //
        // The token and its menu are in this file's history if the choice is
        // ever folded back in: `tokenBox` drew the token over an unseen
        // rounded field so the row stood one height with it or without, which
        // is the part that took measuring.
        TextField("", text: $user, prompt: Text(prompt))
            .textFieldStyle(.roundedBorder)
            .labelsHidden()
            .multilineTextAlignment(.leading)
    }

    /// What picking `identity` leaves in the field: its id, and a user typed
    /// there cleared where the identity names one of its own — picking it is
    /// asking for its login, and the typed user would quietly win — or kept
    /// where it names none, since it is then the only user there is.
    nonisolated static func picking(
        _ identity: Identity, over typed: String
    ) -> (identityId: String, user: String) {
        let namesOne = !identity.user.trimmingCharacters(in: .whitespaces).isEmpty
        return (identity.id, namesOne ? "" : typed)
    }

    /// What a User row says its user is from, beside it, given what is typed
    /// in it, the identity picked in it, and where the user comes from: nil
    /// where the record says one itself — typed, or an identity picked here
    /// that names one, whose token beside the grey user already says whose
    /// it is — or where nothing gives one. Both editors ask it.
    nonisolated static func caption(typed: String, picked: Identity?, from: String) -> String? {
        guard typed.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if let picked, !picked.user.trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        return from.isEmpty ? nil : from
    }

    /// What the field says in grey after `identity`'s token: what leaving it
    /// empty logs in as, `prompt` — but nothing where the identity logs in as
    /// its own name, the usual way to name one, since the token already says
    /// it and "deploy deploy" would say one word twice. Where the identity
    /// names no user the grey one is from above, and stays whatever it is
}
