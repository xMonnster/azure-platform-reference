#!/usr/bin/env bash
# Read-only first-response triage for a Kubernetes node (AKS or any cluster).
# Collects what an on-call engineer checks in the first 5 minutes and writes it to
# one file that can be attached to the incident ticket. Never mutates the cluster.
#
#   ./aks-node-triage.sh --context my-aks-admin aks-user-12345678-vmss000003
#   ./aks-node-triage.sh --context my-aks-admin --all-notready
set -euo pipefail

usage() {
  cat <<USAGE
Usage: $(basename "$0") --context <kube-context> (<node-name> | --all-notready) [--out <dir>]
USAGE
  exit 64
}

CONTEXT="" NODES=() ALL_NOTREADY=false OUT_DIR="./triage"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --context) CONTEXT="${2:-}"; shift 2 ;;
    --all-notready) ALL_NOTREADY=true; shift ;;
    --out) OUT_DIR="${2:-}"; shift 2 ;;
    -h|--help) usage ;;
    -*) echo "unknown option: $1" >&2; usage ;;
    *) NODES+=("$1"); shift ;;
  esac
done

# Explicit context only - running triage against the wrong cluster is a classic mistake.
[[ -n "$CONTEXT" ]] || { echo "error: --context is required" >&2; usage; }
command -v kubectl >/dev/null || { echo "error: kubectl not found" >&2; exit 69; }
k() { kubectl --context "$CONTEXT" "$@"; }

if $ALL_NOTREADY; then
  # Fetch first so an unreachable API server fails loudly instead of looking "healthy".
  node_list=$(k get nodes --no-headers) || { echo "error: cannot list nodes in $CONTEXT" >&2; exit 1; }
  mapfile -t NODES < <(awk '$2 !~ /^Ready/ {print $1}' <<<"$node_list")
  [[ ${#NODES[@]} -gt 0 ]] || { echo "All nodes are Ready in context $CONTEXT"; exit 0; }
fi
[[ ${#NODES[@]} -gt 0 ]] || usage

mkdir -p "$OUT_DIR"
section() { printf '\n===== %s =====\n' "$*"; }

for node in "${NODES[@]}"; do
  report="$OUT_DIR/${node}-$(date +%Y%m%d-%H%M%S).txt"
  {
    section "node $node (context $CONTEXT) at $(date -Iseconds)"
    k get node "$node" -o wide

    section "conditions (look for MemoryPressure / DiskPressure / PIDPressure / Ready=Unknown)"
    k get node "$node" -o jsonpath='{range .status.conditions[*]}{.type}{"\t"}{.status}{"\t"}{.reason}{"\t"}{.message}{"\n"}{end}' | column -t -s $'\t'

    section "taints and cordon state"
    k get node "$node" -o jsonpath='{.spec.unschedulable}{"\n"}{range .spec.taints[*]}{.key}={.value}:{.effect}{"\n"}{end}'

    section "allocated resources"
    k describe node "$node" | sed -n '/Allocated resources:/,/Events:/p'

    section "resource usage (metrics-server)"
    k top node "$node" 2>/dev/null || echo "metrics-server unavailable"

    section "pods on the node that are not Running/Succeeded"
    k get pods -A --field-selector "spec.nodeName=$node" -o wide --no-headers \
      | awk '$4 != "Running" && $4 != "Completed" {print}' || true

    section "top restarting pods on the node"
    k get pods -A --field-selector "spec.nodeName=$node" --no-headers \
      | sort -k5 -nr | head -10

    section "recent events for the node"
    k get events -A --field-selector "involvedObject.name=$node" --sort-by=.lastTimestamp | tail -30

    section "AKS hints"
    provider_id=$(k get node "$node" -o jsonpath='{.spec.providerID}')
    echo "providerID: ${provider_id:-n/a}"
    if [[ "$provider_id" == azure://* ]]; then
      echo "Next steps (manual, need approval): az vmss list-instances / az vmss run-command invoke"
      echo "to inspect kubelet, or cordon+drain then reimage the instance."
    fi
  } 2>&1 | tee "$report"
  echo ">> saved $report"
done
