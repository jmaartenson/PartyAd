# PartyAd

Click the [icon](https://maartenson.net/partyad-0.3.0-horn.png) to open PartyAd. Drag the icon or the compact window to move it. Right-click either to lock or unlock it. If you've hidden the icon, type `/partyad`.

## Find a group

1. Open [Find a group](https://maartenson.net/partyad-0.3.0-finder.png). Check the roles you can play, preferred role first.
2. Check one or more activities. For example, choose **Healer**, **Beastlord** and **Gunbad** to offer healing for either run.
3. Click **Find Group**. Your listing stays active for the time you choose in **Settings** (**60 minutes by default**), even after you close the window. Joining a party ends your listing for every activity.

You can browse without listing. [All players](https://maartenson.net/partyad-0.3.0-players.png) shows everyone looking in Finder, even with no activities checked. Hover a player for their career, roles and runs. **Whisper** opens a draft.

### Start this group

While you're listed, click an activity's **name** to see a [suggested lineup](https://maartenson.net/partyad-0.3.0-lineup.png). Only its checkbox changes your selection.

If a group already needs your role, Finder points you to **Groups** first. Otherwise, when you and five others fill the roles, click **Start this group**. Review your role, then click [Confirm and lead](https://maartenson.net/partyad-0.3.0-confirm.png).

This replaces your solo listing with a group listing for that run. You start at [1/6](https://maartenson.net/partyad-0.3.0-lead.png). Send the invites yourself from **Discovered**. A seat fills when the player joins.

## Recruit players

Choose a purpose for the group. PartyAd remembers your last choice. Use **Custom...** to write your own, such as *Chapter 22 after the keep*.

Set targets including yourself. For example, a [Gunbad party](https://maartenson.net/partyad-0.3.0-recruit.png) with one tank, one healer and two DPS needs one healer and one DPS to reach 1/2/3. To enter only the vacancies, open **Settings** and turn off **Detect roles**.

| Action | Who sees it |
|---|---|
| **Update** | Players reading your open party note. You must lead the party. |
| **Post once to LFG** | Everyone in your LFG channel. Each click sends one ad. |
| **List in Finder** | Other Finder users. Available for dungeons and Beastlord. |

**Discovered** shows matching Finder players and optional LFG chat leads. Click **Invite** or right-click it to whisper first. Chat leads get **Whisper**. Use **Show chat** to read their messages. Your confirmed solo listing appears first here and in **All players**, marked **You**.

Full parties stay dimmed below recruiting groups. If someone leaves, Finder reopens the missing role. **Delist group** ends recruiting without leaving the party.

## What stays active?

The [icon and Compact view](https://maartenson.net/partyad-0.3.0-mini.png) show the time left. The icon shows **LFG** when looking, **LFM** when recruiting or **Full** while watching for a vacancy. Hover for details.

Click **Compact view** or type `/partyad compact` to show the timer in a smaller window. Use **+5m** to extend your listing, **X** to hide the window or **Stop** to withdraw. Going AFK or reloading the UI ends your listing.

- Open [Settings](https://maartenson.net/partyad-0.3.0-settings.png) in **Find a group** to set availability from 5 minutes to 4 hours. Check **Also reset the current timer** to apply a new duration immediately. Private reminders default to every 15 minutes.
- **Recruit players** must stay open for **Scan LFG chat**, **Auto-invite** and **Auto-update note**. Auto-update defaults on and respects an existing off setting. Click **Update** once to create your `[PA]` note. PartyAd updates it when players join or leave.

## How Finder uses chat

PartyAd automatically joins `PartyAdFinder`, a custom channel for your side. Order and Destruction have separate channels. PartyAd exchanges listings there and hides those messages from your chat tabs. Other channel members can see your name. Only listing yourself advertises your availability.

Finder uses one chat slot. If all slots are taken, it waits for space. Check `/channellist` to see which channels you're in. Channel numbers can differ between players. See the [RoR chat channel guide](https://wiki.returnofreckoning.com/Chat_Channels).

If the server refuses the connection, check `/partyad status` and try `/partyad finder retry`.

To turn Finder off, open **Find a group → Settings**, uncheck **Enable Finder** and click **Save settings**. Switching tabs without saving leaves your listing active. Recruit settings take effect immediately. You can still use the icon, party notes, chat leads and public LFG ads with Finder off.
