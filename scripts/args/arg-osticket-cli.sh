#!/usr/bin/env bash

argparse "$@" <<ARGEOF || exit 1
parser.add_argument('PROJECT_NAME',
                    help='The name of the osTicket project in this folder.')
parser.add_argument('-a', '--add-users',
                    action='store_true',
                    default=False,
                    help='Make the default accounts (the agents owner, developer and viewer in their departments, the client requester), or give them back their names, passwords, departments and roles.')
parser.add_argument('-c', '--cancel-users',
                    action='store_true',
                    default=False,
                    help='Keep the default accounts from logging in (agents inactive, the client locked): their work stays.')
parser.add_argument('-s', '--sample-content',
                    action='store_true',
                    default=False,
                    help='Add the sample tickets the step pack and the tracker are tested on; a ticket of the same subject already there is left alone.')
parser.add_argument('-t', '--tidy',
                    action='store_true',
                    default=False,
                    help='Remove for good what a test run that was stopped half way left: its tickets, titled "Webship test …", with their threads, by osTicket\'s own removal.')
parser.add_argument('-u', '--upgrade',
                    action='store_true',
                    default=False,
                    help='Bring the site to the release this plugin pins: osTicket\'s code at its tag, deployed by osTicket, then osTicket\'s own upgrader when the database is behind.')
parser.add_argument('--connect',
                    dest='CONNECT',
                    default="_none_",
                    help='Point the dashboard\'s osTicket at this site as this agent: its username and password go into core/config/plugin.osticket.settings.yml (never shown). The tracker works only the sites this workspace builds.')
parser.add_argument('--work',
                    dest='WORK',
                    default="_none_",
                    help='For the dashboard\'s tracker: run one of its calls (who, departments, agents, tickets, ticket, reply, note, status, assign, create) as the agent of --input.')
parser.add_argument('--input',
                    dest='WORK_INPUT',
                    default="",
                    help='With --work: a JSON file only you can read, with the agent\'s username and password and what to do; it is removed once read.')
ARGEOF
