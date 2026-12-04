Feature: YAML is the source of truth for image release versions

  Every release image has one canonical YAML file with a top-level `version`
  value. For a Workload Kit or Mixin Kit, this is the Kit descriptor. For a
  Base image, it is `images/<image>/<image>.yaml`, used as release metadata.
  The version is a single-line semantic version in X.Y.Z form. No per-image
  `VERSION` file is used; release tooling discovers images and reads versions
  from YAML.

  Scenario: Discover every image from its canonical YAML file
    Given every image has exactly one designated YAML file with a top-level version
    And no image has a VERSION file
    When I run `bin/release images` without a running Docker daemon
    Then every image in the build graph is listed exactly once
    And each image is associated with its existing image directory
    And unrelated YAML files are not treated as image version sources

  Scenario: A Base image has release metadata without being a Kit
    Given the Base image "agent-shell" has the file `images/agent-shell/agent-shell.yaml`
    And that file has the top-level version "0.4.0"
    When release tooling reads the version of "agent-shell"
    Then it returns "0.4.0"
    And it does not treat the file as a Docker Sandbox Kit descriptor

  Scenario: A Kit descriptor declares its own version
    Given the Workload Kit descriptor for "pi-sbx" has the top-level version "1.2.3"
    When I build the "pi-sbx" Kit image
    Then its embedded Kit descriptor has version "1.2.3"
    And the descriptor does not require a "kitVersion" argument
    And the "pi-sbx" target does not pass a "kitVersion" build argument

  Scenario: A Mixin Kit descriptor declares its own version
    Given the Mixin Kit descriptor for "github-mixin" has the top-level version "0.3.0"
    When I build the "github-mixin" Kit image
    Then its embedded Kit descriptor has version "0.3.0"
    And the descriptor does not require a "kitVersion" argument
    And the "github-mixin" target does not pass a "kitVersion" build argument

  Scenario: The Kit release version is distinct from its software version
    Given the Workload Kit descriptor for "pi-sbx" has version "1.2.3"
    And its "piVersion" argument resolves to "3.1.4"
    When I build the "pi-sbx" Kit image
    Then the embedded Kit descriptor has version "1.2.3"
    And the Kit continues to provide Pi version "3.1.4"

  Scenario: Release metadata uses the canonical YAML version
    Given the canonical YAML file for an image has version "1.2.3"
    When I run `bin/release build --release`
    Then the image's versioned release tags use "1.2.3"
    And its OCI version metadata uses "1.2.3"
    And, for a Kit image, its embedded Kit descriptor has version "1.2.3"

  Scenario: Reject missing or invalid YAML versions before changing an image
    Given an image's canonical YAML file has a missing, duplicated, or invalid top-level version
    When a build or release cut reads that image's version
    Then the command fails with the image and YAML file identified
    And it does not build, tag, update, or commit a partial release for that image

  Scenario: Cut writes the next version to the canonical YAML file
    Given an image has a valid version in its canonical YAML file
    And it has one or more valid pending changesets
    When I run `bin/release cut`
    Then the version in the canonical YAML file is bumped by the largest changeset size
    And the image's CHANGELOG.md is prepended with the changeset entries
    And the consumed changesets are removed
    And no VERSION file is created or updated
    And the release changes are committed as one release commit

  Scenario: Dry-run cut reads YAML without changing files
    Given an image has a valid version in its canonical YAML file
    And it has a pending changeset
    When I run `bin/release cut --dry-run`
    Then the output reports the image and its proposed next version
    And the canonical YAML file, CHANGELOG.md, and changesets are unchanged

  Scenario: A direct version edit is rejected by the changeset check
    Given a branch directly changes an existing image's top-level YAML version
    When I run `bin/release check`
    Then the check reports that release versions must be changed by `bin/release cut`
    And the version-only edit is not treated as an image material change

  Scenario: Other Kit descriptor changes remain material
    Given a branch changes a Kit descriptor field other than its top-level version
    When I run `bin/release check`
    Then the descriptor change is treated as a material change to that Kit image
    And the Kit image requires a changeset
    And downstream images retain the existing changeset-size requirements

  Scenario: Base image version metadata is not material image content
    Given a branch adds or changes only a Base image's release-metadata YAML
    When I run `bin/release check`
    Then that metadata change does not require a changeset
    And changes to the Base image's build inputs remain material

  Scenario: A cut is the only operation that updates release versions
    Given an image has pending changesets
    When `bin/release cut` computes its next version
    Then it writes that version to the image's canonical YAML file
    And build, list, add, and check operations do not write image versions
