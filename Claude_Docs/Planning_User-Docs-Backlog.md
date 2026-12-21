# aPePAS: User Docs Backlog

> **Stage: Planning.** Add one line per user-visible change when it's made. At the end of the project, `User_Docs/` is written from this list instead of re-reading the project history. Once an entry is covered in `User_Docs/`, delete it.

| Date | Change | User doc / section it affects |
|---|---|---|
| 2026-10-14 | Accounts now has a group menu between the category and its actions: Accounts, CPM tasks, Access and retrieval, Linked accounts, Dependent accounts, Discovered accounts. Groups with no actions for the system type (Dependent and Discovered on ISPSS) aren't shown. Action numbers changed | Interactive menu / Accounts actions |
| 2026-10-14 | `-Verbose` (or `-LogLevel VERBOSE`) on `Manage-Privilege.ps1` and `Invoke-AutomationWithCredential.ps1` writes every API call's request headers, response headers and response body to the log file (not the console). Credential headers show as `***` and password/SSH-key retrieval bodies are withheld. Log files get large on big lists | Troubleshooting / logging, parameter reference |
| 2026-10-14 | Onboard Discovered Account: give a DefaultPassword. A 14.6 PVWA fails the onboard with DAFWS005E without one, and the error now says so. The new account ID isn't returned; find it by username | Accounts / Discovered accounts |
| 2026-10-15 | CredentialSources.json: a profile's Params can have a Reason (CP and CCP; tokens {Profile}, {Category}, {Action}, {JobFile}, {JobDescription}, {Host}, {Date}) that shows in the PVWA audit when the driver retrieves the credential. A job file can carry a top-level Description. Needs the new aPeSecrets. | User-Guide: Credential sources |
| 2026-12-21 | The Session Summary at the end of the log lists each run once. It used to list most write actions twice and double the totals (interactive, CSV and automation runs alike). | Logging / Session Summary |
| 2026-10-15 | Export All has a new IncludePendingAccounts option (Self-Hosted, off by default) that also saves the Pending (discovered) accounts to Export_AccountsListDiscovered.csv. It needs Vault Admins or PVWAAccountsFeedAdmins rights | Custom / Export All |
