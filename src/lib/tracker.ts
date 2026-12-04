/**
 * osTicket, as a provider of the tracker family (@webship.co/workspace-tracker): the tickets of a department of an
 * osTicket site THIS WORKSPACE BUILDS, as the person's own staff account. osTicket's own API can only create tickets,
 * so the provider works through the site's tool (cmd-tools-osticket-cli.sh <site> --work <verb> --input <file>), which
 * runs the plugin's osticket-site.php with osTicket's own code in the site's web container. The input (the agent's
 * username and password, and what to do) is a JSON file only this user reads, removed once read; no password is ever
 * on a command line. osTicket checks the password on every call, and refuses what the agent may not see or do as it
 * does on its pages. A site this workspace did not build cannot be worked: it has no such tool.
 *
 * A scope is a department, by its name ("Support"); an item is a ticket, by its number ("622912"), the same on the
 * whole site.
 *
 * Reads: the open tickets of the department the agent may see, mine (assigned to the agent), assigned to someone, and a
 * search (the subject, or the number); one ticket with its thread: the client's messages, the agents' replies and the
 * internal notes. An item's state is its status (Open, Resolved, Closed by default).
 *
 * Standing: an administrator of the helpdesk is an owner, another agent a member, a client (who may be anyone who
 * writes in) outside, so the base keeps a client's ticket analyze-only unless a person confirms by name.
 *
 * Writes, which the base offers only with writes on, each after a person's click: a comment is an INTERNAL NOTE (seen
 * by the agents only, never mailed to the client), a status, an assignee, and a new ticket in the department.
 */

import crypto from 'crypto';
import fs from 'fs';
import os from 'os';
import path from 'path';
import type { PluginApi } from '@webship.co/workspace-plugin-api';
import type { Person, TrackerItem, TrackerItemFull, TrackerProvider, TrackerScope, WriteResult } from '@webship.co/workspace-tracker';

/** A ticket: its number, with or without "#". */
export const ITEM_RE = /^#?([0-9A-Za-z][0-9A-Za-z-]{0,19})$/;
/** A department's name, as a scope. */
const NAME_RE = /^[^\u0000-\u001f\u007f]{1,128}$/;
/** A site of this workspace: its folder and its project ("dev/helpdesk"). */
export const SITE_RE = /^([a-z0-9][a-z0-9_-]*)\/([a-z0-9][a-z0-9-]{0,39})$/;
/** How long the agent, a department's people are kept before they are asked again. */
const KEEP_MS = 5 * 60 * 1000;
/** osTicket's statuses a person sets a ticket to (its default ones: the archived and deleted are not set from here). */
const STATUSES = ['Open', 'Resolved', 'Closed'];

const configured = (v: unknown) => { const s = String(v == null ? '' : v).trim(); return s && s !== 'CHANGE_ME' ? s : ''; };

/** How a ticket's status reads: an open ticket that someone is assigned to is work going on; closed is done. */
export function stateClassOf(state: unknown, assigned: boolean): TrackerItem['stateClass'] {
  const s = String(state || '').toLowerCase();
  if (!s) return undefined;
  if (s !== 'open') return 'done';
  return assigned ? 'doing' : 'open';
}

/** A person of the site's answer, as the base reads one. */
export function personOf(p: any): Person {
  if (!p || !p.name) return { name: 'unknown', association: 'unknown' };
  const s = String(p.standing || '');
  return { name: String(p.name), association: s === 'owner' || s === 'member' || s === 'outside' ? s : 'unknown' };
}

/** A ticket of the site's answer, as the base reads an item. */
export function itemOf(t: any, base: string): TrackerItem {
  const assignee = t && t.assignee && t.assignee.name ? String(t.assignee.name) : '';
  return {
    id: String(t.number),
    title: String(t.subject || ''),
    url: `${base}/scp/tickets.php?number=${encodeURIComponent(String(t.number))}`,
    state: String(t.status || ''),
    stateClass: stateClassOf(t.state, !!assignee),
    assignees: assignee ? [assignee] : [],
    labels: t.topic ? [String(t.topic)] : [],
    ...(t.department ? { column: String(t.department) } : {}),
    updated: t.updated ? String(t.updated).replace(/\+00:00$/, 'Z') : undefined,
  };
}

/** The last line of JSON of the tool's answer: what the site said. */
export function answerOf(stdout: string): any | null {
  const lines = String(stdout || '').replace(/\r/g, '').split('\n').map((l) => l.trim()).filter((l) => l.startsWith('{'));
  for (let i = lines.length - 1; i >= 0; i--) {
    try { return JSON.parse(lines[i]); } catch (_) { /* the next one up */ }
  }
  return null;
}

export function osticketTracker(api: PluginApi): TrackerProvider {
  const lib = api.lib;
  const settings = () => api.settings.read() || {};
  const site = () => configured(settings().site);
  const base = () => configured(settings().url).replace(/\/+$/, '');
  const username = () => configured(settings().username);
  const password = () => configured(settings().password);

  // Who is asking: the site and the agent, so that what is kept follows a change of either.
  const asker = () => crypto.createHash('sha1').update(`${site()}\n${username()}\n${password()}`).digest('hex').slice(0, 12);

  /** One call of the site's tool: the input in a file only this user reads, which the tool removes (and this, after). */
  async function work(verb: string, payload: Record<string, unknown> = {}): Promise<any> {
    const m = SITE_RE.exec(site());
    if (!m) throw new Error(`no site of this workspace in ${api.settings.file} (site: <folder>/<project>, set by the site's tool --connect)`);
    const [, folder, project] = m;
    const tool = path.join(lib.ROOT, folder, 'cmd-tools-osticket-cli.sh');
    if (!fs.existsSync(tool)) throw new Error(`${folder}/cmd-tools-osticket-cli.sh is not there: is the osTicket plugin installed for ${folder}?`);
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ws-osticket-'));
    const input = path.join(dir, 'input.json');
    try {
      fs.writeFileSync(input, JSON.stringify({ ...payload, username: username(), password: password() }), { mode: 0o600 });
      const r = await lib.run('bash', [tool, project, '--work', verb, '--input', input], path.join(lib.ROOT, folder), { timeoutMs: 90 * 1000, env: process.env });
      const data = answerOf(String(r.stdout || ''));
      if (!data) throw new Error(`osTicket did not answer ${verb}${r.stderr ? `: ${lib.cliError(String(r.stderr))}` : ''}`);
      if (data.ok === false) throw new Error(`osTicket refused: ${String(data.error || 'no reason given').slice(0, 300)}`);
      return data;
    } finally { fs.rmSync(dir, { recursive: true, force: true }); }
  }

  const kept = new Map<string, { at: number; value: unknown }>();
  async function keep<T>(what: string, make: () => Promise<T>): Promise<T> {
    const key = `${asker()}:${what}`;
    const hit = kept.get(key);
    if (hit && Date.now() - hit.at < KEEP_MS) return hit.value as T;
    const value = await make();
    kept.set(key, { at: Date.now(), value });
    return value;
  }
  const me = () => keep('me', async () => (await work('who')).agent as { name: string; username: string });
  const agentsOf = (scope: TrackerScope) => keep(`agents:${scope.id}`, async () => ((await work('agents', { department: scope.id })).agents || []) as any[]);

  const ticketUrl = (id: string) => `${base()}/scp/tickets.php?number=${encodeURIComponent(String(id).replace(/^#/, ''))}`;
  const failed = (e: unknown): WriteResult => ({ ok: false, error: String((e as Error).message || e) });
  const number = (id: string) => {
    const m = ITEM_RE.exec(String(id || '').trim());
    if (!m) throw new Error(`not a ticket: ${id}`);
    return m[1];
  };
  /** The ticket behind an id, checked to be in the scope's department. */
  async function ticketIn(scope: TrackerScope, id: string): Promise<any> {
    const t = (await work('ticket', { number: number(id) })).ticket;
    if (!t || String(t.department) !== scope.id) throw new Error(`#${number(id)} is not a ticket of ${scope.id}`);
    return t;
  }

  return {
    id: api.name,
    title: 'osTicket',
    label: 'OSTICKET',
    noun: { one: 'ticket', many: 'tickets' },
    capabilities: {
      views: ['open', 'mine', 'assigned', 'query'],
      comment: true, worklog: false, transition: true, labels: false, assign: true, create: true,
      request: 'none',
    },
    idPattern: ITEM_RE,
    tokenVariables: ['OSTICKET_PASSWORD'],
    secret: () => password(),
    ready: () => (!site() ? `no site of this workspace in ${api.settings.file} (site): osTicket's API can only create tickets, so the tracker works the sites this workspace builds (the site's tool: --connect <agent>)`
      : !username() || !password() ? `no agent in ${api.settings.file} (username, password: the site's tool --connect <agent>)` : ''),
    // A workspace project has no department of its own: it remembers one, or the default is used.
    scopeOf: () => null,
    parseScope: (text) => {
      const t = String(text || '').trim();
      return NAME_RE.test(t) && site() ? { id: t, name: t, web: `${base()}/scp/tickets.php` } : null;
    },
    urlOf: (_scope, id) => ticketUrl(id),
    account: async () => { try { return (await me()).name; } catch (_) { return ''; } },
    // The departments the agent works in.
    scopes: async () => ((await work('departments')).departments || [])
      .filter((d: string) => NAME_RE.test(d)).map((d: string) => ({ id: d, name: d, web: `${base()}/scp/tickets.php` })),

    list: async (scope, q) => {
      const limit = Math.max(1, Math.min(q.limit, 100));
      const payload: Record<string, unknown> = { department: scope.id, limit, view: q.view };
      if (q.view === 'assigned') {
        if (!q.who) return [];
        const w = q.who.trim();
        if (w.toLowerCase() === 'me') payload.who = 'me';
        else {
          const found = (await agentsOf(scope)).find((a) => String(a.username).toLowerCase() === w.toLowerCase() || String(a.name).toLowerCase() === w.toLowerCase());
          if (!found) throw new Error(`${q.who} is not an agent of ${scope.id}`);
          payload.who = found.username;
        }
      }
      if (q.view === 'query') payload.text = String(q.text || '').trim();
      if (!['open', 'mine', 'assigned', 'query'].includes(String(q.view))) payload.view = 'open';
      return ((await work('tickets', payload)).tickets || []).map((t: any) => itemOf(t, base()));
    },

    get: async (scope, id) => {
      const t = await ticketIn(scope, id);
      const entries = (Array.isArray(t.entries) ? t.entries : []) as any[];
      const first = entries.find((e) => e.type === 'message');
      const rest = entries.filter((e) => e !== first && String(e.body || '').trim());
      const lastAgent = entries.slice().reverse().find((e) => e.author && e.author.kind === 'agent');
      const full: TrackerItemFull = {
        ...itemOf(t, base()),
        body: String(first && first.body || ''),
        author: personOf(t.user || (first && first.author)),
        ...(lastAgent ? { lastEditor: personOf(lastAgent.author) } : {}),
        comments: rest.map((e) => ({
          author: personOf(e.author),
          body: `${e.type === 'note' ? '(internal note) ' : e.type === 'reply' ? '(reply) ' : ''}${String(e.body || '').trim()}`,
          at: String(e.created || '').replace(/\+00:00$/, 'Z'),
        })),
      };
      return full;
    },

    // A comment is an internal note: the agents see it, the client is not mailed.
    comment: async (scope, id, markdown) => {
      try {
        const t = await ticketIn(scope, id);
        await work('note', { number: t.number, text: String(markdown || ''), title: 'From the Webship Workspace' });
        return { ok: true, error: '', url: ticketUrl(t.number) };
      } catch (e) { return failed(e); }
    },
    transitions: async (scope, id) => {
      const t = await ticketIn(scope, id);
      return STATUSES.filter((s) => s.toLowerCase() !== String(t.status || '').toLowerCase()).map((s) => ({ id: `status:${s}`, name: s }));
    },
    transition: async (scope, id, to) => {
      try {
        const m = /^status:([A-Za-z]+)$/.exec(String(to));
        if (!m || !STATUSES.includes(m[1])) return { ok: false, error: `not a status of osTicket: ${to}` };
        const t = await ticketIn(scope, id);
        await work('status', { number: t.number, status: m[1] });
        return { ok: true, error: '', url: ticketUrl(t.number) };
      } catch (e) { return failed(e); }
    },
    assign: async (scope, id, who) => {
      try {
        const t = await ticketIn(scope, id);
        const w = who.trim();
        let to = 'me';
        if (w.toLowerCase() !== 'me') {
          const found = (await agentsOf(scope)).find((a) => String(a.username).toLowerCase() === w.toLowerCase() || String(a.name).toLowerCase() === w.toLowerCase());
          if (!found) throw new Error(`${who} is not an agent of ${scope.id}`);
          to = found.username;
        }
        await work('assign', { number: t.number, to });
        return { ok: true, error: '', url: ticketUrl(t.number) };
      } catch (e) { return failed(e); }
    },
    create: async (scope, item) => {
      try {
        const r = await work('create', { department: scope.id, subject: String(item.title || ''), body: String(item.body || item.title || '') });
        const n = String(r.number || '');
        return n ? { ok: true, error: '', url: ticketUrl(n), id: n } : { ok: false, error: 'osTicket made no ticket (its answer had no number)' };
      } catch (e) { return failed(e); }
    },
  };
}
