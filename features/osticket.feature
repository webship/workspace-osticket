Feature: The osTicket plugin on the dashboard
  Once the plugin is activated and installed, the sites folders offer the osTicket builder, each AI folder lists the
  items of its kind the plugin ships, the Plugins page lists the plugin with its settings, and the project rows of
  sites and code folders carry the OSTICKET menu of tickets once a site of this workspace is connected.

  # Settings lists every plugin that was added; the package and what the plugin ships are on its own page.
  Scenario: Settings lists the plugin, and its own page names its package, what it ships and its settings
    Given I am on "/settings"
     Then I should see "osTicket"
     When I go to "/settings/plugin/osticket"
     Then I should see "@webship.co/workspace-osticket"
      And I should see "cmd-osticket-project.sh"
      And I should see "osticket-site-builder"
      And I should see "Writes to osTicket (tickets)"

  Scenario: A sites folder offers the osTicket builder
    Given I am on "/dev"
     Then "option[value='cmd-osticket-project.sh']" should be attached

  # The AI folders are searched by name: with every plugin on, a folder lists more than one page of items.
  Scenario: The AI Agents folder lists the agents the plugin ships
    Given I am on "/ai-agents?q=osticket-"
     Then I should see "osticket-site-builder"
      And I should see "osticket-tester"
      And I should see "osticket-ticket-worker"

  Scenario: The AI Skills folder lists the skill the plugin ships
    Given I am on "/ai-skills?q=osticket-scenarios"
     Then I should see "osticket-scenarios"

  Scenario: The AI Commands folder lists the command the plugin ships
    Given I am on "/ai-commands?q=osticket-test"
     Then I should see "osticket-test"

  Scenario: The AI Prompts folder lists the prompts the plugin ships
    Given I am on "/ai-prompts?q=osticket-"
     Then I should see "osticket-build-and-test"
      And I should see "osticket-ticket-to-branch"

  # The tickets as work items (@webship.co/workspace-tracker), of a site this workspace builds: the tracker runs the
  # site's tool as an agent. The list asks the site again when its View or its filter changes, and Enter submits it. It
  # needs a connected site (its agent's password) and a project in the dev folder: CI has none, so it skips this, saying
  # why.
  @needs-setting-osticket-password @needs-setting-osticket-default_scope @needs-project-dev
  Scenario: The ticket list follows its View and its filter
    Given I am on "/dev"
     When I click on the element ".act-menu-osticket > button"
      And I click on the element ".act-menu-osticket a[hx-get*='/tracker/list/']"
     Then eventually I should see "All open tickets ·" within 60 seconds
     When I select "My tickets" from "view"
     Then eventually I should see "My tickets ·" within 60 seconds
