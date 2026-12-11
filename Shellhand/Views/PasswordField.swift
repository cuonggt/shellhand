import SwiftUI

/// A host's or a group's own password, beside its key, at the owner's word
/// (2026-11-08): typed here and kept in this Mac's keychain on Save — the
/// record's own Add or Save, never as it is typed, as an identity's is kept
/// on its own Set.
///
/// **A password kept is never read back to be shown.** The field over one
/// stays empty and says it is kept, as an identity's says "unchanged": what
/// is typed replaces it, and the bin at the field's end forgets it on Save,
/// with a way back until then. What reaches the record from above — a
/// group's, an identity's — is said in grey and credited beside it by the
/// row, as the key's is.
struct PasswordField: View {
    /// What has been typed, kept on Save where it is not empty.
    @Binding var typed: String
    /// Whether Save forgets the one kept.
    @Binding var forgetting: Bool
    /// Whether the record keeps one of its own now, before this edit.
    let keeps: Bool
    /// Whether one reaches it from above, should it keep none.
    let inherited: Bool

    /// Whether what is typed is shown as characters rather than dots. Kept
    /// here rather than by the editor: it is about this field on this screen
    /// and nothing outside it, and it goes back to hidden with the editor.
    @State private var showing = false

    var body: some View {
        // The field, and the room a menu stands in **only where this row
        // has one**: the bin, which is there for a record that keeps a
        // password of its own. Kept beside every password field, as it was
        // until 2026-12-10, it left this field ending 42 points short of
        // every other field in the form — the same stale room the Key row
        // had, found the same day by the owner looking at it.
        //
        // **It follows `keeps`, not whether the control is drawn.** The bin
        // goes as soon as something is typed, since what is typed replaces
        // the one kept, and a room that came and went with it would move the
        // field 42 points sideways under the person typing into it. `keeps`
        // is the record as it was opened, so it cannot change while the
        // editor is up.
        HStack(spacing: 6) {
            field
                .editorField()
                .help("Kept in this Mac's keychain, never in the list or its export. A "
                    + "terminal tab types it when ssh asks for it, once, and SFTP hands it over.")
            // The room holds the bin **or** the eye, which are exactly
            // mutually exclusive: the bin is offered only while nothing has
            // been typed, and a password kept is never read back, so there is
            // nothing for an eye to reveal until somebody types. One slot
            // does for both, so the row still ends where every other row in
            // the form ends.
            if keeps || !typed.isEmpty {
                FieldMenu.room.overlay(alignment: .trailing) { control }
            }
        }
    }

    /// Dots or characters. **Two views rather than one with a flag**, since
    /// `SecureField` and `TextField` are different types; the binding is the
    /// same, so what was typed survives the switch.
    @ViewBuilder private var field: some View {
        let hint = Text(Self.prompt(keeps: keeps, forgetting: forgetting, inherited: inherited))
        if showing {
            TextField("", text: $typed, prompt: hint)
        } else {
            SecureField("", text: $typed, prompt: hint)
        }
    }

    /// Forget the one kept, or keep it after all — only while nothing has
    /// been typed, since what is typed replaces it either way.
    @ViewBuilder
    private var control: some View {
        if !typed.isEmpty {
            // **Only over something typed.** A password kept is never read
            // back to be shown, so an eye over an empty field would promise
            // to reveal a thing this app does not hold.
            Button { showing.toggle() } label: {
                Image(systemName: showing ? "eye.slash" : "eye")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(showing ? "Hide the password" : "Show the password")
            .help(showing ? "Hide the password" : "Show the password")
        } else if keeps, typed.isEmpty {
            if forgetting {
                Button { forgetting = false } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Keep the saved password")
                .help("Keep the saved password")
            } else {
                Button { forgetting = true } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Forget the saved password")
                    .help("Forget the saved password on Save")
            }
        }
    }

    /// What the empty field says: that one is kept — the record's own, or
    /// one from above, which the row's caption names — or that Save will
    /// forget the record's own. Nothing where there is none: an example of a
    /// password is no use to anyone.
    nonisolated static func prompt(keeps: Bool, forgetting: Bool, inherited: Bool) -> String {
        if keeps { return forgetting ? "forgotten on Save" : "kept in this Mac's keychain" }
        // **"Optional" where there is none**, at the owner's word
        // (2026-12-11). It was empty, on the reasoning that an example of a
        // password is no use to anyone — which is still true, and this is
        // not an example: it says the row may be left alone, which is the
        // one thing somebody meeting an empty field wants to know.
        return inherited ? "kept in this Mac's keychain" : "Optional"
    }

    /// Whether the row names where a password from above comes from: only
    /// where the record has none of its own in play — none kept, and none
    /// typed. Over one kept and being forgotten the field says so, and a
    /// caption beside it would say two things at once.
    nonisolated static func namesSource(typed: String, keeps: Bool) -> Bool {
        typed.isEmpty && !keeps
    }

    /// What Save does with it.
    nonisolated static func change(typed: String, forgetting: Bool) -> HostStore.PasswordChange {
        if !typed.isEmpty { return .set(typed) }
        return forgetting ? .forget : .keep
    }
}
