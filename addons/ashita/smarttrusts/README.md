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

Choose **Edit gambits** for either Trust. Select a **Priority slot**, read or edit its **IF** condition, choose its **THEN** action, and click **Save**. **Load stock row** copies the default into the draft for that priority. Click **Save** to apply it. Switching Trusts in the main window switches the open editor and discards unsaved edits. **Enable or disable stock rules** opens the original rule toggles.

Kupipi supports custom spell rules. Valaineral supports changing the job ability on his stock ability rules. His target, condition and timing appear as read-only fields. Resummon after saving to rebuild combat rules.

## Build Kupipi's rules

**Server stock rules** shows the 18 rules the server uses by default, including this profile's routine cure threshold. **My rules** selects the character's personal list of up to 32 rules. Switching back to stock preserves that list.

1. Choose **My rules**. Start empty, or choose **Copy stock rules** to populate an empty list with enabled, available defaults. Click **Add rule** to open a fresh draft. Saving it uses the next priority after the last rule, or the first vacancy if the last priority is occupied.
2. Choose **IF target** and **condition**. For a status condition, choose a named effect. For a percentage, enter a whole number from 0 to 100.
3. Choose an action section and **THEN action**. Healing and waking includes Cure I through VI and highest available Cure. Protection includes Protectra and Shellra. Status removal includes spells such as Poisona and Erase. Enemy debuffs includes Paralyze, Slow and Flash.
4. Choose the extra retry delay (0, 15, 30, 60, 120 or 300 seconds), save the slot, and resummon Kupipi. A zero delay uses the normal combat and spell recast checks.
5. Select a saved rule and click **Move up** or **Move down** to swap it with the nearest saved rule. Save any edits before moving. The server evaluates priorities in ascending order and skips empty positions. Action categories filter the spell picker. Each player-authored rule has one condition and one action.

The addon keeps the current draft in memory. The server owns the saved character variables and validates direct commands using the same repertoire and field checks as edits submitted through the UI.

For example, choose Party member, Has status effect, Poison, Status removal, and Poisona. Kupipi attempts Poisona when she finds a party member with Poison. A higher-priority emergency rule can check for a party member below 25% HP and cast the highest available Cure.

Spell choices and unlock levels come from Kupipi's assigned LSB spell list. The label on Cure IV shows level 41 on the stock server. Players can prepare a higher-level rule in advance. At execution the server checks the Trust and the spell. The catalog also shows LSB options specific to other Trusts, unavailable action types, and unimplemented choices with an explanation.

### Kupipi's rule command parameters

The editor fills in these numbers when you click **Save**. A macro or direct chat command takes the fields in this order.

```text
/say !trust book add <slot> <target> <condition> <value> <action> <delay>
```

For example, `/say !trust book add 1 1 1 60 2 0` means “At priority 1, if a party member has less than 60% HP, cast the highest available Cure.”

| Position | Field | Example | What to enter |
| --- | --- | --- | --- |
| 1 | Slot | `1` | A priority from 1 to 32. Lower numbers are checked first. **Add** requires an empty slot in **My rules**. |
| 2 | IF target | `1` | The target selector ID. Here it means **Party member**. Other common choices are `0` for Kupipi herself and `2` for the current enemy. |
| 3 | IF condition | `1` | The condition ID. Here it means **HP below percent**. At exactly 60% HP this condition is false. |
| 4 | Condition value | `60` | What the condition tests. Here it is a whole-number HP percentage (0–100). **Has status effect** takes the status ID here. **Always** takes `0`. |
| 5 | THEN action | `2` | The editor's action ID. Here it means **Highest available Cure**. Choose `1` for **Cure I** specifically. |
| 6 | Extra delay in seconds | `0` | How long this rule waits after its action executes before it can run again. Valid choices are `0`, `15`, `30`, `60`, `120`, and `300`. Zero adds no wait. The spell's own recast still applies. |

**Finding IDs.** Open `/smarttrusts`, select **Kupipi → Edit gambits**, and look for the number in square brackets beside a target, condition, status, or action. Each field has its own set of IDs. For direct-command lookup, `/say !trust book open 1 1` requests catalog page 1 for slot 1. A reply such as `KUPPAGE|2` points to the next page. Change the final number to `2` to read it.

**Typing the example by hand.** First select **My rules**, or send `/say !trust book mode 1 custom`. This switches Kupipi to your personal list. The `1` selects the slot shown in the reply. Send the example **add** command, then use `/say !trust book show 1` to read it back. The last field of the reply is your saved rule, `1,1,60,2,0` (target, condition, value, action, delay). To edit that rule later, `book set` takes the same six parameters as `book add`. Resummon Kupipi to apply the saved list.

## Choose a job ability for Valaineral

Select one of his job ability rules. The editor shows the existing condition and the actions his server script grants. The stock level requirements are Provoke at 5, Sentinel at 30, Chivalry and Defender at 50, Rampart at 62, Majesty at 70, and Fealty and Divine Emblem at 75.

Both the rule and the replacement ability must be unlocked. The server reads the summoned Trust's level, or the character's effective main level when planning without Valaineral summoned. For example, a level 30 Valaineral can use Sentinel in his Provoke row. If you subsequently summon him at level 20, that saved replacement stays in your profile and the row is skipped. Restore the stock choice to return the row to Provoke. Kupipi's script grants her no job abilities.

## In-game verification

On a test server, summon both Trusts and keep your weapon sheathed. Select a nearby unclaimed monster, pull with Valaineral, and confirm the opener, return, and re-engagement. Repeat with Kupipi's Slow. Try Stop during approach, casting, and return. Set one Trust to skip group attack, select a different monster, and verify only the participating Trust joins. Toggle a gambit, resummon, and compare profiles on two characters. Also check rejection of an enemy claimed by another party.
