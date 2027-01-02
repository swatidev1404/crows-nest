# Crew chat commands

Tap the slash button in an empty chat field or type `/`. Filter the list by typing a name or keyword such as `/timer`. Tap a command to insert it, then add any details and press Send. For commands with arguments, tapping the suggested example fills in an editable example. The calendar and settings shortcuts open directly. Use the close button to clear a command.

| Command | What happens |
| --- | --- |
| `/schedule Walk tomorrow at 7 am` | Preview a reminder. Confirm to save it and refresh Android alarms. |
| `/repeat Read weekdays at 8 pm for 20 min` | Preview a repeating routine. Include a repeat pattern, such as daily, weekdays or every Friday. |
| `/start Reading` | Choose when you started a timer. |
| `/pause` or `/resume` | Pause or resume the current timer. |
| `/status` | Show elapsed time. |
| `/done` | Finish the current timer, or list tasks that have started today. |
| `/done Walk` | Finish the matching timer or complete the matching due routine. If multiple tasks match, choose one in My Day. |
| `/log Drink water` | Record a separate activity and choose when it happened. |
| `/today`, `/tomorrow` or `/yesterday` | Show the day's routines and recorded activities. |
| `/calendar` | Open My Day for date navigation and editing. |
| `/context Work: WFH weekdays` | Set a recurring day label. |
| `/voice` | Manage chat replies and spoken reminders separately. |
| `/gemma` | Open local model setup and testing on Android. |
| `/name Sam` | Save or change the name Redscarf uses. You can also say “Call me Sam”. |
| `/greetings off` or `/greetings on` | Pause or resume the daily hello. |
| `/help` | Open the command list. |

Slash commands run locally. An invalid command stays editable. Plain-language messages keep the regular parser and optional Gemma fallback. Opening `/gemma` only checks model status. The Test Gemma button runs the model on a sample.

## Daily greetings

Tell Redscarf your name once to get a greeting right away. After that, Redscarf says hello the first time you open chat each day, using the phone’s local date and time. On January 1, a New Year wish takes the place of the normal hello. Returning from another screen or resuming the app counts as opening chat. There is no background alarm for this.

The greeting appears in chat history and follows the “Read chat replies aloud” switch in `/voice`. Your name, the greeting preference and chat history are stored locally and included in exported backups. Changing your name or turning greetings off keeps previous messages in history.

## Adding a local command

Register a `SlashCommand` with `SlashRegistry.shared.register` at app startup. Supply a lowercase name, a description and an async handler. Use `Argument.required` and an example when input is needed. The same entry supplies menu search, argument validation and dispatch. A handler receives its arguments and the local time and returns a reply for chat history. Duplicate names are rejected. Only register trusted code compiled into the app.

See [Goals and quick capture](goals.md) for goal tracking, ideas, notes, review periods and the extended log command.
