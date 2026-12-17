# @webship.co/workspace-osticket

<!-- links:start -->
**Links:** [npm](https://www.npmjs.com/package/@webship.co/workspace-osticket) · [GitHub](https://github.com/webship/workspace-osticket) · [Issues](https://github.com/webship/workspace-osticket/issues) · [Releases](https://github.com/webship/workspace-osticket/releases) · [Docs](https://webship.co/docs/webship-workspace/1.0.x/plugins/osticket) · [Webship Workspace](https://webship.co/docs/webship-workspace/1.0.x)
<!-- links:end -->

osTicket, the open-source helpdesk ticket system, for the [Webship Workspace](https://github.com/webship/workspace), a
container-based workspace (DDEV by default). The plugin brings:

- **a builder**, `cmd-osticket-project.sh`: a real osTicket site, v1.18.5 at the commit the plugin pins
  (`c0cb19a46003`), put in place by osTicket's own deploy and installed by osTicket's own installer, on the Workspace's
  php stack (Apache, PHP 8.4) and the project's own MariaDB, with the workspace account as the helpdesk's
  administrator, the default agents in their departments and a client of the portal, and sample tickets;
- **a tool**, `cmd-tools-osticket-cli.sh`: what a site is, its counts and its tickets, the default accounts, the sample
  tickets, a clean-up after a stopped test run, the pinned release again, and the dashboard's connection;
- **the step pack** [`@webship-js/osticket-steps`](https://github.com/webship/osticket-steps) wired into the
  workspace's testing setup, with a first feature for a site;
- **the tickets as work items** of the tracker family
  ([`@webship.co/workspace-tracker`](https://github.com/webship/workspace-tracker)), **for the sites this workspace
  builds only**: the OSTICKET menu on a project row lists them, reads one with its thread, analyzes it, and lets the
  workspace's AI CLI work it on a branch, with a person in charge;
- **AI items** in their folders: three agents, a skill, a command and two prompts.

## Install

From the workspace's root, the same four steps as Settings → Plugins:

```bash
bash core/scripts/plugins.sh --require @webship.co/workspace-osticket
bash core/scripts/plugins.sh --activate osticket --with-needs
bash core/scripts/plugins.sh --install osticket --with-needs
bash core/scripts/plugins.sh --configure osticket
```

Or the same steps with the core's command line, from the workspace: `webship-workspace plugin require osticket --with-needs`, then `plugin activate`, `plugin install` (and `plugin configure`) with the same name.

## What it needs

- A sites folder: one of the `dev`, `test`, `sandboxes` or `demos` plugins. The commands are placed there.
- The AI folders `ai-agents`, `ai-skills`, `ai-commands` and `ai-prompts`, where its AI items land.
- A container runtime: DDEV (the default), Docker Compose, Podman or Kubernetes (`--runtime`). Lando and Docksal are
  not proven for it yet: asked for one, the builder says so and changes nothing.
- A fetch of osTicket's code from github.com with each build, and memory: the builder asks for 768 MB free before it
  starts (`free -m`).

## Build a site

```bash
cd ~/workspace/dev                             # or test, sandboxes, demos
bash cmd-osticket-project.sh helpdesk --install --add-users --sample-content
```

- **The code.** osTicket's code comes from github.com/osTicket/osTicket: the release tag v1.18.5, fetched shallow (with
  retries; a fetch that stalls is given up and tried again) and checked to be the commit the plugin pins
  (`c0cb19a46003b4891ee56e54bb01b0ae83a2938d`) before anything is deployed. Another release is refused.
- **The deploy.** osTicket's own `manage.php deploy --setup` puts it in `web/` and writes its version from the tag.
- **The project.** On DDEV it is a php project (Apache and PHP 8.4) on the project's own MariaDB 11.4, at
  `https://helpdesk.ddev.site`, the staff panel at `/scp/`. Apache hands osTicket the addresses it uses with a path
  after a script (`ajax.php/…`, `api/http.php/…`).
- **`--install`** runs osTicket's own installer (its `Installer` class, in the web container) from an answers file only
  you can read, which is removed once read. The workspace account becomes the helpdesk's administrator; osTicket
  refuses the names admin, admins, username and osticket, and the builder says so before it changes anything. Then
  osTicket's `setup/` folder goes, `include/ost-config.php` is made read-only, and osTicket's auto cron is turned on.
  Its cron, among its tasks, brings the search index up to date with new tickets.
- **Without `--install`** the site is left at osTicket's own installer, `/setup/`, for a person to fill in.
- **`--add-users`** makes the default accounts (below) and **`--sample-content`** the sample tickets; osTicket's cron
  then runs once, so the search finds them.

A project of the same name is deleted first, with its database and its files. osTicket keeps the files of tickets in
its database (its default), so the row's Backup and Import carry them. The site's own values are in `osticket/env` of
the project and osTicket's in `web/include/ost-config.php`; only their owner can read the first, and neither is ever
printed.

The accounts and the sample tickets are made by the plugin's site script (`osticket/osticket-site.php`) with osTicket's
own code and classes in the web container: the passwords come on the script's input, never on a command line.

### On Docker Compose, Podman and Kubernetes

```bash
bash cmd-osticket-project.sh helpdesk --install --add-users --sample-content --runtime docker   # or podman, kubernetes
```

The builder works through the Workspace's runtime layer there, and the site is the same: osTicket v1.18.5 on the php
stack (Apache and PHP 8.4) and the project's own MariaDB 11.4, the same accounts and sample tickets, at the address the
runtime gives it (`http://127.0.0.1:<port>`, or the node's address and a NodePort on Kubernetes). The stack's Mailpit
catches its mail.

### The default accounts

| Account | Name | Kind | Departments and role |
| --- | --- | --- | --- |
| `owner` | Owner Test | agent | The helpdesk's administrator; Support, Maintenance and Sales with All Access |
| `developer` | Developer Test | agent | Support and Maintenance with Expanded Access; not Sales |
| `viewer` | Viewer Test | agent | Support with View only |
| `requester` | Requester Test | client | A client of the portal: opens tickets, sees and answers its own |

The agents log in on the staff panel, the client on the portal, each with its username and the password of the
workspace's other default lists. osTicket's own View only role has no Post Reply, no status and no assign, but still
allows internal notes.

### The sample content

Six tickets: in Support "The login page does not keep the user name" (the requester's, open, assigned to the
developer, with the developer's reply and the owner's internal note), "Exported reports have no date" (open,
unassigned), "Attachments larger than 2 MB fail" (resolved) and "A theme of another colour" (closed); in Maintenance
"The upload error page has no way back" (assigned to the developer); in Sales "The release checklist of the site"
(assigned to the owner). osTicket's installer adds its own "osTicket Installed!".

## The tool

```bash
bash cmd-tools-osticket-cli.sh helpdesk                         # what the site is: release, address, counts, tickets
bash cmd-tools-osticket-cli.sh helpdesk --add-users             # the default accounts, their passwords, departments and roles back
bash cmd-tools-osticket-cli.sh helpdesk --cancel-users          # keep them from logging in (agents inactive, the client locked)
bash cmd-tools-osticket-cli.sh helpdesk --sample-content        # the sample tickets, when they are not there
bash cmd-tools-osticket-cli.sh helpdesk --tidy                  # remove what a stopped test run left
bash cmd-tools-osticket-cli.sh helpdesk --upgrade               # the pinned release again, osTicket's own upgrader after
bash cmd-tools-osticket-cli.sh helpdesk --connect developer     # the dashboard works this site's tickets as developer
```

`--tidy` deletes the tickets titled "Webship test …" with osTicket's own removal, and the users a test run's guest
tickets made (`webship.…@example.com`) once they have no ticket. `--work` and `--input` are the dashboard tracker's
own: see below.

## The tickets as work items

**Only the sites this workspace builds.** osTicket's own API can only create tickets: it cannot list, read, reply to or
change one. So the plugin's tracker works the tickets of an osTicket site this workspace built, through that site's tool
(`cmd-tools-osticket-cli.sh <site> --work <verb> --input <file>`), which runs the site script with osTicket's own code
in the site's web container, as the person's own agent account. The input (the agent's username and password, and what
to do) is a JSON file only you can read, removed once read: no password is ever on a command line. osTicket checks the
agent's password on every call, and refuses what the agent may not see or do as it does on its pages. A site of
someone else has no such tool, and the tracker cannot work it.

`bash cmd-tools-osticket-cli.sh <site> --connect <agent>` connects the dashboard. osTicket checks the agent first. Then
the site (`<folder>/<project>`), the agent's username and its password go into the plugin's settings, which only you
can read. A default account's or the workspace account's password is known to the tool; another agent's is typed, not
shown. Then the project rows of sites and code folders carry the **OSTICKET** menu once they have a department to work
against (`default_scope` as the department's name, `Support`, or one remembered from the list):

- **The list**: the open tickets of the department the agent may see, mine (assigned to the agent), assigned to
  someone, and a search of the subject or the number. A ticket's state is its status (Open, Resolved, Closed by
  default): open and assigned reads as work going on.
- **One ticket** (`#622912` or `622912`: a number the whole site shares): the client's message, its author with their
  standing, and the thread: the agents' replies, the internal notes (marked as such) and the client's further messages.
- **Analyze**: the AI CLI reads it and proposes a plan, with reading tools only.
- **Do the work**: the AI CLI works it on a new branch of the project (or a worktree), made from the default branch of
  the project's remote, in a screen session you watch. The ticket is saved as data, never as instructions.
- **Result**: the branch, its commits and the notes, the reviewer role, and the comment to post.
- With writes on (`allow_writes: true`), each your click after a preview:
  - a comment, which is an **internal note**: the agents see it, the client is not mailed;
  - a status (Open, Resolved, Closed);
  - an assignee (`me`, or an agent of the department, by username or name);
  - a new ticket in the department, the agent's own. osTicket lets only an agent with Users: Create make the user a
    new ticket is for.

  A reply to the client is a person's, on the staff panel.

**Who is inside.** An administrator of the helpdesk is an owner, another agent a member, a client (who may be anyone
who writes in) outside. A client's ticket is analyze only unless you confirm it by its author's name
(`outsider_items: refuse` refuses it), and each thread entry's author counts on their own.

**The last editor** is the agent of the ticket's newest reply or note.

**Credentials.** The agent's password travels in a file only you can read, never on a command line. Before anything
is posted, the text is checked for credentials: the ones the tracker family knows, and the password of the settings.

osTicket opens no pull request: push the branch and open its pull request from the project's forge menu (GITHUB,
GITLAB) when its remote is on a forge.

### Settings

`core/config/plugin.osticket.settings.yml` (Settings → Plugins → osTicket):

| Key | What it is |
| --- | --- |
| `site` | The site of this workspace the tracker works, as `<folder>/<project>` (`dev/helpdesk`): only a site this workspace builds |
| `url` | The site's address, for the links to its tickets, without a trailing slash |
| `username` | The username of the agent the dashboard reads (and, with writes on, writes) as |
| `password` | The password of that agent: osTicket checks it on every call. Never printed |
| `allow_writes` | Internal notes, statuses, assignees and new tickets to osTicket; `false` by default |
| `max_agents` | Author sessions at once |
| `default_scope` | The department a workspace project works against when it remembers none: its name, `Support` |
| `scopes` | The departments (their names) the list may be switched to; empty is any department the agent works in |
| `work_in` | `branch` (a new branch in the project) or `worktree` (outside the workspace folders) |
| `sandbox` | `required` (the AI CLI's sandbox, and no session without it) or `off` (a person's choice) |
| `network_domains` | The domains the sandbox allows (the project's package registries) |
| `allow_web` | Web fetch and web search in the author session |
| `comments_from` | The thread entries a saved ticket keeps: `members` (the agents' replies and notes), `all` (the clients' messages too), `none` |
| `outsider_items` | A client's ticket: `analyze` (work it only after a confirmation by name) or `refuse` |

## Testing a site

```bash
bash cmd-tools-testing.sh helpdesk                       # webship-js, the step pack, the users registry, a first feature
bash cmd-tools-testing.sh helpdesk --run
```

The testing setup adds `@webship-js/osticket-steps` to the project, its step definitions to `cucumber.js`, the
managing agent (`owner`, which makes and removes the test content in a browser session of its own through the site's
own pages), the department of the steps (`Support`), the users registry (the agents `owner`, `developer` and `viewer`,
the client `requester`, each logging in with its username), and `tests/features/site.feature`. The suite leaves the
site as it found it.

## AI items

| Kind | Item | What it is for |
| --- | --- | --- |
| Agent | `osticket-site-builder` | Build, look after and remove osTicket sites |
| Agent | `osticket-tester` | Test a site with the step pack: look at the screens first, write scenarios, run, read |
| Agent | `osticket-ticket-worker` | Work a ticket on a branch, the writes left to a person |
| Skill | `osticket-scenarios` | The pack's phrases by area, the traps found on real sites, whole features |
| Command | `/osticket-test <site>` | Set the testing stack up, run the suite, report |
| Prompt | `osticket-build-and-test` | Build a site and prove it with its first feature |
| Prompt | `osticket-ticket-to-branch` | Work a ticket on a branch |

## Sponsor

Webship-js, its step packs, Webship Workspace and its plugins are free and open source. If they help your team, please [sponsor Webship](https://webship.co/sponsor). Sponsorship keeps them working with every new release of the platforms they test.

## Users and roles

The accounts the plugin makes on a site, the ones a scenario signs in as, each with a real role of osTicket (the build makes them with its own tools).

| User | Role in osTicket | What they can do |
| --- | --- | --- |
| `owner` | agent, administrator | Helpdesk admin, all departments |
| `developer` | agent, Expanded Access | Works tickets of its departments |
| `viewer` | agent, View only | Reads tickets |
| `requester` | user (client portal) | Opens and follows own tickets |

Roles as osTicket documents them: https://docs.osticket.com/en/latest/Admin/Agents/Roles.html

## License

ISC (see `LICENSE`). osTicket itself is GPL-2.0: the plugin fetches osTicket's own code at its release and carries none
of it.

## Languages

The strings this plugin draws are in `i18n/en.json`, written from the sources by the core's extractor, and translated in `i18n/ar.json`, which the manifest's `translations` ships. On a dashboard drawn in Arabic the plugin's menus, pages and settings labels are in Arabic; an older dashboard shows the English text.

After changing a text a person reads, run `WORKSPACE_APP=<core>/core/workspace-app npm run i18n` and add its translation to each catalog: `npm test` fails on a string that is not in the catalogs.

The words for its items can be the owner's: `labels` (`item`, `items`) in its settings, each one string or one per language (`item: { en: request, ar: … }`); empty keeps the provider's words.
