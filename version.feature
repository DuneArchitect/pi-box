Feature: Kit descriptors are the source of truth for Kit image release versions

  Release tooling reads each image's version from the top-level `version` in
  its image-named YAML file. For a Kit image, this is its Kit descriptor. The
  version is a single-line semantic version in X.Y.Z form. No per-image
  `VERSION` file is used; release tooling discovers images and reads versions
  from these files.

  Scenario: Discover every image from its image-named YAML file
    Given every image has an image-named YAML file with a top-level version
    And no image has a VERSION file
    When I run `bin/release images` without a running Docker daemon
    Then every image in the build graph is listed exactly once
    And each image is associated with its existing image directory
    And unrelated YAML files are not treated as image version sources

  Scenario: Release tooling pulls a Kit image version from its Kit descriptor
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

  Scenario: Release tags and OCI metadata use the version from the Kit descriptor
    Given the Kit descriptor for "pi-sbx" has version "1.2.3"
    When I run `bin/release build --release`
    Then the image's versioned release tags use "1.2.3"
    And its OCI version metadata uses "1.2.3"
    And its embedded Kit descriptor has version "1.2.3"

  Scenario: Reject missing or invalid versions before changing an image
    Given an image's YAML version source has a missing, duplicated, or invalid top-level version
    When a build or release cut reads that image's version
    Then the command fails with the image and YAML file identified
    And it does not build, tag, update, or commit a partial release for that image

  Scenario: Cut writes the next version to the image's YAML version source
    Given an image has a valid version in its YAML version source
    And it has one or more valid pending changesets
    When I run `bin/release cut`
    Then the version in the image's YAML version source is bumped by the largest changeset size
    And the image's CHANGELOG.md is prepended with the changeset entries
    And the consumed changesets are removed
    And no VERSION file is created or updated
    And the release changes are committed as one release commit

  Scenario: Dry-run cut reads the version source without changing files
    Given an image has a valid version in its YAML version source
    And it has a pending changeset
    When I run `bin/release cut --dry-run`
    Then the output reports the image and its proposed next version
    And the YAML version source, CHANGELOG.md, and changesets are unchanged

  Scenario: A direct version edit is rejected by the changeset check
    Given a branch directly changes an existing image's version
    When I run `bin/release check`
    Then the check reports that release versions must be changed by `bin/release cut`
    And the version-only edit is not treated as an image material change

  Scenario: Other Kit descriptor changes remain material
    Given a branch changes a Kit descriptor field other than its top-level version
    When I run `bin/release check`
    Then the descriptor change is treated as a material change to that Kit image
    And the Kit image requires a changeset
    And downstream images retain the existing changeset-size requirements

  Scenario: Non-build input changes are not material image content
    Given a branch adds or changes an image file that is not a build input
    When I run `bin/release check`
    Then that change does not require a changeset
    And changes to the image's build inputs remain material

  Scenario: A cut is the only operation that updates release versions
    Given an image has pending changesets
    When `bin/release cut` computes its next version
    Then it writes that version to the image's YAML version source
    And build, list, add, and check operations do not write image versions
