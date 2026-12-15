#!/usr/bin/env bash
#
# The CustomResourceDefinitions of the machine.openshift.io API group (Machine,
# MachineSet and MachineHealthCheck) are delivered in the release payload by
# openshift/api (payload-manifests/crds). The install/ directory of this
# repository is copied into the operator image as its payload manifests, so a
# copy of one of these CRDs added here would give the cluster two sources for
# the same CRD.
#
# Fail if any manifest under install/ is a CustomResourceDefinition in the
# machine.openshift.io group.

set -o errexit
set -o nounset
set -o pipefail

REPO_ROOT="${1:-.}"
INSTALL_DIR="${REPO_ROOT}/install"

if [ ! -d "${INSTALL_DIR}" ]; then
  echo "error: ${INSTALL_DIR} does not exist" >&2
  exit 1
fi

manifest_list=$(mktemp)
trap 'rm -f "${manifest_list}"' EXIT

# Follow symlinks and match extensions case-insensitively, as manifests are
# read from the image regardless of either. Fail closed if any path cannot be
# listed.
if ! find -L "${INSTALL_DIR}" -type f \( -iname '*.yaml' -o -iname '*.yml' -o -iname '*.json' \) -print0 > "${manifest_list}"; then
  echo "error: failed to list the manifests under ${INSTALL_DIR}" >&2
  exit 1
fi

found=0
while IFS= read -r -d '' manifest; do
  # Print the name of every CustomResourceDefinition document in the file whose
  # name is in the machine.openshift.io group. Keys and values are matched
  # anywhere on a line so that block-style, flow-style and JSON manifests, with
  # single, double or no quotes, are all recognised.
  crds=$(awk '
    function flush() {
      if (crd && name != "") print name
      crd = 0
      name = ""
    }
    { sub(/\r$/, "") }
    /^---([[:space:]]|$)/ { flush(); next }
    /(^|[^[:alnum:]_])["\047]?kind["\047]?[[:space:]]*:[[:space:]]*["\047]?CustomResourceDefinition["\047]?([^[:alnum:]_]|$)/ { crd = 1 }
    name == "" && match($0, /(^|[^[:alnum:]_])["\047]?name["\047]?[[:space:]]*:[[:space:]]*["\047]?[a-z0-9][a-z0-9.-]*\.machine\.openshift\.io(["\047,}#[:space:]]|$)/) {
      value = substr($0, RSTART, RLENGTH)
      match(value, /[a-z0-9][a-z0-9.-]*\.machine\.openshift\.io/)
      name = substr(value, RSTART, RLENGTH)
    }
    END { flush() }
  ' "${manifest}")

  if [ -n "${crds}" ]; then
    while IFS= read -r crd; do
      echo "error: ${manifest} contains the ${crd} CustomResourceDefinition" >&2
    done <<< "${crds}"
    found=1
  fi
done < <(sort -z "${manifest_list}")

if [ "${found}" -ne 0 ]; then
  echo "CustomResourceDefinitions in the machine.openshift.io group are delivered in the release payload by openshift/api (payload-manifests/crds) and must not be added to install/." >&2
  exit 1
fi

echo "install/ does not contain any machine.openshift.io CustomResourceDefinition."
