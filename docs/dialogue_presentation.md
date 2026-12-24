# Dialogue presentations

`BaseStyle` is the default bottom textbox for conversations. `Tutorial` is a
Dialogic style variation that stacks the speaker portrait, text, and Continue
button in a right-hand panel. The `system` character (displayed as **Tutorial**)
uses the question-mark portrait at [`Assets/Icons/question.png`](../Assets/Icons/question.png).
The layout does not change which portrait a character uses.

Use Dialogic's built-in timeline events to select the presentation:

```text
[style name="Tutorial"]
system: Tutorial instructions here.
[style name="BaseStyle"]
Survivor1: Conversation here.
```

Keep the character's **Style** field unset when the timeline should choose the
presentation. A character style overrides the timeline's selection on every line.
The inherited style includes the base style's layer IDs because the bundled
Dialogic style-switching code uses that list to apply overrides to existing nodes.

Car Defense switches to the side panel for the tutorial prompt and, if accepted,
returns to the bottom textbox before the closing encouragement. Wait events
hide the textbox until the required gameplay milestone or Scrap balance is reached.
Wave 2 starts after a timed breather, whether or not the player researches the
Scrap Shooter. When the Wave 3 Zombie enters view, the Survivor speaks once
without pausing the encounter, even if the tutorial was declined or disabled.
Tutorial text and Continue accept mouse input; clicks outside the panel do not
advance it.
Enter, Space and A / Cross advance dialogue. Use the D-pad to highlight a response
and A / Cross to select it. Menu and Tech Tree pauses block dialogue input.

## Campfire Survivors

With **Enable Tutorial** on, the opening tip appears during the preparation
time before Wave 1. Each section of `campfire.dtl` plays at most once per
attempt. Continue dismisses a tip, and all lines advance automatically while
gameplay continues.

The first live Sprinter and Tank (Logger) in the camera view prompt a
Survivor reaction followed by a tip. If the usual speaker is gone, the other
Survivor speaks. With no speaker, only the tip appears. The Minimap and Enemy
Indicator reminder belongs to `Wave4` and the interruption reminder to
`BossWave`. The extra `Wave3_5` makes these Waves 5 and 6 on the Wave Indicator.

## Survivor voices

Set `dialogue_character` on a Survivor instance to its Dialogic identifier
(e.g. `Survivor1` in Car Defense). Mumblish performs the displayed plain text
using the same voice as that Survivor's spatial panic, damage and death
reactions. Dialogue plays on **Sound Effects** while the tutorial pauses
gameplay. The `system` character has no voice.

Open `Assets/Audio/Voices/recipe.tres` in the Mumblish editor to audition or
edit the cast. Bake to `Assets/Audio/Voices/survivors.tres`, save the recipe,
and keep `survivors-samples/` and its `.import` files together with the bank.
Existing Survivor profiles remember a slot ID and delivery. Rerolling a slot
changes how those Survivors sound.

Initialize Mumblish with `git submodule update --init external/Mumblish`.

## Verification

Run `./run_tests.sh -gselect=test_tutorial_presentation.gd` for the scenario-one
timeline, opt-in/opt-out, disabled tutorial, all gameplay waits, choice/Continue
input, menu blocking, style restoration, and panel bounds at 720p/1080p with
100%/200% UI scale.

For Campfire Survivors, run `./run_tests.sh -gunit_test_name=campfire` to
include the restart and exit checks. In play, pan away from a Sprinter, then
back to it. Check the speaker's portrait and name, dismiss the tip, and confirm
that a second Sprinter does not repeat it. Restart during a reaction and check
that the opening tip returns.

For visual review, start Car Defense with the tutorial enabled, select **Yes**, and
check the portrait and long instruction text in the side panel. Clear the first
Wave and check that the camera tips come before the scrap-box cue. Salvage both
boxes to bring the balance to 80 Scrap, then research the Scrap Shooter for 75.
Earn 16 Scrap from the opening pair in Wave 2 and place the Blueprint for 20.
Confirm the Resource Display and Hotbar remain usable, and the Scrap
Shooter fires before Wave 3. Check for the Survivor's line when the final Zombie
comes into view and verify that Victory unlocks Scenario 2. Repeat with early
harvesting, with **No**, and after restarting with tutorials disabled.
