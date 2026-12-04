/**
 * osTicket for Webship Workspace: a platform plugin and a provider of the tracker family.
 *
 * What the package carries is placed by the installer from the manifest: the builder and the tool in the sites
 * folders, their functions and argparse under core/scripts/plugins/osticket/ (with the PHP scripts the builder runs with
 * osTicket's own code in the web container: its installer's and the site's, and the first feature of a site), and its
 * AI items (ai/ in this package) in the folder of their kind.
 *
 * What register() adds: the tickets of an osTicket site this workspace builds as work items
 * (@webship.co/workspace-tracker): the OSTICKET menu on the project rows, the list of a department, one ticket with its
 * thread, analyze, do the work with the workspace's AI CLI on a branch, and, with writes on, an internal note, a
 * status, an assignee and a new ticket, each a person's click after a preview. osTicket's own API can only create
 * tickets, so the tracker works through the site's tool as the person's own agent account: only the sites this
 * workspace builds. And what the assistant is told.
 *
 * Everything the dashboard is asked for goes through `api`; this package requires nothing from the dashboard's own
 * files, so it can be installed from npm and removed without a trace.
 */

import type { PluginApi } from '@webship.co/workspace-plugin-api';
import { registerTracker } from '@webship.co/workspace-tracker';

import { osticketTracker } from './lib/tracker';

export { osticketTracker };

/** The plugin's name: a site is a php project in containers that the plugin claims, and the core's tools call its functions under it. */
export const PLATFORM = 'osticket';

/** The commands the installer places in every sites folder. */
export const COMMANDS = ['cmd-osticket-project.sh', 'cmd-tools-osticket-cli.sh'];

/** The agents the installer places in the AI Agents folder. */
export const AGENTS = ['osticket-site-builder', 'osticket-tester', 'osticket-ticket-worker'];

/** The skill the installer places in the AI Skills folder (a folder each, with its SKILL.md). */
export const SKILLS = ['osticket-scenarios'];

/** The slash command the installer places in the AI Commands folder. */
export const AI_COMMANDS = ['osticket-test'];

/** The prompts the installer places in the AI Prompts folder: each a whole launch command for a new session. */
export const PROMPTS = ['osticket-build-and-test', 'osticket-ticket-to-branch'];

/** What the assistant is told about osTicket sites in this workspace (the issues are told by the tracker). */
export function assistantContext(): string {
  return [
    'osTicket (a plugin, @webship.co/workspace-osticket), the open-source helpdesk ticket system: a site is built with',
    '`bash cmd-osticket-project.sh <name> --install --add-users --sample-content` from a sites folder (dev, test, sandboxes, demos):',
    'osTicket v1.18.5, the release the plugin pins (its commit c0cb19a46003 checked), fetched from github.com/osTicket/osTicket and put in place by osTicket\'s own `manage.php deploy`, on the Workspace\'s php stack (Apache, PHP 8.4, MariaDB 11.4),',
    'on DDEV at https://<name>.ddev.site (the staff panel at /scp/), or with `--runtime docker`, `podman` or `kubernetes` at the address the runtime gives it.',
    'It is installed by osTicket\'s own installer from an answers file only the owner reads, removed after, and its setup/ folder goes. Its attachments live in its database.',
    'The builder asks for 768 MB of free memory before it starts.',
    '`--install` makes the workspace account the helpdesk\'s administrator (osTicket refuses the names admin, admins, username and osticket); without it the site is left at osTicket\'s installer (/setup/).',
    '`--add-users` adds the default accounts, logging in with their usernames: the agents owner (administrator, every department), developer (Support and Maintenance) and viewer (Support, osTicket\'s View only role, which still allows internal notes), and the client requester of the portal;',
    '`--sample-content` adds six tickets in Support, Maintenance and Sales, with an assignee, replies, an internal note and the statuses Open, Resolved and Closed.',
    '`bash cmd-tools-osticket-cli.sh <name>` says what the site is, its counts and its tickets;',
    '`--sample-content` adds the sample tickets later, `--tidy` removes the tickets a stopped test run left ("Webship test …"), `--add-users` gives the default accounts back their values and `--cancel-users` keeps them from logging in, `--upgrade` brings the site to the pinned release,',
    'and `--connect <agent>` points the dashboard\'s osTicket at the site as that agent (its password in the plugin\'s settings, never shown).',
    'The dashboard\'s osTicket tracker works ONLY the sites this workspace builds: osTicket\'s own API can only create tickets, so it runs the site\'s tool as the person\'s own agent account; its comment is an internal note, never mailed to the client.',
    'A client sees its own tickets on the portal and never the internal notes; an agent sees the departments it has access to, and osTicket answers others with "Access denied".',
    '`bash cmd-tools-testing.sh <name>` sets up webship-js with the osTicket step pack; `--run` runs the suite.',
    `For osTicket sites hand over to the agent \`${AGENTS[0]}\`, for testing one to \`${AGENTS[1]}\`, for working a ticket to \`${AGENTS[2]}\`.`,
    `The plugin also places the skill ${SKILLS.map((a) => `\`${a}\``).join(', ')} (the step pack's phrases, by area) in ai-skills/,`,
    `the command ${AI_COMMANDS.map((a) => `\`/${a} <site>\``).join(', ')} in ai-commands/ and the prompts ${PROMPTS.map((a) => `\`${a}\``).join(' and ')} in ai-prompts/.`,
    'Never run osTicket\'s tools on the host for a project; removing the project removes its database and its files too.',
  ].join(' ');
}

export function register(api: PluginApi): void {
  registerTracker(api, osticketTracker(api));
  if (typeof api.addAssistantContext === 'function') api.addAssistantContext(assistantContext);
}
