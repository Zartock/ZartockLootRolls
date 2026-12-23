# Zartock Loot Rolls

One window for Need, Greed and Pass that also shows what everyone else picked.

I made this because the default roll frames only tell you what you picked
yourself. To find out whether the priest also needed those gloves, you had
to scroll through loot chat. With this addon, every item up for a roll gets
its own card in one window. Each card has the item, with a border in its
rarity colour, a timer and buttons for Need, Greed and Pass. Under the
buttons there's a row for each person in the group with what they picked,
so you'd see Barkskin and Holypriest on Need and Tankard still waiting.

The roll numbers show up at the end of each row as soon as they're rolled.
When someone wins, their row moves to the top with a check mark and the
card says "Won by Barkskin". A finished card stays for 5 seconds so you can
see who got it, or you can close it with the X.

Hover over the icon to see the item's tooltip, and shift-click it to link
the item in chat.

## Commands

| Command         | What it does                                                         |
| --------------- | -------------------------------------------------------------------- |
| `/zlr test`     | Shows two sample rolls so you can drag the window into place. Type it again to remove them. |
| `/zlr reset`    | Puts the window back in its default position.                        |
| `/zlr blizzard` | Turns the default roll frames back on (or off again), if you want both. |

## Good to know

The addon learns what other people picked from the loot messages in chat,
the same lines you'd otherwise read yourself. If two copies of the same item
drop at once, chat doesn't say which copy someone rolled on, so the addon
fills in the first copy before the second.

If you /reload during a roll, the items you haven't rolled on yet come back
with the time they have left. What other people picked before the reload is
gone though, so they show as "Unknown" until chat says something new about
them.

## Feedback

Found a bug or have a suggestion? Please open an issue on the project's
GitHub page.
