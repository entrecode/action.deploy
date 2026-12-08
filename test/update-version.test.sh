#!/usr/bin/env bash
# Tests for scripts/update-version.sh. Needs bash and yq v4. Run: test/update-version.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/scripts/update-version.sh"
WORK=$(mktemp -d)
trap 'rm -rf "${WORK}"' EXIT
FAILED=0

# app <dir> <Chart.yaml content|-> <version.yaml content>
app() {
  mkdir -p "${WORK}/$1"
  [[ "$2" != "-" ]] && printf '%s\n' "$2" > "${WORK}/$1/Chart.yaml"
  printf '%s\n' "$3" > "${WORK}/$1/version.yaml"
}

run() { "${SCRIPT}" "${WORK}/$1" "$2" "$3" "$4" > /dev/null; }

# expect <name> <dir> <expected version.yaml>
expect() {
  local actual
  actual=$(cat "${WORK}/$2/version.yaml")
  if [[ "${actual}" == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    diff <(printf '%s\n' "$3") <(printf '%s\n' "${actual}") | sed 's/^/     /'
    FAILED=1
  fi
}

NODE_DEP='  - name: node
    version: "*"
    repository: file://../../../../charts/node/current'
SERVICE_DEP='  - name: service
    version: 2.0.0
    repository: file://../../../../charts/service/2.0.0'

# 1. node app via NAME: unchanged behaviour
app node-app "apiVersion: v2
name: node-app
dependencies:
${NODE_DEP}" 'node:
  version: develop
  gitsha: old'
run node-app "" 1.2.3 sha1
expect "node app (NAME)" node-app 'node:
  version: 1.2.3
  gitsha: sha1'

# 2. node app via SERVICES without path: unchanged behaviour
app node-srv "apiVersion: v2
dependencies:
${NODE_DEP}" 'node:
  version: develop
  gitsha: old'
run node-srv "" 1.2.3 sha1
expect "node app (SERVICES, no path)" node-srv 'node:
  version: 1.2.3
  gitsha: sha1'

# 3. no Chart.yaml at all: falls back to .node
app no-chart - 'node:
  version: develop
  gitsha: old'
run no-chart "" 1.2.3 sha1
expect "no Chart.yaml" no-chart 'node:
  version: 1.2.3
  gitsha: sha1'

# 4. custom nested path (README example): unchanged behaviour
app custom "apiVersion: v2
dependencies:
${NODE_DEP}" 'my:
  custom:
    path:
      version: develop
      gitsha: old'
run custom .my.custom.path 1.2.3 sha1
expect "custom nested path" custom 'my:
  custom:
    path:
      version: 1.2.3
      gitsha: sha1'

# 5. service app without alias via NAME
app svc-app "apiVersion: v2
name: dssv-api
dependencies:
${SERVICE_DEP}" 'service:
  image:
    tag: develop
  gitsha: old'
run svc-app "" 1.2.3 sha1
expect "service app (NAME)" svc-app 'service:
  image:
    tag: 1.2.3
  gitsha: sha1'

# 6. service app without alias via SERVICES without path
app svc-srv "apiVersion: v2
dependencies:
${SERVICE_DEP}" 'service:
  image:
    tag: develop
  gitsha: old'
run svc-srv "" 1.2.3 sha1
expect "service app (SERVICES, no path)" svc-srv 'service:
  image:
    tag: 1.2.3
  gitsha: sha1'

# 7. service app, version.yaml still empty: keys get created
app svc-new "apiVersion: v2
dependencies:
${SERVICE_DEP}" '{}'
run svc-new "" 1.2.3 sha1
expect "service app, empty version.yaml" svc-new 'service:
  image:
    tag: 1.2.3
  gitsha: sha1'

# 8. umbrella, both aliases on service (e.g. hec-render after the move)
UMBRELLA_SERVICE="apiVersion: v2
name: hec-render
dependencies:
  - alias: api
    name: service
    version: 2.0.0
    repository: file://../../../../charts/service/2.0.0
  - alias: worker
    name: service
    version: 2.0.0
    repository: file://../../../../charts/service/2.0.0"
UMBRELLA_VERSION='api:
  image:
    tag: develop
  gitsha: old
worker:
  image:
    tag: develop
  gitsha: old'
app umbrella-svc "${UMBRELLA_SERVICE}" "${UMBRELLA_VERSION}"
run umbrella-svc .api 1.2.3 sha1
expect "umbrella with alias on service (.api)" umbrella-svc 'api:
  image:
    tag: 1.2.3
  gitsha: sha1
worker:
  image:
    tag: develop
  gitsha: old'
run umbrella-svc .worker 2.0.0 sha2
expect "umbrella with alias on service (.worker)" umbrella-svc 'api:
  image:
    tag: 1.2.3
  gitsha: sha1
worker:
  image:
    tag: 2.0.0
  gitsha: sha2'

# 9. mixed umbrella: redis + api on service + worker on node, alias with trailing space
app mixed "apiVersion: v2
name: lizzen-queueing
dependencies:
  - name: redis
    version: 0.42.0
    repository: oci://registry-1.docker.io/cloudpirates
  - alias: api
    name: service
    version: 2.0.0
    repository: file://../../../../charts/service/2.0.0
  - alias: worker
    name: node
    version: '*'
    repository: file://../../../../charts/node/current" 'api:
  image:
    tag: develop
  gitsha: old
worker:
  version: develop
  gitsha: old'
run mixed .api 1.2.3 sha1
run mixed .worker 1.2.3 sha1
expect "mixed umbrella (service + node)" mixed 'api:
  image:
    tag: 1.2.3
  gitsha: sha1
worker:
  version: 1.2.3
  gitsha: sha1'

# 10. node umbrella with aliases: unchanged behaviour
app umbrella-node "apiVersion: v2
dependencies:
  - name: node
    alias: server
    version: '*'
    repository: file://../../../../charts/node/current" 'server:
  version: main
  gitsha: old'
run umbrella-node .server 1.2.3 sha1
expect "node umbrella with alias" umbrella-node 'server:
  version: 1.2.3
  gitsha: sha1'

# 11. missing version.yaml: warning, no failure
mkdir -p "${WORK}/missing"
if out=$("${SCRIPT}" "${WORK}/missing" "" 1.2.3 sha1) && [[ "${out}" == *"::warning::Skipping missing"* ]] && [[ ! -e "${WORK}/missing/version.yaml" ]]; then
  echo "ok   missing version.yaml is skipped"
else
  echo "FAIL missing version.yaml is skipped: ${out}"
  FAILED=1
fi

# 12. version that looks like a number stays a string, quotes in input cannot break the expression
app quoting "apiVersion: v2
dependencies:
${SERVICE_DEP}" '{}'
run quoting "" '1.10' 'a"b'
expect "values are written as strings" quoting 'service:
  image:
    tag: "1.10"
  gitsha: a"b'

exit "${FAILED}"
