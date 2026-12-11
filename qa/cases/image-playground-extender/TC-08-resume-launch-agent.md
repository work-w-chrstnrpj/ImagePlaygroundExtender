# TC-08: "Resume when Extender is closed" installs and removes the launch agent

**Covers:** image-playground-extender/18#AC5
**Priority:** P2
**Type:** functional
**Automate:** partly (plist and launchctl calls tested with a fake)

## Steps

| # | Action | Expected |
|---|---|---|
| 1 | Turn "Resume when Extender is closed" on | `~/Library/LaunchAgents/local.ImagePlaygroundExtender.resume.plist` exists; `launchctl print gui/$UID/local.ImagePlaygroundExtender.resume` shows it loaded with a 900 s interval |
| 2 | With a due queue, quit Extender and `launchctl kickstart gui/$UID/local.ImagePlaygroundExtender.resume` | Extender opens and picks up the queue |
| 3 | With no due queue, quit Extender and kickstart again | Extender does not open |
| 4 | Turn the switch off | The plist is gone and `launchctl print` finds no such service |
