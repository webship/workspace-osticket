@site
Feature: The tickets of the helpdesk
  A first feature of an osTicket site of the Webship Workspace, placed by the testing setup: an agent reads the open
  queue and a sample ticket's thread and works a ticket of its own, which goes after the scenario; a client reads its
  ticket without the internal note. It passes on a site built with --install --add-users --sample-content; add your
  own features beside it.

  Scenario: An agent reads the open queue and a sample ticket
    Given I am a logged in user with the "developer" user
    When I open the open tickets
    Then the ticket list should show "The login page does not keep the user name"
    And the ticket list should not show "The release checklist of the site"
    When I open the ticket "The login page does not keep the user name"
    Then the status of the ticket should be "Open"
    And the ticket should show the internal note "The session cookie is set too late." by "Owner Test"

  Scenario: An agent works a ticket of its own
    Given there is a ticket "Webship test site"
    And I am a logged in user with the "developer" user
    When I open the ticket "Webship test site"
    And I reply "Checked on the test site" to the ticket
    Then the ticket should show the reply "Checked on the test site" by "Developer Test"
    When I set the status of the ticket to "Resolved"
    Then the status of the ticket should be "Resolved"

  Scenario: A client reads its ticket, never the internal note
    Given I am a logged in user with the "requester" user
    When I open the ticket "The login page does not keep the user name"
    Then the ticket should show the reply "Reproduced on the test site." by "Developer Test"
    And the ticket should not show "The session cookie is set too late."
