# GuildGate

**What your guild offers and needs, plus notes on the players you meet.**

Right-click anyone — friendly or hostile — and write it down. Who ninja'd the drop, who's a good enchanter, who camps the Tarren Mill graveyard. Tag them, find them again later, and share what you know with your guild.

Alongside that: a board of what the guild can craft or help with, a list of what people are looking for, and a calendar of events the guild can sign up to — all shared over the guild channel, with no server involved.

Built for **WoW Forever** (Interface 16001).

---

## What it does

- **Right-click any player** for a note and a set of tags. Works on unit frames, nameplates, chat names, and the party, raid and guild rosters.
- **Tags that fit the player.** Friendly tags never clutter an enemy's menu, and enemy tags never appear on your own faction.
- **Professions as tags**, so "who can make this?" is a search rather than a guild-chat shout.
- **Under their nameplate.** A tagged player carries their tags under the plate while targeted, offset however you like.
- **Alerts.** Pick which tags matter and get a warning when one walks past.
- **Guild sharing.** Your notes reach guildmates running the addon, and theirs reach you, each kept separate from your own.
- **Services.** A board of what you can craft or help with, searchable across the whole guild.
- **Needs.** The other half of the board: what you are looking for, with optional details — how many, by when, what you will pay.
- **Events.** Propose an event, have an officer approve it, and let guildmates sign up. Approved events can be pushed to the game's own calendar so people without the addon still see them.

## First launch

GuildGate offers a short guided tour once per account and add-on version. Follow the highlighted controls or choose **Skip** to dismiss it for this version. The guide waits until you are out of combat.

The tracking lesson shows the purple button on an example enemy target. The final three steps open Alerts, show silent examples of targeting, stealth and casting, and highlight the quieter preset and tracked-only filter. The tour leaves your settings unchanged unless you choose to edit them.

## Getting started

1. Right-click any player.
2. Click **Player Note**.
3. Type something, hit **Save and close**.

The minimap button opens search. `/gate` opens settings.

The guild window gets a **GuildGate** tab, which is where the services,
needs and events boards live.

## Removing a Gate Note

Open a player’s Gate Note and choose **Remove Note** at the bottom left. Authors can remove their own saved text, tags, subtags and tracking. A regular author confirms in the footer. If other contributions remain, the Guild tab shows them. When the last one is gone, the record disappears from Search and Players we know.

Members who meet the removal rank can choose **Remove Mine** or **Clear All Notes**. The second option requires a separate confirmation naming the player. It clears shared contributions on this player only. Services, Needs and calendar events are unaffected.

Go to **J > GuildGate > gear > May clear all notes** to choose the required rank. The default is rank 1 and above (normally Officer and Guild Master). Set **Nobody (off)** to allow personal removal only. The guild master or a rank 1 officer can change this setting. Updated clients check the sender’s rank using the current guild roster.

Guild-wide removal requires sending and receiving guild updates. Use 3.15.6 or later across the guild. Clients that are offline need to sync with the author or a permitted moderator who has the removal. Older versions and clients with sync disabled can retain copies. A small record of the player key, author where applicable, and removal time prevents old updates from restoring cleared content. New edits are still allowed.

## Tags

Tags come in five groups, each with its own colour and a WoW icon.

| Group | Who it applies to | Examples |
|---|---|---|
| **Professions** | Your faction | All 14, from Alchemy to Lockpicking |
| **Positive** | Your faction | Helpful, Good Healer, Fair Looter, Reliable |
| **Negative** | Your faction | Loot Ninja, Toxic, Scammer, Griefer, Leaver |
| **Enemy** | Opposing faction | Kill on Sight, Dangerous, Ganker, Friendly, Avoid |
| **Guild** | Either faction | Guild Ally, Guild Enemy, Guild Friend |

**Kill on Sight** carries a dagger so it reads at a glance.

Guild tags require officer rank or above in your current guild. Without it they appear greyed with the reason, rather than quietly vanishing — so you know they exist.

You can also invent your own tag on any player, and those work everywhere the preset ones do.

### Subtags

Any tag can hold subtags, which live inside it rather than beside it. Tag someone **Alchemy**, then add **Flasks** and **Transmute** under it. Search can then look at tags, subtags, or both — so "Flasks" finds the right alchemist instead of every alchemist.

Select a tag in the note window, then use the subtag box.

## Finding people again

The minimap button opens search. Type a word, or press **Pick a tag** to choose from what you've actually used.

The selector cycles through:

- **Tags** — only tag names
- **Subtags** — only subtags
- **Both** — either
- **Services** — the guild's crafting and help board

Each result shows level, class, guild and where you last saw them, coloured by class. Click one to open their note.

The gear icon opens full settings.

## Nameplate display

Tagged players show their tags under the nameplate while targeted — or under the target frame when nameplates are off, so it never silently disappears.

Adjustable: X and Y offsets (negatives included, to fit around whatever UI you run), size, and how many tags show at once.

## Nearby enemy players

The compact list shows each hostile player with a visible nameplate, including their class icon, class and level when available. Enable enemy player nameplates in WoW for the best coverage. The list works independently of tracking, stays silent and hides when empty. It respects your dungeon, raid, battleground and arena mutes.

Drag the header to move it. GuildGate remembers the position. Scroll if more than eight players are nearby. Outside combat, left-click a row to target and ping that player when WoW allows it. Right-click the minimap icon and uncheck **Show nearby enemy players** to turn off the list.

## Alerts

Right-click the GuildGate minimap button and scroll to **Alerts**. Choose **Use quieter alerts** to turn off the initial targeting warning and get a warning only when an enemy targeting you enters stealth or starts a cast. You can adjust each option separately.

- **Warn as soon as an enemy targets me** includes nearby enemies who already have you targeted when you see them.
- **Warn when an enemy enters stealth** covers Stealth, Vanish, Druid Prowl, Night Elf Shadowmeld and Mage Invisibility. Check **Only if that enemy is targeting me** to limit these warnings.
- **Warn if an enemy targeting me starts casting** includes regular casts and channels. The warning shows the spell name and icon when available. The enemy can target you and still cast a spell on someone else.

The first two warnings start enabled. The stealth filter and casting warning start off. Each warning has a separate **Sound** menu set to **No sound** by default. Use **Preview** to see it and hear the selected sound. **Only warn about enemies I track** limits all three warnings to your tracking list.

GuildGate checks the enemy's current target when WoW reports the action. If the game withholds the target, warnings that require a target stay silent. Instant spells without a cast start do not trigger a cast warning. Losing sight of a player alone never triggers a stealth warning.

Outside combat, left-click a live alert to target the displayed player by exact name and ping them. Right-click to dismiss it. If the player has vanished or is out of range, WoW may be unable to target them. The ping requires a living target and is subject to WoW’s ping permissions and cooldown. Previews never target or ping anyone.

**Timing and position** controls duration, placement and instance mutes. The repeat delay applies separately to each enemy and type of warning. Set **Stealth repeat delay** from 3 to 60 seconds in one-second steps. It defaults to 10 seconds and applies to the same enemy using the same stealth ability. The other alert delay is independent. A different stealth ability can warn immediately. A cast and its immediate buff count as one action. **Tracking and tag alerts** retain their own settings when you use the preset.

## Guild sharing

Right-click the minimap button to choose what to send and receive.

- **Send guild updates, including player sightings** shares notes, tags, player details, listings and events. Services and Needs also have individual sharing switches.
- **Receive guild updates and proposals** lets incoming guild messages update your view.

### Shared player details

With GuildGate 3.15.8, anyone who has a shared Gate Note on file can help fill in its missing details. You do not have to write your own note or start tracking the player. For example, one member can supply the portrait and another can supply the guild and level. The same information appears on both note tabs. Search and Players we know use the combined profile too.

The last known zone uses the time someone saw that character. A delayed report can still fill a blank without overwriting a newer location. The date and time beside the zone are local to the viewer. This is the last reported sighting, so the player could have moved since then.

Update participating guildmates to 3.15.8 or later for sightings from members who have never written a note. A sighting alone cannot add a player to the directory, restore a cleared entry or add the observer to the list of authors.

Guildmates' notes live in the **Guild** tab, never mixed into your own. Nothing anyone else writes can overwrite what you wrote.

Notes longer than an addon message allows are split and rebuilt automatically — the game truncates oversized messages silently, so the addon chunks anything that would be cut.

### Grudgekeeper

If [Grudgekeeper](https://github.com/vBaustad/Grudgekeeper) is loaded, GuildGate imports tracked players and available notes automatically at login and every 30 seconds outside combat. Right-click the GuildGate minimap button to change **Automatically import from Grudgekeeper**. An automatic check leaves unchanged entries you cleared in GuildGate alone. **Sync with Grudgekeeper now** can restore them. Sending tracked players back is a separate option for supported versions.

Gate Notes show the player's class, level, guild and last known zone when available. GuildGate uses WoW's race portrait and class badge when it knows the character's race and sex. It falls back to a class icon when possible. No custom face image is stored.

GuildGate can also use dated sightings from Grudgekeeper kill orders for players with existing entries. Unchanged imported Death Note lines and automatically added tracking tags stay local. Your own edits and tags follow your sharing settings.

## Services

Right-click **your own portrait** and choose **My Services and Needs**. Use the **Services** tab.

List what you can make or do, and pick how you want paying: **Free**, **Gold**, **Mats**, or **Gold and Mats**. Add keywords so people find you when they search for something you didn't name exactly.

Entries don't have to be items. "Help with dungeons 30-40" works as well as "Arcanite Reaper".

**About mats:** this client only exposes recipe reagents while a profession window is open. Open each profession once and the addon learns your recipes — after that, adding a craftable lists its mats automatically, each one marked for who brings it.

## Needs

The mirror of Services: what you are looking for rather than what you can
give. `/gate needs`, or the **Needs** tab in the guild window.

Name an item and the addon looks it up, so the row carries the real icon.
Anything that is not an item works too — a dungeon run, a raid slot, help
with a quest — with an icon you pick from a short list.

Each need takes optional **details**: how many, by when, what you will pay.
Click a row to read the whole thing; rows with nothing more to show do not
open.

Needs expire after ten days, because a need nobody filled is noise a week
later. A row shows how long it has left once it is inside three days of
going.

## Events

Open **J → GuildGate → calendar** or type `/gate calendar`. Choose a day, then **Add New Event**. Add a title and details, enable sign-ups if needed and press **Propose**. Check the chat message for the submission status.

Officers see a red count on the calendar icon. Opening the calendar selects the first pending proposal. Use **Next pending** to move between requests. **Approve** publishes to GuildGate's Events tab. Use **Save response** for other responses, such as asking for more details.

GuildGate also requests a guild event on the game calendar when the realm and your permissions allow it. The game calendar uses the existing default of 19:00 for new proposals. A failed or unavailable game calendar leaves the GuildGate event in place. If a request times out, check the game calendar before retrying from Events. Withdraw unwanted events separately in GuildGate and in the game.

GuildGate shares data between online guild members. Enable sending and receiving in `/gate`. A proposal can reach an offline officer later through a member who already has it. If nobody else was online at submission, the proposer must come online again to share it.

## Commands

Both `/gate` and `/guildgate` work.

| Command | Does |
|---|---|
| `/gate` | Settings |
| `/gate search <text>` | Open search, optionally pre-filled |
| `/gate note <name>` | Open a note on someone by name |
| `/gate services` | Your Services board |
| `/gate needs` | Your Needs board |
| `/gate events` | The event calendar |
| `/gate sync` | Ask the guild for what they have |
| `/gate import` | Import from Grudgekeeper |
| `/gate items` | What the item index knows |
| `/gate guildtab` | Report on the guild page's state |
| `/gate defaults` | Restore default settings (data kept) |
| `/gate reset` | Clear collected notes, tags, services and needs (settings kept) |

`/gate reset` asks before it does anything: it takes a second word,
`/gate reset confirm`.

## How guild data travels

Everything is sent over the guild addon channel. There is no server: WoW
addons cannot make network requests, so the guild itself is the database.

Each client stores what it hears and passes it on. If Alice proposes an
event and logs off, and Bob logs in the next day, Bob still gets it as
long as *somebody* was online for both — that person relays it. One shared
member anywhere along the chain is enough for the whole guild to converge.

Three things keep that from turning into a flood:

- **A relay is never relayed again.** A message lives two hops — author,
  then one relayer — so nothing can circulate.
- **Whoever answers first silences the rest.** Everybody hears that relay
  and marks the event as covered, so twenty people answering one login send
  roughly one copy each instead of twenty.
- **Sending is rate limited.** Messages queue and drain a few per second,
  because the server drops addon messages sent faster than that.

What this still does not do: if nobody who knows about an event is ever
online at the same time as you, you will not see it. In an active guild
that is rare; in a guild of three people in three time zones it is not.
See `BACKEND-INVESTIGATION.md` in the project notes for what fixing that
properly would take.

## Compatibility

- **WoW Forever** (Interface 16001)
- Optional: Grudgekeeper, for importing

Grudgekeeper also adds right-click entries, so running both gives you two sets. They don't conflict, but the menu gets busy.

## Privacy

Everything stays between you and your guild. Notes are sent over the game's own guild addon channel and stored locally. Nothing leaves the game.

## Installing

Drop the `GuildGate` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

Then `/reload` or restart the client. Open it with `/gate`.

## Licence

The addon's own code and art are **All Rights Reserved**.
Icons and game data are property of Blizzard Entertainment.

The fonts in `Media/Fonts` are **not** covered by that and are not
the author's work. Each is redistributed under the **SIL Open Font
License 1.1**, with its licence file beside it:

| Font | Licence file |
| --- | --- |
| Barlow Semi Condensed | `Media/Fonts/BarlowSemiCondensed-OFL.txt` |
| Fira Sans | `Media/Fonts/FiraSans-OFL.txt` |
| Open Sans | `Media/Fonts/OpenSans-OFL.txt` |
| PT Sans Narrow | `Media/Fonts/PTSans-OFL.txt` |

Those files must travel with the fonts in any copy or fork.
