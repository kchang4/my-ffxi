# Smart Trusts

Smart Trusts gives each character a saved profile for Valaineral and Kupipi. Their initial combat rules come from the server's existing Trust scripts. The server runs every action.

## Install

1. Build and deploy the map server and scripts from the `smart-trusts` branch. In the server's active `settings/main.lua`, set `ENABLE_SMART_TRUSTS = 1` in the main settings table and restart the map server. Profiles use existing character variables.
2. Copy this `smarttrusts` directory to the Ashita v4 `addons` directory.
3. Enter `/addon load smarttrusts`, then `/smarttrusts` to open the editor. Use the same command to reopen it.

## Issue an order

Use `/say !trust list` to look up Trust indexes. The server replies `TRUSTLIST|Valaineral,Kupipi`, so **1 is Valaineral** and **2 is Kupipi**. The addon reads the list when you open it and displays the index beside each name. Indexes start at 1 and new Trusts are appended. Update older macros to put this index immediately after `!trust`. Saved character profiles carry over.

Select an enemy before using Attack or Pull. These examples can go in the in-game macro palette.

| Macro line | Result |
| --- | --- |
| `/say !trust attack <t>` | Send your supported Trusts that participate in group attack. You can keep your weapon sheathed, change your cursor, and cast on another target. |
| `/say !trust stop` | Interrupt the supported Trusts' current orders and call them back to follow you. |
| `/say !trust 1 pull <t>` | Send Valaineral alone. He uses his saved opener, returns toward you after gaining enmity, and resumes combat against the pulled enemy. |
| `/say !trust 2 pull <t>` | Send Kupipi alone with her saved opener. |

A pull can start an encounter with an eligible unclaimed enemy. Enemy selection, ownership, claim, distance and line of sight are checked on the server. Stand where you want your puller to return. The monster moves according to its own AI. Stop cancels your Trusts' orders at any point, including the return trip. A fresh attack or pull can start combat again. The normal engagement setting also resumes on your next engagement cycle.

## Configure a Trust

Select a Trust in the editor to read that character's saved values. **Group attack** controls participation in the attack command. **Pull opener** offers melee for either Trust, Provoke for Valaineral (level 5), and Slow for Kupipi (level 13). Job openers require the action to be available. Click **Save profile** to apply participation and opener choices to the next order.

Resummon to apply **Party cures** and **Combat positioning**. Valaineral's routine party cure triggers below 50% HP by default, 70% for Earlier, or 25% for Later. Kupipi's corresponding thresholds are 75%, 90%, and 50%. Her separate emergency cure rule triggers below 25%. Ranged spacing uses the server's existing six-yalm positioning behavior.

Choose **Edit gambits** for either Trust. Select a **Priority slot**, read or edit its **IF** condition, choose its **THEN** action, and click **Save**. **Load stock row** copies the default into the draft for that priority. Click **Save** to apply it. Switching Trusts in the main window switches the open editor and discards unsaved edits. **Enable or disable stock rules** opens the original rule toggles.

In the **IF** section, use **Add condition** for a flat rule. Choose **Match** to require **All conditions** or **Any condition**. For mixed logic, choose **Required groups**. Every group must pass for the same candidate target. **Add alternative** adds an OR check within a group. **Add required group** starts another group joined with AND. The preview shows parentheses around alternatives. A player rule can contain up to eight conditions in total.

For example, Valaineral can consider Chivalry when **HP is at least 50% AND (MP is below 50% OR TP is at least 1,000)**. Open priority 04, select **Required groups**, and make the first group the HP check. Put the MP and TP checks together in the second group. The direct command is `/say !trust 1 ability 4 0 1+2 2 50 3 50 6 1000`. The token `1+2` gives the size of each group in order. Use `2+2` when either check in the first pair and either check in the second pair must pass.

Kupipi's personal spell rules and Valaineral's ten job ability priorities support these controls. Valaineral keeps the target and timing assigned to each priority. Save and resummon the Trust to use the edited rule.

## Combat positioning

Open **Combat positioning** for the selected Trust. Choose a preset to apply its defaults, or edit individual fields and click **Save positioning**. The panel lists your overrides and offers a reset for each one. **Build from blank fields** lets you enter a complete profile. **Export saved positioning** prints two executable chat commands. The first selects the base for future resets. The second specifies every field, so it can reproduce the movement even from a different starting profile.

| Command inside `/say` | Result |
| --- | --- |
| `!trust 2 position flank` | Give Kupipi the flank-healer preset. |
| `!trust 2 position set side left buffer 3` | Prefer the enemy's left side and aim to keep allies within 12 yalms. |
| `!trust 2 position reset side` | Restore the preset's side preference and keep the other edits. |
| `!trust 2 position show` | Read the selected preset, changed-field mask and all eight effective values. |
| `!trust 2 position export` | Print the saved preset and a complete, editable `set` command. Prefix each line with `/say` in an FFXI macro. |
| `!trust 2 position stock` | Restore only Kupipi's original combat positioning. |
| `!trust 1 position ranged` | Set Valaineral to fight on the native six-yalm ring. |

For example, these are the fields for Kupipi's original positioning:

```text
!trust 2 position set trigger leash leash 15 place ring side auto range 9 buffer 2 spread urgent blocked hold
```

Here `trigger leash leash 15` means check both the summoner and enemy against a 15-yalm leash. At exactly 15 yalms the Trust stays under the leash. If either distance exceeds it, seek a point on the nine-yalm ring using native movement. Valaineral's stock fields instead use `trigger engaged place melee`. A ring uses a numeric enemy distance.

| Field | Allowed values | Meaning |
| --- | --- | --- |
| `trigger` | `engaged`, `leash` | Reposition in combat or only when the leash is exceeded. |
| `leash` | `9`, `12`, `15`, `18` | Distance to the summoner or enemy in yalms when using the leash. |
| `place` | `melee`, `ring`, `flank` | Native melee, a ring around the enemy, or Kupipi's healing flank. |
| `side` | `auto`, `left`, `right` | Preferred flank relative to the enemy's facing. Either flank can be used to maintain healing coverage. |
| `range` | `far`, `6`, `9`, `12`, `15`, `18` | Preferred enemy distance for ring or flank. Flank with `far` seeks the farthest candidate that preserves healing coverage. |
| `buffer` | `1`, `2`, `3` | Margin inside the 15-yalm party gambit range. A two-yalm margin targets 13 yalms from allies. |
| `spread` | `urgent`, `tank`, `most` | Prioritize allies below 25% HP, the enemy's current tank, or the greatest number of allies. |
| `blocked` | `hold`, `cover` | If neither flank is accessible, hold a usable healing spot or seek better coverage. |

Side, buffer, spread and blocked apply to flank movement. Left and right are from the enemy's perspective. With `far`, Kupipi compares reachable points on both sides up to 22 yalms from the enemy. If she already has a good spot, she holds through small movements and brief turns. If the enemy turns to attack her, she holds a spot where she can still reach allies. A party spread across the battlefield can exceed her healing reach from any one spot.

The server chooses paths, checks destinations and leaves active casts and pull orders in control. Stock, melee and ranged presets work on both Trusts. Flank healing is available on Kupipi. Resummon after saving. With full server stock behavior active, positioning is read-only and export describes the effective native profile. Switch back to saved behavior to resume personal edits.

Existing characters keep their previous Fight distance until they save a new positioning profile. The three-field `config <join> <pull> <cure>` command preserves positioning. Supplying the optional legacy fourth distance explicitly selects that legacy movement.

## Recreate the server defaults

| Player command | What happens |
| --- | --- |
| `!trust 1 stock` | Use all of Valaineral's native priorities, level gates, party cure threshold and spacing. |
| `!trust 2 stock` | Use all 18 of Kupipi's native priorities, with her original cure thresholds, debuff delays and positioning. |
| `!trust 2 custom` | Resume Kupipi's previously saved profile, including her choice of stock or personal rule list. |
| `!trust 1 rules` | List Valaineral's 19 stock priority numbers, names and saved enabled flags. |
| `!trust 1 template 4` | Read the original Chivalry rule. From level 50, if Valaineral has less than 50% MP **and** at least 1,000 TP, he can use Chivalry. |
| `!trust 1 restore 4` | Re-enable priority 4 and restore Chivalry as its action in the saved profile. |
| `!trust 2 restore 16` | Restore Kupipi's Paralyze rule at priority 16. In My rules this replaces the contents of that slot, including its retry delay. |

The editor offers **Use full server stock behavior**, **Use saved behavior**, and **Restore** next to each stock priority. Whole-profile stock mode preserves your edits. Resummon for combat rules and spacing to take effect. When editing a saved profile, the party-cure preset still applies to its built-in list. Restoring a row in Kupipi's personal list copies its original values.

For addon authors, `!trust <index> template <priority>` returns one record in this order:

```text
TRUSTTPL|trustIndex|priority|minRegistrationLevel|target|conditionExpression|reaction,selector,action|extraDelaySeconds
```

In template replies, `&` separates required groups and `+` separates alternatives inside a group. All groups are checked for the same candidate target. The reaction and selector identify how to interpret the action, for example a specific job ability, a mob skill, a specific spell or the highest available spell in a family. The minimum level controls when the rule is registered. The server still checks spell availability, recasts and legal targets when acting. Templates are read-only. Use the short `restore` command to replay one at its original priority. Kupipi's `add` and `set` commands use the spell editor's action index, documented below.

Valaineral's Uriel Blade eligibility and weaponskill listener, TP strategy, and shield modifiers run in the Trust script. Kupipi's summon messages and default positioning also remain in her script. Both profiles inherit these behaviors. The editor can therefore recreate stock without asking players to encode script callbacks or stat changes.

## Build Kupipi's rules

**Server stock rules** shows the 18 rules the server uses by default, including this profile's routine cure threshold. **My rules** selects the character's personal list of up to 32 rules. Switching back to stock preserves that list.

1. Choose **My rules**. Start empty, or choose **Copy stock rules** to populate an empty list with enabled, available defaults. Click **Add rule** to open a fresh draft. Saving it uses the next priority after the last rule, or the first vacancy if the last priority is occupied.
2. Choose **IF target** and **condition**. For a status condition, choose a named effect. For a percentage, enter a whole number from 0 to 100.
3. Choose an action section and **THEN action**. Healing and waking includes Cure I through VI and highest available Cure. Protection includes Protectra and Shellra. Status removal includes spells such as Poisona and Erase. Enemy debuffs includes Paralyze, Slow and Flash.
4. Choose the extra retry delay (0, 15, 30, 60, 120 or 300 seconds), save the slot, and resummon Kupipi. A zero delay uses the normal combat and spell recast checks.
5. Select a saved rule and click **Move up** or **Move down** to swap it with the nearest saved rule. Save any edits before moving. The server evaluates priorities in ascending order and skips empty positions. Action categories filter the spell picker. Moving a rule moves all of its conditions together.

The addon keeps the current draft in memory. The server owns the saved character variables and validates direct commands using the same repertoire and field checks as edits submitted through the UI.

For example, choose Party member, Has status effect, Poison, Status removal, and Poisona. Kupipi attempts Poisona when she finds a party member with Poison. A higher-priority emergency rule can check for a party member below 25% HP and cast the highest available Cure.

Spell choices and unlock levels come from Kupipi's assigned LSB spell list. The label on Cure IV shows level 41 on the stock server. Players can prepare a higher-level rule in advance. At execution the server checks the Trust and the spell. The catalog also shows LSB options specific to other Trusts, unavailable action types, and unimplemented choices with an explanation.

### Kupipi's rule command parameters

In `!trust 2 add`, **2** identifies Kupipi as the Trust that runs the rule. The **target** field inside the rule tells her whom to check. A typed command uses the supplied Trust index regardless of the editor's current selection.

The editor fills in these numbers when you click **Save**. A macro or direct chat command takes the fields in this order.

```text
/say !trust 2 add <slot> <target> <condition> <value> <action> <delay> [<match> <condition> <value> ...]
```

For example, `/say !trust 2 add 1 1 1 60 2 0` means “At priority 1, if a party member has less than 60% HP, cast the highest available Cure.”

| Position | Field | Example | What to enter |
| --- | --- | --- | --- |
| 1 | Slot | `1` | A priority from 1 to 32. Lower numbers are checked first. **Add** requires an empty slot in **My rules**. |
| 2 | IF target | `1` | The target selector ID. Here it means **Party member**. Other common choices are `0` for Kupipi herself and `2` for the current enemy. |
| 3 | IF condition | `1` | The condition ID. Here it means **HP below percent**. At exactly 60% HP this condition is false. |
| 4 | Condition value | `60` | What the condition tests. Here it is a whole-number HP percentage (0–100). **Has status effect** takes the status ID here. **Always** takes `0`. |
| 5 | THEN action | `2` | The editor's action ID. Here it means **Highest available Cure**. Choose `1` for **Cure I** specifically. |
| 6 | Extra delay in seconds | `0` | How long this rule waits after its action executes before it can run again. Valid choices are `0`, `15`, `30`, `60`, `120`, and `300`. Zero adds no wait. The spell's own recast still applies. |

To require both HP below 60% and at least 500 missing HP on one party member before casting Cure, use `/say !trust 2 add 1 1 1 60 2 0 all 28 500`. The first condition is part of the original command. Each extra pair follows `all`, `any`, or a group-size token such as `1+2`. The sizes count every condition, including the first one in the base command. A `set` replaces the whole rule, so leave off the suffix to save a single condition.

**Finding IDs.** Open `/smarttrusts`, select **Kupipi → Edit gambits**, and look for the number in square brackets beside a target, condition, status, or action. Each field has its own set of IDs. For direct-command lookup, `/say !trust 2 open 1 1` requests catalog page 1 for slot 1. A reply such as `KUPPAGE|2` points to the next page. Change the final number to `2` to read it.

**Typing the example by hand.** With **Use saved behavior** active, select **My rules**, or send `/say !trust 2 mode 1 custom`. This switches Kupipi to your personal list. The `1` selects the slot shown in the reply. Send the example **add** command, then use `/say !trust 2 row 1` to read it back. The reply includes your saved rule, `1,1,60,2,0` (target, condition, value, action, delay). To edit that rule later, `!trust 2 set` takes the same six parameters as `!trust 2 add`. Resummon Kupipi to apply the saved list.

## Choose a job ability for Valaineral

Use index 1 for Valaineral. For example, `/say !trust 1 abilities 2` lists his options for priority 2. Select one of his job ability rules. The editor shows the conditions available for that priority and the abilities his server script grants. Numeric checks accept a value in the displayed range. Stock checks such as **Lacks Sentinel** include their named effect. The stock level requirements are Provoke at 5, Sentinel at 30, Chivalry and Defender at 50, Rampart at 62, Majesty at 70, and Fealty and Divine Emblem at 75.

For Chivalry, select priority **04**, change **Match** from **All conditions** to **Any condition**, and click **Save**. The command equivalent is `/say !trust 1 ability 4 0 any 3 50 6 1000`. Here `4` selects the priority, `0` keeps its stock ability, `3 50` means MP below 50%, and `6 1000` means TP at least 1,000. Changing **Match** changes when Valaineral considers Chivalry. Its own requirements and recast still apply. **Load stock row** followed by **Save** restores the original **All** group. An ability-only command such as `!trust 1 ability 4 0` changes only the action.

Both the rule and the replacement ability must be unlocked. The server reads the summoned Trust's level, or the character's effective main level when planning without Valaineral summoned. For example, a level 30 Valaineral can use Sentinel in his Provoke row. If you subsequently summon him at level 20, that saved replacement stays in your profile and the row is skipped. Restore the stock choice to return the row to Provoke. Kupipi's script grants her no job abilities.

## In-game verification

On a test server, summon both Trusts and keep your weapon sheathed. Select a nearby unclaimed monster, pull with Valaineral, and confirm the opener, return, and re-engagement. Repeat with Kupipi's Slow. Try Stop during approach, casting, and return. Set one Trust to skip group attack, select a different monster, and verify only the participating Trust joins. Toggle a gambit, resummon, and compare profiles on two characters. Also check rejection of an enemy claimed by another party.
