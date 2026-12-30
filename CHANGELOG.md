# Changelog

## 1.0.11 - 2026-12-30
- Dancouncil windows and controls now follow DaylightUI’s font and colors. EllesmereUI and the standalone theme remain available.
- Hidden settings fields no longer grab keyboard focus as you enter the world.

## 1.0.10 - 2026-12-17
- Open `/dc settings` and enable **Casino Royale Gnome Mode** under **Options** for dancing Winter Veil helpers, falling snow and red and green stage lights.
- Gnome Mode is off by default and saved just for you. Switch it on or off mid-spin without interrupting the draw or changing what other players see.

## 1.0.9 - 2026-12-17
- Casino Royale moves to a standalone round table with a floating ticket list. Drag the prize name to move the scene. The layout scales to fit your screen, including full 40-player draws.
- A Tauren and a female orc dance under rotating mirror balls. Slams pulse the lights, spotlights converge during the final bounces, and gold confetti falls when the winner is revealed.
- The draw odds, timing and Master Looter award controls are unchanged. Try it solo with `/dc test`.

## 1.0.8 - 2026-12-17
- Council voting now shows vote squares, exact counts, your selection and response progress. Colored response badges, gear quality borders and item levels make candidates easier to compare. Blind votes stay hidden until you vote.
- Awards trigger a gold burst in the council window. Winners see the item fly toward their backpack, even with council closed. Manual trades still need to be completed.
- Casino Royale gets a felt table, a walnut and brass wheel and numbered ticket chips. The wheel stays visible when EllesmereUI refreshes the window skin.
- Anyone watching can hold and release on the table to slam it. The hand lands at the cursor with a name tag and hitmarker. Slams have a 250 ms cooldown and never change the draw. Three different players slamming within 0.6 seconds trigger a short air horn.
- Update together to see each other's aimed slams. Try it solo with `/dc test`.

## 1.0.7 - 2026-12-15
- Loot History shows 12 full rows and scrolls through the remaining entries. The last row and its delete button stay above the footer.
- The Master Looter now links eligible drops in raid chat when opening boss loot. Starting council no longer repeats those links. Manual `/dc add` items still wait for confirmation.

## 1.0.6 - 2026-12-13
- The Master Looter now links selected drops in raid chat when a live council session starts. The guild's **Raid Announcements** setting controls these links, rolls and awards.
- Raiders can Ctrl-click an item icon or name to preview it in the Dressing Room. Shift-click still inserts the item link in chat.
- Automatic disenchant transfers no longer create history entries. History and CSV exports hide older Auto-DE records and keep manual disenchant awards.

## 1.0.5 - 2026-12-13
- Fixed the last player's Vote and Award buttons overlapping History and Settings. The council window shows ten full rows and scrolls through the rest of the raid.
- Fixed missed Start Council prompts when loot data arrives late, boss details are restricted, or an earlier session shares a drop with the new boss. A standard WoW confirmation appears if the custom picker fails.
- Updated `/dc add` to preserve the linked item and keep manual awards separate from corpse loot. Solo players can preview a session without enabling Debug Mode.
- Added loot and prompt diagnostics to `/dc debug info`. Run it with the loot window open.

## 1.0.4 - 2026-12-13
- Added **Whisper auto-invite** in `/dc settings`. Enter a personal keyword to invite anyone who whispers it. Clear the field to turn it off.
- If you lead the party, a whisper invite that fills the fifth spot or a request at five players starts a raid conversion. Further requests wait for the raid roster.

## 1.0.3 - 2026-12-12
- Added class-colored names around the Casino Royale rim and turquoise pointers on your own pockets.

## 1.0.2 - 2026-12-12
- Restricted live Start Council prompts to the assigned raid Master Looter. Solo simulations remain available through `/dc test`.
- Unified the Council toolbar with matching glyphs for Casino Royale, Raid Poll, Tiebreaker Roll, Disenchant and Guild Bank.
- Added Casino Royale, a synchronized raid draw with a numbered low-poly wheel, bouncing ball, SFX and an **Award to Winner** button for the Master Looter. Try the mock mount with `/dc test`.
- Added a gold ball trail, rising chimes on the final bounces and a loot reveal in the center of the wheel.
- Mounts skip automatic disenchant routing.

## 1.0.1 - 2026-12-11
- Added 1-click **Tiebreaker Roll** (`1-100`, guaranteed unique rolls synced across Council) and **Raid Poll** (30s live mini bar graph popup for the whole raid, locked-in votes, blind until you vote or the poll closes).
- Added a **contender picker popover** on both Roll and Poll so the ML can pick any 2+ responders (with tied/top contenders pre-selected).
- Bundled the Raid Poll voice cue (`Media/poll.mp3`) with a personal **Raid Poll Voice Cue** toggle in Settings.
- Added a **right-click context menu** on Council rows (Ask to Re-choose, Set Response, Award Item, Whisper).
- Replaced `Poll`, `Roll`, `DE`, and `Bank` text buttons with crisp in-game WoW icons.

## 1.0.0 - 2026-12-11
- Minimal corpse-direct Master Loot Council addon for WoW Forever.
- Dedicated Council window (`/dc`) with Marketplace-style left-side loot icon tabs, stable option-priority A-Z ordering, optional Blind Voting, and direct `GiveMasterLoot` awarding.
- Minimal 1-line inline Raider loot bars with collapsible notes and configurable guild-synced response timeout.
- Standalone infinite Loot History window (`/dc history`) with rarity-colored items, search, Copy CSV, and guild-synced deletion tombstones.
- Guild-synced setup (strictly editable by Guild Master & max rank - 1) over Marketplace-style `GUILD` gossip: council rank threshold + class-colored member picker, customizable response buttons, Blind Voting, Raid announcements, response timeout, and multi-player DE fallback priority queue with Auto-DE quality threshold.
- Native Blizzard Settings panel (`Options -> AddOns -> Dancouncil`) with EllesmereUI Skinning API support, bundled flat UI icons, and a built-in solo Debug Mode simulator.
