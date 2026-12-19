# Changelog
All notable changes to this project are documented in this file.

## About PartyAd
PartyAd helps Return of Reckoning players find or recruit for a single party.

## [0.3.0] - 2026-12-19

- Click the movable icon to open PartyAd. If the icon is hidden, type `/partyad`.
- **Find a group** lets you list your roles for several dungeons or Beastlord. Browse groups or **All players** without listing.
- Click an activity name to see a suggested lineup. When six players fit, choose **Start this group** and **Confirm and lead** to replace your solo listing with a group at 1/6. Send the invites yourself from **Discovered**.
- **Recruit players** combines Finder matches and LFG chat leads in **Discovered**. You can still use a custom purpose, update your party note and post once to LFG.
- **Show chat** and hover history label each message with `LFG:` or `General:`.
- Finder automatically joins `PartyAdFinder`, a [custom chat channel](https://wiki.returnofreckoning.com/Chat_Channels) for your side. It waits if no slot is free. To turn it off, uncheck **Enable Finder** in **Find a group → Settings** and click **Save settings**. Finder keeps the final withdrawal message hidden while leaving its channel.
- Listings last 60 minutes by default. Change the duration up to four hours and set private reminders, initially every 15 minutes. The movable icon and Compact view show the time left. **X** hides the compact window. **Stop** ends the listing.
- Joining a party ends your solo listing. Full groups stay visible and reopen vacancies until the leader delists or time runs out.
- **Auto-update note** now defaults on for new settings. Existing choices stay unchanged. Note updates, chat scanning and Auto Inviter pause when you leave **Recruit players**.

## [0.2.6] - 2026-12-19

- **Auto-update note** is off by default. Turn it on while leading an open party to refresh your existing `[PA]` note right away and whenever players join or leave. Closing PartyAd pauses updates.
- A six-player party now shows `Full!` in the note even if the roles differ from your targets.
- PartyAd now picks up party changes when the game restores its window after a UI reload.
- The purpose menu now lists general activities first, then follows gear progression. Beastlord comes right before Gunbad, and Hunter's Vale comes before Bastion Stair.
- Works with the relaunched chat channels: channel numbers now differ per player, so PartyAd finds the LFG and General channels by name instead of assuming `/5` and `/3`.
- Advertise sends to your own LFG channel number. Without the LFG channel the Advertise button is greyed out and its tooltip says to type `/channeljoin LFG`; `/partyad advertise` replies with the same reason.
- Scan LFG chat is greyed out when you are in neither LFG nor General, and its tooltip says which channel is missing. PartyAd does not listen to chat while there is nothing to scan.
- The candidate scan reads LFG and General wherever they are, and line prefixes show your own channel numbers.
- Labels now say "LFG" instead of "/5": Scan LFG chat, Advertise LFG, LFG Advertise Preview and LFG Candidates.

## [0.2.5] - 2026-10-05

- Add optional Auto Inviter controls and whisper keys in advertisements. Temporary invite settings apply only while PartyAd is open; controls are disabled when Auto Inviter is unavailable.

## [0.2.4] - 2026-09-19

### Added
- Added Silver Falls Pass (Order) and Blood River Canyon (Destruction) to purpose presets and LFG matching, including SFP/BRC abbreviations.

## [0.2.3] - 2026-05-17

### Changed
- Tightened LFG scan matching against a larger recruiter/candidate chat corpus.
- Tightened LFG scan filtering for open counted-role bucket recruiter and warband ads.
- Shows up to five recent LFG lines per candidate in row tooltips, newest first.

## [0.2.2] - 2026-05-16

### Added
- Added a small `clear` button to `/5 Candidates` that shows only when there are rows to clear.

### Changed
- Improved LFG scan false-positive filtering.

## [0.2.1] - 2026-05-15

### Changed
- Aligned LFG scan include/exclude phrases to keep more solo-candidate posts while filtering recruiter and abbreviation-chatter lines.
- Added inline icons to purpose presets so `/partynote` and `/5` previews/ads show the selected activity more clearly.

## [0.2.0] - 2026-05-04

### Added
- Added the optional `Scan /5 (/lfg)` UI toggle and attached `/5 Candidates` side window.
- Shows likely solo LFG players from `/5` and clear LFG messages from `/3`, including recent chat when the window opens.
- Shows matched chat lines and discovered players in separate sections, with clickable player names, row tooltips, and muted rows for players already in your party.
- Recognizes common role, career, dungeon, and abbreviation phrasing while filtering out group or warband recruiting messages.
- Can show extra character details when available, including killboard links.
- Shows an estimated role and `CR??` for discovered players when no character details are available.

### Changed
- When switching from detected-role mode to `Needed roles` mode with 6 configured targets, deduct the addon user's own role once so direct needed-role counters total at most 5.
- Main window title now includes the addon version.

## [0.1.1] - 2026-05-02

### Changed
- Added filled/wanted progress after role needs in `/5` ads when detected-role steering is enabled.
- Added the same progress marker to `/partynote` only when it fits within the 69-character cap.
- Changed the role target UI header to `Needed roles` when detected-role steering is disabled.
- Omitted filled/wanted progress in target-only `Needed roles` mode.

## [0.1.0] - 2026-02-13
Initial documented release baseline.

### Added
- Core party-target logic for `Tank/Healer/DPS` with normalization to a 6-player party cap.
- Purpose system with preset support, realm-aware dungeon preset filtering, and `Custom...` text mode.
- `/partynote` text builder with `[PA]` prefix and a 69-character cap.
- `/5` advertise text builder including purpose, missing roles, and clickable leader mention formatting.
- Slash command surface:
  - `/partyad`
  - `/partyad update note`
  - `/partyad clear note`
  - `/partyad advertise`
  - `/partyad targets <t> <h> <d>`
  - `/partyad purpose <text>`
  - `/partyad purposepreset <name|custom>`
  - `/partyad altspec <on|off|toggle>`
  - `/partyad detectedroles <on|off|toggle>`
  - `/partyad yourrole <auto|tank|healer|dps>`
  - `/partyad status`
- PartyAd window UI for targets, purpose selection, detection options, self-role override, previews, and action buttons.
- Alt-spec role steering via `RoRGroupScoreboard.playersDataRaw` (healer careers in DPS spec count as DPS).
- Toggle to compute missing-role needs from detected current roles or from configured targets only.
- Self-role override for local player (`auto|tank|healer|dps`).
