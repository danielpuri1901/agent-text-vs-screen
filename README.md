# agent-text-vs-screen

Version 1 of this tool failed its own rule.
It found 12 of 12 planted differences in our test app.
But 21 of 100 findings on Apple apps were wrong, and the limit was 10.
So do not use its numbers as facts about Mac apps.

Agents often trust the accessibility (AX) tree of an app.
This Swift tool reads the tree of one Mac window, reads the text in a picture of the same window, and lists where they disagree.
Version 2 is in work.

## Why version 1 failed

The tool reported 212 findings in six Apple apps.
We checked 100 of them against the pictures.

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

The checker was Claude Opus, which looked at the pictures in `results/sheets/`.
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

## The planted check

The test app plants 4 differences of each kind and has 20 normal controls.
The tool found 12 of 12 with 0 false alarms, on the CI runner with a real window capture (`results/check.txt`).

![The test app window](results/testapp/testapp-window.png)

## Run it

You need macOS 14 or later and the Command Line Tools.

```sh
swift build
.build/debug/check                      # starts the test app and checks the tool
.build/debug/axdiff summary results     # rebuilds results/summary.json
.build/debug/axdiff verdicts results    # counts the verdicts of the hand check
```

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
| Mac apps | No share is given. Desktop probes are ScreenSpot-Pro screenshots with an edited structure | 8 Apple apps | We could not compare |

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
- Text recognition often misses single characters.
- A row that is scrolled away can lie over other text. The tool then says `differs` where `tree-only` is correct.
- The tree and the picture are not taken at the same instant.

## Credits

- Do GUI Agents Believe Their Eyes? Zhang, Chen, Qi and Yang, arXiv 2607.04334.
- CLAY, Li et al. 2022.
- Screen2AX, Muryn et al., arXiv 2507.16704.
- trycua/cua.

License: MIT.

## Fixed before the runs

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
