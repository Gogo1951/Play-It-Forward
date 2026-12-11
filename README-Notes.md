# Play It Forward // Notes

> Where Play It Forward departs from the Gogo1951 add-on Style Guide, kept so no review raises it again.

## Exceptions

### Diagnostics extensions

- **Departs from:** DIAGNOSTIC TOOLS → Layout, Run Tests holding only live tools.
- **Instead:** the two reports that read a pasted item link or a level sit on Run Tests as boxes with their own input, and a Code report prints what each API Endpoints row found.
- **Why:** maintainer decision: reports that take a typed input and API rows that say what they found are upgrades the shared kit should carry, kept here until it does.

### One mail reset

- **Departs from:** SAVED VARIABLES → Reset, a Reset per player-editable text input.
- **Instead:** the Mail Message Text panel's one Reset resets the subject and the body together, asking first.
- **Why:** maintainer decision: the subject and body are one message, so they are restored as one.

### Spec reset

- **Departs from:** SAVED VARIABLES → Reset, no control resets settings Reset Profile can reach.
- **Instead:** the Recipients panel's Classes & Specs section keeps a confirmed Reset that resets the spec choices and nothing else.
- **Why:** maintainer decision: the spec grid is many hand-set choices, restored together without wiping the rest of the profile.

### English mail

- **Departs from:** LOCALIZATION, every string translated in every locale.
- **Instead:** `MAIL_SUBJECT`, `MAIL_BODY` and the `MAIL_POWERED_BY` footer stay English in every locale file.
- **Why:** The maintainer's choice.

### English-only equip and school-damage stats

- **Departs from:** GAME NAMES, never match against a name we typed in.
- **Instead:** reads "Equip:" stat lines and per-school spell damage lines off item tooltips by their English wording, so on other locales those stats go unread.
- **Why:** maintainer decision: the client offers no ID or global for those stats, and a per-flavor stats table built from IDs costs more than the scoring it would gain.

### Typed spec names where the client has none

- **Departs from:** GAME NAMES, never translate a game name.
- **Instead:** spec names come from the client wherever it can name them, and from the add-on's SPEC_* strings only where it cannot.
- **Why:** Classic Era, TBC Anniversary and WoW Forever offer no API that names another class's talent trees, and Season of Discovery's rune roles have no name in the game.

### Centered window title

- **Departs from:** WINDOWS, the title at the left of the title bar.
- **Instead:** the Distribution Window's title stays centered in its title bar.
- **Why:** The maintainer's choice.

### All-gray status line

- **Departs from:** WINDOWS → Tables, a done status in C_ON and a can't status in C_OFF.
- **Instead:** the Distribution Window's status line stays gray in every state, done and can't-send included.
- **Why:** The maintainer's choice.

### Badge preview while sharing is off

- **Departs from:** OPTIONS PANEL → Example Lines, an Example leaves while its control is off.
- **Instead:** the Badge of Generosity page keeps its tooltip preview shown while sharing is off.
- **Why:** the totals keep counting while sharing is off, so the preview still shows something true.

## Rejected Ideas

- **Gift History:** a lasting record of what was sent, as a page in Options or last visit's Sent list coming back. Turned down: Keep as is.
- **Where it's headed, on the bag tooltip:** a block on an item's tooltip naming who it will go to. Turned down: Keep as is.
- **One letter per alt:** bundling every gift to the same alt or enchanter into one letter. Turned down: Keep as is.
- **Alts get only upgrades:** rating gear against what each alt wears and sending only what beats it. Turned down: Keep as is.
- **No Accept popup for your own alts:** adding alts to the Friends list so their mail skips the confirmation. Turned down: Keep as is.
