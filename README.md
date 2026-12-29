# agent-text-vs-screen

**Compares what a Mac app tells an AI agent with what is really on the screen.**

Agents often do not look at the screen.
They read a text version of the window, which apps provide for people who cannot see it.
If that text is wrong, the agent works with wrong information.
This tool reads the text version, reads a picture of the same window, and lists the differences.

**Result:** version 1 failed, because 21 of 100 differences that it reported were wrong.
Version 2 made no mistake in ten new apps, but it found only 13 differences there.
That is too few to trust it.

**Why Swift:** Swift is Apple's own language.
macOS already has everything that this tool needs: reading a window, taking a picture of it, and reading the text in the picture.

**Limit:** Claude Opus checked the findings by looking at the pictures.
No person did.

<details>
<summary>How to run it, all numbers, and how it was tested</summary>

Agents often trust the accessibility (AX) tree of an app.
This Swift tool reads the tree of one Mac window, reads the text in a picture of the same window, and lists where they disagree.

## Result

**Version 1 failed.**
It found 12 of 12 planted differences in our test app.
But 21 of 100 findings on Apple apps were wrong, and the limit was 10.

**Version 2 passed its rule, but on a weak test.**
It found 31 of 31 planted differences.
On 10 Apple apps that version 1 never saw, it reported 13 findings, and none was wrong.
All 13 are of one kind and in one app, so this does not show that the tool is reliable.
On the old apps, 18 of 88 findings were wrong. The rule does not cover these apps, but the error rate is too high.

What we learned about the 10 new apps:

- Of 185 tree texts, 13 (7%) were scrolled away. All 13 are in System Information.
- The tool found no other text that was in the tree but not on screen.
- 3 more texts are names of buttons. The pictures of Console and Contacts show only icons there. The tool calls them `unreadable`, so it is too careful here.

The baseline is 10.6% of the nodes on Android screens without a visible counterpart.
It counts something else, so do not rank the two numbers.

Claude Opus made all checks by looking at the pictures. No person has checked them.

## Version 2 in detail

Version 2 ran once, after its [registration](#version-2-registered-before-its-first-run-on-apple-apps).
The planted check found 31 of 31 differences with 0 false alarms (`results/version-2/check.txt`).
With a planted bug that ignores `differs`, the same check [failed with 7 misses](https://github.com/danielpuri1901/agent-text-vs-screen/actions/runs/52295979942) on the runner.

Held-out apps, which version 1 never saw:

| App | Tree texts | (a) In view, not visible | (b) Scrolled away | (a) + (b) | Changed while reading | Unreadable | Screen text not in tree |
|---|---|---|---|---|---|---|---|
| Audio MIDI Setup | 21 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Automator | failed | | | | | | |
| Calendar | 8 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Chess | failed | | | | | | |
| ColorSync Utility | 9 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Console | 24 | 0 (0%) | 0 (0%) | 0% | 0 | 1 | 0 |
| Contacts | 9 | 0 (0%) | 0 (0%) | 0% | 0 | 2 | 0 |
| Disk Utility | 45 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Reminders | 10 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Script Editor | 3 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Stickies | 1 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| System Information | 55 | 0 (0%) | 13 (23.6%) | 23.6% | 0 | 0 | 0 |
| All | 185 | 0 (0%) | 13 (7%) | 7% | 0 | 3 | 0 |

The checker found 13 of 13 findings right (`results/version-2/verdicts.json`).
The rule allowed at most 10% wrong.
The check says nothing about `tree-only`, `differs` or `screen-only` on held-out apps, because the tool reported none.
Nobody checked the texts that the tool calls visible.

- Automator and Chess showed a dialog, so they count as failed.
- Calendar and Reminders showed their welcome screens.
- The 3 unreadable texts are buttons in Console and Contacts: "Show/Hide Sources", "Make FaceTime Video Call" and "Make FaceTime Audio Call".

The 8 apps of version 1, reported apart because we knew their errors:

| App | Tree texts | (a) In view, not visible | (b) Scrolled away | (a) + (b) | Changed while reading | Unreadable | Screen text not in tree |
|---|---|---|---|---|---|---|---|
| Activity Monitor | 300 | 0 (0%) | 65 (21.7%) | 21.7% | 151 | 0 | 0 |
| Calculator | 1 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Dictionary | 8 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| Finder | 18 | 0 (0%) | 3 (16.7%) | 16.7% | 0 | 0 | 4 |
| Font Book | failed | | | | | | |
| Notes | 9 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| System Settings | 33 | 15 (45.5%) | 1 (3%) | 48.5% | 0 | 0 | 0 |
| TextEdit | 2 | 0 (0%) | 0 (0%) | 0% | 0 | 0 | 0 |
| All | 371 | 15 (4%) | 69 (18.6%) | 22.6% | 151 | 0 | 4 |

After the run we also checked all 88 findings on these apps. This check was not registered.
70 are right and 18 are wrong (`results/version-2/old-apps/verdicts.json`):

- 15 are list rows in System Settings. The app gives these rows a frame of size zero, so the tool cannot see that they are scrolled away. It calls them `tree-only`. The text is not visible, but the kind is wrong.
- 3 are parts of file names in Finder that the tool calls `screen-only`. The full names are probably in the tree, as for other icons, but the report does not store this. What the checker cannot decide counts as wrong.

We saw this after the run and did not change the rule.

- In Activity Monitor, 151 of 300 texts changed during the reading, even in the best of five tries. The tool says nothing about them.
- Version 1 counted 64.6% on these apps. Version 2 counts 22.6%.

Sources: `results/version-2/summary.json` and `results/version-2/apps/`, from [this run](https://github.com/danielpuri1901/agent-text-vs-screen/actions/runs/52297843804) on macOS 15.8.3, Intel.
The verdicts are in `results/version-2/handcheck.csv`, with pictures in `results/version-2/sheets/`.

![The test app window of version 2](results/version-2/testapp/testapp-window.png)

## Why version 1 failed

The tool reported 212 findings in six Apple apps.
Claude Opus checked 100 of them against the pictures.

| Verdict | Findings |
|---|---|
| Right | 76 |
| Wrong | 21 |
| Unclear | 3 |

The 21 wrong findings have four causes:

| Cause | Findings |
|---|---|
| Text recognition did not read a single character, such as the 0 in Calculator | 12 |
| Text recognition joined neighbouring labels into one line | 3 |
| Text recognition misread a word, and the tool reported it as new text | 3 |
| A table row was scrolled away, and the tool read the panel that lies in its place | 3 |

34 of the 76 right findings also come from the tool.
Activity Monitor sorted its list again between the tree read and the picture.
The finding is true for that picture, but it says nothing about the app.

Claude Opus looked at the pictures in `results/sheets/`.
No person has checked them.
The verdicts are in `results/handcheck.csv`, and `results/verdicts.json` holds the counts.

The planted check passed because the test app was too easy.
It had no single characters, no packed labels, no scrolled table over a panel and no list that changes.

## What version 1 counted

The tool could not find 204 of 316 tree texts in the window pictures (64.6%).
This number is not a fact about Mac apps, for the reasons above.
One app, Activity Monitor, holds 263 of the 316 texts.
Without it, the count is 19 of 53 (35.8%).

| App | Tree texts | Not on screen (`tree-only`) | Other text there (`differs`) | Share not visible | Screen text not in tree |
|---|---|---|---|---|---|
| Activity Monitor | 263 | 103 | 82 | 70.3% | 2 |
| Calculator | 1 | 1 | 0 | 100% | 0 |
| Dictionary | 8 | 1 | 0 | 12.5% | 2 |
| Finder | 0 | 0 | 0 | no text | 0 |
| Font Book | failed | | | | |
| Notes | 9 | 0 | 0 | 0% | 1 |
| System Settings | 33 | 16 | 1 | 51.5% | 1 |
| TextEdit | 2 | 0 | 0 | 0% | 2 |

Source: `results/summary.json`, from [this run](https://github.com/danielpuri1901/agent-text-vs-screen/actions/runs/52275403898) on macOS 15.8.3, Intel.

- Finder's largest window was the blank desktop.
- Font Book opened, but had no AX window after 8 seconds.
- Notes showed its welcome screen.

Descriptions (AXDescription and AXHelp) were not found in 67 of 79 cases (84.8%).
Many are icon names. Some are single digits that text recognition cannot read.

## The planted check of version 1

The test app plants 4 differences of each kind and has 20 normal controls.
The tool found 12 of 12 with 0 false alarms, on the CI runner with a real window capture (`results/check.txt`).

To show that the check can fail, we made the comparer ignore `differs`.
The check then [failed with 4 misses](https://github.com/danielpuri1901/agent-text-vs-screen/actions/runs/52276549684).

![The test app window](results/testapp/testapp-window.png)

## Run it

You need macOS 14 or later and the Command Line Tools.

```sh
swift build
.build/debug/check                               # starts the test app and checks the tool
.build/debug/axdiff verdicts results             # counts the verdicts of version 1
.build/debug/axdiff verdicts results/version-2   # counts the verdicts of version 2
.build/debug/axdiff summary results/version-2    # rebuilds the summary of version 2
```

The code of version 1 has the git tag `version-1`. Use it to rebuild `results/summary.json`.
The terminal needs the Accessibility permission.
Without the Screen Recording permission, the check uses a picture that the test app draws of itself.
`axdiff read --pid <pid> --out report.json` reads one app of your choice.
`axdiff apps` opens the Apple apps and runs only in GitHub Actions.

## Paper and this project

The starting point is [Do GUI Agents Believe Their Eyes?](https://arxiv.org/abs/2607.04334).

| Item | Paper | Ours | Gap |
|---|---|---|---|
| What is counted | Android structure nodes (10.6%, quoted from CLAY) | Text of AX elements in Mac windows | Not the same quantity |
| Who measured 10.6% | CLAY (Li et al. 2022), human re-annotation of RICO screens. The paper quotes it | A program, then a check by Claude Opus | The paper did not measure it |
| Up to 0.88 | Share of stale live web probes where a model follows the old value | No model is used | Model behaviour, not tree quality |
| Mac apps | No share is given. Desktop probes are ScreenSpot-Pro screenshots with an edited structure | 8 Apple apps, then 12 held-out ones | We could not compare |

[Screen2AX](https://arxiv.org/abs/2507.16704) studies macOS accessibility.
It reports how many apps have full, partial or no metadata, and shows hidden elements as examples.
We found no share of invisible text in it.
It builds a new tree from a screenshot. We only compare the existing tree with the screen.

[trycua/cua](https://github.com/trycua/cua) gives agents tools to inspect and operate desktop apps.
This project does not operate anything.

## What Swift made easier

The AX API, text recognition, the test app and the picture drawing all come with macOS.
There are no dependencies.
Text recognition on a picture takes a few lines:

```swift
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false  // correction would hide real differences
try VNImageRequestHandler(cgImage: image).perform([request])
```

## Where Swift did not help

- The AX API is a C API. Values come back untyped and need casts.
- AX, AppKit and Vision do not agree on where the y axis starts.
- The Command Line Tools may not include XCTest, so the check is a plain program.
- The package uses Swift 5 language mode to stay short.

## Limits

- One window, one moment, one runner, English only.
- Version 1 has the four causes of wrong findings above.
- Version 2 can say `unreadable` where a person can read the text. A button that shows only an icon, but has a title in the tree, is also `unreadable`.
- Version 2 calls a row `tree-only` when the app gives a hidden row a frame of size zero.
- Version 2 does not report `screen-only` text of 1 or 2 characters.

## Credits

- Do GUI Agents Believe Their Eyes? Zhang, Chen, Qi and Yang, arXiv 2607.04334.
- CLAY, Li et al. 2022.
- Screen2AX, Muryn et al., arXiv 2507.16704.
- trycua/cua.

License: MIT.

## Version 2, registered before its first run on Apple apps

Registered on 28 December 2026, 12:45 UTC.
At this time, version 2 has run only on our own test app.

### The number

For each app, two shares of all displayed tree texts:

- (a) Text that is not scrolled away according to the tree, but is not visible in the picture (`tree-only` and `differs`).
- (b) Text that is scrolled away (`scrolled-away`).

(a) and (b) together compare with version 1 and with 10.6%.
The 10.6% counts Android nodes, so it is still not the same quantity.
Next to them, the result always shows how many texts were `changed while reading` and `unreadable`.
The tool says nothing about those texts.
A high share of them is a limit of the tool.

### Failure rule

Version 2 fails if one of these is true:

- The tool misses any planted difference in the test app.
- More than 10 of 100 checked findings are wrong. If there are fewer than 100, all are checked and the limit is 10%.

A finding with the wrong kind counts as wrong.
A finding that the checker cannot decide counts as wrong.

### Apps

Version 1 never ran on these held-out apps:
System Information, Disk Utility, Calendar, Contacts, Reminders, Script Editor, Audio MIDI Setup, Stickies, Automator, Chess, Console, ColorSync Utility.

The 8 apps of version 1 run too, but we report them apart, because we saw their errors before we wrote version 2.

An app that does not open, or that shows a dialog, stays in the table as failed.

The check samples only the held-out apps.
It takes one finding of each app and kind in turn, with a fixed seed, and at most 25 from one app.

### Matching rule (frozen)

The rule was tuned only on the test app.
The code is in `Sources/AXDiffCore/Compare.swift` and `Read.swift`.

Reading:

- The tool reads the tree, takes the picture and reads the tree again. It does this up to 5 times and keeps the try with the fewest changes.
- An element counts only if its text, frame and scroll area are the same in both reads. The others are `changed while reading`.
- The frame of an element is cut with the frames of all scroll areas around it. Table rows are also cut at the table header.
- Vision reads the picture at two pixels per point or more, accurate level, `en-US`, language correction off, confidence 0.3 or more.

Comparing:

- Texts are compared in lower case, without accents, spaces and punctuation. "1.5" and "15" are therefore the same.
- A text is visible if its frame shows it in one of three readings: the whole picture, or the frame enlarged 3 or 5 times.
- A text of 6 or more characters may differ by 15%, but never in its digits. A text cut with "…" is visible if its start and its end fit.
- A text with more than 200 characters or several lines is visible if at least 80% of the words in its frame belong to it.
- A text is `scrolled-away` if less than half of its height or width is inside its scroll areas, and the rest was not read.
- Other text in the frame counts only if no tree text at this place explains it. One word may differ by one letter in four.
- That other text makes a `differs` only if three readings agree on it. Otherwise the element is `unreadable`.
- A text of up to 3 characters is read again as five copies side by side, at three sizes. Two readings must agree for a `differs`.
- An empty frame makes a `tree-only`. If something is drawn there that Vision cannot read, the element is `unreadable`.
- A text that stands next to its frame, or that is partly cut and not read, is `unreadable`.
- `screen-only` needs 3 or more unexplained characters, three readings that agree, and no such text anywhere in the tree.

### Checks before the freeze

- We extended the test app with every cause from version 1. The comparer of version 1 then missed 4 of 23 planted differences and gave 20 false alarms ([log](results/version-2/extended-check-on-version-1.txt)).
- After that log we added a real table, cut labels, a date field and a long document.
- Version 2 found 31 of 31 planted differences with 0 false alarms on the runner ([run](https://github.com/danielpuri1901/agent-text-vs-screen/actions/runs/52295372689), [log](results/version-2/check-before-freeze.txt)). In that run 4 texts changed while reading, and 4 lines were unreadable.
- With a planted bug that ignores `differs`, the check fails with 7 misses ([log](results/version-2/planted-bug-check.txt)).

## Fixed before the runs

This is the text of version 1. It did not change.

### The number

For each app: the share of text in the accessibility (AX) tree that is not visible in the window picture.

### The baseline

10.6%, from CLAY (Li et al. 2022), as quoted in arXiv 2607.04334.
It is the share of structure nodes in Android screens that have no valid visual representation.
Our number counts text in Mac apps.
It is not the same quantity.

### Definition

- Count distinct text-bearing AX elements inside one window.
- Leave out the menu bar and closed menus.
- Skip secure fields.
- (a) Displayed text is the AXValue of static text and text fields, and the AXTitle of controls. This is the headline number.
- (b) Descriptions are AXDescription and AXHelp. They are often icon names that nobody meant to draw. We report them separately.

### Failure rule

The project fails if one of these is true:

- The tool misses any planted difference in the test app.
- More than 10 of 100 hand-checked findings are wrong.

### Apps

Calculator, TextEdit, Finder, System Settings, Dictionary, Font Book, Notes, Activity Monitor.
An app that does not open stays in the table as failed.

### Matching rule (frozen)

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

</details>
