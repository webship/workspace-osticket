---
name: osticket-scenarios
description: Write webship-js scenarios for an osTicket site (the open-source helpdesk ticket system) of the Webship Workspace from phrases that exist — the osTicket step pack's steps by area (logging in and out on the staff panel and the portal and a refused login, test content, the portal's new ticket, one ticket with its replies, internal notes, status, assignee and department, the queues, a client's tickets and the search, and what an agent or a client may not see or do), the sample tickets they read, and the traps found on real sites. Use when writing or fixing an osTicket scenario.
---

# osticket-scenarios

Scenarios for a site built with the osTicket plugin (`bash cmd-osticket-project.sh <site> --install --add-users
--sample-content`) in a container-based workspace (DDEV by default), tested with webship-js and
`@webship-js/osticket-steps` once `bash cmd-tools-testing.sh <site>` set the project up. Every phrase below exists in
the pack or in webship-js; a scenario names no platform.

## Accounts

- `Given I am a logged in user with the "developer" user`. The agents log in on the staff panel: `owner` (the
  helpdesk's administrator, every department), `developer` (Support and Maintenance, not Sales), `viewer` (Support,
  osTicket's View only role). The client `requester` logs in on the portal. `Given I am not logged in` is a visitor.
- The site logs in with the user name (`developer`), and shows an agent's first name ("Welcome, Developer.") and a
  client's full name ("Requester Test").
- The accounts are made by the build (`cmd-tools-osticket-cli.sh <site> --add-users`); a suite never creates or deletes
  one, and never writes a password: it logs in by the handle.

## Phrases by area

| Area | Steps |
| --- | --- |
| Session | `I am a logged in user with the "developer" user`, `I log in with the "requester" user`, `I log in as "nobody" with the password "…"`, `I log in to the portal as "…" with the password "…"`, `the login should be refused with "Access denied"`, `I am not logged in`, `I log out`, `I should be logged in as "Developer Test"` (or the handle), `I should not be logged in` |
| Refusals | `I should be refused with "Access denied"`, `I should be refused the ticket "…"`, `I should not be able to reply to the ticket` |
| Test content | `there is a ticket "Webship test …"` (`from the "requester" user`, `in the department "Maintenance"`; it goes after the scenario), `there is no ticket "Webship test …"` |
| The portal | `I open a new ticket "Webship test …"` (`in the help topic "…"`, `as "Name" from "address"` for a guest, `with the message "…"`; it goes after the scenario), `the ticket should be opened` |
| One ticket | `I open the ticket "…"`, `I reply "…" to the ticket`, `I post the internal note "…" on the ticket`, `I set the status of the ticket to "Resolved"`, `I assign the ticket to "Developer Test"`, `I transfer the ticket to the department "Maintenance"`, `the status of the ticket should be "…"`, `the department of the ticket should be "…"`, `the ticket should be assigned to "…"` (`should not be assigned`), `the ticket should show the reply "…" by "…"` (`the internal note`, `the message`), `the ticket should not show "…"` |
| Lists | `I open the open tickets`, `I open the closed tickets`, `I open the tickets assigned to me`, `I search for "…"`, `the ticket list should show "…"` (`should not show`), `the ticket list should be empty` |

## The sample content

`--sample-content` adds, in Support: "The login page does not keep the user name" (the requester's, open, assigned to
the developer, with the developer's reply "Reproduced on the test site." and the owner's internal note "The session
cookie is set too late."), "Exported reports have no date" (the requester's, open, unassigned), "Attachments larger
than 2 MB fail" (resolved), "A theme of another colour" (the requester's, closed); in Maintenance "The upload error page
has no way back" (Owner Test's, assigned to the developer); in Sales "The release checklist of the site" (a sales
contact's, assigned to the owner). osTicket's installer adds its own "osTicket Installed!". A suite reads them and never
changes them.

## Traps found on real sites

- A reply stays in the thread: change only a ticket the scenario made (`there is a ticket "Webship test …"`), which
  goes after it (osTicket's Delete Ticket); `bash cmd-tools-osticket-cli.sh <site> --tidy` removes what a stopped run
  left.
- A reply by an agent assigns the ticket to that agent when nobody has it.
- A reply is mailed to the client; an internal note is the agents' only: the client's page never shows it.
- osTicket's View only role has no Post Reply, no status and no assign, but still has Post Internal Note.
- An agent is refused a department it has no access to ("Access denied"); a client a ticket that is not its own
  ("Unknown or invalid ticket ID.").
- The open queue leaves out a resolved or closed ticket; the closed queue lists it.
- The search finds what osTicket's cron indexed: search the sample tickets, not a ticket made a moment ago.
- osTicket locks an account after several failed logins: refuse the login of an account the next scenarios do not use.

## Whole features

`examples/` holds three features that pass on a site built with `--install --add-users --sample-content`: the session
(`session.feature`), a ticket worked on the staff panel (`ticket.feature`) and what each account may see and do
(`permissions.feature`).

## The book

For any automated functional testing in this work (a Gherkin feature, a step definition, choosing a
step, a test run and its failures), read the book *Automated Functional Testing Recipes* first.

- **Where.** Use the first that exists: `.claude/automated-functional-testing-recipes/` in the project,
  `~/.claude/automated-functional-testing-recipes/` (installed by webship/webship-js-ai-agent,
  webship/webship-js-skills or webship/ai-agents), or
  https://github.com/webship/webship-js-ai-agent/tree/2.0.x/automated-functional-testing-recipes
- **How.** Its `README.md` first, then the chapter that matches the task (one file per chapter,
  named by its subject), not the single complete file.
- **Which wins.** The installed webship-js package and the step pack are the source of truth for
  step phrasing. When they differ from the book, follow them and say so.
- **For a site.** Start with `ch10-authentication-authorization.md` (logins, refusals and what each role may do),
  `ch07-waiting-dynamic-content.md` (waiting on the app's own signals) and `ch26-testing-cms-applications.md`
  (content made and removed, roles, a workflow across roles).
