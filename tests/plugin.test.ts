import test, { after } from 'node:test';
import assert from 'node:assert';
import fs from 'fs';
import path from 'path';
import os from 'os';
import { spawnSync } from 'child_process';

import { assistantContext, PLATFORM, COMMANDS, AGENTS, SKILLS, AI_COMMANDS, PROMPTS } from '../src/index';

// Compiled, these tests run from dist/tests, so the package root is one folder further up.
const PKG = fs.existsSync(path.join(__dirname, '..', 'package.json')) ? path.join(__dirname, '..') : path.join(__dirname, '..', '..');
const read = (f: string) => fs.readFileSync(path.join(PKG, f), 'utf8');
const pkg = JSON.parse(read('package.json'));
const manifest = pkg.workspacePlugin;
const FUN = read('scripts/functions/fun-osticket.sh');
const SITE = read('scripts/osticket-site.php');
const INSTALL = read('scripts/osticket-install.php');
const FUNCTIONS = path.join(PKG, 'scripts/functions/fun-osticket.sh');
const made: string[] = [];
after(() => { for (const d of made) fs.rmSync(d, { recursive: true, force: true }); });

/** A function of the builder's functions file, as written. */
const fn = (name: string) => FUN.slice(FUN.indexOf(`function ${name}()`), FUN.indexOf('\n}\n', FUN.indexOf(`function ${name}()`)) + 2);
/** A function of the site script, as written. */
const php = (name: string) => {
  const start = SITE.indexOf(`function ${name}(`);
  assert.ok(start > 0, `the site script has ${name}()`);
  return SITE.slice(start, SITE.indexOf('\n}\n', start) + 2);
};
/** A folder of its own for a test, removed after. */
const folder = () => { const d = fs.mkdtempSync(path.join(os.tmpdir(), 'osticket-')); made.push(d); return d; };
/** Run bash with the builder's functions sourced. */
const bash = (script: string, cwd: string, env: NodeJS.ProcessEnv = {}) => {
  const r = spawnSync('bash', ['-c', `source "${FUNCTIONS}"\n${script}`], { cwd, encoding: 'utf8', env: { ...process.env, ...env } });
  return { status: r.status, out: (r.stdout || '') + (r.stderr || '') };
};

test('the manifest names the platform, and every file it names ships', () => {
  assert.strictEqual(manifest.name, PLATFORM);
  const named = [...manifest.commands.files, ...manifest.scripts.functions, ...manifest.scripts.args, ...manifest.scripts.machine,
    ...manifest.ai.agents, ...manifest.ai.skills, ...manifest.ai.commands, ...manifest.ai.prompts, ...manifest.features, manifest.settingsTemplate, manifest.labels];
  for (const f of named) assert.ok(fs.existsSync(path.join(PKG, f)), `${f} is in the package`);
  for (const f of named) assert.ok(pkg.files.includes(f.split('/')[0]), `${f} is published with the package`);
  assert.deepStrictEqual(manifest.commands.files.map((f: string) => path.basename(f)), COMMANDS);
  assert.deepStrictEqual(manifest.ai.agents.map((f: string) => path.basename(f, '.md')), AGENTS);
  assert.deepStrictEqual(manifest.ai.skills.map((f: string) => path.basename(f)), SKILLS);
  assert.deepStrictEqual(manifest.ai.commands.map((f: string) => path.basename(f, '.md')), AI_COMMANDS);
  assert.deepStrictEqual(manifest.ai.prompts.map((f: string) => path.basename(f, '.md')), PROMPTS);
  assert.deepStrictEqual(manifest.commands.types, ['sites'], 'the commands go to sites folders only');
  assert.deepStrictEqual(manifest.typeActions, { osticket: ['sites', 'code'] }, 'the OSTICKET menu on the rows of sites and code folders');
  assert.deepStrictEqual(manifest.scripts.machine.map((f: string) => path.basename(f)), ['osticket-site.php', 'osticket-install.php', 'site.feature']);
  assert.deepStrictEqual(manifest.features, ['features/osticket.feature', 'features/osticket-runtimes.feature']);
  assert.strictEqual(manifest.featuresSite, 'cmd-osticket-project.sh ci-osticket --install --add-users --sample-content --runtime docker', 'CI builds a site on Docker Compose for the features');
  assert.deepStrictEqual(pkg.dependencies, { '@webship.co/workspace-tracker': '^1.0.3' });
  assert.ok(manifest.summary.length <= 110, 'the catalogue line shows at most 110 characters');
});

test('every command finds the workspace by itself, names its folder, and sources its args from where the installer puts them', () => {
  for (const f of manifest.commands.files) {
    const src = read(f);
    assert.match(src, /^#!\/usr\/bin\/env bash/, `${f} is a bash script`);
    assert.match(src, /WORKSPACE_SCRIPTS="\$\{WORKSPACE_SCRIPTS:-\$\(cd "\$\(dirname "\$\{BASH_SOURCE\[0\]\}"\)\/\.\.\/core\/scripts" && pwd\)\}"/, `${f} locates the tooling from its own path`);
    assert.match(src, /workspace\.__WORKSPACE__\.settings\.yml/, `${f} loads the settings of the folder it is installed into`);
    assert.match(src, /source \$\{WORKSPACE_SCRIPTS\}\/plugins\/osticket\/args\/arg-[a-z-]+\.sh \|\| exit 1 ;/, `${f} reads its arguments from the plugin's args`);
    const last = src.trim().split('\n').pop() as string;
    assert.match(FUN, new RegExp(`^function ${last.replace(/ ;$/, '')}\\(\\)`, 'm'), `${f} ends by calling a function the plugin defines`);
  }
  assert.match(read('commands/cmd-osticket-project.sh'), /^# workspace-name: osTicket \(helpdesk tickets\)$/m, 'the builder carries the name the Build list shows');
  assert.doesNotMatch(read('commands/cmd-tools-osticket-cli.sh'), /^# workspace-name:/m, 'a tool is not a builder');
});

test('every shell script parses', () => {
  for (const f of [...manifest.commands.files, ...manifest.scripts.functions, ...manifest.scripts.args]) {
    const r = spawnSync('bash', ['-n', path.join(PKG, f)], { encoding: 'utf8' });
    assert.strictEqual(r.status, 0, `${f}: ${r.stderr}`);
  }
});

const PHP = spawnSync('php', ['--version'], { encoding: 'utf8' }).status === 0;

test('the PHP scripts parse', { skip: PHP ? false : 'no php on this machine (the workspace runs PHP in containers only); the CI runner has one' }, () => {
  for (const f of ['scripts/osticket-site.php', 'scripts/osticket-install.php']) {
    const r = spawnSync('php', ['-l', path.join(PKG, f)], { encoding: 'utf8' });
    assert.strictEqual(r.status, 0, r.stdout + r.stderr);
  }
});

test('the release is pinned: its tag fetched shallow with retries, and nothing deployed unless it is the pinned commit', () => {
  assert.match(FUN, /^readonly OSTICKET_RELEASE='v1\.18\.5';$/m);
  assert.match(FUN, /^readonly OSTICKET_COMMIT='c0cb19a46003b4891ee56e54bb01b0ae83a2938d';$/m);
  assert.match(FUN, /^readonly OSTICKET_REPOSITORY='https:\/\/github\.com\/osTicket\/osTicket\.git';$/m);
  const fetch = fn('osticket_fetch');
  assert.match(fetch, /timeout 300 git -c http\.lowSpeedLimit=1000 -c http\.lowSpeedTime=60 fetch -q --depth 1 origin tag "\$\{OSTICKET_RELEASE\}"/, 'a stalled fetch is given up and tried again');
  assert.match(fetch, /for i in 1 2 3 4 5 ; do/);
  assert.match(fetch, /if \[ "\$\(git rev-parse HEAD\)" != "\$\{OSTICKET_COMMIT\}" \] ; then/, 'the tag must be the pinned commit');
  const build = fn('osticket_build');
  assert.ok(build.indexOf('osticket_fetch') < build.indexOf('osticket_deploy --setup'), 'fetched and checked before it is deployed');
  assert.ok(build.indexOf('This plugin builds osTicket ${OSTICKET_RELEASE}, the release it pins') < build.indexOf('drop_database'), 'another release is refused before anything is changed');
});

test('osTicket\'s own deploy puts the code in web/ and writes its version from the tag', () => {
  const deploy = fn('osticket_deploy');
  assert.match(deploy, /php manage\.php deploy \$\{setup\} \/var\/www\/html\/\$\{OSTICKET_DOCROOT\}/);
  assert.match(deploy, /GIT_CONFIG_KEY_0=safe\.directory/, 'git in the container reads the project user\'s source folder');
  assert.match(deploy, /define\('THIS_VERSION', '\$\{OSTICKET_RELEASE\}'\)/, 'the version osTicket\'s deploy writes is checked');
});

test('osTicket\'s own installer, from a 0600 answers file removed after; then setup/ goes and the config is made read-only', () => {
  const run = (answer: string) => {
    const dir = folder();
    fs.mkdirSync(path.join(dir, 'osticket'));
    fs.mkdirSync(path.join(dir, 'web', 'setup'), { recursive: true });
    fs.mkdirSync(path.join(dir, 'web', 'include'), { recursive: true });
    fs.writeFileSync(path.join(dir, 'web', 'include', 'ost-config.php'), '<?php\n', { mode: 0o666 });
    const script = [
      'account_name=webmaster ; account_pass="The.Secret-9" ; account_mail=webmaster@example.com',
      // osTicket's installer in the web container: what it was asked, and the answers file as it found it.
      `osticket_exec() { printf '%s' "$1" > asked.txt ; stat -c %a osticket/answers.json > mode.txt ; cp osticket/answers.json seen.json ; echo '${answer}' ; }`,
      'osticket_install https://site.test ; echo "install: $?"',
      '[ -e osticket/answers.json ] && echo "answers: left" || echo "answers: gone"',
      '[ -e web/setup ] && echo "setup/: there" || echo "setup/: gone"',
      'echo "config: $(stat -c %a web/include/ost-config.php)"',
    ].join('\n');
    const r = bash(script, dir);
    return { dir, out: r.out };
  };
  const done = run('\x1b[0mosTicket v1.18.5 is installed.\r');
  assert.match(done.out, /^install: 0$/m);
  assert.match(done.out, /^answers: gone$/m);
  assert.match(done.out, /^setup\/: gone$/m);
  assert.match(done.out, /^config: 644$/m);
  assert.doesNotMatch(done.out, /The\.Secret-9/, 'the password is never printed');
  assert.strictEqual(fs.readFileSync(path.join(done.dir, 'mode.txt'), 'utf8').trim(), '600', 'the answers file is readable by its owner only');
  const asked = fs.readFileSync(path.join(done.dir, 'asked.txt'), 'utf8');
  assert.strictEqual(asked, 'php /var/www/html/osticket/osticket-install.php /var/www/html/web /var/www/html/osticket/answers.json');
  assert.doesNotMatch(asked, /Secret/, 'no password on the command line');
  const answers = JSON.parse(fs.readFileSync(path.join(done.dir, 'seen.json'), 'utf8'));
  assert.deepStrictEqual([answers.username, answers.passwd, answers.admin_email, answers.helpdesk_url, answers.dbhost], ['webmaster', 'The.Secret-9', 'webmaster@example.com', 'https://site.test/', 'db']);
  const failed = run('passwd: Password too short');
  assert.match(failed.out, /^install: 1$/m);
  assert.match(failed.out, /osTicket's installer did not complete \(exit status 0\):/);
  assert.doesNotMatch(failed.out, /Password too short/, 'a line of the installer about the password is not repeated');
  assert.match(failed.out, /^answers: gone$/m, 'the answers go even when the install fails');
  assert.match(failed.out, /^setup\/: there$/m, 'an installer that did not complete keeps setup/');
});

test('the installer\'s script: CLI only, a 0600 answers file it removes once read, osTicket\'s own Installer', () => {
  assert.match(INSTALL, /if \(PHP_SAPI !== 'cli'\) \{ exit\(1\); \}/);
  assert.match(INSTALL, /\(fileperms\(\$answersFile\) & 0077\) !== 0/, 'an answers file others can read is refused (and removed)');
  const read1 = INSTALL.indexOf('file_get_contents($answersFile)');
  const gone = INSTALL.indexOf('@unlink($answersFile);', read1);
  assert.ok(read1 > 0 && gone > read1 && gone - read1 < 80, 'removed right after it is read');
  assert.match(INSTALL, /\$installer = new Installer\("\$root\/include\/ost-config\.php"\);/);
  assert.match(INSTALL, /\$ok = \$installer->install\(\$vars\);/);
  assert.match(INSTALL, /osTicket is installed already: nothing done\./, 'once');
});

test('the build refuses what osTicket would, and the runtimes it is not proven on, before anything is changed', () => {
  assert.match(read('scripts/args/arg-osticket.sh'), /choices=\['ddev', 'docker', 'podman', 'kubernetes'\]/);
  const build = fn('osticket_build');
  const removed = build.indexOf('drop_database');
  assert.match(build, /case "\$\{runtime\}" in\n\s+ddev\|docker\|podman\|kubernetes\) ;;/);
  for (const what of ['case "${runtime}" in', 'declare -f rt_claim', 'osticket_free_memory', '(admin|admins|username|osticket)', '--add-users needs --install', '--sample-content needs --add-users']) {
    assert.ok(build.indexOf(what) > 0 && build.indexOf(what) < removed, `${what}: before anything is removed`);
  }
  assert.match(FUN, /^readonly OSTICKET_MEMORY_MB=768;$/m);
  assert.match(FUN, /^readonly OSTICKET_PHP='8\.4';$/m);
  assert.match(FUN, /^readonly OSTICKET_DATABASE='mariadb:11\.4';$/m);
  assert.match(build, /ddev config --project-type=php --docroot=\$\{OSTICKET_DOCROOT\} --php-version=\$\{OSTICKET_PHP\} --webserver-type=apache-fpm/, 'Apache hands osTicket its paths after a script (ajax.php/…)');
  assert.ok(build.indexOf('base_url="$(osticket_url)"') > build.indexOf('osticket_write_config'), 'the address is read once the runtime has given the project its port');
  assert.match(fn('osticket_write_config'), /\( cd "\$\{project_path\}" && rt_claim osticket \) \|\| return 1 ;/, 'elsewhere the plugin claims the project');
});

test('the functions carry the names the core\'s tools look for, and the default accounts', () => {
  for (const name of ['set_osticket_users', 'add_osticket_users', 'cancel_osticket_users', 'testing_configure_osticket', 'osticket_build', 'osticket_cli_tool', 'osticket_connect', 'osticket_work', 'osticket_upgrade']) {
    assert.match(FUN, new RegExp(`^function ${name}\\(\\) \\{`, 'm'), `${name} is defined`);
  }
  assert.match(FUN, /users=\(owner developer viewer requester\);/);
  assert.match(fn('osticket_site'), /osticket_exec "php \/var\/www\/html\/\$\{OSTICKET_FILES\}\/osticket-site\.php \$1 \/var\/www\/html\/\$\{OSTICKET_DOCROOT\}"/, 'the site script in the web container, on osTicket\'s code');
  assert.doesNotMatch(FUN, /ddev stop -y/, 'ddev stop takes no -y');
  const r = bash('set_osticket_users ; osticket_json_accounts', folder());
  const accounts = JSON.parse(r.out.trim().split('\n').pop() as string);
  assert.deepStrictEqual(accounts.accounts.map((a: any) => [a.login, a.role, a.first, a.last, a.email]), [
    ['owner', 'owner', 'Owner', 'Test', 'owner@example.com'], ['developer', 'developer', 'Developer', 'Test', 'developer@example.com'],
    ['viewer', 'viewer', 'Viewer', 'Test', 'viewer@example.com'], ['requester', 'requester', 'Requester', 'Test', 'requester@example.com']]);
  assert.deepStrictEqual([accounts.department, accounts.other_department, accounts.private_department], ['Support', 'Maintenance', 'Sales']);
  const sample = JSON.parse(bash('osticket_json_sample', folder()).out.trim());
  assert.strictEqual(sample.tickets.length, 6);
  assert.deepStrictEqual([...new Set(sample.tickets.map((t: any) => t.department))], ['Support', 'Maintenance', 'Sales']);
});

test('--connect: the agent checked by osTicket first; its password into the 0600 settings, never printed or on a command line', () => {
  const dir = folder();
  const settings = path.join(dir, 'plugin.osticket.settings.yml');
  fs.writeFileSync(settings, read('config/plugin.osticket.settings.yml'));
  const script = (answer: string) => [
    `WORKSPACE_CONFIG="${dir}" ; doc_name=dev ; PROJECT_NAME=helpdesk ; account_name=webmaster ; account_pass=x`,
    'osticket_url() { echo https://helpdesk.ddev.site ; }',
    `osticket_site() { cat > "${dir}/who-input.json" ; echo '${answer}' ; }`,
    'osticket_connect developer ; echo "connect: $?"',
  ].join('\n');
  const refused = bash(script('{"ok":false,"error":"no"}'), dir);
  assert.match(refused.out, /^connect: 1$/m);
  assert.match(refused.out, /does not know developer as an active agent with that password: nothing was changed/);
  assert.match(fs.readFileSync(settings, 'utf8'), /^password: CHANGE_ME$/m, 'a refused agent changes nothing');
  const ok = bash(script('{"ok":true,"agent":{}}'), dir);
  assert.match(ok.out, /^connect: 0$/m);
  assert.doesNotMatch(ok.out, /dD\.123123ddd/, 'the password is never printed');
  assert.strictEqual(JSON.parse(fs.readFileSync(path.join(dir, 'who-input.json'), 'utf8')).username, 'developer', 'osTicket is asked about the agent on the input');
  const text = fs.readFileSync(settings, 'utf8');
  assert.match(text, /^site: "dev\/helpdesk"$/m);
  assert.match(text, /^url: https:\/\/helpdesk\.ddev\.site$/m);
  assert.match(text, /^username: developer$/m);
  assert.match(text, /^password: "dD\.123123ddd"$/m);
  assert.match(text, /^default_scope: "Support"$/m);
  assert.strictEqual(fs.statSync(settings).mode & 0o777, 0o600);
  const connect = fn('osticket_connect');
  assert.match(connect, /OSTICKET_NEW_PASSWORD="\$\{password\}" python3/, 'the password reaches the settings writer in its environment only');
  assert.match(connect, /read -r -s -p/, 'another agent\'s password is typed, not shown');
});

test('--work: one of the tracker\'s verbs, its input a 0600 file removed once read; another file or verb is refused', () => {
  const dir = folder();
  const run = (verb: string, mode: number) => {
    const input = path.join(dir, `in-${verb}-${mode}.json`);
    fs.writeFileSync(input, '{"username":"developer","password":"p"}');
    fs.chmodSync(input, mode);
    const r = bash(`osticket_site() { echo "verb $1: $(cat)" ; }\nosticket_work ${verb} "${input}" ; echo "work: $?"`, dir);
    return { out: r.out, left: fs.existsSync(input) };
  };
  const ok = run('tickets', 0o600);
  assert.match(ok.out, /^verb tickets: \{"username":"developer","password":"p"\}$/m, 'the input reaches the site script on its input');
  assert.match(ok.out, /^work: 0$/m);
  assert.strictEqual(ok.left, false, 'the input is removed once read');
  const open = run('tickets', 0o644);
  assert.match(open.out, /must be readable by its owner only/);
  assert.strictEqual(open.left, false);
  assert.match(run('accounts', 0o600).out, /--work takes who, departments, agents, tickets, ticket, reply, note, status, assign or create, not accounts\./, 'the site\'s own verbs are not the tracker\'s');
});

test('the site script: osTicket\'s own code and classes, its input on stdin, every agent checked by osTicket', () => {
  assert.match(SITE, /^if \(PHP_SAPI !== 'cli'\) \{ exit\(1\); \}$/m);
  assert.match(SITE, /^\$raw = stream_get_contents\(STDIN\);$/m, 'what it reads comes on its input');
  assert.match(SITE, /Bootstrap::loadConfig\(\);\nBootstrap::defineTables\(TABLE_PREFIX\);\nBootstrap::loadCode\(\);\nBootstrap::connect\(\);/, 'osTicket\'s own bootstrap');
  for (const verb of ['accounts', 'cancel', 'sample', 'counts', 'list', 'tidy', 'who', 'departments', 'agents', 'tickets', 'ticket', 'reply', 'note', 'status', 'assign', 'create']) {
    assert.match(SITE, new RegExp(`'${verb}' => '`), `the site script answers ${verb}`);
  }
  assert.match(php('agent_of'), /\$staff->check_passwd\(\$password, false\)/, 'osTicket checks the agent\'s password');
  assert.match(php('agent_of'), /!\$staff->isActive\(\)/, 'an inactive agent is refused');
  assert.match(php('ticket_for'), /\$t->checkStaffPerm\(\$staff\)/, 'a ticket the agent may not see is refused');
  assert.match(php('work_reply'), /Ticket::PERM_REPLY/);
  assert.match(php('work_assign'), /Ticket::PERM_ASSIGN/);
  assert.match(php('work_status'), /Ticket::PERM_CLOSE/);
  assert.match(php('work_create'), /User::PERM_CREATE/, 'a new ticket\'s user is made only by an agent osTicket lets make users');
  assert.match(php('save_agent'), /\$staff->cmp_passwd\(\$password\)/, 'a password is set only when it differs');
  assert.match(php('save_client'), /UserAccount::register\(/, 'osTicket\'s own client account');
  assert.match(php('tidy'), /'cdata__subject__startswith' => SITE_TEST_PREFIX/, 'only the tickets of a test run');
  assert.match(php('tidy'), /\$t->delete\(\)/, 'osTicket\'s own removal');
  assert.match(php('sample'), /there\./, 'once');
});

test('the assistant is told how to build, test and connect a site, and that the tracker works only the sites this workspace builds', () => {
  const told = assistantContext();
  for (const c of COMMANDS) assert.ok(told.includes(c), `the assistant is told about ${c}`);
  for (const a of AGENTS) assert.ok(told.includes(a), `the assistant is told about ${a}`);
  assert.match(told, /768 MB of free memory/);
  assert.match(told, /--connect <agent>/);
  assert.match(told, /ONLY the sites this workspace builds/);
  assert.match(told, /API can only create tickets/);
  assert.match(told, /internal note, never mailed to the client/);
  assert.match(told, /View only role, which still allows internal notes/);
  assert.match(told, /setup\/ folder goes/);
});

test('the docs say container-based, name only what ships, say the tracker is local only, and carry no personal value', () => {
  const docs = ['README.md', ...manifest.ai.agents, 'scripts/functions/fun-osticket.sh', 'config/plugin.osticket.settings.yml'];
  for (const f of docs) {
    const src = read(f);
    assert.doesNotMatch(src, /DDEV-only/i, `${f}: the workspace is container-based, DDEV by default`);
    assert.doesNotMatch(src, /\/home\/(?!YOUR_USER)[a-z]/, `${f} carries no personal path`);
    const mails = src.match(/[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[a-z]{2,}/g) || [];
    for (const m of mails) assert.match(m, /@example\.(com|org)$/, `${f}: ${m} is not an example address`);
  }
  const readme = read('README.md');
  for (const c of COMMANDS) assert.ok(readme.includes(c), `the README lists ${c}`);
  const keys = [...read('config/plugin.osticket.settings.yml').matchAll(/^([a-z_]+):/gm)].map((m) => m[1]);
  assert.ok(keys.length >= 14);
  for (const k of keys) assert.ok(readme.includes(`\`${k}\``), `the README describes the setting ${k}`);
  const flat = readme.replace(/\s+/g, ' ');
  assert.match(flat, /only the sites this workspace builds/i, 'the tracker works only the sites this workspace builds');
  assert.match(flat, /API can only create tickets/, 'and why');
  assert.match(flat, /v1\.18\.5/);
  assert.match(flat, /c0cb19a46003/);
  assert.match(read('config/settings.labels.yml'), /only a site this workspace builds/, 'the settings label says so too');
});
