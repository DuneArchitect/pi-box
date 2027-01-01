# ..:: variables ::..
# --release flag
variable "CUT_RELEASE" {
  type    = bool
  default = false
}

variable "RELEASE_MIXIN" {
  default = ""
}

variable "SEMVER_REGEX" {
  default = "^((0|[1-9]\\d*)[.](0|[1-9]\\d*)[.](0|[1-9]\\d*))?$"
}

variable "GIT_SHA" {
  default = ""
}

# Version from each Kit descriptor
variable "AGENT_SHELL_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || RELEASE_MIXIN != "" || AGENT_SHELL_VERSION != ""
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
    condition = !CUT_RELEASE || RELEASE_MIXIN != "" || AGENT_SHELL_DOCKER_VERSION != ""
    error_message = "AGENT_SHELL_DOCKER_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, AGENT_SHELL_DOCKER_VERSION))
    error_message = "AGENT_SHELL_DOCKER_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "PI_KIT_CONTEXT_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || RELEASE_MIXIN != "" || PI_KIT_CONTEXT_VERSION != ""
    error_message = "PI_KIT_CONTEXT_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, PI_KIT_CONTEXT_VERSION))
    error_message = "PI_KIT_CONTEXT_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "PI_KIT_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || RELEASE_MIXIN != "" || PI_KIT_VERSION != ""
    error_message = "PI_KIT_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, PI_KIT_VERSION))
    error_message = "PI_KIT_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "PI_DOCKER_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || RELEASE_MIXIN != "" || PI_DOCKER_VERSION != ""
    error_message = "PI_DOCKER_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, PI_DOCKER_VERSION))
    error_message = "PI_DOCKER_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "GITHUB_MIXIN_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "github-mixin") || GITHUB_MIXIN_VERSION != ""
    error_message = "GITHUB_MIXIN_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, GITHUB_MIXIN_VERSION))
    error_message = "GITHUB_MIXIN_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "CREDS_OPENAI_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "creds-openai") || CREDS_OPENAI_VERSION != ""
    error_message = "CREDS_OPENAI_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, CREDS_OPENAI_VERSION))
    error_message = "CREDS_OPENAI_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "CREDS_OPENAI_ACCOUNT_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "creds-openai-account") || CREDS_OPENAI_ACCOUNT_VERSION != ""
    error_message = "CREDS_OPENAI_ACCOUNT_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, CREDS_OPENAI_ACCOUNT_VERSION))
    error_message = "CREDS_OPENAI_ACCOUNT_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "CREDS_OPENCODE_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "creds-opencode") || CREDS_OPENCODE_VERSION != ""
    error_message = "CREDS_OPENCODE_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, CREDS_OPENCODE_VERSION))
    error_message = "CREDS_OPENCODE_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "NETWORK_POLICY_MIXIN_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "network-policy-mixin") || NETWORK_POLICY_MIXIN_VERSION != ""
    error_message = "NETWORK_POLICY_MIXIN_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, NETWORK_POLICY_MIXIN_VERSION))
    error_message = "NETWORK_POLICY_MIXIN_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "VIM_MIXIN_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "vim-mixin") || VIM_MIXIN_VERSION != ""
    error_message = "VIM_MIXIN_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex(SEMVER_REGEX, VIM_MIXIN_VERSION))
    error_message = "VIM_MIXIN_VERSION must be in format <major>.<minor>.<patch>: 0.0.0"
  }
}

variable "CRYSTAL_MIXIN_VERSION" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "crystal-mixin") || CRYSTAL_MIXIN_VERSION != "") && can(regex(SEMVER_REGEX, CRYSTAL_MIXIN_VERSION))
    error_message = "CRYSTAL_MIXIN_VERSION must be a kit version in X.Y.Z format for a release"
  }
}

variable "CRYSTAL_VERSION" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "crystal-mixin") || CRYSTAL_VERSION != "") && can(regex(SEMVER_REGEX, CRYSTAL_VERSION))
    error_message = "CRYSTAL_VERSION must be a stable X.Y.Z release version"
  }
}

variable "CRYSTAL_PACKAGE_REVISION" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "crystal-mixin") || CRYSTAL_PACKAGE_REVISION != "") && can(regex("^([1-9][0-9]*)?$", CRYSTAL_PACKAGE_REVISION))
    error_message = "CRYSTAL_PACKAGE_REVISION must be a positive integer"
  }
}

variable "CRYSTAL_SHA256_AMD64" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "crystal-mixin") || CRYSTAL_SHA256_AMD64 != "") && can(regex("^([0-9a-f]{64})?$", CRYSTAL_SHA256_AMD64))
    error_message = "CRYSTAL_SHA256_AMD64 must be a 64-character lowercase SHA-256 digest"
  }
}

variable "CRYSTAL_SHA256_ARM64" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "crystal-mixin") || CRYSTAL_SHA256_ARM64 != "") && can(regex("^([0-9a-f]{64})?$", CRYSTAL_SHA256_ARM64))
    error_message = "CRYSTAL_SHA256_ARM64 must be a 64-character lowercase SHA-256 digest"
  }
}

variable "PYTHON3_MIXIN_VERSION" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "python3-mixin") || PYTHON3_MIXIN_VERSION != "") && can(regex(SEMVER_REGEX, PYTHON3_MIXIN_VERSION))
    error_message = "PYTHON3_MIXIN_VERSION must be a kit version in X.Y.Z format for a release"
  }
}

variable "PYTHON3_VERSION" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "python3-mixin") || PYTHON3_VERSION != "") && can(regex("^(3[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*))?$", PYTHON3_VERSION))
    error_message = "PYTHON3_VERSION must be a stable CPython 3 release version"
  }
}

variable "PYTHON3_BUILD_TAG" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "python3-mixin") || PYTHON3_BUILD_TAG != "") && can(regex("^([0-9]{8})?$", PYTHON3_BUILD_TAG))
    error_message = "PYTHON3_BUILD_TAG must be an eight-digit release tag"
  }
}

variable "PYTHON3_SHA256_AMD64" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "python3-mixin") || PYTHON3_SHA256_AMD64 != "") && can(regex("^([0-9a-f]{64})?$", PYTHON3_SHA256_AMD64))
    error_message = "PYTHON3_SHA256_AMD64 must be a 64-character lowercase SHA-256 digest"
  }
}

variable "PYTHON3_SHA256_ARM64" {
  default = ""

  validation {
    condition = (!CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "python3-mixin") || PYTHON3_SHA256_ARM64 != "") && can(regex("^([0-9a-f]{64})?$", PYTHON3_SHA256_ARM64))
    error_message = "PYTHON3_SHA256_ARM64 must be a 64-character lowercase SHA-256 digest"
  }
}

# Resolved by mixins/vim/resolve-args for each build
variable "VIM_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "vim-mixin") || VIM_VERSION != ""
    error_message = "VIM_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^([0-9]+[.][0-9]+[.][0-9]+)?$", VIM_VERSION))
    error_message = "VIM_VERSION must be a stable X.Y.Z tag version"
  }
}

variable "VIM_SHA256" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "vim-mixin") || VIM_SHA256 != ""
    error_message = "VIM_SHA256 is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^([0-9a-f]{64})?$", VIM_SHA256))
    error_message = "VIM_SHA256 must be a 64-character lowercase SHA-256 digest"
  }
}

variable "FZF_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "vim-mixin") || FZF_VERSION != ""
    error_message = "FZF_VERSION is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^([0-9]+[.][0-9]+[.][0-9]+)?$", FZF_VERSION))
    error_message = "FZF_VERSION must be a stable X.Y.Z release version"
  }
}

variable "FZF_SHA256_AMD64" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "vim-mixin") || FZF_SHA256_AMD64 != ""
    error_message = "FZF_SHA256_AMD64 is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^([0-9a-f]{64})?$", FZF_SHA256_AMD64))
    error_message = "FZF_SHA256_AMD64 must be a 64-character lowercase SHA-256 digest"
  }
}

variable "FZF_SHA256_ARM64" {
  default = ""

  validation {
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "vim-mixin") || FZF_SHA256_ARM64 != ""
    error_message = "FZF_SHA256_ARM64 is required when CUT_RELEASE is set."
  }

  validation {
    condition = can(regex("^([0-9a-f]{64})?$", FZF_SHA256_ARM64))
    error_message = "FZF_SHA256_ARM64 must be a 64-character lowercase SHA-256 digest"
  }
}

variable "PI_VERSION" {
  default = ""

  validation {
    condition = !CUT_RELEASE || RELEASE_MIXIN != "" || PI_VERSION != ""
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
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "github-mixin") || GH_VERSION != ""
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
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "github-mixin") || GH_SHA256_AMD64 != ""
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
    condition = !CUT_RELEASE || (RELEASE_MIXIN != "" && RELEASE_MIXIN != "github-mixin") || GH_SHA256_ARM64 != ""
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

# Local pi-kit-context digest, set by bin/release after building Base images
variable "PI_KIT_CONTEXT_DIGEST" {
  default = ""

  validation {
    condition = can(regex("^(sha256:[0-9a-f]{64})?$", PI_KIT_CONTEXT_DIGEST))
    error_message = "PI_KIT_CONTEXT_DIGEST must be in format sha256:<64 hex digits>"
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

# Returns an image reference for a Workload Kit build arg:
# <name:tag@digest> when digest is set, otherwise the published dunearchitect/pi-box:<image>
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
  targets = ["agent-shell", "agent-shell-docker", "pi-kit-context"]
}

# Built by bin/release after base-images, in a second bake
group "workload-kits" {
  targets = ["pi", "pi-docker"]
}

group "mixin-kits" {
  targets = ["creds-openai", "creds-openai-account", "creds-opencode", "crystal-mixin", "github-mixin", "network-policy-mixin", "python3-mixin", "vim-mixin"]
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

target "pi-kit-context" {
  inherits = ["_common"]
  context  = "extensions/pi-kit-context"
  tags     = tags("pi-kit-context", PI_KIT_CONTEXT_VERSION)
  labels = {
    "org.opencontainers.image.version" = PI_KIT_CONTEXT_VERSION
  }
}

target "pi" {
  inherits   = ["_common"]
  context    = "images/pi"
  dockerfile = "pi.yaml"
  args = {
    piVersion  = PI_VERSION
    # The Kit frontend does not support contexts, so the Base image and pi-kit-context are passed as args
    baseImage  = base_image_tag("agent-shell", AGENT_SHELL_DIGEST)
    piKitContextImage = base_image_tag("pi-kit-context", PI_KIT_CONTEXT_DIGEST)
  }
  tags = tags("pi", PI_KIT_VERSION)
  labels = {
    "org.opencontainers.image.version" = PI_KIT_VERSION
  }
}

target "pi-docker" {
  inherits   = ["_common"]
  context    = "images/pi-docker"
  dockerfile = "pi-docker.yaml"
  args = {
    piVersion  = PI_VERSION
    # The Kit frontend does not support contexts, so the Base image and pi-kit-context are passed as args
    baseImage  = base_image_tag("agent-shell-docker", AGENT_SHELL_DOCKER_DIGEST)
    piKitContextImage = base_image_tag("pi-kit-context", PI_KIT_CONTEXT_DIGEST)
  }
  tags = tags("pi-docker", PI_DOCKER_VERSION)
  labels = {
    "org.opencontainers.image.version" = PI_DOCKER_VERSION
  }
}

target "crystal-mixin" {
  inherits   = ["_common"]
  context    = "mixins/crystal"
  dockerfile = "crystal-mixin.yaml"
  args = {
    crystalVersion         = CRYSTAL_VERSION
    crystalPackageRevision = CRYSTAL_PACKAGE_REVISION
    crystalSha256Amd64     = CRYSTAL_SHA256_AMD64
    crystalSha256Arm64     = CRYSTAL_SHA256_ARM64
  }
  tags = mixin_kit_tags("crystal-mixin", CRYSTAL_MIXIN_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${CRYSTAL_MIXIN_VERSION}",
  ]
}

target "github-mixin" {
  inherits   = ["_common"]
  context    = "mixins/github"
  dockerfile = "github-mixin.yaml"
  args = {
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

target "creds-openai" {
  inherits   = ["_common"]
  context    = "mixins/credentials/openai"
  dockerfile = "creds-openai.yaml"
  tags = mixin_kit_tags("creds-openai", CREDS_OPENAI_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${CREDS_OPENAI_VERSION}",
  ]
}

target "creds-openai-account" {
  inherits   = ["_common"]
  context    = "mixins/credentials/openai-account"
  dockerfile = "creds-openai-account.yaml"
  tags = mixin_kit_tags("creds-openai-account", CREDS_OPENAI_ACCOUNT_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${CREDS_OPENAI_ACCOUNT_VERSION}",
  ]
}

target "creds-opencode" {
  inherits   = ["_common"]
  context    = "mixins/credentials/opencode"
  dockerfile = "creds-opencode.yaml"
  tags = mixin_kit_tags("creds-opencode", CREDS_OPENCODE_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${CREDS_OPENCODE_VERSION}",
  ]
}

target "network-policy-mixin" {
  inherits   = ["_common"]
  context    = "mixins/network-policy"
  dockerfile = "network-policy-mixin.yaml"
  tags       = mixin_kit_tags("network-policy-mixin", NETWORK_POLICY_MIXIN_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${NETWORK_POLICY_MIXIN_VERSION}",
  ]
}

target "python3-mixin" {
  inherits   = ["_common"]
  context    = "mixins/python3"
  dockerfile = "python3-mixin.yaml"
  args = {
    python3Version     = PYTHON3_VERSION
    python3BuildTag    = PYTHON3_BUILD_TAG
    python3Sha256Amd64 = PYTHON3_SHA256_AMD64
    python3Sha256Arm64 = PYTHON3_SHA256_ARM64
  }
  tags = mixin_kit_tags("python3-mixin", PYTHON3_MIXIN_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${PYTHON3_MIXIN_VERSION}",
  ]
}

target "vim-mixin" {
  inherits   = ["_common"]
  context    = "mixins/vim"
  dockerfile = "vim-mixin.yaml"
  args = {
    vimVersion    = VIM_VERSION
    vimSha256     = VIM_SHA256
    fzfVersion    = FZF_VERSION
    fzfSha256Amd64 = FZF_SHA256_AMD64
    fzfSha256Arm64 = FZF_SHA256_ARM64
  }
  tags = mixin_kit_tags("vim-mixin", VIM_MIXIN_VERSION)
  annotations = [
    "manifest:org.opencontainers.image.revision=${GIT_SHA}",
    "manifest:org.opencontainers.image.version=${VIM_MIXIN_VERSION}",
  ]
}
