import SwiftUI

/// Tags as things you can see and take off, rather than a line of commas.
///
/// The value is still the comma form — that is what `Tags.clean` reads and
/// what gets saved — so nothing below this knows the difference. What changes
/// is that the tags on a host are countable at a glance and one of them can be
/// removed without editing a string around it.
struct TagField: View {
    @Binding var text: String
    /// What has been typed and not yet made a tag. The editor holds it, so
    /// that Save counts it as `Tags.saved` says.
    @Binding var typing: String
    /// Tags already in use anywhere, to pick from rather than retype.
    let known: [String]

    private var tags: [String] { Tags.clean(text) }

    /// Where AppKit puts a borderless field's first baseline, from its top,
    /// in the body font: what the typing field says it has. Asked from
    /// inside the flow, it answered 8pt down a 22pt field, above its words,
    /// where its words sit 13pt down. The user field's typing field after an
    /// identity's token stands on it too.
    static let fieldBaseline: CGFloat = {
        let probe = NSTextField(string: "")
        probe.isBezeled = false
        probe.font = .systemFont(ofSize: NSFont.systemFontSize)
        probe.sizeToFit()
        return probe.firstBaselineOffsetFromTop
    }()

    /// Where a **bordered** field puts its first baseline, from its top.
    ///
    /// The one above is borderless, which is what the typing field inside
    /// the box is; this is what the rows around the box are — `.roundedBorder`
    /// — and so what the row lines the box up against.
    ///
    /// **The box has to say this itself.** A row aligns on the first text
    /// baseline, and the box's own came from `FlowLayout.explicitAlignment`,
    /// which hands back its first subview's — a token's words, inset by the
    /// capsule's own padding, where there is a token, and the typing field's
    /// where there is not. So the row stood about 3.5pt lower than a field's
    /// did, and moved as the first tag came and went. It is the same fault
    /// `UserField.tokenBox` fixed by drawing its token over an unseen
    /// rounded field; a flowing box cannot borrow a field's frame, because
    /// it wraps, so it borrows only the baseline.
    static let borderedBaseline: CGFloat = {
        let probe = NSTextField(string: "")
        probe.isBezeled = true
        probe.bezelStyle = .roundedBezel
        probe.font = .systemFont(ofSize: NSFont.systemFontSize)
        probe.sizeToFit()
        return probe.firstBaselineOffsetFromTop
    }()

    var body: some View {
        // Read here, on the main actor: an alignment closure is Sendable,
        // and reading a main-actor property in one is a warning on every
        // build. **Both of them**, which is the half this missed: the
        // typing field's was hoisted and the box's was left reading
        // `Self.borderedBaseline` inside its own closure, so the warning
        // went on being printed by the one line nobody had looked at —
        // through 0.9.0, 0.10.0 and 0.11.0, where xcodebuild wraps it in
        // `error: the following command failed with exit code 0`, which
        // reads as a failed build and is not one.
        let baseline = Self.fieldBaseline
        let boxBaseline = Self.borderedBaseline
        // On the text's line, the row's label with it: the form lines a
        // label up with the baseline of what is beside it, and this said
        // none, or one it took from the typing field 5pt too high — "Tags"
        // stood above "add a tag" either way.
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            FlowLayout(spacing: 4) {
                ForEach(tags, id: \.self) { tag in
                    Token(title: tag, removeLabel: "Remove tag \(tag)") { remove(tag) }
                }
                // The same words with tags or without: "web, eu" named two
                // tags the list already holds, in the comma form the field
                // turns into tokens.
                TextField("", text: $typing, prompt: Text("add a tag"))
                    .textFieldStyle(.plain)
                    // A grouped form's rows right-align their fields, and
                    // that reaches in here: "add a tag" floated off the last
                    // token, and "web, eu" sat 25pt inside an empty box.
                    .multilineTextAlignment(.leading)
                    .frame(minWidth: 72)
                    .alignmentGuide(.firstTextBaseline) { d in d[.top] + baseline }
                    .onSubmit { commit() }
                    // One rule for reading tags, and it says a comma, a
                    // semicolon, a bar or a space all separate — so typing any
                    // of them finishes the tag, the same as pressing return.
                    .onChange(of: typing) { _, now in
                        if now.contains(where: Tags.separates) { commit() }
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 5)
            // A system field's frame, 24pt for the typing field's 22, and
            // its border 1pt outside the frame, as macOS 26 draws a rounded
            // field's: drawn inside, at 3pt of padding, the box stood 1pt in
            // from the fields above it at the left and 2pt taller.
            .padding(.vertical, 1)
            .fieldGround()
            // Said rather than taken from whatever is first in the flow, so
            // the row lines this up as it lines a field up — and so the box
            // does not move when the first tag is added or taken off.
            .alignmentGuide(.firstTextBaseline) { _ in boxBaseline }

            // In the room every field's menu stands in (`FieldMenu.room`), so
            // the box ends where the fields above it end: on its own, the
            // wider, it left the box 2pt short of them.
            FieldMenu.room.overlay(alignment: .trailing) { tagMenu }
        }
    }

    private var tagMenu: some View {
        Menu {
            if known.isEmpty { Text("No tags yet") }
            ForEach(known, id: \.self) { tag in
                let on = tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
                Button {
                    text = Tags.text(on
                        ? tags.filter { $0.caseInsensitiveCompare(tag) != .orderedSame }
                        : tags + [tag])
                } label: {
                    Label(tag, systemImage: on ? "checkmark" : "tag")
                }
            }
        } label: {
            Image(systemName: "tag")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Tags already in use")
        .help("Tags already in use")
    }

    /// Takes whatever has been typed and makes tags of it.
    private func commit() {
        let added = Tags.clean(typing)
        typing = ""
        guard !added.isEmpty else { return }
        // `Tags.clean` drops repeats, so a tag added twice stays once.
        text = Tags.text(tags + added)
    }

    private func remove(_ tag: String) {
        text = Tags.text(tags.filter { $0.caseInsensitiveCompare(tag) != .orderedSame })
    }
}

/// Something in a field that can be seen and taken off — a tag, or the
/// identity a login is picked from — as a capsule with its × inside, the one
/// look for both.
struct Token: View {
    let title: String
    /// A mark before the words, for a token that is not a tag.
    var systemImage: String?
    /// What its × is called to VoiceOver.
    let removeLabel: String
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(title).font(.caption)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(removeLabel)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.accentColor.opacity(0.18), in: Capsule())
    }
}

extension View {
    /// A rounded field's ground and border, for a field made of parts — the
    /// tag field's box, the user field's token — drawn as macOS 26 draws
    /// them round a field's own 24pt frame: the border 1pt outside it, 26pt
    /// from edge to edge, read off the screen.
    func fieldGround() -> some View {
        background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .textBackgroundColor))
                .padding(-1))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(nsColor: .separatorColor))
                    .padding(-1))
    }
}

/// Lays its children in rows, wrapping when the next one would not fit.
///
/// A host with six tags should not push a form row off the side of the dialog,
/// and SwiftUI has no flowing stack of its own.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let limit = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = held(view, within: CGRect(x: 0, y: 0, width: limit, height: 0))
            if x > 0, x + size.width > limit {
                widest = max(widest, x - spacing)
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        widest = max(widest, x - spacing)
        return CGSize(
            width: limit == .infinity ? max(widest, 0) : limit,
            height: y + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            // **Never wider than the box.** A subview is placed at the size
            // it asks for unprompted, and the wrap below cannot help the
            // first on a line — so one that asks for more than the whole
            // box is placed anyway and draws outside it. The typing field
            // asks for an ideal width of its own, so on the host editor's
            // Tags row it ran 58pt past where every other control ends,
            // through the tag menu, and "add a tag" was drawn outside the
            // box and clipped at the form's edge: measured and photographed
            // by the walk after 0.8.0. A token is narrower than the box and
            // is untouched by this.
            let size = held(view, within: bounds)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }

    /// What a subview is given: what it asks for unprompted, held to the
    /// width of the box it is being placed in. Asked of an infinite width —
    /// which is what a flow with no proposal has — it is the ask itself.
    private func held(_ view: LayoutSubview, within bounds: CGRect) -> CGSize {
        let asked = view.sizeThatFits(.unspecified)
        guard bounds.width.isFinite, bounds.width > 0 else { return asked }
        return CGSize(width: min(asked.width, bounds.width), height: asked.height)
    }

    /// The first line's text baseline, its first view's, which sits at the
    /// top: without it the flow said no baseline at all, and a label lined
    /// up with it stood off the text.
    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) -> CGFloat? {
        guard guide == .firstTextBaseline, let first = subviews.first else { return nil }
        let size = first.sizeThatFits(.unspecified)
        return bounds.minY + first.dimensions(in: ProposedViewSize(size))[.firstTextBaseline]
    }
}
