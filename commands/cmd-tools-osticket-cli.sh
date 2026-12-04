#!/usr/bin/env bash

# Installed by the osTicket plugin (plugins.sh --install osticket); __WORKSPACE__ is the workspace it was installed into.
#
# An osTicket site of this folder: what it is, its accounts and its counts; --add-users and --cancel-users the default
# accounts; --sample-content the sample tickets; --tidy what a stopped test run left; --upgrade the pinned release;
# --connect the dashboard's osTicket to this site; --work the dashboard tracker's calls.

# Bootstrap.
# Find the workspace tooling from this script, so a fresh clone needs no setup.
WORKSPACE_SCRIPTS="${WORKSPACE_SCRIPTS:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../core/scripts" && pwd)}";
source ${WORKSPACE_SCRIPTS}/bootstrap.sh || exit 1 ;

# Load workspace settings.
eval $(parse_yaml ${WORKSPACE_CONFIG}/workspace.__WORKSPACE__.settings.yml);

ARGPARSE_DESCRIPTION="An osTicket site of __WORKSPACE__: what it is, its accounts, its sample content"
# The args file comes with the plugin: core/scripts/plugins/osticket/ is where plugins.sh --install puts it.
source ${WORKSPACE_SCRIPTS}/plugins/osticket/args/arg-osticket-cli.sh || exit 1 ;

shift $#;

osticket_cli_tool ;
