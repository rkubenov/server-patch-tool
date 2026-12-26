# Server Patch Tool

A PowerShell + WPF desktop tool for driving Windows Updates across domain-joined servers: scan for missing updates, install them, reboot, and confirm the result — all from one grid.

> [!NOTE]
> **Field status.** In use against test and production servers: scan, install, reboot, and the confirming scan afterwards. That includes a cumulative update that failed on one server while the rest of the batch installed cleanly, and sequential batches where each reboot waited for the previous server to come back before the next one was touched. Of the credential work, changing a stored password and testing one against a server have both been used in anger; the rest of the list below has not.

## What it does

- Scan many servers for pending Windows Updates at once
- Install updates in parallel, or one server at a time
- Reboot with confirmation that the server actually came back
- Import the server list from a file or from Active Directory
- Several credential sets, for different domains, bound to individual servers, with in-place password changes
- A stale stored password is caught before a run, and stops one before it locks the account
- Named updates held back across every install, and a pre-flight that refuses an install that cannot succeed
- A patch window: scan and install now, then reboot one by one, in your order, at a time you choose — including servers patched outside this tool, which only need the reboot
- Email by SMTP when a run finishes or is halted, so a night window is not read off one screen
- Export results to CSV

## Requirements

- Windows PowerShell 5.1
- WinRM (port 5985) enabled on the target servers
- An account with local administrator rights on the targets
- The `ActiveDirectory` module — only for importing a list from AD

## Running

```bash
powershell.exe -ExecutionPolicy Bypass -NoProfile -File ServerPatchTool.ps1
```

Or through `Launch.bat`.

## How installing works

Windows Updates cannot be installed over an ordinary remote session: the update agent's COM objects refuse a delegated network token with "Access denied".

So the tool connects to the server over WinRM, creates a temporary scheduled task running as `SYSTEM`, and lets that do the work. Results are written to a JSON file which is read back, after which the task and its temporary files are removed — except when the time limit expired (see below).

The working directory is `%ProgramData%\ServerPatchTool`, permitted to `SYSTEM` and `Administrators` only. This matters: in a world-writable directory such as `%SystemRoot%\Temp`, an unprivileged local user could swap the script between the moment it is written and the moment `SYSTEM` executes it — a straightforward path to code execution as `SYSTEM`. The ACL is re-asserted on every run, in case it was loosened since.

Any user may create folders in `%ProgramData%`, so the directory could also be planted before the tool ever ran there. The tool therefore refuses to work on that server, and writes nothing, if `ServerPatchTool` is a junction or another kind of link, or if it belongs to anyone but `SYSTEM`, `Administrators` or the account the tool connects with. The row shows `Error` with the reason. Find out who created the folder, then remove it — `rmdir` removes a link without touching what it points to — and the next run creates a proper one.

Every run gets its own GUID in the task and file names, so two operations against the same server cannot read or delete each other's results. The result file appears under its final name only once it is complete, so a half-written one is never read.

### Long installs

The install time limit is set in the toolbar ("Limit", 30–240 minutes, default 90): cumulative updates routinely run for more than an hour. Running out of time cancels nothing — the install continues on the server, and the tool merely stops waiting and marks the row `Still installing`. In that case the task and its log are **deliberately left behind** in `%ProgramData%\ServerPatchTool`: deleting the task would not stop a running install, only destroy the one record of what happened. Leftovers older than a week are cleaned up during the next operation against that server.

`Still installing` no longer sits there until somebody scans by hand. The tool comes back to such a server every 10 minutes, up to six times, and scans as soon as the server is free to answer. Every scan first asks the server whether an install started by this tool is still running there. If it is, nothing is scanned: the row stays `Still installing` and the re-checks carry on. A check that fails to connect leaves the status alone too, because it says nothing about the install. The first successful scan replaces the status with a real one. If the server has still not answered after an hour, the tool stops trying and says plainly in the log that a manual scan is needed. Re-checks do not survive closing the window.

A connection that drops during an install is treated the same way: the install does not depend on it, so the row becomes `Still installing` and is re-checked, not `Error`. **Stop**, and closing the tool mid-install, leave `Still installing` as well, but without re-checks: scan the server to see how it ended. Until then neither Reboot All nor a patch window takes it down. The task stays registered on the server in all of these cases, because that is how a scan can tell that the install is still going.

### Watching the reboot

The watch limit is set in the toolbar too ("Reboot", 15–120 minutes, default 30). The tool does not ping. It connects over WinRM and compares the moment the OS booted against a snapshot taken before the restart — so "back online" means the machine really rebooted, not merely that the host started answering again. That moment is worked out from how long the server has been up, not read off its clock, so a clock corrected during the watch is not taken for a reboot. A server applying a cumulative update while booting can exceed 30 minutes; raise the limit for those, or the watch ends with `Offline` or `Partially Online`.

If the watch itself falls over (the monitor job returned nothing, or threw), the server is **not** declared broken: neither outcome says anything about the server's state. A scan is started instead, which does establish the truth, and the reason the watch failed is written to the log.

In sequential mode the queue waits on this: the next server is not rebooted until the previous one's watch has finished, whether it ended by the server coming back, by the limit expiring, or by the watch failing. A server that never returns delays the queue by the watch limit; it does not stall it.

### Reading the status after an install

Results are reported per KB. If some updates did not install, the server gets the status `Completed with errors`, and the updates that failed stay in the `Available` count and are listed in `Details` and in the log. After an install the tool runs a confirming scan and replaces the installer's own account of events with the server's verified state; when a reboot is required, that scan happens after it.

That scan only knows which updates are missing, so a failed install becomes `Available (N)` again, ready for another try. The failure is not lost: `Details` keeps the failed updates and their codes in front of the scan result, and the run report and the patch window report list the server as needing attention. The note goes away when the next install starts, or when a scan finds nothing outstanding and no reboot pending.

An update that could not be downloaded counts as failed as well and is listed as `not downloaded`, with the code if the agent gave one. If none of them could be downloaded, the row shows `Error`.

Updates that failed carry the update agent's failure code:

```
KB5120238 (0x800F0922 - installer failed - often space on the system partition)
```

That is the `HRESULT`, not the `ResultCode` — the latter only ever says "Failed" and explains nothing. Six of the most common codes get a short hint alongside them; the rest show the code itself, which is enough to search on. If the agent returned no code at all (an aborted install, for instance), the row shows `result code N` rather than a misleading `0x00000000`.

The `Installed` column refers only to the most recent install run: it is cleared when one starts and filled in only when one succeeds, so a failed install leaves no stale number behind. Scanning does not change it — it is a record that an install happened, not the server's current state, and it survives a restart of the tool.

## Patch window

The usual routine is to scan and install in parallel the day before, then reboot one server at a time during the window. "Patch Window..." (next to the reboot buttons) turns that into a single click the day before:

1. Pick **All** or **Selected** servers. Put them in reboot order with **Up/Down**, and untick any server that should stay out.
2. Choose what runs now, under **Before the reboot**:
   - **Scan and install now (parallel)** — the usual routine.
   - **Scan only - the updates are already installed** — for servers patched outside this tool. Nothing is installed; the scan is what establishes which of them Windows is waiting to restart, and those are the ones the window reboots.
   - **Nothing - use what the grid already says** — the reboot is decided from the last scan in the grid, however old it is.
3. Pick the day and the time (24-hour, on this computer's clock), confirm the summary, then lock the screen.

Whatever was chosen starts straight away, with the usual pre-flight, held-back KBs and password guard. A pending reboot is read from the server itself, not from what this tool did: the scan reports one when the update agent says so **or** when the servicing stack's registry keys are set, which is how an update installed by hand — `wusa`, DISM, a vendor installer — shows up. When the time comes, the tool reboots one server at a time, in your order, and only servers whose `Reboot?` column says `Yes` at that moment. A server still installing or scanning at that point is skipped and logged, not rebooted mid-install. The same is checked again right before each server's turn: one that was removed from the list, became busy or no longer needs a reboot is skipped, and the queue moves on. That holds for a sequential reboot started by hand as well. Each server that comes back is **scanned before the next one goes down**. A server that fails to reboot or does not come back within the reboot watch limit is logged and the queue moves on.

### Servers patched outside this tool

Updates put on by hand still leave Windows waiting for a restart, and that restart can be scheduled here. Plan the window as usual, but choose **Scan only** — those servers have nothing left to install, and the scan is what finds the pending reboot. It is not optional: with **Nothing** the window only sees whatever the last scan left in the grid, so a server patched since then reads `Reboot? = No` and is skipped, which shows up in the log as `no server needs a reboot` and in the countdown as `0 of N need a reboot`.

The scan finds such a reboot because it does not go by what this tool installed. It reports one when the update agent's own flag is set **or** when either servicing-stack key is — `Component Based Servicing\RebootPending` or `WindowsUpdate\Auto Update\RebootRequired` — which is what `wusa`, DISM and vendor installers leave behind. The install pre-flight reads the same two keys.

At the end the log has a report: how many were rebooted, which ones are clean (post-reboot scan `Up to date`, no reboot pending), which need attention (updates still pending, offline, scan failed) and which were skipped, and why. A skipped server whose install failed is listed under both: it needed no reboot, but it does need a look.

While a plan is armed, the status bar shows a countdown next to a **Cancel** button: `Patch window: waiting - reboot Wed 23.09 02:00 (in 7 h 13 min), 4 of 5 need a reboot`. While the scan or install runs it counts the servers in the plan; once they are done it counts the ones that will actually go down, by the same rule the reboot itself applies. During the reboots it reads `sequential reboot in progress`, and Cancel is disabled — **Stop** is what ends a run that has begun.

### The prompts, and what Enter does

Four prompts belong to a patch window. In all but the first, **No is the default**, so a reflexive Enter never costs a maintenance window:

| When | What it asks | Enter |
|---|---|---|
| After **Schedule...** | The whole plan: what starts now, the reboot time, the order, and that the tool must stay open | **Yes** — this is the click that asked for it |
| **Cancel** next to the countdown | Cancel the plan; scans and installs already started carry on | **No** — the plan stays |
| Closing the tool with a plan armed | Nothing will happen at the reboot time; it will be offered again at the next start | **No** — the tool stays open |
| Closing the tool **during** the reboots | How many servers are still queued, and that closing stops the queue, the watch and the report — a reboot already sent still happens | **No** — the tool stays open |

At start-up, a saved plan gets a fifth prompt. If its time is still ahead, it offers to restore the countdown and Enter accepts. If the time has already passed — the workstation restarted overnight, say — the prompt says plainly that **Yes** starts rebooting immediately, one by one, and the default is No.

The same question comes up without a restart if the computer slept through the reboot time, or the tool was unresponsive for more than 10 minutes when it was due. Nothing is rebooted until it is answered, and the default is No. The log says the window was held, and a mail goes out if patch window mails are on.

Other things to know:

- **The tool has to stay open.** A locked screen is fine, and so is a test result nobody has closed. Logging off, closing the window, or the workstation restarting (watch for its own Windows Update) means nothing happens at the reboot time.
- **The computer is kept from falling asleep** on its own while a plan is armed. Closing the lid or choosing Sleep still works, and so may a power policy. That is what the question about a missed reboot time is for.
- **The plan is saved** to `%LOCALAPPDATA%\ServerPatchTool\patch-window.json`, mode included. If the tool was closed, the next start offers to restore it; if the time has already passed, it asks whether to start the reboots now. A restored plan never installs — that decision belonged to the session that is gone — but one whose mode included a scan is **scanned again on restore**, because the grid it would otherwise trust is as old as the closed session, and a server patched by hand in between would read `Reboot? = No` and be skipped. An overdue plan is not scanned first: **Yes** there means reboot now. Scans or installs that were in progress when the tool closed are not resumed. Results are written to disk as they come in, so after a crash the grid shows the last known state, not the one from the last normal exit.
- **Reboot Selected** and **Reboot All** follow the same rule about busy servers: one that is scanning, installing or `Still installing` is left out, and the confirmation names it. Rebooting a single server from the context menu does not check.
- **Stop** also cancels the plan, and so does the password guard halting a run.
- A reboot run started by hand when the time comes is not interrupted. The window waits for it to finish.

## Email notifications

A night window is only useful if its result reaches someone, and the report otherwise lives on one screen. **Email...** in the toolbar sets up an SMTP relay and picks which runs are worth a message:

| Event | Sent when | Subject looks like |
|---|---|---|
| A patch window finishes | The morning report, after the last reboot and its scan; also when a missed reboot time is waiting for an answer | `[SPT] Patch window finished: 4 rebooted, 2 clean, 2 need attention, 1 skipped` |
| A run is halted | The stale-password guard stopped a run before the domain lockout policy did | `[SPT] Run halted: 2 logons in a row as 'DOMAIN\user' were rejected` |
| An install started by hand finishes | Install Selected/All, parallel or sequential | `[SPT] Install all (parallel) finished: 5 server(s), 1 need attention, 3 awaiting a reboot` |
| A reboot started by hand finishes | Reboot Selected/All, parallel or sequential | `[SPT] Reboot all (sequential) finished: 4 server(s), 1 need attention` |

The body repeats the summary, then one line per server that needs looking at — with the status and the reason — and, for an install, which servers are waiting on a reboot. Servers that came out clean are not listed: a short mail gets read.

- **The relay may be anonymous or authenticated.** Anonymous is the usual case for an internal relay that accepts mail from a known host. With a user name and password, the password is stored the same way the server credentials are: encrypted with DPAPI for this Windows account on this computer. Leaving the password box empty when editing keeps the stored one.
- **Nothing blocks a run.** Sending happens in the same runspace pool as everything else, so a relay that does not answer costs no time in the window, and a refused message is a `WARN` in the log — never a failed run. The report is in the log either way.
- **Send test** uses the settings on screen and the same code path as the real mail, so a relay that would refuse the night's message refuses the test too.
- **Settings that cannot work are refused when saved**, not at 2 a.m.: no server, a port that is not a number, an address without an `@`, no recipient, or a user name with no password.
- **A parallel run has no single end**, so the tool watches it the way it watches a patch window: the mail goes out once nothing in the batch is busy and no confirming scan or reboot watch is still out. A server that ran past the install limit counts as finished for the report and is listed as needing attention — waiting for it would hold back the very message that says an install is still running. If a second run is started before the first has ended, each gets its own mail, once both are over. Pressing **Stop** cancels the report — a stopped run has no result worth mailing.
- **What leaves the machine:** server names, statuses, KB numbers. Fine for an internal relay; worth a thought if the mail goes to a cloud mailbox.

## Where data lives

| What | Where | Note |
|---|---|---|
| Server list and results | `servers.json` next to the script | Gitignored — contains host names. Written after every change; a file that cannot be read is kept as `servers.json.unreadable` |
| Tool log | `logs/ServerPatchTool_YYYYMMDD.log` | One file per day |
| Credentials | `%LOCALAPPDATA%\ServerPatchTool\credentials.json` | Only with "Remember" ticked |
| Held-back KBs | `%LOCALAPPDATA%\ServerPatchTool\excluded-kb.json` | Removed when the list is cleared |
| Scheduled patch window | `%LOCALAPPDATA%\ServerPatchTool\patch-window.json` | Removed when the window ends or is cancelled |
| Email settings | `%LOCALAPPDATA%\ServerPatchTool\smtp.json` | Any relay password is DPAPI-encrypted, as in `credentials.json` |

`servers.json` format:

```json
[
  {
    "Name": "SRV-EXAMPLE-01",
    "Credential": "EXAMPLE\svc-patch",
    "Selected": true,
    "Status": "Available (3)",
    "Available": "3",
    "Installed": "0",
    "RebootRequired": "No",
    "LastScan": "2026-08-11 02:15",
    "Details": "KB0000000: example",
    "UpdateList": []
  }
]
```

## About stored credentials

Saving the password is **optional**, via the "Remember" checkbox. It is encrypted with Windows DPAPI under the current user account: the file is worthless to any other Windows account and on any other machine.

**What that does not give you:** protection from anyone already running as this account on this machine — any code running as you can decrypt it. For an account with domain administrator rights, that means its security is only as good as the security of the workstation.

Unticking the box deletes the file immediately, not on exit. Removing a credential rewrites the file, so a deleted account does not reappear on the next launch — including when it was the last one, in which case the file is removed rather than written empty.

"Credentials ▾ → Test Credential" proves a stored credential still authenticates before a maintenance window finds out the hard way. It opens one WinRM session against a single server, deliberately over the same path the real work uses, and says which of the two things went wrong: a rejected account sends you to Change Password in the same menu, an unreachable server does not.

That matters because of what the tool does with a password that has been rotated in the domain but not here. Fired at every server in the batch at once, each rejection is a bad logon against the same account, so a fifty-server scan would walk straight into the domain lockout policy and lock the account the maintenance window depends on.

So an account is first tried on no more than two servers at a time, with a logon and nothing else, and the rest of the batch waits for the answer. As soon as one server accepts it, all of them start. An accepted logon vouches for the account for 15 minutes; a changed password is checked again at once. A server that fails the check gets that error on its row, and its operation is not attempted. If the first servers in the list are down, the start is delayed until their connections time out.

The guard counts rejected logons for each account separately, stops the run once two in a row come back rejected, and stops it immediately if a server reports the account already locked. A server that is merely unreachable does not count, and a success clears the count of the account it was made with - so a run only halts when an account itself looks like the problem. It halts as a whole, including servers that use another account. A password rotated in the middle of a run, after it has been accepted, can still be rejected by up to "Max parallel" servers at once.

A rotated domain password is changed in place with "Credentials ▾ → Change Password": the stored username stays exactly as it was, so every server already bound to that account keeps working, and the new password is written to the file straight away rather than only living until the tool is closed.

## Before an install

Two things happen before any update is downloaded.

**Held-back KBs.** One bad cumulative fails on every server in the estate, and until the vendor fixes it the only way through a window was to let it fail again each time. The "Held-back KBs" button takes a list of KB numbers - typed however you like, KB5120238 or 5120238 - and every install skips them until the list is cleared. Clearing it takes a confirmation, because the dialog returns the same empty answer for Cancel as for an emptied box. The list travels to each server as a prelude line prepended to the install payload, so the update agent never selects those updates at all, rather than being told to undo them afterwards. A scan gets the same list: held-back updates are named in `Details` but not counted, so a server with nothing else outstanding is `Up to date` and is not reported as needing attention. After changing the list, scan again to bring the counts in line. Anything typed that is not a KB number is dropped rather than sent: a stray word would match nothing on the server and look exactly like a working exclusion, right up to the moment the update installs anyway.

**Pre-flight.** An install that runs the system drive dry fails with 0x80070070 about an hour in, having spent the window and changed nothing, and a disabled update agent fails on the first call into it. Both facts cost one WinRM round trip to learn beforehand, so they are learned beforehand. A server with less than 8 GB free on its system drive, or with the Windows Update service disabled or missing, is marked "Blocked" with the reason and no install is started - and in a sequential run the queue moves straight on to the next server rather than stopping. A server removed from the list while it is queued or being checked is not installed on: the run skips it and says so in the log. A reboot that is already pending is reported as a warning instead: plenty of estates patch on top of one, and it is worth having in the log when a failure follows.

## Checks before changing anything


```bash
powershell.exe -NoProfile -ExecutionPolicy Bypass -File _validate.ps1
```

Parses the main file, loads the XAML markup (the main window, and the patch-window dialog with the main window's styles copied in, as at run time), checks that every named control resolves, and separately parses the code that is shipped out to the servers. That last part matters: the payloads live inside here-strings, so parsing the file does not look into them, and a syntax error there would surface only on a live server, halfway through a maintenance window.

```bash
powershell.exe -NoProfile -ExecutionPolicy Bypass -File _tests.ps1
```

Behavioural tests — 661 checks, no live server and no window required. The tool is a single file that builds a window as it loads, so it cannot simply be dot-sourced; instead each unit under test is located in the real file with the PowerShell parser and evaluated on its own against stubs. That way the shipped code is exercised rather than a copy of it, and a test fails loudly if the code it targets is renamed or moved.

Covered: the job completion timer, install reporting, credential selection, removal and password changes, the stale-password guard (each account counted apart, one or two servers tried before the rest) and the credential test, held-back updates and the install pre-flight, the post-reboot monitor, how it is launched and that a corrected clock does not fool it, saving and loading the server list, the sequential queues and what is checked again before each reboot, notices that must not stop the job timer, deferred re-checks, both time limits, and the patch window (plan validation and its three modes, who is rebooted and in what order, the phases and the reboot time, the scan-before-next hand-over, the morning report, saving and restoring the plan — mode included, and older files without one — Stop disarming it, and a reboot time that was slept through), the scan and install payloads run against a stand-in update agent, what a scan may conclude after a failed or unfinished install, and the email notifications (settings validation and storage, which events are sent, the message an operator gets, when a run counts as finished, and a refused send staying a warning).

> [!IMPORTANT]
> `.ps1` files are stored **without a BOM**, so PowerShell 5.1 reads them in the system's single-byte code page. Code and strings must stay ASCII. The validator checks this.

## A note on PowerShell closures

This cost the project two production failures, so it is worth writing down.

Every completion callback here is a closure created with `.GetNewClosure()`, and a closure is bound to a module of its own. It can see only the local variables that were copied into it at the moment it was created. Three consequences:

- A `$script:` variable **read** inside a closure comes out empty.
- An assignment to a `$script:` variable inside a closure sets a copy, and never reaches the variable everyone else reads.
- A closure created **inside another closure** captures nothing at all.

Method calls still work — `$queue.Dequeue()` mutates the real object — which is exactly why this hides so well: half of the code appears to behave.

Anything a callback needs to do therefore belongs in a named function. Function bodies run in the script's own session state, so their reads and writes land where they are expected. `Step-SequentialInstallQueue`, `Step-RebootQueue`, `Start-RebootMonitor` and `Complete-ADImport` all exist for this reason, and `_tests.ps1` guards each of them.

## Known limitations

- **No per-server locking.** A scan notices an install that is still running, but nothing stops a second install from being started on the same server. Task and file names are unique per run, so nothing is corrupted; the update agent serialises the work and the second operation fails with a confusing error.
- **Sleep in the middle of the reboots is not caught.** The missed-time question covers the start of a patch window. If the computer is put to sleep once the reboots have begun, the queue carries on when it wakes.
- **Nothing survives closing the window** except a scheduled patch window, which is offered again at the next start. In-flight monitoring, sequential queues and deferred re-checks are all lost. Work already handed to a server carries on there regardless.
- **One file, including the XAML.** Splitting it up would make more of it testable.
- **A patch window reboots only what the last scan says.** With **Nothing** chosen, or after restoring an overdue plan — where **Yes** means reboot now, so no scan runs first — a server patched since that scan reads `Reboot? = No` and is skipped. The countdown shows this before the night does: `0 of 5 need a reboot`.
- **A patch window does not reschedule itself.** If it ends with servers still needing a reboot — one that never came back, one skipped as busy — that is in the morning report, and the next window is planned by hand.
- The grid rebuilds rows through `RemoveAt`/`Insert` rather than `INotifyPropertyChanged`, so it flickers on update.
- `Get-StatusColor` is dead code: defined, never called.
- **Several paths have not come up in practice yet.** Each is covered by the tests, and none has been exercised against a live server:
  - importing from Active Directory;
  - the deferred re-checks that follow an install time-out, including the question to the server about an install that is still running, and a connection that drops in the middle of one; the refusal of a planted working folder, on real junctions;
  - the stale-password guard actually halting a run, including how well `Test-AuthFailure` recognises the wording the domain controllers really use - a formulation it does not match simply means the guard stays quiet;
  - holding a KB back, end to end, as far as the server skipping it;
  - the patch window, end to end: the timed start, the scan-before-next hand-over, and restoring a saved plan — including the rescan a restored scan plan performs. The dialog itself has been driven by a script (reordering, unticking, a bad time refused) and the prompts have been read from screenshots, but neither through a real window. The prompts' default buttons are not covered by the tests;
  - the wider pending-reboot check. The scan now reports a reboot from `Component Based Servicing\RebootPending` and `WindowsUpdate\Auto Update\RebootRequired` as well as the update agent's flag. That code runs on the server, so the tests cannot reach it: a server patched by hand is the case to watch the first time;
  - the pre-flight blocking an install. Its 8 GB free-space threshold is an estimate for cumulative updates, not a measured figure for this estate: a server that normally runs closer to the line will start being blocked where it used to install.


## License

MIT — see [LICENSE](LICENSE).
