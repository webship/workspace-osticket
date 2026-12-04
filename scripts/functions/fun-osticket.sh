#!/usr/bin/env bash

# osTicket for the Webship Workspace: build a site of osTicket (the open-source helpdesk ticket system) on the
# Workspace's php stack from osTicket's code at the release this plugin pins, put it in place with osTicket's own
# deploy (manage.php deploy --setup), install it with osTicket's own installer (from an answers file only you can read,
# removed after), make its default agents and client and its sample tickets, and wire its step pack into the testing
# setup.
#
# Placed by `plugins.sh --install osticket` in core/scripts/plugins/osticket/functions/, where bootstrap sources it
# after the core's own functions. Everything runs in containers, never on the host:
#   - DDEV (the default): a php project (Apache, PHP 8.4, MariaDB 11.4) with osTicket in web/, at
#     https://<name>.ddev.site; DDEV's mail catcher takes the site's mail.
#   - Docker Compose, Podman and Kubernetes (--runtime docker|podman|kubernetes), through the core's runtime layer: the
#     same php stack, at the address the runtime gives it (http://127.0.0.1:<port>, or the node's address on
#     Kubernetes); the stack's Mailpit takes the site's mail.
# Lando and Docksal are not proven yet: asked for one, the builder says so and changes nothing.
# osTicket's code comes from github.com/osTicket/osTicket: its release tag, fetched shallow with retries, checked to be
# the commit this plugin pins before anything is deployed. osTicket's deploy writes its version from that tag. Apache
# hands osTicket's addresses with a path after the script (ajax.php/…, api/http.php/…) to PHP as osTicket needs.
# osTicket's setup/ folder is removed once the installer has run. Attachments live in the database (osTicket's
# default), so the row's Backup and Import carry them.
# The site's accounts and content go through osTicket's own code in the web container (osticket-site.php): what it
# reads (accounts, passwords) comes on its input, never on a command line.
#
# The dashboard's tracker reads and writes the tickets of a site this Workspace builds only: osTicket's own API can
# only create tickets. It runs osticket-site.php through the tool (cmd-tools-osticket-cli.sh <site> --work …) as the
# person's own staff account, whose password is checked by osTicket first.
#
# The container tool has no project type for osTicket, so a site of this plugin is recognised by a file on DDEV
# (.ddev/config.osticket.yaml, written by the builder), and by the plugin's claim elsewhere.
# Four names are the ones the core's tools look for:
#   set_osticket_users          the default accounts                     (cmd-tools-add-users.sh <project> osticket)
#   add_osticket_users          make them, in their departments          (the same tool, and --add-users of the builder)
#   cancel_osticket_users       keep them from logging in                (cmd-tools-cancel-users.sh <project> osticket)
#   testing_configure_osticket  the step pack in the testing stack       (cmd-tools-testing.sh <project>)

# The step pack a site is tested with, and the release line it is required at.
readonly OSTICKET_STEPS_PACKAGE='@webship-js/osticket-steps';
readonly OSTICKET_STEPS_VERSION='^2.0.0';

# The release this plugin pins: its tag and the commit the tag must be.
readonly OSTICKET_RELEASE='v1.18.5';
readonly OSTICKET_COMMIT='c0cb19a46003b4891ee56e54bb01b0ae83a2938d';
readonly OSTICKET_REPOSITORY='https://github.com/osTicket/osTicket.git';

# The folder of a site with the plugin's scripts and the site's own values, the folder of osTicket's code at its tag,
# and the folder osTicket is deployed in (the site's document root).
readonly OSTICKET_FILES='osticket';
readonly OSTICKET_SOURCE='osticket-source';
readonly OSTICKET_DOCROOT='web';

# The department the default accounts work in, the second one the developer works too, and the one kept to the owner.
readonly OSTICKET_DEPARTMENT='Support';
readonly OSTICKET_OTHER_DEPARTMENT='Maintenance';
readonly OSTICKET_PRIVATE_DEPARTMENT='Sales';
# The helpdesk's name, as its pages show it.
readonly OSTICKET_TITLE='Webship helpdesk';

# The free memory a build asks for, in MB: Apache and PHP, beside MariaDB.
readonly OSTICKET_MEMORY_MB=768;

# The project's PHP and database: osTicket 1.18 asks for PHP 8.2 to 8.4 and MySQL 5.5 or later (mysqli).
readonly OSTICKET_PHP='8.4';
readonly OSTICKET_DATABASE='mariadb:11.4';

# The default accounts, the ones a scenario logs in as: three agents and a client. The owner administers the helpdesk
# and works every department; the developer works Support and Maintenance; the viewer sees Support with osTicket's View
# only role; the requester is a client of the portal. osTicket logs both kinds in by username, and shows an agent's
# first name in its header and a client's full name. Accounts are configuration, made once on the site; a test suite
# never creates or deletes one. The workspace account, osTicket's administrator made by its installer with --install,
# is not in this list.
function set_osticket_users() {
  users=(owner developer viewer requester);
  local user ;
  for user in "${users[@]}" ; do
    printf -v "user_${user}_name" '%s' "${user}" ;
    printf -v "user_${user}_mail" '%s' "${user}@example.com" ;
    printf -v "user_${user}_password" '%s' 'dD.123123ddd' ;
    printf -v "user_${user}_fullname" '%s' "${user^} Test" ;
    printf -v "user_${user}_role" '%s' "${user}" ;
  done
}

# The runtime of the project in this folder, or of a new build (--runtime, else the workspace's setting, else DDEV).
# A core without the runtime layer has DDEV only.
function osticket_runtime() {
  if declare -f runtime_of > /dev/null ; then runtime_of "$@" ; else echo 'ddev' ; fi
}

# The address of the site in this folder (or of a new build named PROJECT_NAME, on DDEV); on another runtime the one
# the runtime gives it.
function osticket_url() {
  if [ "$(osticket_runtime)" != 'ddev' ] && declare -f rt_url > /dev/null ; then rt_url ; return ; fi
  echo "https://${1:-${PROJECT_NAME}}.ddev.site" ;
}

# Is this folder an osTicket site of this plugin? On DDEV the builder leaves .ddev/config.osticket.yaml in it; on
# another runtime the project carries the plugin's claim.
function osticket_is_project() {
  local project_path="$1" ;
  [ -f "${project_path}/.ddev/config.osticket.yaml" ] && return 0 ;
  if declare -f rt_is_platform > /dev/null ; then rt_is_platform "${project_path}" osticket ; return $? ; fi
  return 1 ;
}

# Go to the project a tool was asked about, or say why not.
function osticket_enter_project() {
  local project_path="${WORKSPACE_ROOT}/${doc_name}/${PROJECT_NAME}";
  if [ ! -d "${project_path}" ] ; then
    echo "No project ${PROJECT_NAME} in ${WORKSPACE_ROOT}/${doc_name}." ;
    return 1 ;
  fi
  if ! osticket_is_project "${project_path}" ; then
    echo "${doc_name}/${PROJECT_NAME} is not an osTicket site of this plugin." ;
    return 1 ;
  fi
  osticket_refresh_files "${project_path}" || return 1 ;
  cd "${project_path}" || return 1 ;
}

# The site's copies of the plugin's scripts (osticket/), brought up to the installed plugin's, so a plugin updated with
# --install reaches the sites built before it. The site's own values (osticket/env) stay.
function osticket_refresh_files() {
  local project_path="$1" from="${WORKSPACE_SCRIPTS}/plugins/osticket" f ;
  [ -d "${project_path}/${OSTICKET_FILES}" ] || return 0 ;
  for f in osticket-site.php osticket-install.php ; do
    if [ -f "${from}/${f}" ] && ! cmp -s "${from}/${f}" "${project_path}/${OSTICKET_FILES}/${f}" ; then
      cp "${from}/${f}" "${project_path}/${OSTICKET_FILES}/${f}" || return 1 ;
    fi
  done
}

# A value of the site's own values (osticket/env), never printed by the tools: OSTICKET_RELEASE, OSTICKET_URL.
function osticket_setting() {
  sed -n "s/^$1=\\(.*\\)\$/\\1/p" "${2:-.}/${OSTICKET_FILES}/env" 2>/dev/null | head -n 1 ;
}

# The free memory of this machine, in MB (what the kernel says is available).
function osticket_free_memory() {
  awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo 2>/dev/null ;
}

# osTicket's code at its release tag, fetched shallow (with retries; a fetch that stalls is given up and tried again)
# into the project's osticket-source/, and checked to be the commit this plugin pins: nothing else is deployed.
function osticket_fetch() {
  local project_path="$1" ;
  mkdir -p "${project_path}/${OSTICKET_SOURCE}" || return 1 ;
  echo "Fetching osTicket ${OSTICKET_RELEASE} (${OSTICKET_COMMIT:0:12}) from ${OSTICKET_REPOSITORY}." ;
  (
    cd "${project_path}/${OSTICKET_SOURCE}" || exit 1 ;
    if [ ! -d .git ] ; then git init -q && git remote add origin "${OSTICKET_REPOSITORY}" || exit 1 ; fi
    local i ;
    for i in 1 2 3 4 5 ; do
      timeout 300 git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60 fetch -q --depth 1 origin tag "${OSTICKET_RELEASE}" < /dev/null && break ;
      [ "${i}" = 5 ] && { echo "osTicket could not be fetched from ${OSTICKET_REPOSITORY}." ; exit 1 ; } ;
      sleep 5 ;
    done
    git -c advice.detachedHead=false checkout -q "${OSTICKET_RELEASE}" || exit 1 ;
    if [ "$(git rev-parse HEAD)" != "${OSTICKET_COMMIT}" ] ; then
      echo "osTicket's tag ${OSTICKET_RELEASE} is not the commit this plugin pins (${OSTICKET_COMMIT}): nothing is deployed from it." ;
      exit 1 ;
    fi
  ) ;
}

# osTicket's own deploy (manage.php deploy) from its code into web/, in the web container: it writes osTicket's version
# from the tag; with --setup the installer comes too. include/ost-config.php is started from osTicket's sample.
function osticket_deploy() {
  local setup="${1:-}" ;
  # git in the container reads the source folder, which belongs to the project's user.
  osticket_exec_in "/var/www/html/${OSTICKET_SOURCE}" "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*' php manage.php deploy ${setup} /var/www/html/${OSTICKET_DOCROOT}" < /dev/null > /dev/null || {
    echo "osTicket's deploy (manage.php deploy) did not complete." ; return 1 ;
  } ;
  if ! grep -q "define('THIS_VERSION', '${OSTICKET_RELEASE}')" "${OSTICKET_DOCROOT}/bootstrap.php" 2>/dev/null ; then
    echo "osTicket's deploy did not write its version (${OSTICKET_RELEASE}) into web/bootstrap.php." ; return 1 ;
  fi
}

# Write the project's files: the plugin's scripts and, on DDEV, the claim (.ddev/config.osticket.yaml); on another
# runtime the plugin's claim.
function osticket_write_config() {
  local project_path="$1" runtime="${2:-ddev}" f ;
  local from="${WORKSPACE_SCRIPTS}/plugins/osticket" ;
  for f in osticket-site.php osticket-install.php ; do
    if [ ! -f "${from}/${f}" ] ; then
      echo "${f} is not in ${from}: install the plugin (plugins.sh --install osticket)." ;
      return 1 ;
    fi
  done
  mkdir -p "${project_path}/${OSTICKET_FILES}" || return 1 ;
  cp "${from}/osticket-site.php" "${from}/osticket-install.php" "${project_path}/${OSTICKET_FILES}/" || return 1 ;
  if [ "${runtime}" != 'ddev' ] ; then
    ( cd "${project_path}" && rt_claim osticket ) || return 1 ;
    return 0 ;
  fi
  cat > "${project_path}/.ddev/config.osticket.yaml" <<YAMLEOF
# osTicket in this project: its code at ${OSTICKET_RELEASE} in ../${OSTICKET_SOURCE}, deployed in ../${OSTICKET_DOCROOT},
# the site's own values in ../${OSTICKET_FILES}/env. Written by the osTicket builder of the workspace; build again rather
# than editing.
web_environment:
  - OSTICKET_RELEASE=${OSTICKET_RELEASE}
YAMLEOF
}

# The site's own values (osticket/env, which only you can read): its release and its address. osTicket keeps its
# database's values and its secret in its own include/ost-config.php.
function osticket_write_env() {
  local project_path="$1" base_url="$2" ;
  ( umask 077 && cat > "${project_path}/${OSTICKET_FILES}/env" <<ENVEOF
# The values of this osTicket site, made by the osTicket builder of the workspace; never printed.
OSTICKET_RELEASE=${OSTICKET_RELEASE}
OSTICKET_URL=${base_url}
ENVEOF
  ) ;
}

# Run a command line in the web container, in a folder of it; what is piped in reaches it.
function osticket_exec_in() {
  ddev exec "cd ${1} && ${2}" ;
}
function osticket_exec() {
  osticket_exec_in "/var/www/html/${OSTICKET_DOCROOT}" "$1" ;
}

# The answer of osTicket's staff login page, asked in the web container: 200 once the site is up.
function osticket_probe() {
  ddev exec "curl -s -o /dev/null -m 15 -w '%{http_code}' http://127.0.0.1/scp/login.php" < /dev/null 2>/dev/null | tr -d '\r' | tail -1 ;
}

# Wait until the site answers, in the project's folder: up to five minutes. Before its installer has run, osTicket
# answers its staff login page by sending the browser to its installer (302): that is osTicket answering too.
function osticket_wait() {
  local attempt code="" ;
  for attempt in $(seq 1 100) ; do
    code="$(osticket_probe)" ;
    { [ "${code}" = '200' ] || [ "${code}" = '302' ] ; } && return 0 ;
    sleep 3 ;
  done
  echo "osTicket did not answer (its staff login page: ${code:-none}); the end of the web server's log:" ;
  ddev logs --tail 40 < /dev/null 2>/dev/null ;
  return 1 ;
}

# Run a verb of osticket-site.php with osTicket's own code in the web container. A payload (accounts, passwords)
# travels on the input, never on a command line.
function osticket_site() {
  osticket_exec "php /var/www/html/${OSTICKET_FILES}/osticket-site.php $1 /var/www/html/${OSTICKET_DOCROOT}" ;
}

# osTicket's own cron (api/cron.php), once, in the web container: among its tasks the search index takes the tickets
# made since it last ran.
function osticket_cron() {
  osticket_exec "php api/cron.php" < /dev/null > /dev/null 2>&1 || echo "osTicket's cron did not run: its search finds a new ticket's subject once it has." ;
}

# The release the site runs, as osTicket's deploy wrote it (THIS_VERSION in the project's web/bootstrap.php).
function osticket_version() {
  sed -n "s/^define('THIS_VERSION', '\([^']*\)');.*/\1/p" \
    "${WORKSPACE_ROOT}/${doc_name}/${PROJECT_NAME}/${OSTICKET_DOCROOT}/bootstrap.php" 2>/dev/null | head -n 1 ;
}

# osTicket's own installer (setup/inc/class.installer.php, through osticket-install.php in the web container), from an
# answers file only you can read, which the installer's script removes once read (and the builder after it, in any
# case): the helpdesk's name and address, its support address, the workspace account as its administrator, the
# project's database. Then setup/ goes (osTicket warns while it is there) and include/ost-config.php is made read-only,
# as osTicket asks.
function osticket_install() {
  local base_url="$1" answers="${OSTICKET_FILES}/answers.json" status=0 out ;
  ( umask 077 && OSTICKET_ANSWER_URL="${base_url%/}/" OSTICKET_ANSWER_NAME="${OSTICKET_TITLE}" \
    OSTICKET_ANSWER_LOGIN="${account_name}" OSTICKET_ANSWER_PASSWORD="${account_pass}" \
    OSTICKET_ANSWER_MAIL="${account_mail:-${account_name}@example.com}" OSTICKET_ANSWER_FIRST="${account_name^}" python3 -c '
import json, os
e = os.environ
print(json.dumps({"name": e["OSTICKET_ANSWER_NAME"], "helpdesk_url": e["OSTICKET_ANSWER_URL"], "email": "support@example.com",
  "fname": e["OSTICKET_ANSWER_FIRST"], "lname": "Workspace", "admin_email": e["OSTICKET_ANSWER_MAIL"],
  "username": e["OSTICKET_ANSWER_LOGIN"], "passwd": e["OSTICKET_ANSWER_PASSWORD"], "prefix": "ost_", "dbhost": "db",
  "dbname": "db", "dbuser": "db", "dbpass": "db", "timezone": "UTC", "lang_id": "en_US"}))' > "${answers}" ) || return 1 ;
  out="$(osticket_exec "php /var/www/html/${OSTICKET_FILES}/osticket-install.php /var/www/html/${OSTICKET_DOCROOT} /var/www/html/${answers}" < /dev/null 2>&1)" || status=$? ;
  rm -f "${answers}" ;
  [ ! -e "${answers}" ] || { echo "The answers file ${answers} could not be removed: remove it by hand." ; return 1 ; } ;
  # A runtime's exec may end its lines with a carriage return, and its own exit status may not be the script's (Podman's
  # do): the installer's script says "osTicket <release> is installed." only when the install went through.
  out="$(printf '%s\n' "${out}" | tr -d '\r' | sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g')" ;
  if ! printf '%s\n' "${out}" | grep -q "osTicket ${OSTICKET_RELEASE} is installed\.\s*$" ; then
    echo "osTicket's installer did not complete (exit status ${status}):" ;
    printf '%s\n' "${out}" | grep -v -i -e 'passw' | tail -n 12 ;
    return 1 ;
  fi
  rm -rf "${OSTICKET_DOCROOT:?}/setup" ;
  [ ! -e "${OSTICKET_DOCROOT}/setup" ] || { echo "osTicket's setup/ folder could not be removed." ; return 1 ; } ;
  chmod 0644 "${OSTICKET_DOCROOT}/include/ost-config.php" || return 1 ;
}

# The default accounts (set_osticket_users) as the JSON of the accounts verb: rows travel in OSTICKET_ROWS.
function osticket_json_accounts() {
  local user user_name user_mail user_password user_fullname user_role rows="" ;
  for user in "${users[@]}" ; do
    user_name="user_${user}_name"; user_mail="user_${user}_mail"; user_password="user_${user}_password";
    user_fullname="user_${user}_fullname"; user_role="user_${user}_role";
    rows="${rows}${!user_name}"$'\x1f'"${!user_mail}"$'\x1f'"${!user_password}"$'\x1f'"${!user_fullname}"$'\x1f'"${!user_role}"$'\x1e' ;
  done
  OSTICKET_ROWS="${rows}" python3 - "${OSTICKET_DEPARTMENT}" "${OSTICKET_OTHER_DEPARTMENT}" "${OSTICKET_PRIVATE_DEPARTMENT}" <<'PYEOF'
import json, os, sys
accounts = []
for line in os.environ["OSTICKET_ROWS"].split("\x1e"):
    if line:
        login, mail, password, fullname, role = line.split("\x1f")
        first, _, last = fullname.partition(" ")
        accounts.append({"login": login, "email": mail, "password": password, "first": first, "last": last or "Test", "role": role})
print(json.dumps({"department": sys.argv[1], "other_department": sys.argv[2], "private_department": sys.argv[3], "accounts": accounts}))
PYEOF
}

# The sample tickets: from the requester (a client) and two others, in Support, Maintenance and Sales, with an
# assignee, replies and an internal note, at osTicket's statuses (open, resolved, closed).
function osticket_json_sample() {
  python3 - "${OSTICKET_DEPARTMENT}" "${OSTICKET_OTHER_DEPARTMENT}" "${OSTICKET_PRIVATE_DEPARTMENT}" <<'PYEOF'
import json, sys
support, other, private = sys.argv[1:4]
req = {"email": "requester@example.com", "name": "Requester Test"}
tickets = [
    dict(req, subject="The login page does not keep the user name", department=support, topic=10,
         message="After a wrong password the form is empty again.", assignee="developer",
         replies=[{"by": "developer", "text": "Reproduced on the test site."}],
         notes=[{"by": "owner", "text": "The session cookie is set too late."}]),
    dict(req, subject="Exported reports have no date", department=support, topic=1,
         message="The CSV export has no date column."),
    dict(req, subject="Attachments larger than 2 MB fail", department=support, topic=10,
         message="A 3 MB file gives an error page.", assignee="developer",
         replies=[{"by": "developer", "text": "Fixed with a larger upload limit."}], status="Resolved"),
    {"email": "owner@example.com", "name": "Owner Test", "subject": "The upload error page has no way back",
     "department": other, "topic": 10, "message": "The error page has no link back to the form.", "assignee": "developer"},
    dict(req, subject="A theme of another colour", department=support, topic=2,
         message="Could the site have a darker theme?", status="Closed"),
    {"email": "sales.contact@example.com", "name": "Sales Contact", "subject": "The release checklist of the site",
     "department": private, "topic": 1, "message": "The checklist for the next release.", "assignee": "owner"},
]
print(json.dumps({"tickets": tickets}))
PYEOF
}

# Build an osTicket site from nothing: the project and osTicket's code at its tag, deployed by osTicket; with --install
# osTicket's own installer, the workspace account its administrator; with --add-users the default agents in their
# departments and the client; with --sample-content their tickets, replies, a note and statuses. Without --install the
# site is left at osTicket's own installer (its address /setup/), for a person to fill in.
function osticket_build() {
  trim_project_name ;
  local release="${OSTICKET_VERSION:-${site_osticket_release:-${OSTICKET_RELEASE}}}" ;
  local project_path="${WORKSPACE_ROOT}/${doc_name}/${PROJECT_NAME}" ;
  local runtime ; runtime="$(cd "${WORKSPACE_ROOT}/${doc_name}" && osticket_runtime)" ;

  case "${runtime}" in
    ddev|docker|podman|kubernetes) ;;
    *) echo "osTicket builds on DDEV, Docker Compose, Podman and Kubernetes for now (--runtime ddev, docker, podman or kubernetes), not on ${runtime}: that runtime is not proven for it yet. Nothing was changed." ; exit 1 ;;
  esac
  if [ "${runtime}" != 'ddev' ] && ! declare -f rt_claim > /dev/null ; then
    echo "--runtime ${runtime} needs a Webship Workspace whose runtimes know a platform's projects (rt_claim): update the workspace, or build on DDEV. Nothing was changed." ;
    exit 1 ;
  fi
  if [ "v${release#v}" != "${OSTICKET_RELEASE}" ] ; then
    echo "This plugin builds osTicket ${OSTICKET_RELEASE}, the release it pins (${OSTICKET_COMMIT:0:12}), not ${release}. Nothing was changed." ;
    exit 1 ;
  fi
  if [ "${ADD_USERS}" == 'yes' ] && [ "${INSTALL}" != 'yes' ] ; then
    echo "--add-users needs --install: the default accounts go into the site --install sets up." ;
    exit 1 ;
  fi
  if [ "${SAMPLE_CONTENT}" == 'yes' ] && [ "${ADD_USERS}" != 'yes' ] ; then
    echo "--sample-content needs --add-users: the sample tickets are worked by the default accounts." ;
    exit 1 ;
  fi
  if [ "${INSTALL}" == 'yes' ] && [[ "${account_name,,}" =~ ^(admin|admins|username|osticket)$ ]] ; then
    echo "osTicket refuses an administrator named ${account_name} (admin, admins, username and osticket are too easy to guess): give the workspace account another name. Nothing was changed." ;
    exit 1 ;
  fi
  if [ ${#PROJECT_NAME} -gt 40 ] || ! [[ "${PROJECT_NAME}" =~ ^[a-z0-9][a-z0-9-]*$ ]] ; then
    echo "The project name ${PROJECT_NAME} must be small letters, digits and dashes (its address and its containers take it). Nothing was changed." ;
    exit 1 ;
  fi
  local free ; free="$(osticket_free_memory)" ;
  if [ -n "${free}" ] && [ "${free}" -lt "${OSTICKET_MEMORY_MB}" ] ; then
    echo "osTicket needs about ${OSTICKET_MEMORY_MB} MB of free memory (Apache and PHP, and MariaDB); this machine has ${free} MB available now. Stop a site you do not need, then build again. Nothing was changed." ;
    exit 1 ;
  fi

  cd ${WORKSPACE_ROOT}/${doc_name} || exit 1 ;

  # A project of the same name goes first, with its containers and its volumes (osTicket's database).
  drop_database ;
  rm -rf "${PROJECT_NAME:?}" ;
  mkdir -p "${PROJECT_NAME}/${OSTICKET_DOCROOT}" ;
  cd "${project_path}" || exit 1 ;

  osticket_fetch "${project_path}" || exit 1 ;
  if [ "${runtime}" = 'ddev' ] ; then
    ddev config --project-type=php --docroot=${OSTICKET_DOCROOT} --php-version=${OSTICKET_PHP} --webserver-type=apache-fpm \
      --project-name=${PROJECT_NAME} --database=${OSTICKET_DATABASE} --nodejs-version=$(ddev_nodejs_version) < /dev/null || exit 1 ;
  else
    # The runtime's own project: Docker Compose, Podman or Kubernetes, through the runtime layer: its php stack.
    ddev config --project-type=php --docroot=${OSTICKET_DOCROOT} --php-version=${OSTICKET_PHP} --project-name=${PROJECT_NAME} \
      --database=${OSTICKET_DATABASE} --auto < /dev/null || exit 1 ;
  fi
  osticket_write_config "${project_path}" "${runtime}" || exit 1 ;
  # The address once the runtime has given the project its port.
  local base_url ; base_url="$(osticket_url)" ;
  osticket_write_env "${project_path}" "${base_url}" || exit 1 ;

  echo "Starting the project: PHP ${OSTICKET_PHP} and $(echo "${OSTICKET_DATABASE}" | sed 's/^mariadb:/MariaDB /')." ;
  ddev_up start -y < /dev/null || exit 1 ;
  echo "Deploying osTicket ${OSTICKET_RELEASE} with its own manage.php deploy." ;
  osticket_deploy --setup || exit 1 ;
  cp "${OSTICKET_DOCROOT}/include/ost-sampleconfig.php" "${OSTICKET_DOCROOT}/include/ost-config.php" || exit 1 ;
  chmod 0666 "${OSTICKET_DOCROOT}/include/ost-config.php" || exit 1 ;
  osticket_wait || exit 1 ;

  if [ "${INSTALL}" == 'yes' ] ; then
    echo "Running osTicket's own installer: the workspace account (${account_name}) as its administrator." ;
    osticket_install "${base_url}" || exit 1 ;
    echo '{}' | osticket_site configure > /dev/null || { echo "osTicket's settings could not be written." ; exit 1 ; } ;
    osticket_wait || exit 1 ;
    if [ "${ADD_USERS}" == 'yes' ] ; then
      set_osticket_users ;
      add_osticket_users || exit 1 ;
      cd "${project_path}" || exit 1 ;
      if [ "${SAMPLE_CONTENT}" == 'yes' ] ; then
        echo "Adding the sample content: tickets in ${OSTICKET_DEPARTMENT}, ${OSTICKET_OTHER_DEPARTMENT} and ${OSTICKET_PRIVATE_DEPARTMENT}, with an assignee, replies, an internal note and statuses." ;
        osticket_json_sample | osticket_site sample || exit 1 ;
        # osTicket's own cron, once: its search index takes the new tickets' subjects.
        osticket_cron ;
      fi
      users=() ;
    fi
    echo "${doc_name} ${PROJECT_NAME} has been installed: osTicket $(osticket_version) (${OSTICKET_COMMIT:0:12}).";
    echo "The site: ${base_url} (the staff panel: ${base_url%/}/scp/)" ;
    echo "The workspace account logs in to the staff panel as ${account_name}, the helpdesk's administrator." ;
  else
    echo "${doc_name} ${PROJECT_NAME} is ready at ${base_url%/}/setup/: osTicket's own installer, for a person to fill in." ;
    echo "Build it again with --install (and --add-users) for the workspace account as its administrator and the default accounts.";
  fi

  if [ "${LAUNCH}" == 'yes' ] ; then
    ddev launch ;
  fi

  cd ${WORKSPACE_ROOT}/${doc_name};
}

# Make the default accounts, or give them back their names, passwords, departments and roles. The list is loaded by the
# caller (set_osticket_users): the core's add_users, the builder, the tool.
function add_osticket_users() {
  osticket_enter_project || return 1 ;
  local user user_name user_mail user_password user_role ;
  for user in "${users[@]}" ; do
    user_name="user_${user}_name"; user_mail="user_${user}_mail"; user_password="user_${user}_password"; user_role="user_${user}_role";
    echo " ---------------------------------------------------------------- ";
    echo "      User name: ${!user_name}";
    echo "      User mail: ${!user_mail}";
    echo "  User password: ${!user_password}";
    echo "      User role: ${!user_role}";
    echo " ================================================================= ";
  done
  osticket_json_accounts | osticket_site accounts > /dev/null ;
  local status=$? ;
  cd ${WORKSPACE_ROOT}/${doc_name};
  return ${status} ;
}

# Keep the default accounts from logging in (their work stays): agents inactive, the client's portal account locked;
# never the workspace account.
function cancel_osticket_users() {
  osticket_enter_project || return 1 ;
  local user user_name user_mail names=() ;
  for user in "${users[@]}" ; do
    user_name="user_${user}_name"; user_mail="user_${user}_mail";
    echo " ---------------------------------------------------------------- ";
    echo "      User name: ${!user_name}";
    echo "      User mail: ${!user_mail}";
    echo " ================================================================= ";
    names+=("${!user_name}") ;
  done
  python3 -c 'import json, sys; print(json.dumps({"logins": sys.argv[1:]}))' "${names[@]}" | osticket_site cancel ;
  local status=$? ;
  cd ${WORKSPACE_ROOT}/${doc_name};
  return ${status} ;
}

# Point the dashboard's osTicket (core/config/plugin.osticket.settings.yml) at this site, as an agent of it: the site
# (folder/project), the agent's username and its password go into the settings file, which only you can read, never
# on a screen or in a log; the department Support becomes the default one when none was set. The password is a default
# account's or the workspace account's when the login is one of them, else it is asked for (not shown as it is typed).
# osTicket checks it on every call of the tracker.
function osticket_connect() {
  local login="$1" settings="${WORKSPACE_CONFIG}/plugin.osticket.settings.yml" password="" user user_name user_password ;
  if ! [[ "${login}" =~ ^[A-Za-z0-9._@-]+$ ]] ; then echo "--connect takes the username of an agent of the site." ; return 1 ; fi
  if [ ! -f "${settings}" ] ; then echo "No ${settings}: install the plugin first (plugins.sh --install osticket)." ; return 1 ; fi
  set_osticket_users ;
  for user in "${users[@]}" ; do
    user_name="user_${user}_name"; user_password="user_${user}_password";
    [ "${!user_name}" = "${login}" ] && password="${!user_password}" ;
  done
  [ "${login}" = "${account_name}" ] && password="${account_pass}" ;
  if [ -z "${password}" ] ; then
    if [ ! -t 0 ] ; then echo "${login} is not a default account: run --connect ${login} in a terminal, to type its password." ; return 1 ; fi
    read -r -s -p "The password of ${login} (not shown): " password ; echo ;
  fi
  # osTicket checks the account first: an agent, active, with this password.
  if ! OSTICKET_CHECK_LOGIN="${login}" OSTICKET_CHECK_PASSWORD="${password}" python3 -c '
import json, os
print(json.dumps({"username": os.environ["OSTICKET_CHECK_LOGIN"], "password": os.environ["OSTICKET_CHECK_PASSWORD"]}))' \
      | osticket_site who 2>/dev/null | tr -d '\r' | grep -q '^{"ok":true' ; then
    password='' ;
    echo "osTicket does not know ${login} as an active agent with that password: nothing was changed." ;
    return 1 ;
  fi
  OSTICKET_NEW_PASSWORD="${password}" python3 - "${settings}" "${doc_name}/${PROJECT_NAME}" "$(osticket_url)" "${login}" "${OSTICKET_DEPARTMENT}" <<'PYEOF' || { password='' ; return 1 ; }
import os, re, sys
path, site, url, login, scope = sys.argv[1:6]
password = os.environ['OSTICKET_NEW_PASSWORD']
text = open(path).read()
def put(text, key, value):
    line = '%s: %s' % (key, value)
    if re.search(r'^%s:.*$' % key, text, re.M):
        return re.sub(r'^%s:.*$' % key, lambda m: line, text, count=1, flags=re.M)
    return text.rstrip('\n') + '\n' + line + '\n'
quote = lambda s: '"%s"' % s.replace('\\', '\\\\').replace('"', '\\"')
text = put(text, 'site', quote(site))
text = put(text, 'url', url)
text = put(text, 'username', login)
text = put(text, 'password', quote(password))
if not re.search(r'^default_scope:[ \t]*[^ \t\n"]', text, re.M) and not re.search(r'^default_scope:[ \t]*"[^"]', text, re.M):
    text = put(text, 'default_scope', quote(scope))
fd = os.open(path + '.new', os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, 'w') as f:
    f.write(text)
os.replace(path + '.new', path)
PYEOF
  password='' ;
  echo "The dashboard works the tickets of ${doc_name}/${PROJECT_NAME} as ${login} now: its password is in ${settings} (not shown here), and ${OSTICKET_DEPARTMENT} is the default department." ;
}

# The tracker's work on this site (--work <verb> --input <file>): the input, a JSON file only you can read (the agent's
# username and password, and what to do), goes to osticket-site.php on its input; the file is removed once read.
function osticket_work() {
  local verb="$1" input="$2" ;
  case "${verb}" in
    who|departments|agents|tickets|ticket|reply|note|status|assign|create) ;;
    *) echo "--work takes who, departments, agents, tickets, ticket, reply, note, status, assign or create, not ${verb}." ; return 1 ;;
  esac
  if [ -z "${input}" ] || [ ! -f "${input}" ] ; then echo "--work needs --input <file>." ; return 1 ; fi
  if [ -n "$(find "${input}" -perm /077 2>/dev/null)" ] ; then rm -f "${input}" ; echo "The input of --work must be readable by its owner only." ; return 1 ; fi
  local status=0 ;
  osticket_site "${verb}" < "${input}" || status=$? ;
  rm -f "${input}" ;
  return ${status} ;
}

# Bring the site to the release this plugin pins: osTicket's code fetched again at its tag, deployed over web/ by
# osTicket's own deploy (its configuration and attachments stay: they are in include/ost-config.php and the database),
# then osTicket's own upgrader (manage.php upgrade) when its database is behind.
function osticket_upgrade() {
  local project_path="${WORKSPACE_ROOT}/${doc_name}/${PROJECT_NAME}" ;
  echo "Bringing osTicket to ${OSTICKET_RELEASE} (${OSTICKET_COMMIT:0:12})." ;
  osticket_fetch "${project_path}" || return 1 ;
  local config ; config="$(mktemp -p "${project_path}/${OSTICKET_FILES}")" || return 1 ;
  cp -p "${OSTICKET_DOCROOT}/include/ost-config.php" "${config}" || { rm -f "${config}" ; return 1 ; } ;
  osticket_deploy || { rm -f "${config}" ; return 1 ; } ;
  cp -p "${config}" "${OSTICKET_DOCROOT}/include/ost-config.php" ; rm -f "${config}" ;
  osticket_exec "php manage.php upgrade" < /dev/null 2>&1 | grep -v -i passw | tail -n 3 ;
  rm -rf "${OSTICKET_DOCROOT:?}/setup" ;
  osticket_wait > /dev/null && echo "osTicket $(osticket_version) answers again." ;
}

# What cmd-tools-osticket-cli.sh does: the first of --add-users, --cancel-users, --sample-content, --tidy, --connect,
# --upgrade, --work that was asked for; with none of them, what the site is, its accounts and its counts.
function osticket_cli_tool() {
  trim_project_name ;
  if [ "${WORK}" != '_none_' ] ; then
    # The tracker's call: quiet, its answer the last line.
    osticket_enter_project > /dev/null || exit 1 ;
    osticket_work "${WORK}" "${WORK_INPUT}" ;
    exit $? ;
  fi
  osticket_enter_project || exit 1 ;

  [ "$(osticket_probe)" = '200' ] || ddev start -y < /dev/null > /dev/null || exit 1 ;
  osticket_wait > /dev/null || { echo "osTicket of ${PROJECT_NAME} does not answer; start it again (ddev restart in ${doc_name}/${PROJECT_NAME})." ; exit 1 ; } ;

  set_osticket_users ;
  if [ "${ADD_USERS}" == 'yes' ] ; then
    add_osticket_users ;
  elif [ "${CANCEL_USERS}" == 'yes' ] ; then
    cancel_osticket_users ;
  elif [ "${SAMPLE_CONTENT}" == 'yes' ] ; then
    osticket_json_sample | osticket_site sample && osticket_cron ;
  elif [ "${TIDY}" == 'yes' ] ; then
    # What a test run that was stopped half way left: its tickets ("Webship test …"), with their threads.
    echo '{}' | osticket_site tidy ;
  elif [ "${CONNECT}" != '_none_' ] ; then
    osticket_connect "${CONNECT}" ;
  elif [ "${UPGRADE}" == 'yes' ] ; then
    osticket_upgrade ;
  else
    echo "${doc_name}/${PROJECT_NAME}: osTicket $(osticket_version)" ;
    echo "  the site:  $(osticket_url)" ;
    echo "  its counts: $(echo '{}' | osticket_site counts 2>/dev/null | tr -d '\r' | tail -n 1)" ;
    echo "" ;
    echo '{}' | osticket_site list ;
  fi
  cd ${WORKSPACE_ROOT}/${doc_name};
}

# The step pack in the testing stack of an osTicket site. The core's testing_configure calls this in the project
# folder once webship-js is scaffolded and before the dependencies are installed; for a project that is not one of
# this plugin's it changes nothing.
#
# It adds the pack to package.json, lists its step definitions in cucumber.js after webship-js's own, gives cucumber.js
# the tags that keep the pack's assertions that must fail out of a normal run, the account that prepares and removes
# test content (manager: the owner) and how (the site's tool), the department the steps work in when they name none,
# and the users registry of the default accounts (a handle a scenario reads, mapped to an account; never the workspace
# account), and writes a first feature when the project has none of its own. Every part is skipped when it is already
# there, so a second run adds what the first missed and never resets a suite.
function testing_configure_osticket() {
  local project_path="$1";
  osticket_is_project "${project_path}" || return 0 ;
  if [ ! -f "${project_path}/cucumber.js" ] || [ ! -f "${project_path}/package.json" ] ; then
    echo "  osTicket: cucumber.js is not here yet — run the testing setup again once webship-js is scaffolded." ;
    return 1 ;
  fi

  echo "Adding the osTicket step pack (${OSTICKET_STEPS_PACKAGE} ${OSTICKET_STEPS_VERSION}).";
  set_osticket_users ;
  # osTicket logs in with the username; an agent's header shows the first name, a client's the full name.
  local registry="" user user_name user_password user_fullname user_role ;
  for user in "${users[@]}" ; do
    user_name="user_${user}_name"; user_password="user_${user}_password"; user_fullname="user_${user}_fullname"; user_role="user_${user}_role";
    registry="${registry}${user}|${!user_name}|${!user_password}|${!user_fullname}|${!user_role}"$'\n' ;
  done

  local address ;
  address="$(cd "${project_path}" && osticket_url "$(sed -n 's/^name:[[:space:]]*"\{0,1\}\([A-Za-z0-9._-]*\)"\{0,1\}[[:space:]]*$/\1/p' .ddev/config.yaml 2>/dev/null | head -n 1)")" ;

  python3 - "${project_path}" "${OSTICKET_STEPS_PACKAGE}" "${OSTICKET_STEPS_VERSION}" 'OSTICKET' "${registry}" "${address}" "${OSTICKET_DEPARTMENT}" <<'PYEOF' || return 1
import json, re, sys

project, pack, version, prefix, registry, address, department = sys.argv[1:8]

# package.json: the pack as a dev dependency, at the release line this plugin was proven on.
pkg_file = project + '/package.json'
pkg = json.load(open(pkg_file))
if pack not in pkg.get('dependencies', {}) and pack not in pkg.get('devDependencies', {}):
    pkg.setdefault('devDependencies', {})[pack] = version
    open(pkg_file, 'w').write(json.dumps(pkg, indent=4) + '\n')
    print('  package.json: %s %s' % (pack, version))

cucumber_file = project + '/cucumber.js'
src = open(cucumber_file).read()
before = src

if ('node_modules/%s/' % pack) not in src:
    line = "'node_modules/%s/tests/step-definitions/**/*.js'," % pack
    core = re.search(r"^([ \t]*)'node_modules/webship-js/tests/step-definitions/[^']*',.*$", src, re.M)
    opening = re.search(r"^([ \t]*)require:[ \t]*\[[ \t]*$", src, re.M)
    if core:
        src = src[:core.end()] + '\n' + core.group(1) + line + src[core.end():]
    elif opening:
        src = src[:opening.end()] + '\n' + opening.group(1) + '  ' + line + src[opening.end():]
    else:
        sys.exit("  cucumber.js has no require list this can add to. Add this line to it:\n    " + line)
    print('  cucumber.js: the step definitions of %s' % pack)

if not re.search(r"^[ \t]*tags:", src, re.M):
    default = re.search(r"^([ \t]*)default:[ \t]*\{[ \t]*$", src, re.M)
    if default:
        pad = default.group(1) + '  '
        block = [
            pad + "// The pack's assertions that must fail are no part of a normal run.",
            pad + "tags: process.env.CUCUMBER_TAGS || 'not @wip and not @must-fail',",
        ]
        src = src[:default.end()] + '\n' + '\n'.join(block) + src[default.end():]
        print('  cucumber.js: the tags that keep the assertions that must fail out of a normal run')

world = re.search(r"^([ \t]*)worldParameters:[ \t]*\{[ \t]*$", src, re.M)
if not world:
    sys.exit("  cucumber.js has no worldParameters block to add the users registry to.")
pad = world.group(1) + '  '
additions = []
if not re.search(r"^[ \t]*manager:", src, re.M):
    additions += [
        pad + "// The agent that prepares and removes test content: the owner, who administers the helpdesk.",
        pad + "manager: process.env.MANAGER || 'owner',",
    ]
if not re.search(r"^[ \t]*department:", src, re.M):
    additions += [
        pad + "// The department the steps work in when they name none.",
        pad + "department: process.env.DEPARTMENT || '%s'," % department,
    ]
if not re.search(r"^[ \t]*users:[ \t]*\{", src, re.M):
    rows = [r.split('|') for r in registry.splitlines() if r.strip()]
    additions += [
        pad + "// The users registry: a handle a scenario reads, mapped to an account of the site (the default accounts:",
        pad + "// cmd-tools-osticket-cli.sh --add-users). Override one with %s_<HANDLE>_USER and %s_<HANDLE>_PASSWORD." % (prefix, prefix),
        pad + "users: {",
    ]
    for handle, login, password, display, role in rows:
        env = '%s_%s' % (prefix, handle.upper())
        # A client logs in on the portal; an agent on the staff panel.
        kind = 'client' if role == 'requester' else 'agent'
        additions.append(pad + "  %s: { username: process.env.%s_USER || '%s', password: process.env.%s_PASSWORD || '%s', name: '%s', kind: '%s' }," % (handle, env, login, env, password, display, kind))
    additions.append(pad + "},")
    print('  cucumber.js: the users registry (%s)' % ', '.join(r[0] for r in rows))
if additions:
    src = src[:world.end()] + '\n' + '\n'.join(additions) + src[world.end():]
    print('  cucumber.js: the managing account and the department of the steps')

# The address the suite opens when LAUNCH_URL is not set: the placeholder of the scaffold becomes the site's.
placeholder = "process.env.LAUNCH_URL || 'http://localhost:8080'"
if placeholder in src:
    src = src.replace(placeholder, "process.env.LAUNCH_URL || '%s'" % address)
    print('  cucumber.js: the address of the site (%s)' % address)

if src != before:
    open(cucumber_file, 'w').write(src)
PYEOF

  # A first feature, when the project has none for the site yet.
  local feature="${WORKSPACE_SCRIPTS}/plugins/osticket/site.feature" ;
  if [ -f "${feature}" ] && [ ! -f "${project_path}/tests/features/site.feature" ] ; then
    mkdir -p "${project_path}/tests/features" && cp "${feature}" "${project_path}/tests/features/site.feature" \
      && echo "  tests/features/site.feature: a first feature for the tickets of the helpdesk" ;
  fi

  # The scenarios log in as the default accounts and read the sample tickets: make sure the site has them, once it
  # answers again (installing the testing stack may restart the project).
  if ! ( cd "${project_path}" && osticket_wait > /dev/null 2>&1 ) ; then
    echo "  osTicket does not answer: is the site running (ddev start in ${project_path})? The default accounts and the sample content were not checked." ;
  elif ! ( cd "${project_path}" && add_osticket_users > /dev/null 2>&1 ) ; then
    echo "  The default accounts could not be written (bash cmd-tools-osticket-cli.sh <site> --add-users says why)." ;
  elif ! ( cd "${project_path}" && osticket_json_sample | osticket_site sample > /dev/null 2>&1 ) ; then
    echo "  The sample content could not be written (bash cmd-tools-osticket-cli.sh <site> --sample-content says why)." ;
  else
    echo "  the default accounts and the sample content are on the site (${users[*]})" ;
  fi
}
