# Smart Trusts

Smart Trusts gives each character a saved profile for Valaineral and Kupipi. Their initial combat rules come from the server's existing Trust scripts. The server runs every action.

## Install

1. Build and deploy the map server and scripts from the `smart-trusts` branch. In the server's active `settings/main.lua`, set `ENABLE_SMART_TRUSTS = 1` in the main settings table and restart the map server. Profiles use existing character variables.
2. Copy this `smarttrusts` directory to the Ashita v4 `addons` directory.
3. Enter `/addon load smarttrusts`, then `/smarttrusts` to open the editor. Use the same command to reopen it.

## Issue an order

Select an enemy before using Attack or Pull. These examples can go in the in-game macro palette.

| Macro line | Result |
| --- | --- |
| `/say !trust attack <t>` | Send your supported Trusts that participate in group attack. You can keep your weapon sheathed, change your cursor, and cast on another target. |
| `/say !trust stop` | Interrupt the supported Trusts' current orders and call them back to follow you. |
| `/say !trust valaineral pull <t>` | Send Valaineral alone. He uses his saved opener, returns toward you after gaining enmity, and resumes combat against the pulled enemy. |
| `/say !trust kupipi pull <t>` | Send Kupipi alone with her saved opener. |

A pull can start an encounter with an eligible unclaimed enemy. Enemy selection, ownership, claim, distance and line of sight are checked on the server. Stand where you want your puller to return. The monster moves according to its own AI. Stop cancels your Trusts' orders at any point, including the return trip. A fresh attack or pull can start combat again. The normal engagement setting also resumes on your next engagement cycle.

## Configure a Trust

Select a Trust in the editor to read that character's saved values. **Group attack** controls participation in the attack command. **Pull opener** offers melee for either Trust, Provoke for Valaineral (level 5), and Slow for Kupipi (level 13). Job openers require the action to be available. Click **Save profile** to apply participation and opener choices to the next order.

Resummon to apply **Party cures** and **Fight distance**. Valaineral's routine party cure triggers below 50% HP by default, 70% for Earlier, or 25% for Later. Kupipi's corresponding thresholds are 75%, 90%, and 50%. Her separate emergency cure rule triggers below 25%. Ranged spacing uses the server's existing six-yalm positioning behavior.

**Edit combat gambits** shows the Trust's existing rules in their normal evaluation order. Toggle a rule to save that choice immediately. Resummon to rebuild the active gambit list. Normal level checks, recasts, special listeners, and weapon-skill logic still apply. A pull opener is a separate explicit order, so it can be selected independently of the corresponding combat gambit.

## In-game verification

On a test server, summon both Trusts and keep your weapon sheathed. Select a nearby unclaimed monster, pull with Valaineral, and confirm the opener, return, and re-engagement. Repeat with Kupipi's Slow. Try Stop during approach, casting, and return. Set one Trust to skip group attack, select a different monster, and verify only the participating Trust joins. Toggle a gambit, resummon, and compare profiles on two characters. Also check rejection of an enemy claimed by another party.
