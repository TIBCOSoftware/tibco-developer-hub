#!/bin/bash
set -e
source 0-common-script-functions.sh
start_e2e=$(date +%s)

profile="${1:-initialProfile}"
# use for standalone to remove a specific version
version=v$(date +%s)

# Data Plane NAME
DP_NAME="${2:-Dataplane_$version}"
# Seconds to wait before unregistering (and between the attempts): the Control Plane still cleans up a removed
# capability (e.g. EMS) after it reports it deleted, and unregistering the dataplane during that clean up fails
SETTLE_SECONDS="${3:-60}"
# Number of times to try unregistering the dataplane
MAX_ATTEMPTS="${4:-3}"

echo "----------------- Un-Registering a Dataplane ----------------------------";
echo "-- Profile: $profile"
echo "-------------------------------------------------------------------------";
echo "---- Settings: "
echo "-------------------------------------------------------------------------"
echo "----        Dataplane Name: $DP_NAME"
echo "----        Settle Seconds: $SETTLE_SECONDS"
echo "----          Max Attempts: $MAX_ATTEMPTS"
echo "-------------------------------------------------------------------------"
echo "Refreshing token for profile: $profile"
tibcop refresh-token --profile "$profile"

echo "Current dataplanes:"
tibcop tplatform:list-dataplanes --profile "$profile"

#USAGE
#  $ tibcop tplatform:unregister-dataplane [--json] [--no-warnings] [--config <value>] [--profile <value> | --cpurl <value> | --token <value>] [-n <value>] [-i <value>] [-o] [-d] [-f]
#
#FLAGS
#  -d, --debug
#  -f, --force             This will force the deletion of a dataplane in the control plane, USE WITH CAUTION
#  -i, --id=<value>        Dataplane id
#  -n, --name=<value>      Dataplane name
#  -o, --onlyPrintScripts  Only print the scripts
#      --config=<value>    Path to the local config file
#      --cpurl=<value>     Control plane url
#      --no-warnings       Disable warnings from command output
#      --profile=<value>   Select a profile
#      --token=<value>     OAuth token to interact with the TIBCO Platform

# The exit code of tibcop validate is reliable (unlike the one of unregister-dataplane and list-dataplane-commands)
dataplane_is_unregistered() {
  tibcop tplatform:validate --type=dataplane -n "$DP_NAME" -s "not-exists" --profile "$profile" >/dev/null 2>&1
}

if dataplane_is_unregistered; then
  echo "The dataplane $DP_NAME is not registered on the Control Plane, nothing to unregister"
  exit 0
fi

# Step 1] Wait until the dataplane has no capabilities: the Control Plane does not delete a dataplane with capabilities
list_capabilities() {
  tibcop tplatform:list-capability-instances --dataplane-name "$DP_NAME" --json --profile "$profile" 2>/dev/null | jq -r '.[]? | "\(.capability) (\(.name))"' 2>/dev/null || true
}
counter=0
max_retry=12
capabilities=$(list_capabilities)
while [ -n "$capabilities" ]; do
  if [ "$counter" -ge "$max_retry" ]; then
    echo "ERROR: The dataplane $DP_NAME still has capabilities, remove them first (scripts 7 to 11):"
    echo "$capabilities"
    exit 1
  fi
  echo "Waiting for the capabilities of the dataplane to be removed: $(echo "$capabilities" | tr '\n' ' ')Try #$counter"
  sleep 10
  counter=$((counter + 1))
  capabilities=$(list_capabilities)
done
echo "The dataplane has no capabilities"

# Step 2] Get the commands to clean up the cluster, before unregistering: after that the Control Plane no longer has them
echo "Getting the commands to clean up the cluster..."
DP_NAMESPACE=$(tibcop tplatform:list-dataplanes --json --profile "$profile" | jq -r --arg NAME "$DP_NAME" '[.[] | select(.name == $NAME)][0].namespace // empty')
cleanup_commands=$(tibcop tplatform:list-dataplane-commands --name "$DP_NAME" --operation delete --json --profile "$profile" 2>/dev/null | jq -r '.[]?.cmd // empty' 2>/dev/null || true)
# Only keep the expected commands, so that an error message never ends up in the script
cleanup_commands=$(echo "$cleanup_commands" | grep -E '^(helm uninstall|kubectl delete ns) [-A-Za-z0-9_. ]+$' || true)
if [ -z "$cleanup_commands" ]; then
  echo "ERROR: Could not get the commands to clean up the cluster of the dataplane $DP_NAME, not unregistering it"
  exit 1
fi
echo "#!/bin/bash" > unregister-dp.sh
echo "# Commands to clean up the cluster of the dataplane $DP_NAME (namespace $DP_NAMESPACE)" >> unregister-dp.sh
echo "$cleanup_commands" >> unregister-dp.sh
chmod +x unregister-dp.sh
echo "Cleanup commands (saved in unregister-dp.sh):"
echo "$cleanup_commands"

# The cluster is cleaned up with the current kube context, so check it before unregistering
if [ -n "$DP_NAMESPACE" ] && ! kubectl get namespace "$DP_NAMESPACE" --request-timeout=20s >/dev/null 2>&1; then
  echo "-------------------------------------------------------------------------"
  echo "-- ERROR: The namespace $DP_NAMESPACE is not in the current kube context ($(kubectl config current-context 2>/dev/null || echo none))."
  echo "--        Switch to the kube context of the dataplane cluster and run this script again. The dataplane is not"
  echo "--        unregistered."
  echo "-------------------------------------------------------------------------"
  exit 1
fi

# Step 3] Unregister the dataplane on the Control Plane
echo "Waiting $SETTLE_SECONDS seconds for the Control Plane to finish cleaning up the removed capabilities..."
sleep "$SETTLE_SECONDS"
attempt=1
while true; do
  echo "Unregistering the dataplane $DP_NAME (attempt $attempt of $MAX_ATTEMPTS)..."
  unregister_log=$(mktemp)
  # --onlyPrintScripts still unregisters the dataplane on the Control Plane. Its output is not used: on failure it
  # prints an error message, and it exits with 0 anyway
  tibcop tplatform:unregister-dataplane --name="$DP_NAME" --profile "$profile" --onlyPrintScripts --debug > "$unregister_log" 2>&1 || true
  if dataplane_is_unregistered; then
    rm -f "$unregister_log"
    echo "The dataplane $DP_NAME is unregistered"
    break
  fi
  echo "Unregistering the dataplane $DP_NAME failed:"
  { grep -A12 "Error Response" "$unregister_log" || grep -iE "error|fail" "$unregister_log" || true; } | sed -E 's/("password": *")[^"]*"/\1<redacted>"/g' | head -40
  rm -f "$unregister_log"
  if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then
    echo "-------------------------------------------------------------------------"
    echo "-- ERROR: Could not unregister the dataplane $DP_NAME after $MAX_ATTEMPTS attempts."
    echo "--        Check that it has no apps and capabilities left, wait a few minutes and run this script again."
    echo "--        Otherwise use Force Delete Data Plane in the Control Plane UI (or tibcop tplatform:unregister-dataplane"
    echo "--        --force). Then clean up the cluster with the commands in unregister-dp.sh."
    echo "-------------------------------------------------------------------------"
    exit 1
  fi
  echo "Waiting $SETTLE_SECONDS seconds before trying again..."
  sleep "$SETTLE_SECONDS"
  attempt=$((attempt + 1))
done

# Step 4] Clean up the cluster (with the current kube context)
echo "Running helm commands..."
cleanup_failed=false
while read -r cmd; do
  echo "$cmd"
  read -r -a cmd_parts <<< "$cmd"
  if ! "${cmd_parts[@]}" < /dev/null; then
    echo "WARNING: The command failed: $cmd"
    cleanup_failed=true
  fi
done <<< "$cleanup_commands"

echo "Dataplanes after removal:"
tibcop tplatform:list-dataplanes --profile "$profile"

# Timing
end_e2e=$(date +%s)
runtime_e2e=$((end_e2e-start_e2e))

# Calculate minutes
echo "-------------------------------------------------------------------------";
echo "-- It took $(convertsecs $runtime_e2e) to unregister the Dataplane..."
echo "-------------------------------------------------------------------------";
echo "-- Profile: $profile"
echo "-------------------------------------------------------------------------"
echo "----        Dataplane Name: $DP_NAME"
echo "-------------------------------------------------------------------------"
if [ "$cleanup_failed" = true ]; then
  echo "-- WARNING: Some cleanup commands failed, check the output above (the commands are in unregister-dp.sh)"
fi
