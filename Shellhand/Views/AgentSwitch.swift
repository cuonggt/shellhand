import SwiftUI

/// Agent forwarding, as a switch, at the owner's word (2026-12-06).
///
/// It was a menu of three — inherit, carried, not carried — which is a
/// selection for a setting with two answers. A switch says it in the shape
/// every other on-or-off setting in macOS has.
///
/// **Inheriting survives the switch having only two positions.** A host or a
/// group that says nothing of its own takes what the groups above give, and
/// that is still worth keeping: changing Production then changes every host
/// under it. So the switch stands where inheritance puts it and says so
/// beside itself, and moving it **back** to what inheritance gives goes back
/// to inheriting rather than pinning the same answer by hand — which is the
/// only way two positions can hold three states without a second control.
nonisolated enum AgentForwarding {
    /// Where the switch stands: the record's own answer, or what the groups
    /// above give, or off, which is what ssh does when nothing says.
    static func on(own: Bool?, inherited: Bool?) -> Bool {
        own ?? inherited ?? false
    }

    /// What to write when the switch is moved to `wanted`.
    ///
    /// Nil — inherit — where `wanted` is what inheriting already gives: a
    /// switch flipped and flipped back leaves the record following its group,
    /// as it was before anybody touched it. Writing `wanted` there instead
    /// would quietly pin it, and the host would stop following a group
    /// somebody later changed.
    static func chosen(_ wanted: Bool, inherited: Bool?) -> Bool? {
        wanted == (inherited ?? false) ? nil : wanted
    }

    /// Where the switch's position came from, in the words every inherited
    /// value in this app uses — "from Production" — or "by default" where no
    /// group above says either way, which is ssh's own answer and not
    /// anybody's choice.
    ///
    /// Empty once the record sets it itself: the switch is then its own and a
    /// source beside it would be a lie.
    static func source(own: Bool?, inherited: Bool?, from: String) -> String {
        guard own == nil else { return "" }
        guard inherited != nil, !from.isEmpty else { return "by default" }
        return "from \(from)"
    }
}

/// The switch itself, with where it came from beside it.
struct AgentSwitch: View {
    @Binding var choice: Bool?
    /// What the groups above give (`FromAbove`), and which group gave it.
    let inherited: Bool?
    let from: String

    var body: some View {
        HStack(spacing: 8) {
            let words = AgentForwarding.source(own: choice, inherited: inherited, from: from)
            if !words.isEmpty {
                // The size the palette's "System from Settings" is drawn at,
                // in the row above this one, rather than a caption: these two
                // are the whole of the Advanced tab's first section and a
                // smaller grey beside a larger grey reads as a different kind
                // of thing.
                Text(words)
                    .foregroundStyle(.secondary)
            }
            // **A switch, not a checkbox.** A `Toggle` in a grouped form is a
            // checkbox by default on macOS, which is what this first shipped
            // as for the length of one screenshot: the thing asked for is the
            // sliding switch every other on-or-off setting in this app's
            // Settings has.
            //
            // The form writes "Agent forwarding" at the left, so the switch's
            // own label is hidden — visually only: `labelsHidden` leaves it
            // in the accessibility tree, which is what names the switch.
            Toggle("Agent forwarding", isOn: Binding(
                get: { AgentForwarding.on(own: choice, inherited: inherited) },
                set: { choice = AgentForwarding.chosen($0, inherited: inherited) }))
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}
