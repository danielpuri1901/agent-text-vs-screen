# agent-text-vs-screen

Work in progress, no results yet.
This page fixes the question before the first real run.

## The number

For each app: the share of text in the accessibility (AX) tree that is not visible in the window picture.

## The baseline

10.6%, from CLAY (Li et al. 2022), as quoted in arXiv 2607.04334.
It is the share of structure nodes in Android screens that have no valid visual representation.
Our number counts text in Mac apps.
It is not the same quantity.

## Definition

- Count distinct text-bearing AX elements inside one window.
- Leave out the menu bar and closed menus.
- Skip secure fields.
- (a) Displayed text is the AXValue of static text and text fields, and the AXTitle of controls. This is the headline number.
- (b) Descriptions are AXDescription and AXHelp. They are often icon names that nobody meant to draw. We report them separately.

## Failure rule

The project fails if one of these is true:

- The tool misses any planted difference in the test app.
- More than 10 of 100 hand-checked findings are wrong.

## Apps

Calculator, TextEdit, Finder, System Settings, Dictionary, Font Book, Notes, Activity Monitor.
An app that does not open stays in the table as failed.

## Matching rule (frozen)

This rule was tuned only on the test app.
It was frozen before the first Apple app run.
The code is in `Sources/AXDiffCore/Compare.swift`.

Reading:

- The tool reads the largest AX window of one process. It reads at most 5,000 elements, 40 levels deep.
- Text recognition is Apple Vision, accurate level, `en-US`, language correction off, confidence 0.3 or more.
- Normalise: Unicode NFKC, lower case, no accents, only letters, digits and decimal points.
- A tree string needs at least one letter or digit.

A displayed tree string is visible if one of these is true:

- A run of recognised words in its frame spells the same string.
- The run is at least 85% similar, the string has 6 or more characters, and the digits are the same.
- A line ends with an ellipsis and starts like the string (4 or more characters).
- The string is long (more than 200 characters, or more than one line) and 80% of the recognised words are in it.
- One of these is true after a second look: the tool cuts out the frame, enlarges it up to 4 times and reads it again.

A recognised line lies in a frame if at least half of the line box is inside the frame.

If a string is not visible:

- `differs`: the frame holds a line of 2 or more characters that no visible element has claimed.
- `tree-only`: it does not.

`screen-only`: a line of 2 or more characters that no element claimed, and whose words are not in the strings of the elements around it.

The headline number is `(tree-only + differs) / displayed tree strings`.
The report also gives the two parts separately.
