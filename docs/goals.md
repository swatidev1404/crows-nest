# Goals and quick capture in Crew

Open **Goals** above the empty message box. Tap an example, change it in chat, then send. If an unrecognised message brings up choices, **Goals** keeps that text in a draft. **Idea** and **Note** save it to the local journal. **Log** asks when the activity happened. A regular log can still become a recurring reminder.

## Try it with a reading goal

1. Send “I want to read 24 books this year.” Crew uses **Read** as the goal name. Goal names are unique and ignore case.
2. Send `/log Read 1` when you finish a book. Open **Goals** to see what that one entry did across the day, week, month, quarter and year.
3. To track effort separately, send `/goal Study 100 hours yearly`, then `/link Study to Reading`. Start and finish a Reading timer. Only active time contributes to Study.
4. Send `/review last month` for a comparison or `/progress Read` for a full breakdown. A greeting after a period change can suggest a review.

## Choose what counts

| Goal | How to update it |
| --- | --- |
| `/goal Publish 48 videos yearly` | `/log Publish 1` adds a video. |
| `/goal Exercise 4 times a week` | `/link Exercise to routine Walk` counts future completions of a uniquely named scheduled Walk. |
| `/goal Study 100 hours yearly` | `/link Study to Reading` counts finished timer spans and activity logs with a duration. Instant logs contribute zero time. |
| `/goal Chess 1000 to 1500 yearly` | `/log Chess 1200` sets the latest value. That is 40% of the gap. |
| `/goal Average Sleep 7 hours weekly` | `/log Sleep 6.5` adds one sample. Crew averages the entries you supply. |
| `/goal Limit Shopping 2000 rupees monthly` | `/log Shopping 450` records spending and reports what remains. |
| `/goal Avoid Soda weekly` | `/log Soda clear` or `/log Soda missed` records today. The latest answer on each day wins. Unreported days stay unknown. |
| `/goal Project Launch quarterly` | `/step Launch 30 Design` sets a 30% milestone. `/log Launch \| Design` completes it. Step weights can total at most 100%. |

Use the unit your goal was created with for manual amounts. Select a day, week, month, quarter or year as the main period. Daily, weekly, monthly, quarterly and yearly are also recognised. A goal continues into new periods until you pause it. A measured value like a rating retains its last reading. `/undo Read` undoes the latest manual entry for Read. It leaves linked activity history intact.

## Planning, reviews and missed targets

| Command | Effect |
| --- | --- |
| `/goals` | Browse all goals. Pick a time period to compare them. |
| `/progress` | Post a summary in chat. Add a goal name for details. |
| `/breakdown Publish weekly 1` | Set a smaller target for this and the remaining weeks of the current main period. The main target stays fixed. |
| `/review quarter` | Compare this quarter so far with the full previous quarter. `/review last quarter` compares two completed quarters. |
| `/rebalance Publish` | Preview targets for the current and remaining months of a year or quarter, or days of a week or month. Send `/rebalance Publish apply` to accept the calculation. |
| `/carry Exercise on` | Include unfilled amounts from prior weeks since creation. Extra work clears existing debt but creates no future credit. `/carry Exercise off` restores independent periods. |
| `/pause Exercise` and `/resume Exercise` | Stop or resume counting for a goal. The calendar keeps moving. Use bare `/pause` or `/resume` to control a timer. |
| `/unlink Exercise` | Stop automatic credits. Previous entries remain. |

Time periods follow the phone's calendar. Monday starts the week and January starts the year. A week that crosses the boundary of its parent period is clipped to that period. Targets use whole calendar periods, including the first one. Smaller targets are guides and can be set independently. A short period with no meaningful whole-unit target shows actuals. Counts use the day the work finished. A duration is split at local midnight.

Pick one automatic source per goal. Activity names match exactly ignoring case and surrounding spaces. Routine links follow the saved series ID. Linking starts with future completions and does not replay old logs. Manual entries add to automatic progress, so enter each achievement once. An alarm firing, a skipped routine or a paused timer gives no credit.

## Ideas, notes and logs

- `/idea Film a chess explainer` or `Idea: Film a chess explainer` saves an idea.
- `/note Bring the tripod` saves a note. Times and mentions stay in the text.
- `/ideas chess` and `/notes` return up to 20 newest matches. Add a search word to either command.
- `/log Walk` records an activity. `/log Read 1` records an amount for an existing goal.
- `/today` shows recorded activities alongside scheduled routines.

## Architecture and backups

The local goal model owns date boundaries and scoring. The goal language parser and command dispatcher are separate from the scheduling parser. Chat and the goals sheet read the same SQLite records. Each activity or routine credit is written in the transaction that finishes the work. A unique source key guards against duplicate credits. Completing a timer never marks a calendar entry done. The Android alarm planner stays independent.

The database upgrades from schema 8 to 9 with two added tables. A goal stores its measurement and period. Its events record manual or linked updates, milestones, source links and period plans. Journal entries use the existing journal table. Backup format 5 includes both tables and accepts previous full backups in formats 3 and 4. Use **Save backup to phone** in the earlier app and **Restore from file** in this separate installation before entering new data. Restoring replaces the destination's local records. Optional Gemma model files must be imported separately.
