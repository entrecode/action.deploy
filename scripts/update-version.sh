#!/usr/bin/env bash
# Writes version and gitsha of one app into its version.yaml in ec.argocd.
#
# Usage: update-version.sh <app-dir> <yq-path> <version> <gitsha>
#
# <app-dir>  e.g. apps/stage/dssv/dssv-api (holds version.yaml and Chart.yaml)
# <yq-path>  e.g. .api; empty = default path (.service for service apps, else .node)
#
# Which keys get written depends on the Helm chart behind <yq-path> in Chart.yaml:
#   chart "service" -> <yq-path>.image.tag and <yq-path>.gitsha
#   anything else   -> <yq-path>.version   and <yq-path>.gitsha (node chart, as before)
# The dependency is matched by its alias, or by its name if it has no alias.
set -euo pipefail

APP_DIR=${1:?app dir missing}
YQ_PATH=${2:-}
VERSION=${3:?version missing}
GITSHA=${4:?gitsha missing}

VERSION_FILE="${APP_DIR}/version.yaml"
CHART_FILE="${APP_DIR}/Chart.yaml"

if [[ ! -f "${VERSION_FILE}" ]]; then
  echo "::warning::Skipping $(basename "${APP_DIR}"): ${VERSION_FILE} does not exist yet"
  exit 0
fi

# Prints the chart name of the dependency whose alias (or name) is $1, or nothing.
chart_for() {
  [[ -f "${CHART_FILE}" ]] || return 0
  KEY="$1" yq '[.dependencies[] | select((.alias // .name) == strenv(KEY)) | .name] | .[0] // ""' "${CHART_FILE}"
}

if [[ -z "${YQ_PATH}" ]]; then
  if [[ "$(chart_for service)" == "service" ]]; then
    YQ_PATH=.service
  else
    YQ_PATH=.node
  fi
fi

if [[ "$(chart_for "${YQ_PATH#.}")" == "service" ]]; then
  TAG_PATH="${YQ_PATH}.image.tag"
else
  TAG_PATH="${YQ_PATH}.version"
fi

TAG_PATH="${TAG_PATH}" SHA_PATH="${YQ_PATH}.gitsha" VERSION="${VERSION}" GITSHA="${GITSHA}" \
  yq eval -i 'eval(strenv(TAG_PATH)) = strenv(VERSION) | eval(strenv(SHA_PATH)) = strenv(GITSHA)' "${VERSION_FILE}"

echo "${VERSION_FILE}: ${TAG_PATH} = ${VERSION}, ${YQ_PATH}.gitsha = ${GITSHA}"
