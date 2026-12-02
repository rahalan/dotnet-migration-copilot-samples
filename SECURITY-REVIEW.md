# Security assessment summary

Date: 2026-12-02

**Status: Partial assessment. No remediation performed.**

This document records the findings from the requested security assessment.
No application code, dependency versions, permissions, or deployed resources
were changed to address these findings. The only change in this commit is this
summary.

## Scope and completion

The assessment followed the
[security assessment plan](.github/modernize/assessment/engines/security/security-assessment-plan.md),
with the following exceptions: the blocked injection-category review was
completed directly, and the stalled file/path review was skipped at the user's
request.

- CWE review: 54 of 59 rules assessed; 5 FOUND, 49 NOT_FOUND.
- Skipped rules: CWE-22, CWE-23, CWE-36, CWE-434, and CWE-611. These remain PENDING,
  not NOT_FOUND.
- Dependency review: 45 declared NuGet dependencies assessed; one advisory found.
- Six findings are recorded below: five code-level findings and one dependency
  advisory.
- NOT_FOUND means no matching vulnerability was verified within the reviewed
  scope; it is not proof of absence.

## Findings

| # | Severity | File | Lines | Vulnerability | Confidence |
|---|----------|------|-------|---------------|------------|
| 1 | HIGH | [CoursesController.cs](ContosoUniversity/Controllers/CoursesController.cs) | 130, 170-175 | CWE-99: User-controlled image path permits deletion of other application files | 10/10 |
| 2 | HIGH | [packages.config](ContosoUniversity/packages.config) | 14 | CVE-2024-0056: Microsoft.Data.SqlClient 2.1.4 security feature bypass | 9/10 |
| 3 | HIGH | [notifications.js](ContosoUniversity/Scripts/notifications.js) | 80-84 | CWE-79: Unescaped notification HTML enables XSS for malicious queue writers | 9/10 |
| 4 | MEDIUM | [notifications.js](ContosoUniversity/Scripts/notifications.js) | 103-120 | CWE-835: Six notifications trigger an infinite loop, freezing the page | 10/10 |
| 5 | MEDIUM | [NotificationService.cs](ContosoUniversity/Services/NotificationService.cs) | 20-23 | CWE-732: New notification queues grant Everyone FullControl | 10/10 |
| 6 | MEDIUM | [CoursesController.cs](ContosoUniversity/Controllers/CoursesController.cs) | 54-62 | CWE-778: Rejected prohibited-extension uploads lack application security logging | 9/10 |

### 1. User-controlled file deletion

[CoursesController.Edit](ContosoUniversity/Controllers/CoursesController.cs)
model-binds `TeachingMaterialImagePath` at line 130. When an accepted image upload
is supplied, lines 170-175 map that request-supplied path and delete the selected
file without constraining it to the teaching-material upload directory. A path
such as `~/Web.config` selects another application resource. Deletion depends on
the application identity's filesystem permissions.

The create/edit actions can also persist a supplied image path without an upload;
the delete action later maps and deletes that path at lines 227-234. This finding
was established under CWE-99 in the injection review; it does not imply completion
of the skipped file/path category. No files were deleted during validation.

### 2. Vulnerable SqlClient dependency

[packages.config](ContosoUniversity/packages.config) declares
`Microsoft.Data.SqlClient` version `2.1.4` at line 14. The dependency assessment
tool matched it to
[CVE-2024-0056 / GHSA-98g6-xh36-x2p7](https://github.com/advisories/GHSA-98g6-xh36-x2p7),
a high-severity SQL data provider security feature bypass.

This confirms an affected dependency declaration, not exploitability in the
deployed application.

### 3. Notification HTML injection / XSS

[notifications.js](ContosoUniversity/Scripts/notifications.js) concatenates
notification fields into `innerHTML` at lines 80-84.
[NotificationService](ContosoUniversity/Services/NotificationService.cs)
consumes queue content at lines 74-76, and
[NotificationsController](ContosoUniversity/Controllers/NotificationsController.cs)
returns it to polling clients at lines 36-40.

A malicious writer with access to the queue can supply active HTML for a
polling user's application origin. The queue-creation ACL in finding 5 enables
unintended writers. Remote queue accessibility and deployed ACLs were not tested.
Normal HTTP form submissions remain subject to ASP.NET request validation.

A read-only Node VM harness using the actual script and DOM stubs verified that
benign markup reaches `innerHTML` unescaped. Browser script execution was not
tested.

### 4. Notification loop freezes the page

[NotificationSystem.limitNotifications](ContosoUniversity/Scripts/notifications.js)
loops synchronously while more than five notifications are displayed. Its removal
function only removes an element in a timer callback. At six notifications, the
loop blocks the event loop, preventing that callback from running.

[NotificationsController](ContosoUniversity/Controllers/NotificationsController.cs)
can return ten notifications per batch. A bounded Node VM harness using DOM/timer
stubs verified that five notifications return normally but six time out with no
removals.

### 5. Overbroad queue permissions

[NotificationService](ContosoUniversity/Services/NotificationService.cs) grants
`Everyone` `MessageQueueAccessRights.FullControl` when creating a queue at
lines 20-23. Accounts covered by that grant can manipulate notifications and
queue permissions, subject to queue accessibility. Existing deployed queue ACLs
were not inspected.

### 6. Missing upload-rejection security logging

[CoursesController.Create](ContosoUniversity/Controllers/CoursesController.cs)
rejects prohibited filename extensions at lines 54-62 by adding a model error and
returning a view, without recording an application security event. Repeated
upload probing therefore lacks an application-level rejection audit trail.
Host/proxy logging and external monitoring were not inspected.

## Limitations and retained evidence

- Dependency enumeration through `dotnet list package --format json` failed
  because `Microsoft.WebApplication.targets` was missing. Static declarations
  were used instead; transitive dependencies were not assessed.
- No live IIS, SQL Server, or MSMQ exploitation or integration testing was
  performed.
- Bundled third-party JavaScript received pattern screening, not an exhaustive
  audit. Third-party/native dependency internals were not inspected.
- Detailed CWE evidence is retained locally in the
  [category checklists](.github/modernize/assessment/engines/security/cweChecklist);
  dependency evidence is in the
  [CVE result](.github/modernize/assessment/engines/security/cve_assessment_result.json).
  Those generated assessment artifacts are git-ignored and are not included in
  this commit.

**Disposition: Findings documented only. No fixes or other remediation actions
taken.**
