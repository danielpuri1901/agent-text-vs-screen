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

## Matching rule (first version)

We tune it only on the test app.
We freeze it before the first Apple app run.

- Normalise: Unicode NFKC, lower case, no accents, only letters, digits and decimal points.
- A string needs at least one letter or digit.
- A tree text is visible if the same words are in the recognised lines that lie in its frame.
- A line lies in a frame if at least half of the line box is inside the frame.
- Small recognition errors pass: similarity of 0.85 or more, for 6 or more characters, with the same digits.
