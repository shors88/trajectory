# Trajectory

An iPhone app for getting a little better every day: eating, lifting, weight and sleep in one place.

Each day it answers **how much can I still eat?** from your maintenance calories, real steps, workouts and plans, so a dinner out doesn't turn into guesswork. Over time it shows where your strength, weight and sleep are heading.

The icon is the "1% better" graph: 1.01^365 is about 37.8, and 0.99^365 is about 0.03.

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
- **Workout templates**, plan notes tidied into bullets by Claude, **photo food logging**, a **lift coach** that suggests the next set, a daily **1% score**, and a **home screen widget** with calories left and steps to go.

## How the budget works

```
budget = maintenance + step adjustment + workouts + goal
```

- **Maintenance** already includes a normal day's steps (2,500 cal at 10,000 steps by default).
- **Steps** above or below that use the net cost of walking, about 0.5 kcal per kg per km.
- **Workouts** use Apple Health's active calories when it has them. Otherwise lifting is estimated at 3.5 METs and running at 1 kcal per kg per km, both net of resting.
- **Nothing counts twice.** Steps taken during a run are removed from the walking total, and a workout that is both logged here and in Apple Health counts once.
- **During the day** the headline number counts only the steps you have taken, so it rises as you walk. Underneath it shows what is left if you finish your planned steps, and the meal split uses that.

These are estimates. If your weight trend drifts from your goal over a few weeks, adjust maintenance.

## Run it

1. Create `Config/Signing.xcconfig` containing `DEVELOPMENT_TEAM = YOURTEAMID` (find it in Xcode under Signing & Capabilities; a free Apple Account works). It is git-ignored. Also change the bundle identifiers (`com.shors88.Trajectory` and `.Widget`) and the app group in `Shared/DaySnapshot.swift` and the two entitlements files to your own.
2. Open `Trajectory.xcodeproj` in Xcode 26.
3. Pick your iPhone and press Run.
4. With a free account the app stops opening after 7 days. Press Run again to renew it. Your data stays.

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
| `Trajectory/Core/` | The maths and data types, with no UI |
| `Trajectory/Services/` | Saving, Apple Health, notifications, Keychain, Claude |
| `Trajectory/Views/` | SwiftUI screens |
| `Tests/` | Unit tests for `Core` |
