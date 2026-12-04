#!/usr/bin/env bash

# workspace-name: osTicket (helpdesk tickets)

# Installed by the osTicket plugin (plugins.sh --install osticket); __WORKSPACE__ is the workspace it was installed into.
#
# Build an osTicket site in containers on the Workspace's php stack (Apache, PHP and MariaDB), from osTicket's code at
# the release this plugin pins, deployed by osTicket's own manage.php: on DDEV at https://<name>.ddev.site. With
# --install osTicket's own installer runs, the workspace account the helpdesk's administrator; with --add-users the
# default agents in their departments and the client; with --sample-content their tickets.

# Bootstrap.
# Find the workspace tooling from this script, so a fresh clone needs no setup.
WORKSPACE_SCRIPTS="${WORKSPACE_SCRIPTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../core/scripts" && pwd)}";
source ${WORKSPACE_SCRIPTS}/bootstrap.sh || exit 1 ;

# Load workspace settings.
eval $(parse_yaml ${WORKSPACE_CONFIG}/workspace.__WORKSPACE__.settings.yml);

# Distribution.
distribution_name="osticket";
distribution_title="osTicket";

ARGPARSE_DESCRIPTION="Build a ${distribution_title} site in __WORKSPACE__"
# The args file comes with the plugin: core/scripts/plugins/osticket/ is where plugins.sh --install puts it.
source ${WORKSPACE_SCRIPTS}/plugins/osticket/args/arg-osticket.sh || exit 1 ;

shift $#;

osticket_build ;
