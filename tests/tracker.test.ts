import test, { after } from 'node:test';
import assert from 'node:assert';
import fs from 'fs';
import os from 'os';
import path from 'path';

import { answerOf, itemOf, ITEM_RE, osticketTracker, personOf, SITE_RE, stateClassOf } from '../src/lib/tracker';

// Recorded from an osTicket v1.18.5 site built with --install --add-users --sample-content, through the plugin's
// osticket-site.php as the agent developer (who works Support and Maintenance, not Sales): who, its departments, the
// agents of Support, the open tickets of Support, ticket 622912 with its thread (the client's message, the developer's
// reply, the owner's internal note, the client's second message), and ticket 419214 of Sales, which osTicket refuses it.
const PKG = fs.existsSync(path.join(__dirname, '..', 'package.json')) ? path.join(__dirname, '..') : path.join(__dirname, '..', '..');
const FIX = path.join(PKG, 'tests', 'fixtures', 'tracker');
const fixture = (f: string) => fs.readFileSync(path.join(FIX, `${f}.json`), 'utf8').trim();
const made: string[] = [];
after(() => { for (const d of made) fs.rmSync(d, { recursive: true, force: true }); });

const PASSWORD = 'not-a-real-password-1';
const SCOPE = { id: 'Support', name: 'Support', web: 'https://helpdesk.ddev.site/scp/tickets.php' };

/** A workspace root with the site's tool in dev/, as the plugin installs it. */
function root(): string {
  const r = fs.mkdtempSync(path.join(os.tmpdir(), 'ost-root-'));
  made.push(r);
  fs.mkdirSync(path.join(r, 'dev'));
  fs.writeFileSync(path.join(r, 'dev', 'cmd-tools-osticket-cli.sh'), '#!/usr/bin/env bash\n');
  return r;
}

interface Call { cmd: string; args: string[]; cwd: string; verb: string; input: any; inputMode: number }

/** The answer the recorded site gives to a call of the tool. */
function recorded(c: Call): string {
  switch (c.verb) {
    case 'who': return fixture('who');
    case 'departments': return fixture('departments');
    case 'agents': return fixture('agents-support');
    case 'tickets': return fixture('tickets-support-open');
    case 'ticket': return c.input.number === '622912' ? fixture('ticket-622912') : fixture('refused-419214');
    case 'note': case 'status': return JSON.stringify({ ok: true, number: c.input.number });
    case 'assign': return JSON.stringify({ ok: true, number: c.input.number, assignee: { name: 'Owner Test', username: c.input.to } });
    case 'create': return JSON.stringify({ ok: true, number: '700001' });
  }
  return JSON.stringify({ ok: false, error: `no verb ${c.verb}` });
}

function provider(settings?: Record<string, unknown>, answer: (c: Call) => string = recorded) {
  const r = root();
  const calls: Call[] = [];
  const api: any = {
    name: 'osticket',
    settings: { read: () => settings || { site: 'dev/helpdesk', url: 'https://helpdesk.ddev.site', username: 'developer', password: PASSWORD, default_scope: 'Support' }, file: 'core/config/plugin.osticket.settings.yml' },
    lib: {
      ROOT: r,
      run: async (cmd: string, args: string[], cwd: string) => {
        const file = args[args.indexOf('--input') + 1];
        const c: Call = { cmd, args, cwd, verb: args[args.indexOf('--work') + 1], input: JSON.parse(fs.readFileSync(file, 'utf8')), inputMode: fs.statSync(file).mode & 0o777 };
        calls.push(c);
        // What the tool prints: ddev's lines, then the site's one line of JSON.
        return { ok: true, code: 0, stdout: `Starting…\r\n${answer(c)}\n`, stderr: '' };
      },
      cliError: (s: string) => s,
    },
  };
  return { p: osticketTracker(api), calls, root: r };
}

test('numbers, sites, statuses, people and the tool\'s answer', () => {
  assert.strictEqual(ITEM_RE.exec('#622912')![1], '622912');
  assert.ok(!ITEM_RE.test('62 29'));
  assert.ok(SITE_RE.test('dev/helpdesk'));
  assert.ok(!SITE_RE.test('../etc/helpdesk') && !SITE_RE.test('dev/../x') && !SITE_RE.test('/dev/helpdesk'));
  assert.strictEqual(stateClassOf('open', false), 'open');
  assert.strictEqual(stateClassOf('open', true), 'doing');
  assert.strictEqual(stateClassOf('closed', true), 'done');
  assert.deepStrictEqual(personOf({ name: 'Requester Test', standing: 'outside' }), { name: 'Requester Test', association: 'outside' });
  assert.deepStrictEqual(personOf({ name: 'Web Master', standing: 'owner' }), { name: 'Web Master', association: 'owner' });
  assert.deepStrictEqual(personOf(null), { name: 'unknown', association: 'unknown' });
  assert.deepStrictEqual(answerOf('noise\r\n{"ok":true,"a":1}\n'), { ok: true, a: 1 });
  assert.strictEqual(answerOf('Failed to execute\n'), null);
  const t = JSON.parse(fixture('tickets-support-open')).tickets[0];
  const item = itemOf(t, 'https://helpdesk.ddev.site');
  assert.strictEqual(item.id, '622912');
  assert.strictEqual(item.url, 'https://helpdesk.ddev.site/scp/tickets.php?number=622912');
  assert.strictEqual(item.stateClass, 'doing');
  assert.deepStrictEqual(item.assignees, ['Developer Test']);
});

test('not ready without a site of this workspace, or without an agent', () => {
  assert.match(provider({ url: 'https://x', username: 'developer', password: PASSWORD }).p.ready(), /only create tickets/);
  assert.match(provider({ site: 'dev/helpdesk', url: 'https://x', username: 'developer', password: 'CHANGE_ME' }).p.ready(), /no agent/);
  assert.strictEqual(provider().p.ready(), '');
});

test('every call runs the site\'s tool, with the agent and its password in a 0600 file, never on the command line', async () => {
  const { p, calls, root: r } = provider();
  const items = await p.list(SCOPE, { view: 'open', limit: 20 } as any);
  assert.ok(items.length >= 2);
  const c = calls[0];
  assert.strictEqual(c.cmd, 'bash');
  assert.strictEqual(c.args[0], path.join(r, 'dev', 'cmd-tools-osticket-cli.sh'));
  assert.deepStrictEqual(c.args.slice(1, 4), ['helpdesk', '--work', 'tickets']);
  assert.strictEqual(c.cwd, path.join(r, 'dev'));
  assert.strictEqual(c.inputMode, 0o600);
  assert.strictEqual(c.input.username, 'developer');
  assert.strictEqual(c.input.password, PASSWORD);
  assert.strictEqual(c.input.department, 'Support');
  assert.ok(!c.args.join(' ').includes(PASSWORD), 'no password on the command line');
  assert.ok(!fs.existsSync(c.args[c.args.indexOf('--input') + 1]), 'the input file is gone after the call');
});

test('the views: mine, assigned by name, and a search', async () => {
  const { p, calls } = provider();
  await p.list(SCOPE, { view: 'mine', limit: 10 } as any);
  assert.strictEqual(calls[0].input.view, 'mine');
  await p.list(SCOPE, { view: 'assigned', who: 'Owner Test', limit: 10 } as any);
  assert.strictEqual(calls.find((c) => c.verb === 'tickets' && c.input.view === 'assigned')!.input.who, 'owner');
  await assert.rejects(p.list(SCOPE, { view: 'assigned', who: 'nobody', limit: 10 } as any), /not an agent of Support/);
  await p.list(SCOPE, { view: 'query', text: ' login ', limit: 10 } as any);
  assert.strictEqual(calls.filter((c) => c.verb === 'tickets').pop()!.input.text, 'login');
});

test('one ticket: the client\'s message, the thread with the internal note marked, each author\'s standing', async () => {
  const { p } = provider();
  const t = await p.get(SCOPE, '622912');
  assert.strictEqual(t.title, 'The login page does not keep the user name');
  assert.match(t.body, /After a wrong password/);
  assert.deepStrictEqual(t.author, { name: 'Requester Test', association: 'outside' });
  assert.deepStrictEqual(t.lastEditor, { name: 'Owner Test', association: 'owner' });
  assert.deepStrictEqual(t.comments.map((c) => [c.author.name, c.author.association, c.body.split(')')[0]]), [
    ['Developer Test', 'member', '(reply'], ['Owner Test', 'owner', '(internal note'], ['Requester Test', 'outside', 'It happens in every browser.']]);
});

test('osTicket\'s refusal, and a ticket of another department, are errors', async () => {
  const { p } = provider();
  await assert.rejects(p.get(SCOPE, '419214'), /osTicket refused: #419214 is not a ticket this agent can open/);
  await assert.rejects(p.get({ ...SCOPE, id: 'Maintenance' }, '622912'), /not a ticket of Maintenance/);
});

test('writes: a comment is an internal note, a status, an assignee, a new ticket', async () => {
  const { p, calls } = provider();
  assert.deepStrictEqual(await p.comment!(SCOPE, '#622912', 'Looked at it.'), { ok: true, error: '', url: 'https://helpdesk.ddev.site/scp/tickets.php?number=622912' });
  const note = calls.find((c) => c.verb === 'note')!;
  assert.strictEqual(note.input.text, 'Looked at it.');
  assert.ok(!calls.some((c) => c.verb === 'reply'), 'never a reply mailed to the client');
  const tr = await p.transitions!(SCOPE, '622912');
  assert.deepStrictEqual(tr.map((x) => x.id), ['status:Resolved', 'status:Closed']);
  assert.strictEqual((await p.transition!(SCOPE, '622912', 'status:Resolved')).ok, true);
  assert.strictEqual(calls.find((c) => c.verb === 'status')!.input.status, 'Resolved');
  assert.strictEqual((await p.transition!(SCOPE, '622912', 'status:Deleted')).ok, false);
  assert.strictEqual((await p.assign!(SCOPE, '622912', 'owner')).ok, true);
  assert.strictEqual(calls.find((c) => c.verb === 'assign')!.input.to, 'owner');
  assert.match((await p.assign!(SCOPE, '622912', 'somebody')).error, /not an agent of Support/);
  const made = await p.create!(SCOPE, { title: 'Webship test', body: 'From the tracker.' });
  assert.deepStrictEqual(made, { ok: true, error: '', url: 'https://helpdesk.ddev.site/scp/tickets.php?number=700001', id: '700001' });
  assert.deepStrictEqual(calls.find((c) => c.verb === 'create')!.input.department, 'Support');
});

test('a refused write comes back as osTicket said it', async () => {
  const { p } = provider(undefined, (c) => (c.verb === 'ticket' ? fixture('ticket-622912') : JSON.stringify({ ok: false, error: 'osTicket does not let this agent do that on #622912 (ticket.close)' })));
  const r = await p.transition!(SCOPE, '622912', 'status:Closed');
  assert.strictEqual(r.ok, false);
  assert.match(r.error, /ticket\.close/);
});

test('the scopes are the agent\'s departments; the account its name', async () => {
  const { p } = provider();
  assert.deepStrictEqual((await p.scopes!()).map((s) => s.id), ['Maintenance', 'Support']);
  assert.strictEqual(await p.account!(), 'Developer Test');
});
