Feature: Manage pi-box sandboxes from the host with pbx
  The CLI uses the Pi agent directory described in pbx-agent-directory.feature.
  Host Pi and pi-box remain independent unless I explicitly copy resources between them.

  Rule: Initialization offers a one-time import, not ongoing synchronization
    Scenario Outline: Accept the import on first use
      Given pi-box has not been initialized
      And host Pi has User context in "~/.pi/agent/AGENTS.md"
      When I run "<command>" and accept the offer to initialize from host Pi
      Then pbx creates "~/.pbx/agent/" and offers the same review as "pbx sync sandbox"
      When I confirm the import
      Then "~/.pbx/agent/AGENTS.md" contains the reviewed User context
      And pbx keeps its own configuration outside "~/.pbx/agent/"

      Examples:
        | command  |
        | pbx init |
        | pbx run  |

    Scenario: Decline the first import
      Given only the host Pi agent directory "~/.pi/agent/" exists
      When I run "pbx init" and decline the import
      Then "~/.pbx/agent/" is ready for use without any imported resources
      And host Pi's files are unchanged

    Scenario: Initialize without host Pi
      Given neither Pi agent directory exists
      When I run "pbx init"
      Then pbx creates "~/.pbx/agent/" without offering an import
      And "~/.pi/agent/" remains absent

  Rule: pbx delegates sandbox creation and attachment to sbx
    Background:
      Given pi-box is initialized and the project is outside "~/.pi/" and "~/.pbx/"

    Scenario Outline: Run a project with the shared Pi agent directory by default
      Given I select a project, <mode> mode, the "<kit>" Workload Kit, Mixin Kits, capabilities and additional mounts
      When I run "pbx run" to create the sandbox
      Then pbx passes my selections to sbx with the project as the primary workspace
      And it adds "$HOME/.pbx/agent:/home/agent/.pi/agent" as a writable workspace
      And it does not mount the parent "~/.pbx/", the CLI configuration or "~/.pi/agent/"
      And it passes "--approve" to Pi without changing "defaultProjectTrust" in either environment

      Examples:
        | mode   | kit       |
        | direct | pi        |
        | clone  | pi-docker |

    Scenario: Isolation is chosen at creation and survives reattachment
      Given the shared Pi agent directory contains a custom extension
      When I create a sandbox with "pbx run --isolated"
      Then pbx neither mounts the shared Pi agent directory nor copies its contents into the sandbox
      When I reattach to that sandbox with "pbx run"
      Then pbx reuses the isolated sandbox without adding the shared mount
      And the shared extension is still absent

    Scenario: Running and reattaching do not overwrite either environment
      Given host Pi and pi-box have different themes and User context
      When I run "pbx run" for a new shared sandbox and later reattach to it
      Then both launches use the shared Pi agent directory without another import offer
      And neither launch copies settings or User context between the two environments

  Rule: The argument to pbx sync names the destination
    Scenario Outline: Sync copies only reviewed changes without starting a sandbox
      Given no sandbox is running
      And "<source>/AGENTS.md" contains different User context from "<destination>/AGENTS.md"
      And only "<destination>" contains "prompts/keep.md"
      When I run "pbx sync <target>" and confirm the preview
      Then "<destination>/AGENTS.md" contains the reviewed User context from "<source>"
      And "<destination>/prompts/keep.md" and the entire source are unchanged
      And no sandbox was started

      Examples:
        | target  | source       | destination  |
        | sandbox | ~/.pi/agent  | ~/.pbx/agent |
        | host    | ~/.pbx/agent | ~/.pi/agent  |

    Scenario Outline: Preview changes without applying them
      Given a skill script and an npm package declaration differ between host Pi and pi-box
      When I run "<command>" and <action>
      Then the preview identifies the destination and flags the script and package changes
      And neither Pi agent directory changes

      Examples:
        | command                    | action                 |
        | pbx sync host --dry-run    | the dry run finishes   |
        | pbx sync sandbox --dry-run | the dry run finishes   |
        | pbx sync host              | I decline confirmation |
        | pbx sync sandbox           | I decline confirmation |

  Rule: The same resource and settings policy applies in both directions
    Scenario Outline: Transfer portable resources and all skill sources without mirroring the directory
      Given both Pi agent directories have distinct User context, credentials and installed packages
      And the source contains prompts, themes and skills for both macOS and Linux
      When I review and confirm "pbx sync <target>"
      Then the destination receives these resources from the source:
        | resource     | included files                                                     |
        | User context | AGENTS.override.md, AGENTS.md or AGENTS.MD, CLAUDE.md or CLAUDE.MD |
        | User context | SYSTEM.md, APPEND_SYSTEM.md                                        |
        | keybindings  | keybindings.json                                                   |
        | prompts      | prompts/review.md                                                  |
        | themes       | themes/ocean.json                                                  |
        | all skills   | SKILL.md, references and scripts, even platform-specific scripts   |
      And generated or external dependencies such as "node_modules/" and ".venv/" are skipped
      And secret files such as "skills/review/.env" are skipped
      And these paths are neither copied nor overwritten:
        | path group                                                  |
        | extensions/, pi-kit-context/, npm/, git/, tmp/, sessions/   |
        | auth.json, mcp.json, mcp-auth.json, models.json             |
        | trust.json, models-store.json, caches and unlisted files    |

      Examples:
        | target  |
        | sandbox |
        | host    |

    Scenario Outline: Merge preferences without replacing destination-specific settings
      Given the two "settings.json" files have different values for the settings below
      When I confirm the portable preferences in "pbx sync <target>"
      Then the destination uses these values:
        | origin      | settings                                                               |
        | source      | theme, editorPaddingX, steeringMode, defaultThinkingLevel, compaction  |
        | source      | defaultProvider, defaultModel, enabledModels                           |
        | destination | shellPath, shellCommandPrefix, npmCommand, selfUpdateCommand           |
        | destination | externalEditor, httpProxy, sessionDir, defaultProjectTrust             |
        | destination | deviceId, trackingId, lastChangelogVersion, extensionChangelogVersions |
        | destination | unknown properties                                                     |
      And destination-only preferences are unchanged

      Examples:
        | target  |
        | sandbox |
        | host    |

    Scenario: Review executable package declarations before importing them into host Pi
      Given pi-box settings declare npm and Git packages, a local package path and a URL with embedded credentials
      And pi-box settings change the tool list and resource paths
      When I run "pbx sync host"
      Then the preview calls out the tool list, resource paths and eligible package declarations for review
      When I approve only the npm and Git declarations
      Then host Pi receives only those declarations, not the local path or credential-bearing URL
      And the host tool list and resource paths are unchanged
      And pbx neither installs packages nor runs their code

    Scenario: A sync cannot follow a link outside the selected resources
      Given a source skill links to a file outside the selected resources
      And a destination prompt links to a file outside the destination Pi agent directory
      When I review and confirm a sync
      Then the external source file is not imported
      And the external destination file is unchanged

    Scenario: A sandbox changes a file after the host preview
      Given I am reviewing "pbx sync host" and the preview shows a skill script
      When a sandbox replaces the script
      And I confirm the original preview
      Then the unreviewed replacement is not written to host Pi
