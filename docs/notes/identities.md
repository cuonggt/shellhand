# Identities

The stories behind the identity rules in `CLAUDE.md`. Both of the ones below
were found by reading the sheet rather than by using it, and both are the same
kind of fault: a value that goes on acting after the thing that would show it
has gone.

## A password identity hands no key down

`Identity` carries a `keyPath` whatever its kind, and the sheet hides the Key
row when the kind is "A password". So the obvious thing happens: type a path,
switch the kind, and the path stays in the record with nothing on screen
showing it.

Four places treated it as inert —

- the sheet hides the Key row (`if identity.kind == .key`),
- `Identity.saysNothing` ignores the path for a password identity,
- `Identity.summary` appends "password" and never the path,
- `Validation.deletionWarning` switches on the kind and says such a host
  loses "the user and the password", never the key,

— and three did not: `Resolver.take(identity:)`, the walk up the groups in
`FromAbove`, and the group editor's own Key row (`passedKey`), which read the
path straight off the identity and so said a group passes down a key its hosts
never log in with. The deletion warning is the one that mattered: it
understated what deleting the identity costs those hosts, and that is the one
place somebody is being asked to decide something.

**The one test that would have caught it held over nothing.** It read

    @Test("a password identity fills in the user and leaves the key alone")
    func passwordFillsTheUser() {
        let switches = Identity(id: "i4", name: "switches", kind: .password, user: "root")
        ...
        #expect(out.keyPath == "")

and `switches` carries no key path at all, so the assertion is satisfied by an
identity that had no key to give. Its **name** claimed the kind was what kept
the key out; its body only ever said that nothing comes from nothing. That is
the shape of the four swept out for 0.5.0 — "a negative assertion needs its
premise pinned, or it holds over nothing" — and this one was found by reading
for that rule, not by the app misbehaving.

It was proved before it was fixed. The same claim with the path pinned failed
exactly as it should:

    Expectation failed: out.keyPath == ""
    out.keyPath → "~/.ssh/left-over"

The rule now lives in one place, `Identity.keyGiven` — the path for a key
identity, the empty string for a password one — which the resolver, the group
walk and the group editor's Key row all read. **The field keeps whatever was
typed in it**, so switching the kind back restores the path; what changed is
only what reaches a host. That also makes `SSHArgs.answering` more nearly
right, since it leads with `publickey` "where the host has a key", and a host
whose only key came from an identity that logs in with a password has none.

**It is a change to what reaches a host**, so it is worth saying what happens
to a list that relied on the old behaviour: a host whose key came only from an
identity marked "A password" stops being handed `-i`. That needs somebody to
have set the kind to a password while depending on the key, which the form has
been calling a password login all along — and the way out is one click, since
the path is still in the field: set the kind back to "A key on disk". Say so in
the release notes rather than leaving it to be found by a connection that stops
working.

Each of the three is held with a key identity beside it as the control, so a
resolver that had simply stopped carrying keys would fail too — and it was
driven both ways. With `keyGiven` put back to handing the path on whatever the
kind, the three tests fail at seven assertions between them: the model's own
rule, the resolver's `keyPath` and `keyPathFrom`, the absence of `-i` from the
argv, and the group walk's two.

One line did **not** fire under the break, and the reason is worth keeping.
`key.value == out.keyPath` holds the group editor's row and the resolver to
**each other**, which is what `passedPassword`'s comment asks of it — and
under the defect both were wrong together, so they agreed. A row told only to
agree is not pinned at all, so the test now pins its value as well, and
`passedKey` was lifted out of the view (as `passedPassword` already was) so
there is something to call.

## The pending password's owner

`IdentityDetail` held the password being typed in its own `@State`, beside

    .task(id: identity.id) {
        stored = !identity.id.isEmpty && Keychain.has(identity.id)
        password = ""
        ...
    }

and a draft's id changes from `""` to a real one the moment its name first
saves. So: press `+`, pick "A password", type the password, then type the
name — and half a second later the field empties itself. Nothing is said, and
the next thing that goes wrong is a connection refused with "Permission
denied", which reads as a wrong password rather than as no password at all.

The guard written for exactly this failure sat four lines below it:

    // **Typed and not Set was typed and lost**, in silence
    .onDisappear { if !password.isEmpty { set() } }

It never fires, because the view does not disappear. The row under it is the
same row, gaining an id.

**The password now belongs to the sheet**, which is the thing that knows when
a row is really being left. `IdentitiesSheet.flushPassword` writes it under the
row it was typed on, and does so **before** the record's own guard can return
early: an identity whose name has just been cleared is not written, and the
password typed on it still belongs under the id it already has.
`IdentitiesSheet.filedUnder` says where that is — the identity's own id, or
nothing for a draft, which has no id to file under yet, and nothing for a
record that logs in with a key, so one typed before the kind was changed is not
filed against it. A row deleted, or a draft discarded, **drops** the password
rather than writing it, since a keychain item filed under an identity nothing
names any more is one nobody can ever reach.

The `"" -> id` transition now writes nothing at all: the password stays in the
field with Set live beside it, in plain sight. It is written when the row is
left or the sheet closes, so it cannot be lost either way.

**This half is not driven.** The suite can hold the decision (`filedUnder`)
but not the wiring, which is SwiftUI's lifecycle; the sequence that lost a
password wants walking by hand once.
