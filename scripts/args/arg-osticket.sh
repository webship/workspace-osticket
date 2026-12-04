#!/usr/bin/env bash

argparse "$@" <<ARGEOF || exit 1
parser.add_argument('PROJECT_NAME',
                    help='The name of the project: its folder, its project in containers and its host name.')
parser.add_argument('--runtime',
                    dest='RUNTIME',
                    default="_none_",
                    choices=['ddev', 'docker', 'podman', 'kubernetes'],
                    help='The container runtime to build on: ddev (the default), docker (Docker Compose), podman or kubernetes. osTicket is not proven on Lando or Docksal yet.')
parser.add_argument('-i', '--install',
                    action='store_true',
                    default=False,
                    help='Run osTicket\'s own installer with the workspace account as the helpdesk\'s administrator (from an answers file only you can read, removed after), then remove its setup folder. Without it the site is left at osTicket\'s installer, /setup/.')
parser.add_argument('-a', '--add-users',
                    action='store_true',
                    default=False,
                    help='With --install, add the default accounts the test scenarios log in as: the agents owner (every department), developer (Support and Maintenance) and viewer (Support, View only), and the client requester of the portal.')
parser.add_argument('-s', '--sample-content',
                    action='store_true',
                    default=False,
                    help='With --install and --add-users, add the sample tickets the step pack and the tracker are tested on: in Support, Maintenance and Sales, with an assignee, replies, an internal note and osTicket\'s statuses.')
parser.add_argument('-v', '--release',
                    dest='OSTICKET_VERSION',
                    default="",
                    help='The release of osTicket: only v1.18.5, the release this plugin pins (its commit checked), is built. Example: --release v1.18.5')
parser.add_argument('-l', '--launch',
                    action='store_true',
                    default=False,
                    help='Open the site in a browser when it is ready.')
ARGEOF
