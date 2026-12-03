@mixin-kits
Feature: Build and publish Mixin Kits with bin/release
  As a maintainer of pi-box
  I want Mixin Kits built, versioned, and published by the same tool as every other image
  So that each Mixin Kit has releases, and the GitHub Mixin Kit ships the latest gh without a code edit

  Names used below:
    | Source directory            | Image name           | Published repository               |
    | mixins/github               | github-mixin         | dunearchitect/github-mixin         |
    | mixins/credentials/opencode | creds-opencode-mixin | dunearchitect/creds-opencode-mixin |

  The image name is also the docker-bake.hcl target and the local build tag.
  Base images and Workload Kits stay under images/ and in dunearchitect/pi-box.

  Each scenario is tagged with its test tier: "fast" needs no Docker daemon,
  "integration" is in tests/integration/ (some stub Docker), and "manual" needs
  sbx and published images.

  Background:
    Given the image "github-mixin" in "mixins/github" with a VERSION
    And the image "creds-opencode-mixin" in "mixins/credentials/opencode" with a VERSION

  Rule: With a VERSION, mixins/<name> is the image <name>-mixin, and mixins/credentials/<name> is creds-<name>-mixin

    @fast
    Scenario Outline: A Mixin Kit is accepted wherever an image name is
      When I run "bin/release <arguments>"
      Then "github-mixin" is accepted as an image name

      Examples:
        | arguments                                         |
        | build github-mixin                                |
        | add github-mixin --patch --description "A change" |

    @fast
    Scenario Outline: A Mixin Kit is named by its image name, not its directory or path
      When I run "bin/release build <argument>"
      Then it exits 2 with error "unknown-image" for "<argument>"

      Examples:
        | argument                       |
        | github                         |
        | mixins/github                  |
        | ../mixins/github               |
        | credentials                    |
        | opencode                       |
        | opencode-mixin                 |
        | credentials/opencode           |
        | mixins/credentials/opencode    |
        | ../mixins/credentials/opencode |

    @fast
    Scenario: A Mixin Kit name that does not exist is a usage error
      When I run "bin/release build nope-mixin"
      Then it exits 2 with error "unknown-image" for "nope-mixin"

    @fast
    Scenario Outline: A directory in mixins/ without a VERSION is not an image
      Given a directory "<directory>" without a VERSION
      When I run "bin/release build <image>"
      Then it exits 2 with error "unknown-image" for "<image>"

      Examples:
        | directory                | image             |
        | mixins/draft             | draft-mixin       |
        | mixins/credentials/draft | creds-draft-mixin |

    @fast
    Scenario Outline: Two directories cannot share an image name
      Given a VERSION in "<other directory>"
      When I run "bin/release cut --dry-run"
      Then it exits 1 with error "duplicate-image" for "<image>"
      And the error names both directories

      Examples:
        | other directory       | image                |
        | images/github-mixin   | github-mixin         |
        | mixins/creds-opencode | creds-opencode-mixin |

    @fast
    Scenario: An invalid Mixin Kit VERSION is refused before anything builds
      Given "mixins/github/VERSION" contains "bogus"
      When I run "bin/release build"
      Then it exits 1 with error "invalid-version" for "mixins/github/VERSION"
      And nothing is built

  Rule: Changesets for a Mixin Kit live in its own directory

    @fast
    Scenario Outline: Adding a changeset by image name
      When I run "bin/release add <image> --minor --description 'Add a tool'"
      Then it prints "<directory>/.changeset/add-a-tool.minor.md"
      And that file contains "Add a tool"

      Examples:
        | image                | directory                   |
        | github-mixin         | mixins/github               |
        | creds-opencode-mixin | mixins/credentials/opencode |

    @fast
    Scenario Outline: Other directories in mixins/ do not name an image
      Given my current directory is "<directory>"
      When I run "bin/release add --patch --description 'Fix a rule'"
      Then it exits 2 with error "no-image"
      And the error lists "github-mixin" and "creds-opencode-mixin" among the images

      Examples:
        | directory          |
        | mixins             |
        | mixins/credentials |
        | mixins/github/docs |

  Rule: cut releases Mixin Kits with every other image

    @fast
    Scenario: A dry run lists the images in images/, then Mixin Kits, each in image-name order
      Given "pi-sbx" at 0.2.0 has a pending "patch" changeset
      And "github-mixin" at 0.1.0 has a pending "minor" changeset
      And "creds-opencode-mixin" at 0.1.0 has a pending "patch" changeset
      When I run "bin/release cut --dry-run"
      Then it prints:
        """
        pi-sbx=0.2.1
        creds-opencode-mixin=0.1.1
        github-mixin=0.2.0
        """
      And nothing changes

    @fast
    Scenario: Cutting a release of a Mixin Kit
      Given a fresh "release/test" branch at origin/main
      And "github-mixin" at 0.1.0 has a pending "minor" changeset "Add a tool"
      When I run "bin/release cut"
      Then "mixins/github/VERSION" contains "0.2.0"
      And "mixins/github/CHANGELOG.md" starts with a dated "0.2.0" section listing "Add a tool"
      And the changeset is removed
      And "creds-opencode-mixin" is untouched
      And there is one new commit, "Release github-mixin 0.2.0"

    @fast
    Scenario: A first release starts from 0.0.0
      Given a fresh "release/test" branch at origin/main
      And "creds-opencode-mixin" at 0.0.0 has a pending "minor" changeset
      When I run "bin/release cut"
      Then "mixins/credentials/opencode/VERSION" contains "0.1.0"

  Rule: check requires a changeset for every material change to a Mixin Kit

    @fast
    Scenario Outline: Changes to a Mixin Kit's directory
      Given a branch that changes only "<path>"
      When I run "bin/release check"
      Then it <result>

      Examples: Material changes
        | path                                      | result                                                            |
        | mixins/github/github.yaml                 | exits 1 with error "missing-changeset" for "github-mixin"         |
        | mixins/github/github.dockerfile           | exits 1 with error "missing-changeset" for "github-mixin"         |
        | mixins/github/resolve-args                | exits 1 with error "missing-changeset" for "github-mixin"         |
        | mixins/github/.dockerignore               | exits 1 with error "missing-changeset" for "github-mixin"         |
        | mixins/credentials/opencode/opencode.yaml | exits 1 with error "missing-changeset" for "creds-opencode-mixin" |
        | mixins/credentials/opencode/.dockerignore | exits 1 with error "missing-changeset" for "creds-opencode-mixin" |

      Examples: Not material changes
        | path                                      | result  |
        | mixins/github/README.md                   | exits 0 |
        | mixins/github/scout/scan.md               | exits 0 |
        | mixins/credentials/opencode/README.md     | exits 0 |
        | mixins/credentials/opencode/scout/scan.md | exits 0 |

    @fast
    Scenario: A changeset satisfies the check
      Given a branch that changes "mixins/github/github.yaml"
      And the branch adds a "patch" changeset for "github-mixin"
      When I run "bin/release check"
      Then it exits 0

    @fast
    Scenario: A file outside any Mixin Kit's directory is not a material change
      Given a branch that changes only "mixins/credentials/notes.txt"
      When I run "bin/release check"
      Then it exits 0

    @fast
    Scenario Outline: Release files are written only by cut
      Given "<file>" exists on origin/main
      And a branch that edits "<file>"
      When I run "bin/release check"
      Then it exits 1 with error "edited-release-file" for "<file>"

      Examples:
        | file                                     |
        | mixins/github/VERSION                    |
        | mixins/github/CHANGELOG.md               |
        | mixins/credentials/opencode/VERSION      |
        | mixins/credentials/opencode/CHANGELOG.md |

    @fast
    Scenario Outline: Invalid changesets are refused
      Given a branch that adds "mixins/github/.changeset/<name>" with <body>
      When I run "bin/release check"
      Then it exits 1 with error "<code>" for "mixins/github/.changeset/<name>"

      Examples:
        | name             | body         | code                   |
        | oops.huge.md     | a body       | invalid-changeset-name |
        | .hidden.patch.md | a body       | hidden-changeset       |
        | empty.patch.md   | an empty body | empty-changeset       |

    @fast
    Scenario: Bringing an existing Mixin Kit into the release flow
      Given "creds-opencode-mixin" has no VERSION and no docker-bake.hcl target on origin/main
      And a branch that adds its VERSION "0.0.0" and its target
      When I run "bin/release check"
      Then it exits 1 with error "missing-changeset" for "creds-opencode-mixin"
      And there is no "edited-release-file" error
      When the branch adds a "minor" changeset for "creds-opencode-mixin"
      And I run "bin/release check"
      Then it exits 0

    @integration
    Scenario: A Mixin Kit target in docker-bake.hcl is compared with origin/main
      Given the real docker-bake.hcl
      And a branch that changes only the "github-mixin" target
      When I run "bin/release check"
      Then it exits 1 with error "missing-changeset" for "github-mixin"
      And there is no error for any other image

    @integration
    Scenario: A change to the release platforms is material to Mixin Kits too
      Given the real docker-bake.hcl
      And a branch that removes "linux/arm64" from the release platforms
      When I run "bin/release check"
      Then it exits 1 with error "missing-changeset" for "github-mixin"
      And it exits 1 with error "missing-changeset" for "creds-opencode-mixin"

    @integration
    Scenario: Mixin Kits are not downstream images
      Given the real docker-bake.hcl
      And a branch that changes "agent-shell" with a "minor" changeset
      When I run "bin/release check"
      Then there is a "downstream-changeset" error for "agent-shell-docker", "pi-sbx", and "pi-sbx-docker"
      And there is no error for "github-mixin" or "creds-opencode-mixin"

    @integration
    Scenario: check needs no network to resolve the GitHub Mixin Kit
      Given the real docker-bake.hcl
      And api.github.com is unreachable
      When I run "bin/release check" with no changes
      Then it exits 0
      And no resolve-args hook ran

  Rule: Mixin Kits build in their own pass, independent of Base images

    @integration
    Scenario: Building everything
      When I run "bin/release build"
      Then these bakes run in order:
        | group         |
        | base-images   |
        | workload-kits |
        | mixin-kits    |
      And every image exists locally under its image name
      And no published repository has a local tag

    @integration
    Scenario: Building only a Mixin Kit
      When I run "bin/release build github-mixin"
      Then exactly one bake runs, for "github-mixin"
      And no Base image digest is resolved
      And only the "github-mixin" resolve-args hook runs

    @integration
    Scenario: Building a Mixin Kit without a resolve-args hook
      When I run "bin/release build creds-opencode-mixin"
      Then exactly one bake runs, for "creds-opencode-mixin"
      And no resolve-args hook runs

    @integration
    Scenario: Building a Mixin Kit with a Workload Kit
      When I run "bin/release build github-mixin pi-sbx"
      Then these bakes run in order:
        | targets      |
        | base-images  |
        | pi-sbx       |
        | github-mixin |
      And "pi-sbx" is pinned to the "agent-shell" digest just built
      And "github-mixin" is not checked for a baseImage

    @integration
    Scenario: Building a Mixin Kit with a Base image
      When I run "bin/release build github-mixin agent-shell"
      Then these bakes run in order:
        | targets      |
        | agent-shell  |
        | github-mixin |

    @integration
    Scenario: A failed Mixin Kit bake names its pass
      Given the bake of "github-mixin" fails
      When I run "bin/release build github-mixin"
      Then it exits 1 with error "build-failed" for "Mixin Kit pass"

    @integration
    Scenario Outline: A Mixin Kit missing from the mixin-kits group is refused
      Given "github-mixin" is in no docker-bake.hcl build group
      When I run "bin/release <command>"
      Then it exits 1 with error "ungrouped-images"
      And the error names "github-mixin"
      And nothing is built

      Examples:
        | command         |
        | build           |
        | build --release |

  Rule: resolve-args sets the gh release that the GitHub Mixin Kit installs

    @fast
    Scenario: The hook reads the version and both digests from one response
      Given the latest cli/cli release is "v2.107.0"
      And it lists a SHA-256 digest for each of its linux amd64 and arm64 archives
      When the "github-mixin" resolve-args hook runs
      Then it makes exactly one request to the GitHub releases API
      And it prints GH_VERSION without the leading "v", as "2.107.0"
      And it prints GH_SHA256_AMD64 and GH_SHA256_ARM64 as 64 hex digits from that response

    @fast
    Scenario Outline: An unusable release prints no build args
      Given <problem>
      When the "github-mixin" resolve-args hook runs
      Then it exits nonzero
      And it prints nothing to stdout

      Examples:
        | problem                                        |
        | the GitHub releases API is unreachable         |
        | the GitHub releases API rate limit is exceeded |
        | the latest release tag is not vX.Y.Z           |
        | the linux amd64 archive is missing             |
        | the linux arm64 archive is missing             |
        | the linux amd64 archive has no SHA-256 digest  |
        | the linux arm64 archive has no SHA-256 digest  |

    @fast
    Scenario: A failing hook stops the build before any bake
      Given the "github-mixin" resolve-args hook fails
      When I run "bin/release build github-mixin"
      Then it exits 1 with error "resolve-args-failed" for "mixins/github/resolve-args"
      And nothing is built

    @integration
    Scenario Outline: A release requires every gh build arg
      Given CUT_RELEASE is set and <variable> is <value>
      When docker-bake.hcl is resolved
      Then it fails with an error naming <variable>

      Examples:
        | variable        | value    |
        | GH_VERSION      | empty    |
        | GH_VERSION      | "latest" |
        | GH_SHA256_AMD64 | empty    |
        | GH_SHA256_AMD64 | "abc123" |
        | GH_SHA256_ARM64 | empty    |
        | GH_SHA256_ARM64 | "abc123" |

    @integration
    Scenario: A new gh release needs no code edit
      Given the GitHub Mixin Kit's source contains no gh version or archive digest
      And resolve-args prints a newer gh release than the last build
      When I run "bin/release build github-mixin"
      Then the kit image contains that gh version
      And its descriptor provides "gh" at that version

    @integration
    Scenario Outline: An archive that does not match its digest fails the build
      Given resolve-args prints a wrong <variable>
      When "github-mixin" is built for <platform>
      Then the build fails on a checksum mismatch
      And no kit image is produced

      Examples:
        | variable        | platform    |
        | GH_SHA256_AMD64 | linux/amd64 |
        | GH_SHA256_ARM64 | linux/arm64 |

    @integration
    Scenario Outline: The descriptor has no fallback gh release
      When "github.yaml" is built without its <arg> arg
      Then the build fails because <arg> is required

      Examples:
        | arg           |
        | kitVersion    |
        | ghVersion     |
        | ghSha256Amd64 |
        | ghSha256Arm64 |

  Rule: A kit image carries its own version, separate from the gh version

    @integration
    Scenario Outline: Local builds are Docker Sandbox Kits
      When I run "bin/release build <image>"
      Then the kit image has a "vnd.docker.sandbox.kit.descriptor" annotation
      And the descriptor has kind "mixin"
      And the descriptor version is the VERSION of "<image>"

      Examples:
        | image                |
        | github-mixin         |
        | creds-opencode-mixin |

    @integration
    Scenario: The repository stays a choice made at sandbox creation
      When I run "bin/release build github-mixin"
      Then the build does not ask for the "repo" arg
      And the descriptor still requires "repo"
      And the credential service is still "github-${{ kit.args.repo }}"
      And no reference to any other arg remains

    @integration
    Scenario: The GitHub Mixin Kit adds only gh
      When I run "bin/release build github-mixin"
      Then "/usr/local/bin/gh" is the only file added outside "/usr/share/sandbox/kit"

  Rule: A release build publishes each Mixin Kit to its own repository

    @integration
    Scenario Outline: Tags of a released Mixin Kit
      Given "<image>" is at version 0.1.0 and the UTC date is 2026-12-01
      When I run "bin/release build --release"
      Then "dunearchitect/<image>" has exactly these local tags:
        | tag            |
        | latest         |
        | 0.1.0          |
        | 0.1.0_20261201 |
      And "dunearchitect/pi-box" has no tag for "<image>"

      Examples:
        | image                |
        | github-mixin         |
        | creds-opencode-mixin |

    @integration
    Scenario: Existing images keep their repository and tags
      When I run "bin/release build --release"
      Then every Base image and Workload Kit is tagged in "dunearchitect/pi-box" as before

    @integration
    Scenario Outline: Mixin Kits meet the same release standard as other images
      When I run "bin/release build --release"
      Then "dunearchitect/<image>" is built for "linux/amd64" and "linux/arm64"
      And the bake of "mixin-kits" used "--load --pull --no-cache"
      And every platform has an attestation
      And every platform has a "vnd.docker.sandbox.kit.descriptor" annotation
      And every platform has an "org.opencontainers.image.revision" annotation, the commit it was built from
      And every platform has an "org.opencontainers.image.version" annotation, its VERSION

      Examples:
        | image                |
        | github-mixin         |
        | creds-opencode-mixin |

    @integration
    Scenario: Both platforms carry the same gh release
      When I run "bin/release build --release"
      Then the gh binary for each platform is from the GH_VERSION that resolve-args printed
      And the descriptor on each platform provides that gh version

    @integration
    Scenario: A rebuild of the same release picks up a newer gh
      Given "github-mixin" 0.1.0 was published on an earlier date with an older gh
      When I run "bin/release build --release" without cutting a release
      Then "dunearchitect/github-mixin:0.1.0" is the new build
      And the new build has its own snapshot tag
      And its descriptor provides the newer gh

    @fast
    Scenario Outline: Pending Mixin Kit changesets block a release build
      Given origin/main has a pending changeset for "<image>"
      When I run "bin/release build --release"
      Then it exits 1 with error "pending-changesets"
      And the error lists the changeset's path under "<directory>/.changeset/"

      Examples:
        | image                | directory                   |
        | github-mixin         | mixins/github               |
        | creds-opencode-mixin | mixins/credentials/opencode |

    @integration
    Scenario Outline: Local tags in any published repository block a release build
      Given the local tag "<tag>" exists
      When I run "bin/release build --release"
      Then it exits 1 with error "local-tags-exist" for "<repository>"
      And the error prints the "docker image rm" command for "<tag>"
      And nothing is built

      Examples:
        | repository                         | tag                                      |
        | dunearchitect/pi-box               | dunearchitect/pi-box:agent-shell         |
        | dunearchitect/github-mixin         | dunearchitect/github-mixin:0.1.0         |
        | dunearchitect/creds-opencode-mixin | dunearchitect/creds-opencode-mixin:0.1.0 |

    @integration
    Scenario: The push commands cover every repository
      When I run "bin/release build --release"
      Then its output ends with:
        """
        docker push -a dunearchitect/pi-box
        docker push -a dunearchitect/creds-opencode-mixin
        docker push -a dunearchitect/github-mixin
        """
      And nothing has been pushed

    @integration
    Scenario: No push command is printed when a Mixin Kit was not built
      Given "dunearchitect/github-mixin" is missing after the bakes
      When I run "bin/release build --release"
      Then it exits 1 with error "image-not-built" for "github-mixin"
      And no "docker push" command is printed

  Rule: Published Mixin Kits compose with the Workload Kits

    @manual
    Scenario Outline: Adding both Mixin Kits to a Workload Kit
      Given every image is published
      When I create a sandbox from "dunearchitect/pi-box:<workload>" with these Mixin Kits:
        | kit                                      | kit arg     |
        | dunearchitect/github-mixin:0.1.0         | repo=pi-box |
        | dunearchitect/creds-opencode-mixin:0.1.0 |             |
      Then sbx does not report a duplicate kit name
      And "gh --version" in the sandbox prints the version the descriptor provides

      Examples:
        | workload      |
        | pi-sbx        |
        | pi-sbx-docker |

    @manual
    Scenario: The published kit's handle is its repository name
      When I create a sandbox with "dunearchitect/github-mixin:0.1.0" and "--kit-arg github-mixin.repo=pi-box"
      Then the GitHub credential uses the "github-pi-box" secret

  Rule: A VERSION in images/ or mixins/ outside the known layouts is refused

    The known layouts are images/<name>/VERSION, mixins/<name>/VERSION
    (except mixins/credentials), and mixins/credentials/<name>/VERSION.
    Any other VERSION in images/ or mixins/ would need new handling, so it is an error.

    @fast
    Scenario Outline: A VERSION outside the known layouts is refused
      Given "<path>" contains "0.1.0"
      When I run "bin/release cut --dry-run"
      Then it exits 1 with error "unexpected-version" for "<path>"
      And the error lists the known layouts
      And nothing changes

      Examples: A new level of nesting in mixins/
        | path                           |
        | mixins/tools/something/VERSION |
        | mixins/credentials/VERSION     |

      Examples: Inside an image's directory
        | path                                      |
        | images/pi-sbx/scout/VERSION               |
        | images/pi-sbx/scout/deep/VERSION          |
        | mixins/github/scout/VERSION               |
        | mixins/credentials/opencode/scout/VERSION |

      Examples: Directly in images/ or mixins/
        | path           |
        | images/VERSION |
        | mixins/VERSION |

    @fast
    Scenario: A VERSION outside images/ and mixins/ is ignored
      Given "docs/VERSION" contains "0.1.0"
      When I run "bin/release cut --dry-run"
      Then it exits 0

    @fast
    Scenario Outline: Every command refuses before it acts
      Given "mixins/tools/something/VERSION" contains "0.1.0"
      When I run "bin/release <command>"
      Then it exits 1 with error "unexpected-version" for "mixins/tools/something/VERSION"
      And nothing is built
      And nothing changes

      Examples:
        | command                                           |
        | build                                             |
        | build github-mixin                                |
        | add github-mixin --patch --description "A change" |
        | cut                                               |
        | check                                             |

    @fast
    Scenario Outline: A directory without a VERSION is not refused
      Given a directory "<directory>" containing only "README.md"
      When I run "bin/release cut --dry-run"
      Then it exits 0

      Examples:
        | directory              |
        | mixins/tools/something |
        | mixins/github/scout    |
        | images/pi-sbx/scout    |

  Rule: The test suite treats Mixin Kits as images

    @integration
    Scenario Outline: bin/tests refuses while Mixin Kit tags exist locally
      Given the local tag "<tag>" exists
      When I run "bin/tests --int"
      Then it exits 1 before running any test
      And it prints the "docker image rm" command for "<tag>"

      Examples:
        | tag                              |
        | github-mixin:latest              |
        | dunearchitect/github-mixin:0.1.0 |

    @integration
    Scenario: Fixture repos start without pending Mixin Kit changesets
      Given the working tree has a pending changeset for "github-mixin"
      When a test copies the working tree into a fixture repo
      Then the fixture repo has no pending changesets

    @integration
    Scenario: bin/tests refuses while a VERSION is outside the known layouts
      Given "mixins/tools/something/VERSION" contains "0.1.0"
      When I run "bin/tests --int"
      Then it exits 1 before running any test
      And it names "mixins/tools/something/VERSION"
