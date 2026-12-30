# Dancouncil

Minimal guild Loot Council addon for **World of Warcraft: Forever** (`Interface: 16001`), using Marketplace's `GUILD` gossip sync protocol.

Dancouncil follows DaylightUI’s font, colors and window skins when enabled. It also supports EllesmereUI and has a standalone dark theme. If both UI addons are active, DaylightUI takes precedence.

## What It Does

- **Corpse-Direct Master Loot:** Only the assigned Master Looter in a raid using Master Loot sees the start prompt. Opening a boss corpse shows a tiny 1-click **Start Council** prompt for eligible drops (automatically skipping quest items, consumables, and tradeskill mats). Re-opening the corpse silently re-binds loot slots without re-prompting.
- **Raid Announcements** — When the Master Looter opens boss loot, Dancouncil links eligible drops in raid chat before anyone clicks **Start Council**. Auto-DE items are excluded. Starting council or reopening the same loot won't repeat the links. Manual `/dc add` items are linked on confirmation. The guild's **Raid Announcements** setting controls these links, rolls and awards.
- **Raider popup** — Ctrl-click the item icon or name to preview it in the Dressing Room. Shift-click to insert a link in chat. Choose a response or pass, with an optional note. Dancouncil attaches your equipped gear automatically and can auto-pass unusable items.
- **Council Window (`/dc`):** Dedicated voting screen with Marketplace-style loot item icon tabs on the left edge and bare-bones candidate rows (Player, Response, Equipped gear icons, Note, 1-click Vote with optional Blind Voting, and direct `GiveMasterLoot` Award / DE / Bank).
- **Casino Royale** — For a mount or any council item, the Master Looter clicks the wheel beside Raid Poll in `/dc`. Review the checked players and click **Spin**. Waiting and addon-free players are included, passes are excluded. Each checked player gets one equally likely ticket regardless of votes. The picker previews ticket numbers. A round table floats between two dancing character models, with mirror balls and a light-up floor. Open `/dc settings` and enable **Casino Royale Gnome Mode** under **Options** to switch to dancing Winter Veil helpers, falling snow and red and green lights. This choice is saved just for you. Drag the prize name to move the scene. The ticket list sits to the right. Class-colored names turn with the wheel, and turquoise arrows mark all your pockets. Everyone with the update sees the numbered player list beside the wheel, with their own ticket at the top and the winning row highlighted at the end. Raid chat follows the award announcement setting. Each spin lasts a random 10–20 seconds, including three seconds of final bounces. The Master Looter shares the timing with the raid. Anyone watching can click the felt or wheel to aim a slam, or use **Slam table** for a default spot. Hold to raise the hand and release to hit at the cursor. Both controls share a 250 ms cooldown. Updated clients see your name on the sleeve and a hitmarker where the palm lands. The [hitmarker sound by User391915396](https://freesound.org/people/User391915396/sounds/570335/) is CC0. Three players landing slams within 0.6 seconds trigger a short air horn, limited to once every five seconds. All sounds use the SFX channel. Slams never affect the draw. Each bounce plays a higher note on the SFX channel. The prize appears in the center of the wheel. After the ball lands, the Master Looter can click **Award to Winner**. Keep the corpse open for direct transfer. Manually staged items still require a trade. Try it solo with `/dc test`.
- **Loot history (`/dc history`)** — Search guild awards, copy them as CSV or delete entries across the guild. Automatic disenchant transfers stay out of history and exports. Manual disenchant awards still appear.
- **Native WoW Settings (`Options -> AddOns -> Dancouncil`):** Build your council (guild rank threshold + extra named players), customize response options (label, color, order), toggle Blind Voting / Raid announcements / Auto-pass / Minimap button, and run **Debug Mode**.
- **Whisper auto-invite** — In `/dc settings`, enter a personal keyword such as `inv` and press Enter. Anyone who whispers just that keyword gets an invite if you have invite permissions. Matching ignores case and surrounding spaces. If you lead the party, it converts to a raid when a whisper invite fills the fifth spot or a request arrives at five. Requests during conversion wait for the raid roster. Clear the field to turn it off.
- **Marketplace-Style Guild Sync:** Both Guild Setup and History + Tombstones automatically converge over `GUILD` hidden addon messages (16-bucket digest + jittered single responder), so offline guildmates catch up automatically on login.
- **Built-in Debug Mode:** Test everything solo outside a raid — switch between `ML + Council`, `Council Only`, and `Raider Only`, simulate boss corpses with staggered mock responses & votes, seed history, and test guild sync loopback without touching real guild history.

## Slash Commands

- `/dc` (or `/dancouncil`) — toggle Council & History window
- `/dc settings` — open Blizzard Settings -> AddOns -> Dancouncil
- `/dc history` — open History tab
- `/dc add <itemLink|itemID>` — Type `/dc add` followed by a space, Shift-click an item, then press Enter. Choose **Start Council** to begin or **Skip** to cancel. The assigned raid Master Looter can start a live session and trade the item to the winner. Solo players get a preview with simulated raiders and no saved awards.
- `/dc sync` — trigger guild sync
- `/dc test` — simulate a boss loot drop (enables Debug Mode)
- `/dc debug [on|off|ml|council|raider|loot|seed|sync|reset|log]` — control Debug Mode
- `/dc debug info` — Check raid membership, Master Looter assignment and popup status. Run with the loot window open to see how many items qualified.

## Development & Packaging

```bash
lua5.1 tests/run.lua       # Pure Lua 5.1 core & sync unit tests
lua5.1 tests/smoke.lua     # Mocked WoW Forever end-to-end smoke tests
tools/install.sh           # Symlink into WoW Forever AddOns folder
tools/package.sh           # Run tests and build dist/Dancouncil-<version>.zip
```
