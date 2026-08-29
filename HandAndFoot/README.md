# Hand and Foot

A single-player iOS game of Hand and Foot — the canasta cousin — played head to head
against a computer opponent. SwiftUI, no dependencies, no network, no accounts.

```
open HandAndFoot.xcodeproj      # Xcode 16 or later
⌘R   run on any iPhone or iPad simulator
⌘U   run the test suite
```

The project uses Xcode's synchronised folder groups, so files added under
`HandAndFoot/` or `HandAndFootTests/` join their target automatically. Deployment
target is iOS 17.

## Two ways to play it

**In a browser** — `Web/index.html` is the whole game in one file: no build, no
dependencies, no network. Open it, or play the published version. It saves to
`localStorage`, so closing the tab mid-round costs nothing.

```bash
node Web/playthrough.mjs        # plays a whole match through the DOM (needs playwright)
```

That script clicks the cards and the buttons a person would click and never reaches
into the engine to make a move — it asks the page which plays are legal, exactly as the
Lay-down button does, and then makes them by hand. It plays a full match, checks the
round summary and the final result appear, and fails on any page error.

**On iOS** — the Xcode project below. The two share a ruleset and a strategy, not code:
the browser build carries the same engine and opponent as a JavaScript port, which is
also what verifies both (see *Verification*).

## The rules it plays by

House rules for Hand and Foot vary enormously. These are the ones this app enforces,
and the in-app rules screen is generated from the same constants the engine reads, so
the two cannot drift apart.

| | |
|---|---|
| **Cards** | 3 decks, 162 cards, 6 jokers |
| **Deal** | 11 to the hand, 11 face down to the foot |
| **Turn** | draw 2 from the stock (or claim the pile), meld freely, discard 1 |
| **Meld** | 3–7 cards of one rank, suits irrelevant |
| **Wilds** | jokers and twos; at most 2 per meld, and never more wilds than naturals |
| **Book** | a meld of 7, then closed. Clean (no wilds) 500, dirty 300 |
| **Threes** | never meldable. A red three left in hand costs 300, a black three 5 |
| **Opening** | first lay-down of a round must clear the minimum in one action |
| **Minimums** | 50, 90, 120, 150 by round (quick match: 50 then 120) |
| **Claiming the pile** | once you are on the board: take the top 7 and immediately meld the top card with 2 matching naturals from hand |
| **Going out** | be in your foot, hold ≥1 clean and ≥1 dirty book, play down to one card and discard it. Worth 100 |
| **Round ends** | someone goes out, or the stock cannot cover a draw |

Two rules exist purely so the game can never wedge: a play may not empty your hand
once you are in your foot (you owe a final discard), and it may not leave you holding
a single card that the go-out requirement would then forbid you from discarding.

## How it is put together

```
Web/index.html        the browser build: rules, opponent and table in one file
Web/playthrough.mjs   plays a match through the DOM and checks nothing breaks

HandAndFoot/
  Model/       Card, Meld, Rules, GameState, Difficulty, MatchLength
  Engine/      GameEngine — every rule, and the only thing that mutates a game
  AI/          ComputerPlayer — plans a whole turn, hands back the moves
  Views/       SwiftUI table, menu, rules, round summary, game over
  Support/     seeded RNG, save file
```

`GameEngine` is a struct with a private-setter `state`. Every mutation goes through a
throwing method that either changes the state or leaves it exactly as it was, which
gives three things for free:

- **The UI cannot disagree with the rules.** `canPlay` runs the play against a
  throwaway copy of the game and reports whether it survived, so the Lay-down button
  is lit by the same code that would reject the move.
- **The computer plans on a copy.** `ComputerPlayer.planTurn` plays a whole turn
  against a clone and returns the moves that worked. The table then replays them one
  at a time with a delay, so you can follow what happened — and every move it replays
  was legal when it was made.
- **A game is reproducible from its seed.** Shuffles come from a seeded SplitMix64,
  and meld ids are handed out by a counter in the game state rather than generated,
  so the planner's copy and the real game always agree about which meld a move refers
  to. (They did not, once. It is what the simulation below caught.)

Melding is one action, `play(cards:targetMeldID:)`. It groups the selection by rank,
sends each group to your open meld of that rank or starts a new one, and then places
the wild cards: first into any group that would be illegal without one, then into
whichever meld is closest to becoming a book — or into the meld you tapped.

## The opponent

Three settings, differing in only two things that were measured to matter: whether they
claim the discard pile, and how many wild cards they sit on rather than spend.

| | claims the pile | wilds held back | wins against Standard |
|---|---|---|---|
| Casual | never | 2 | 11% |
| Standard | when it holds 5+ cards | 1 | — |
| Sharp | when it holds 3+ cards | 0 | 67% |

Everything else is shared: open as soon as the round minimum can be met, finish books
rather than start melds, never turn a book that could still close clean into a dirty one
unless a dirty book is the piece that is missing, shed red threes first, stop raiding the
pile once you are racing to go out, and spend held wilds once the foot is in play or the
stock is nearly gone.

Those knobs were picked by simulation rather than intuition, and intuition was wrong
twice. Hoarding wild cards is the single most costly habit an opponent can have — it is
what makes Casual weak — and an opponent that avoids discarding ranks its rival is
visibly collecting does *worse*, by about seven points of win rate, because the cards it
keeps instead are dead. That idea was measured and then deleted.

## Verification

There is no way to run a Swift toolchain in this repository's CI, so the rules engine
and the opponent were also written as a throwaway JavaScript mirror, structurally 1:1
with the Swift, and made to play itself. Every move of several thousand complete games
was checked against the invariants a legal Hand and Foot position must satisfy: no card
created or destroyed, no meld over seven or under three, no meld with more wilds than
naturals, no three melded, never two open melds of one rank, no player stranded in a
position with no legal move, and score lines that add up.

That is what turned up the meld-id defect described above — a bug that only appears
when the opponent plays two moves in one turn and the second refers to a meld the
first created. It is now covered by `FullGameInvariantTests`, which plays complete
computer-versus-computer games in XCTest and re-checks the same invariants after
every single move.

The browser build ships that same JavaScript engine, so the two implementations of the
rules are checked against each other rather than each being trusted on its own. Building
it turned up a second defect the simulation could not see, because it lived in the CSS
rather than the rules: the suit characters fell back to the colour-emoji font on some
systems, which paints a coloured tile behind every pip. The suits are now drawn as
inline SVG and depend on no font at all.

The same harness tuned the difficulty ladder above and confirmed the game is fair to
the seat the human always occupies: over 1200 computer-versus-computer games at equal
strength, seat one wins 51.5% ± 2.8 of matches, and the mean score difference is 28
points ± 133. About 61% of rounds end with somebody going out rather than with the
stock running dry, and a round runs roughly 26 turns each.

## Not included

No multiplayer, no partnership play, no accounts, no analytics, no network access of
any kind. The game saves to a single JSON file in Application Support and that is the
whole of its persistence.
