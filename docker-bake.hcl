# ..:: variables ::..
# --release flag
variable "CUT_RELEASE" {
  type    = bool
  default = false
}

variable "SEMVER_REGEX" {
  default = "^((0|[1-9]\\d*)[.](0|[1-9]\\d*)[.](0|[1-9]\\d*))?$"
}

variable "GIT_SHA" {
  default = ""
}

# VERSION from each image
variable "AGENT_SHELL_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || AGENT_SHELL_VERSION != ""
    error_message = "AGENT_SHELL_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, AGENT_SHELL_VERSION))
    error_message = "AGENT_SHELL_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "AGENT_SHELL_DOCKER_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || AGENT_SHELL_DOCKER_VERSION != ""
    error_message = "AGENT_SHELL_DOCKER_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, AGENT_SHELL_DOCKER_VERSION))
    error_message = "AGENT_SHELL_DOCKER_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "PI_SBX_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || PI_SBX_VERSION != ""
    error_message = "PI_SBX_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, PI_SBX_VERSION))
    error_message = "PI_SBX_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "PI_SBX_DOCKER_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || PI_SBX_DOCKER_VERSION != ""
    error_message = "PI_SBX_DOCKER_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, PI_SBX_DOCKER_VERSION))
    error_message = "PI_SBX_DOCKER_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "GITHUB_MIXIN_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || GITHUB_MIXIN_VERSION != ""
    error_message = "GITHUB_MIXIN_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, GITHUB_MIXIN_VERSION))
    error_message = "GITHUB_MIXIN_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "CREDS_OPENCODE_MIXIN_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || CREDS_OPENCODE_MIXIN_VERSION != ""
    error_message = "CREDS_OPENCODE_MIXIN_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, CREDS_OPENCODE_MIXIN_VERSION))
    error_message = "CREDS_OPENCODE_MIXIN_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "PI_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || PI_VERSION != ""
    error_message = "PI_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, PI_VERSION))
    error_message = "PI_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "GH_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || GH_VERSION != ""
    error_message = "GH_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, GH_VERSION))
    error_message = "GH_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "GH_SHA256_AMD64" {
  default = ""

  validation {
    condition = !CUT_RELEASE || GH_SHA256_AMD64 != ""
    error_message = "GH_SHA256_AMD64 is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^([0-9a-f]{64})?$", GH_SHA256_AMD64))
    error_message = "GH_SHA256_AMD64 must be 64 lowercase hex digits"
  }
}

variable "GH_SHA256_ARM64" {
  default = ""

  validation {
    condition = !CUT_RELEASE || GH_SHA256_ARM64 != ""
    error_message = "GH_SHA256_ARM64 is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^([0-9a-f]{64})?$", GH_SHA256_ARM64))
    error_message = "GH_SHA256_ARM64 must be 64 lowercase hex digits"
  }
}

# Local agent-shell digest, set by bin/release after building Base images
variable "AGENT_SHELL_DIGEST" {
  default = ""

  validation {
    condition = can(regex("^(sha256:[0-9a-f]{64})?$", AGENT_SHELL_DIGEST))
    error_message = "AGENT_SHELL_DIGEST must be in format sha256:<64 hex digits>"
  }
}

# Local agent-shell-docker digest, set by bin/release after building Base images
variable "AGENT_SHELL_DOCKER_DIGEST" {
  default = ""

  validation {
    condition = can(regex("^(sha256:[0-9a-f]{64})?$", AGENT_SHELL_DOCKER_DIGEST))
    error_message = "AGENT_SHELL_DOCKER_DIGEST must be in format sha256:<64 hex digits>"
  }
}

variable "SNAPSHOT_DATE" {
  default = ""

  validation {
    condition = !CUT_RELEASE || SNAPSHOT_DATE != ""
    error_message = "SNAPSHOT_DATE is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^(\\d{4}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\\d|3[01]))?$", SNAPSHOT_DATE))
    error_message = "SNAPSHOT_DATE must be in format YYYYMMDD"
  }
}

# ..:: functions ::..
# Append version and snapshot to tags only when using CUT_RELEASE
function "tags" {
  params = [image, version]
  result = CUT_RELEASE ? [
    "dunearchitect/pi-box:${image}",
    "dunearchitect/pi-box:${image}_${version}",
    "dunearchitect/pi-box:${image}_${version}_${SNAPSHOT_DATE}",
  ] : ["${image}"]
}

function "mixin_kit_tags" {
  params = [image, version]
  result = CUT_RELEASE ? [
    "dunearchitect/${image}:latest",
    "dunearchitect/${image}:${version}",
    "dunearchitect/${image}:${version}_${SNAPSHOT_DATE}",
  ] : ["${image}"]
}

# Returns the Base image digest, used by Workload Kit builds
function "base_image_tag" {
  params = [image, digest]
  result = digest == "" ? "dunearchitect/pi-box:${image}" : "${tags(image, "")[0]}@${digest}"
}

# ..:: build utils ::..
# Default build when no image names are passed to `docker buildx bake`
# (bin/release bakes base-images and workload-kits separately instead)
group "default" {
  targets = ["base-images", "workload-kits", "mixin-kits"]
}

# Built first by bin/release, so Workload Kits can pin to their digests
group "base-images" {
  targets = ["agent-shell", "agent-shell-docker"]
}

# Built by bin/release after base-images, in a second bake
group "workload-kits" {
  targets = ["pi-sbx", "pi-sbx-docker"]
}

group "mixin-kits" {
  targets = ["creds-opencode-mixin", "github-mixin"]
}

# Multi-platform build and attestation only when using CUT_RELEASE
target "_common" {
  platforms = CUT_RELEASE ? ["linux/amd64", "linux/arm64"] : []
  attest    = CUT_RELEASE ? ["type=sbom", "type=provenance,mode=max"] : []
  labels = {
    "org.opencontainers.image.revision" = GIT_SHA
  }
}

# ..:: build targets ::..
target "agent-shell" {
  inherits = ["_common"]
  context  = "images/agent-shell"
  tags     = tags("agent-shell", AGENT_SHELL_VERSION)
  labels = {
    "org.opencontainers.image.version" = AGENT_SHELL_VERSION
  }
}

target "agent-shell-docker" {
  inherits = ["_common"]
  context  = "images/agent-shell-docker"
  # Replaces the remote agent-shell dependency with the one just built
  contexts = {
    "dunearchitect/pi-box:agent-shell" = "target:agent-shell"
  }
  tags = tags("agent-shell-docker", AGENT_SHELL_DOCKER_VERSION)
  labels = {
    "org.opencontainers.image.version" = AGENT_SHELL_DOCKER_VERSION
  }
}

target "pi-sbx" {
  inherits   = ["_common"]
  context    = "images/pi-sbx"
  dockerfile = "pi.yaml"
  args = {
    kitVersion = PI_SBX_VERSION
    piVersion  = PI_VERSION
    # The Kit frontend does not support contexts, so the Base image is passed as an arg
    baseImage  = base_image_tag("agent-shell", AGENT_SHELL_DIGEST)
  }
  tags = tags("pi-sbx", PI_SBX_VERSION)
  labels = {
    "org.opencontainers.image.version" = PI_SBX_VERSION
  }
}

target "pi-sbx-docker" {
  inherits   = ["_common"]
  context    = "images/pi-sbx-docker"
  dockerfile = "pi.yaml"
  args = {
    kitVersion = PI_SBX_DOCKER_VERSION
    piVersion  = PI_VERSION
    # The Kit frontend does not support contexts, so the Base image is passed as an arg
    baseImage  = base_image_tag("agent-shell-docker", AGENT_SHELL_DOCKER_DIGEST)
  }
  tags = tags("pi-sbx-docker", PI_SBX_DOCKER_VERSION)
  labels = {
    "org.opencontainers.image.version" = PI_SBX_DOCKER_VERSION
  }
}

target "github-mixin" {
  inherits   = ["_common"]
  context    = "mixins/github"
  dockerfile = "github.yaml"
  args = {
    kitVersion    = GITHUB_MIXIN_VERSION
    ghVersion     = GH_VERSION
    ghSha256Amd64 = GH_SHA256_AMD64
    ghSha256Arm64 = GH_SHA256_ARM64
  }
  tags = mixin_kit_tags("github-mixin", GITHUB_MIXIN_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${GITHUB_MIXIN_VERSION}",
  ]
}

target "creds-opencode-mixin" {
  inherits   = ["_common"]
  context    = "mixins/credentials/opencode"
  dockerfile = "opencode.yaml"
  args = {
    kitVersion = CREDS_OPENCODE_MIXIN_VERSION
  }
  tags = mixin_kit_tags("creds-opencode-mixin", CREDS_OPENCODE_MIXIN_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${CREDS_OPENCODE_MIXIN_VERSION}",
  ]
}
