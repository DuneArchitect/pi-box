variable "AGENT_SHELL_VERSION" {
  default = ""
}

variable "AGENT_SHELL_DOCKER_VERSION" {
  default = ""
}

variable "SNAPSHOT_DATE" {
  default = ""
}

variable "GIT_SHA" {
  default = ""
}

variable "OCI_LAYOUT_DIR" {
  default = ""
}

function "tags" {
  params = [image, version]
  result = concat(
    ["dunearchitect/pi-box:${image}"],
    version == "" ? [] : ["dunearchitect/pi-box:${image}_${version}"],
    version == "" || SNAPSHOT_DATE == "" ? [] : ["dunearchitect/pi-box:${image}_${version}_${SNAPSHOT_DATE}"],
  )
}

function "layout" {
  params = [image]
  result = OCI_LAYOUT_DIR == "" ? [] : ["type=oci,tar=false,dest=${OCI_LAYOUT_DIR}/${image}"]
}

group "default" {
  targets = ["agent-shell", "agent-shell-docker"]
}

target "_common" {
  platforms = ["linux/amd64", "linux/arm64"]
  attest = [
    "type=sbom",
    "type=provenance,mode=max",
  ]
  labels = {
    "org.opencontainers.image.revision" = GIT_SHA
  }
}

target "agent-shell" {
  inherits = ["_common"]
  context  = "agent-shell"
  tags     = tags("agent-shell", AGENT_SHELL_VERSION)
  output   = layout("agent-shell")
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
  tags   = tags("agent-shell-docker", AGENT_SHELL_DOCKER_VERSION)
  output = layout("agent-shell-docker")
  labels = {
    "org.opencontainers.image.version" = AGENT_SHELL_DOCKER_VERSION
  }
}

# Placeholder: Workload Kit targets `pi-sbx` (FROM agent-shell) and `pi-sbx-docker`
# (FROM agent-shell-docker) will be added here once pi-sbx/ is reviewed.
# Nothing under pi-sbx/ is built yet.
