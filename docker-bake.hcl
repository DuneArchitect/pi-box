variable "RELEASE_MODE" {
  type    = bool
  default = false
}

variable "GIT_SHA" {
  default = ""
}

variable "SNAPSHOT_DATE" {
  default = ""
}

variable "AGENT_SHELL_VERSION" {
  default = ""
}

variable "AGENT_SHELL_DOCKER_VERSION" {
  default = ""
}

function "tags" {
  params = [image, version]
  result = RELEASE_MODE ? [
    "dunearchitect/pi-box:${image}",
    "dunearchitect/pi-box:${image}_${version}",
    "dunearchitect/pi-box:${image}_${version}_${SNAPSHOT_DATE}",
  ] : ["dunearchitect/pi-box:${image}"]
}

group "default" {
  targets = ["agent-shell", "agent-shell-docker"]
}

target "_common" {
  platforms = RELEASE_MODE ? ["linux/amd64", "linux/arm64"] : []
  attest    = RELEASE_MODE ? ["type=sbom", "type=provenance,mode=max"] : []
  labels = {
    "org.opencontainers.image.revision" = GIT_SHA
  }
}

target "agent-shell" {
  inherits = ["_common"]
  context  = "agent-shell"
  tags     = tags("agent-shell", AGENT_SHELL_VERSION)
  labels = {
    "org.opencontainers.image.version" = AGENT_SHELL_VERSION
  }
}

target "agent-shell-docker" {
  inherits = ["_common"]
  context  = "agent-shell-docker"
  contexts = {
    "dunearchitect/pi-box:agent-shell" = "target:agent-shell"
  }
  tags = tags("agent-shell-docker", AGENT_SHELL_DOCKER_VERSION)
  labels = {
    "org.opencontainers.image.version" = AGENT_SHELL_DOCKER_VERSION
  }
}

# Future Workload Kit targets go here: pi-sbx, pi-sbx-docker.
