# Lends this host to the pidgemail GitLab group as CI runner, plus LAN SSH.
#   ci-runners up      start sshd and CI Docker daemon, unpause runner, start runner container
#   ci-runners down    pause runner, let running jobs finish, stop everything
#   ci-runners down --now   same, aborting running jobs
#   ci-runners status
#   ci-runners toggle  down while the runner container runs, up otherwise
# ci-runner.nix installs this as `ci-runners` and sets up the host side. Nothing starts at boot.

GITLAB_URL="https://gitlab.bjoernblessin.de"
GROUP_ID=4
RUNNER_NAME="fractal"
# Takes the jobs tagged `heavy` and no other: those that peak at gigabytes of memory, such as pidgemail's backend suite.
HEAVY_RUNNER_NAME="fractal-heavy"
RUNNER_IMAGE="gitlab/gitlab-runner:v19.5.3"
CONTAINER="gitlab-runner-fractal"
STATE_DIR="$HOME/.local/share/gitlab-runner-fractal"
# CACHE_DIR and NIX_STORE_DIR come from ci-runner.nix, which creates both and prunes CACHE_DIR.
SYSTEMCTL=/run/current-system/sw/bin/systemctl
# CI daemon from ci-runner.nix, in a network namespace of its own.
export DOCKER_HOST=unix:///run/docker-ci.sock
# Matches the runner's job timeout.
DRAIN_TIMEOUT_S=3600

log() { echo "[ci-runners] $*"; }

json_field() {
  grep -o "\"$1\":\"\?[^\",}]*" | head -1 | sed -E "s/^\"$1\":\"?//"
}

# Each runner keeps its id and token in two files: "runner-id" and "token", for the heavy one with the prefix "heavy-".
runner_id() { cat "$STATE_DIR/${1:-}runner-id" 2>/dev/null || true; }

runner_ids() {
  runner_id
  runner_id heavy-
}

runner_exists() {
  local id
  id=$(runner_id "$1")
  [[ -n "$id" && -s "$STATE_DIR/$1token" ]] && glab api "runners/$id" >/dev/null 2>&1
}

# register_runner <file prefix> <name> <glab fields for tags and untagged jobs>...
register_runner() {
  local prefix=$1 name=$2 response
  shift 2
  log "Registering group runner '$name' in group $GROUP_ID"
  response=$(glab api --method POST user/runners \
    -f runner_type=group_type \
    -f group_id="$GROUP_ID" \
    -f description="$name" \
    "$@" \
    -f maintenance_note="Docker runner on fractal (LAN desktop), switched with ci-runners")
  mkdir -p "$STATE_DIR"
  (
    umask 077
    json_field id <<<"$response" >"$STATE_DIR/${prefix}runner-id"
    json_field token <<<"$response" >"$STATE_DIR/${prefix}token"
  )
  log "Registered runner $(runner_id "$prefix")"
}

# Rewritten on every `up`, so edits here reach the runner.
write_config() {
  (
    umask 077
    cat >"$STATE_DIR/config.toml" <<EOF
# Most jobs stay under 2 GB. gitlab-ci.slice holds 12 GB for all of them.
# Caps both runners together, so a heavy job takes the slot of an ordinary one.
concurrent = 6
# Seconds between two requests of one runner for a job.
# The cluster's runner asks every 10 seconds, so a job runs here while a slot is free.
check_interval = 1
log_format = "json"

[[runners]]
  name = "$RUNNER_NAME"
  url = "$GITLAB_URL"
  token = "$(cat "$STATE_DIR/token")"
  executor = "docker"
  limit = 6
  request_concurrency = 4
  # /builds: volume per slot and project, outlives job.
  # Stores beside checkout survive git clean. pnpm hard-links from its store there (pidgemail/ci README, "Caches").
  # KEPT_NIX_STORE: one Nix store for every slot. Nix locks its own store, and a closure runs to gigabytes.
  # PNPM_STORE_DIR serves ci releases older than KEPT_DIR.
  environment = ["KEPT_DIR=/builds", "KEPT_NIX_STORE=/kept-nix", "PNPM_STORE_DIR=/builds/.pnpm-store"]

  [runners.docker]
    image = "alpine:3.23"
    privileged = false
    # Rootless BuildKit unshares namespaces, which Docker's default seccomp profile blocks.
    security_opt = ["seccomp=unconfined", "apparmor=unconfined"]
    # The cap of the cluster's runners. A job past it fails with exit code 137.
    memory = "5g"
    memory_swap = "6g"
    shm_size = 1073741824
    # One host directory for every slot, so a job restores what any earlier job here saved.
    volumes = ["$CACHE_DIR:/cache", "$NIX_STORE_DIR:/kept-nix"]
    pull_policy = ["if-not-present"]

[[runners]]
  name = "$HEAVY_RUNNER_NAME"
  url = "$GITLAB_URL"
  token = "$(cat "$STATE_DIR/heavy-token")"
  executor = "docker"
  # pidgemail's backend suite peaked at 5.4 GB with its services and its image build at 4.8 GB, page cache included.
  # Without the cache the suite holds 2.7 GB and the build 4.0 GB.
  # Two builds fit the slice beside four ordinary jobs. Three would take it whole.
  limit = 2
  request_concurrency = 2
  environment = ["KEPT_DIR=/builds", "KEPT_NIX_STORE=/kept-nix", "PNPM_STORE_DIR=/builds/.pnpm-store"]

  [runners.docker]
    image = "alpine:3.23"
    privileged = false
    security_opt = ["seccomp=unconfined", "apparmor=unconfined"]
    memory = "5g"
    memory_swap = "6g"
    shm_size = 1073741824
    volumes = ["$CACHE_DIR:/cache", "$NIX_STORE_DIR:/kept-nix"]
    pull_policy = ["if-not-present"]
EOF
  )
}

set_paused() {
  local id
  for id in $(runner_ids); do
    glab api --method PUT "runners/$id" -f paused="$1" >/dev/null ||
      log "Could not set paused=$1 on runner $id"
  done
}

remove_job_containers() {
  docker ps -aq --filter label=com.gitlab.gitlab-runner.managed=true | xargs -r docker rm -f >/dev/null
}

up() {
  sudo -n "$SYSTEMCTL" start sshd.service
  log "sshd listening on port 22 (LAN only)"
  sudo -n "$SYSTEMCTL" start docker-ci.service

  runner_exists "" || register_runner "" "$RUNNER_NAME" -f run_untagged=true
  runner_exists heavy- || register_runner heavy- "$HEAVY_RUNNER_NAME" -f run_untagged=false -f tag_list=heavy
  write_config
  set_paused false

  docker rm -f "$CONTAINER" >/dev/null 2>&1 || true
  # A restart of the daemon, as a system switch with a new Docker version makes, starts the container again.
  # `down` removes the container, so a runner that was down stays down.
  docker run -d -q --name "$CONTAINER" --restart unless-stopped \
    -v "$STATE_DIR:/etc/gitlab-runner" \
    -v /run/docker-ci.sock:/var/run/docker.sock \
    "$RUNNER_IMAGE" >/dev/null
  log "Runners $(runner_ids | xargs) up"
}

running_jobs() {
  docker ps -q --filter label=com.gitlab.gitlab-runner.managed=true 2>/dev/null | wc -l
}

# SIGQUIT makes gitlab-runner take no new jobs and exit once running ones finish.
drain() {
  local waited=0
  docker kill -s QUIT "$CONTAINER" >/dev/null 2>&1 || return 0
  while [[ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" == true ]]; do
    if ((waited >= DRAIN_TIMEOUT_S)); then
      log "Jobs still running after ${DRAIN_TIMEOUT_S}s, aborting them"
      return 0
    fi
    log "Waiting for $(running_jobs) job containers to finish ('down --now' aborts them)"
    sleep 15
    waited=$((waited + 15))
  done
}

down() {
  set_paused true
  # --now aborts running jobs; GitLab marks them failed.
  [[ "${1:-}" == --now ]] || drain
  docker stop -t 10 "$CONTAINER" >/dev/null 2>&1 || true
  docker rm "$CONTAINER" >/dev/null 2>&1 || true
  remove_job_containers
  log "Runners $(runner_ids | xargs) paused and stopped"

  sudo -n "$SYSTEMCTL" stop docker-ci.service
  log "CI Docker daemon stopped"

  sudo -n "$SYSTEMCTL" stop sshd.service
  log "sshd stopped"
}

status() {
  local id runner container
  container=$(docker inspect -f '{{.State.Status}}' "$CONTAINER" 2>/dev/null) || container=absent
  echo "sshd:      $($SYSTEMCTL is-active sshd.service || true)"
  echo "docker-ci: $($SYSTEMCTL is-active docker-ci.service || true)"
  echo "container: $container"
  echo "jobs:      $(running_jobs) containers"
  for id in $(runner_ids); do
    if runner=$(glab api "runners/$id" 2>/dev/null); then
      echo "gitlab:    runner $id $(json_field status <<<"$runner"), paused=$(json_field paused <<<"$runner")"
    else
      echo "gitlab:    runner $id missing"
    fi
  done
  [[ -n "$(runner_ids)" ]] || echo "gitlab:    no runner registered"
}

toggle() {
  if [[ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" == true ]]; then
    down
  else
    up
  fi
}

case "${1:-}" in
  up) up ;;
  down) down "${2:-}" ;;
  status) status ;;
  toggle) toggle ;;
  *)
    echo "Usage: ci-runners up | down [--now] | status | toggle" >&2
    exit 1
    ;;
esac
