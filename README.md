# Ration

An iPhone app that answers one question: **how much can I still eat today?**

It starts from your maintenance calories, then adjusts for your real steps, your workouts and your plans, so a dinner out doesn't turn into guesswork. It also tracks strength, weight and sleep over time.

![Today, trends, workout log and strength progress](docs/screens.png)

*Screens show made-up data, drawn from a Mac build of the app.*

## What it does

- **Calories left today**, from maintenance, steps, workouts and a goal, with the breakdown shown.
- **Rations for the meals still to come**, holding calories back for a meal out.
- **Morning check-in** from a daily notification: when you fell asleep and woke up, your weight, and today's plan.
- **Food logging** in plain English ("chipotle bowl, no rice"), by hand, or from your usual meals.
- **Workout logging** with sets, reps and weight, last time's numbers alongside, new bests, and a strength chart for each exercise.
- **Weight trend** with an importer for a handwritten log in almost any date format.
- **Sleep trend** with hours against a target and how steady your bedtime is.
- **Ask**, a chat that knows today's numbers.

## How the budget works

```
budget = maintenance + step adjustment + workouts + goal
```

- **Maintenance** already includes a normal day's steps (2,500 cal at 10,000 steps by default).
- **Steps** above or below that use the net cost of walking, about 0.5 kcal per kg per km.
- **Workouts** use Apple Health's active calories when it has them. Otherwise lifting is estimated at 3.5 METs and running at 1 kcal per kg per km, both net of resting.
- **Nothing counts twice.** Steps taken during a run are removed from the walking total, and a workout that is both logged here and in Apple Health counts once.
- **During the day** it projects where your steps will end up, and leans on your real count more as the day goes on.

These are estimates. If your weight trend drifts from your goal over a few weeks, adjust maintenance.

## Run it

1. Open `Ration.xcodeproj` in Xcode 26 and choose your team under Signing & Capabilities. A free Apple Account works.
2. Pick your iPhone and press Run.
3. With a free account the app stops opening after 7 days. Press Run again to renew it. Your data stays.

Food estimates, plan reading and Ask need a [Claude API key](https://platform.claude.com/), added in the app's Settings. Everything else works without one.

To try it with sample data, add `-demo` to the scheme's launch arguments.

## Tests

```bash
swift test
```

This covers the calorie maths, rationing, strength, weight and sleep trends, and the importer. No simulator needed.

## Privacy

- Your data is one JSON file on the phone. There is no account or server.
- Apple Health is read-only.
- The API key is kept in the iPhone's Keychain, never in the code, the data file or backups.
- The Claude features send what you type to Anthropic. Ask also sends that day's food, steps, workouts, weight trend and average sleep.

## Layout

| Path | What it is |
| --- | --- |
| `Ration/Core/` | The maths and data types, with no UI |
| `Ration/Services/` | Saving, Apple Health, notifications, Keychain, Claude |
| `Ration/Views/` | SwiftUI screens |
| `Tests/` | Unit tests for `Core` |
