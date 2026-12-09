import SwiftUI

/// A line under a control saying what the setting does.
///
/// **Its own row, never inside the `LabeledContent`.** A grouped form
/// trailing-aligns what it is handed, so a caption put in the value column
/// comes out right-aligned — and leading-aligning the stack to fix that drags
/// the control over with it, which is the fight the "Logs in with" segmented
/// control already lost once. As a row of its own it sits at the form's
/// leading edge, under the control it is about, and moves nothing.
///
/// The idiom is `SSHOptionsField`'s, which has had one of these under it
/// since it was drawn: `.caption2`, secondary, wrapping rather than
/// truncating. This is that line, made reusable, because the second one of
/// anything in this app is where the drift starts.
struct FieldHelp: View {
    let words: String

    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words)
            .font(.caption2)
            .foregroundStyle(.secondary)
            // A sentence that will not wrap is a sentence with its end cut
            // off: the form is 560 wide and these run to two lines in it.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What each of them says.
///
/// **In one place because both editors show both settings.** A host's
/// Advanced tab and a group's say the same thing about agent forwarding and
/// about the startup snippet, and this app has already watched one sentence
/// drift into two where it was written twice — which is the whole of why one
/// setting has one name wherever it is shown. There is nothing to test here:
/// the single constant is the mechanism.
///
/// **Only the settings that earn one.** Colours is a swatch you choose by
/// looking at it, and the user, key and password rows already say where their
/// value came from — a line under those would be a sentence about a feature
/// rather than about this host.
nonisolated enum FieldHelpText {
    /// What forwarding the agent actually does, and the part of it that is a
    /// decision rather than a convenience: ssh's own manual warns about this,
    /// and nothing in this app said it.
    ///
    /// **It does not say "this host", and that is why it reads as it does.**
    /// One wording is shown in both editors, and in the group editor there
    /// is no host — a group hands the setting down to the machines beneath
    /// it. The walk after 0.8.0 read "Lets **this host** use the keys on
    /// your Mac" off Production's Advanced tab, which is a sentence about
    /// something that is not on the screen. Naming the far end instead is
    /// true of a host, true of every host under a group, and plainer than
    /// either: it is the machine the keys would be lent to that matters,
    /// not which record you happen to be editing.
    static let agentForwarding =
        "Lets the machine you connect to use the keys on your Mac, so you can "
            + "connect onward from it. Anyone with root on it can use them while "
            + "you are connected."

    /// When the snippet is typed, and the honest caveat about it not running
    /// — which is what somebody stares at an unchanged terminal wondering.
    static let startupSnippet =
        "Typed once the shell is ready, as if you had typed it. "
            + "A prompt Shellhand does not recognise means it is not sent at all."
}
