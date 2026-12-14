"Show the About Workspace panel.
 Usage: stalk Workspace Tests/StepTalk/test_about_panels.st"

| app delegate runLoop |

app := Application.
delegate := app delegate.
runLoop := NSRunLoop currentRunLoop.

Transcript show: 'Calling showInfo:...'; cr.
delegate showInfo: nil.
runLoop runUntilDate: (NSDate dateWithTimeIntervalSinceNow: 2).

Transcript show: 'Done. The panel should be on screen.'; cr.
