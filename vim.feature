Feature: Personal Vim Mixin Kit
  The Mixin Kit provides a full Vim runtime and fzf to Docker Sandbox Workload Kits.
  The user's Vim configuration and plugins remain on the host and are mounted read-only.

  Background:
    Given a sandbox composes the Vim Mixin Kit
    And the host's ~/.vim directory is mounted read-only at /home/agent/.vim
    And ~/.sbxenv.yaml persists that mount for sandbox runs

  Scenario: Use the full Vim runtime and fzf from the Mixin Kit
    When the user invokes vim, vi, view, or vimdiff
    Then each command resolves to the full Vim supplied by the Mixin Kit
    And the Vim executable's runtime libraries are available in the Workload Kit
    And the fzf executable is available on PATH
    And the host-mounted plugin tree is not included in the kit image

  Scenario: Load host configuration and plugins without rebuilding the kit image
    Given /home/agent/.vim/.vimrc and the plugin directories are present on the host
    When the user starts Vim in the sandbox
    Then the generic Mixin startup wrapper loads /home/agent/.vim/.vimrc
    And Vim discovers plugins from /home/agent/.vim
    When the host updates the configuration or plugin files
    And the user starts a new Vim process
    Then Vim uses the updated files without rebuilding the kit image

  Scenario: Keep sandbox writes out of the host Vim directory
    Given the host's ~/.vim directory is mounted read-only
    When a sandbox process attempts to create or modify a file under /home/agent/.vim
    Then the write is rejected
    And the host's configuration and plugin files remain unchanged

  Scenario: Keep the Vim configuration compatible with host and sandbox
    Given the host configuration is stored at ~/.vim/.vimrc
    And ~/.vim/after/plugin/source-vimrc.vim sources that path
    When Vim starts in the sandbox
    Then sandbox-safe backup, swap, and netrw state is stored outside the read-only mount
    And no macOS-only Homebrew path is required to find fzf
    And plugin-dependent settings are applied after plugins load
    And sourcing the configuration more than once does not duplicate autocommands

  Scenario: Exclude personal settings and host plugins from the published kit image
    Given personal Vim settings and plugin directories live only in the host-mounted directory
    When the Mixin Kit image is built and published
    Then the image contains no personal Vim settings
    And the image contains no host plugin files
    And the image contains only the generic startup wrapper, Vim runtime, fzf executable, and their required runtime dependencies

  Scenario: Copy yanked text from Vim to the host clipboard
    Given the host terminal supports OSC 52 clipboard writes
    When the user yanks text in Vim
    Then the host clipboard receives the yanked text

  Scenario: Paste host clipboard text after per-request iTerm2 approval
    Given sbx does not provide a supported text clipboard capability
    And iTerm2 is configured to ask each time an application requests clipboard contents
    And the host terminal can return clipboard contents through OSC 52
    When the user invokes an explicit paste action in Vim
    Then iTerm2 prompts the user to allow or deny the clipboard read
    When the user approves the request
    Then Vim receives the current host clipboard text
    And starting Vim or regaining terminal focus does not request clipboard contents

  Scenario: Deny an iTerm2 clipboard read
    Given iTerm2 prompts before sending clipboard contents to the sandbox
    When the user denies the request
    Then the clipboard contents are not returned to Vim

  Scenario: Publish the Mixin Kit through this repository's release process
    Given the Mixin Kit source is isolated from the host Vim directory
    When its bake target, Kit descriptor, tests, version, and changeset are added
    Then the Mixin Kit can be built and published independently
    And dependency versions may follow upstream releases without pinning
    But the Mixin Kit itself follows the repository's versioning and release process
