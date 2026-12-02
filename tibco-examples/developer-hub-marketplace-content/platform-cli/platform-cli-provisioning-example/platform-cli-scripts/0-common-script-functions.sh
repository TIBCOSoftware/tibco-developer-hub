# TIBCO Platform CLI to Use
# export PATH=/PlatformCLI/tibcop/bin:$PATH

# Kubeconfig file to use
# export KUBECONFIG=$PWD/cluster.yaml

# The scripts use --profile. From CLI 1.22 these environment variables set --cpurl/--token, and then every command
# that also gets --profile fails, so they must not be set for the scripts
unset TIBCOP_CLI_CPURL TIBCOP_CLI_OAUTH_TOKEN

#################################
# TIBCO Platform CLI version check
#################################
TIBCOP_MIN_VERSION="1.22"
TIBCOP_DOWNLOAD_URL="https://www.tibco.com/downloads/12464"

# Stops the script when tibcop is missing or older than TIBCOP_MIN_VERSION (checked once, child scripts skip it)
check_tibcop_version() {
  local found="" rest major minor min_major min_minor
  if [ -n "${TIBCOP_VERSION_CHECKED:-}" ]; then
    return 0
  fi
  if command -v tibcop >/dev/null 2>&1; then
    found=$(tibcop --version 2>/dev/null | grep -oE 'tp-cli/[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n 1 || true)
    found="${found#tp-cli/}"
  fi
  major="${found%%.*}"; rest="${found#*.}"; minor="${rest%%.*}"
  min_major="${TIBCOP_MIN_VERSION%%.*}"; rest="${TIBCOP_MIN_VERSION#*.}"; min_minor="${rest%%.*}"
  if [ -z "$found" ] || [ "$major" -lt "$min_major" ] || { [ "$major" -eq "$min_major" ] && [ "$minor" -lt "$min_minor" ]; }; then
    echo "-------------------------------------------------------------------------"
    echo "-- ERROR: These scripts need the TIBCO Platform CLI (tibcop) $TIBCOP_MIN_VERSION or later."
    if [ -z "$found" ]; then
      echo "--        tibcop was not found on the PATH, or its version could not be read (tibcop --version)."
    else
      echo "--        Found tibcop $found ($(command -v tibcop))."
    fi
    echo "--        Download the TIBCO Platform CLI from: $TIBCOP_DOWNLOAD_URL"
    echo "-------------------------------------------------------------------------"
    exit 1
  fi
  export TIBCOP_VERSION_CHECKED="$found"
}
check_tibcop_version

convertsecs() {
 # Guard against an unset/invalid timer (would otherwise print epoch seconds)
 if ! [[ "${1}" =~ ^[0-9]+$ ]]; then
   printf "unknown duration (timer not started)\n"
   return 0
 fi
 ((h=${1}/3600))
 ((m=(${1}%3600)/60))
 ((s=${1}%60))
 printf "%02d Hour(s), %02d Minute(s) and %02d Second(s)\n" $h $m $s
}

#################################
# App deployment helpers (13/14-deploy-* and 15/16-undeploy-* scripts)
#################################

# Prints a field of an app on a dataplane (empty when the app does not exist)
# get_app_field <profile> <dataplane name> <app name> <FLOGO|BWCE> <app_id|app_namespace>
get_app_field() {
  tibcop tplatform:list-apps --dataplane-name "$2" --profile "$1" --json 2>/dev/null |
    jq -r --arg NAME "$3" --arg CAPABILITY "$4" --arg FIELD "$5" \
      '[.response[]? | select(.app_name == $NAME and .capability_id == $CAPABILITY)][0][$FIELD] // empty'
}

# Prints the names of the current instances of an app
# get_app_instance_names <flogo|bwce> <profile> <dataplane name> <app id>
get_app_instance_names() {
  tibcop "$1:list-app-instances" --app-id "$4" --dataplane-name "$3" --profile "$2" --json 2>/dev/null |
    jq -r '.[]?.instanceName' 2>/dev/null | tr '\n' ' ' || true
}

# Prints the build id of a deployed app
# get_app_build_id <flogo|bwce> <profile> <dataplane name> <app id>
get_app_build_id() {
  local values_dir
  values_dir=$(mktemp -d)
  if tibcop "$1:get-app-release-values" --app-id "$4" --output-dir "$values_dir" --dataplane-name "$3" --profile "$2" --json >/dev/null 2>&1 &&
    [ -f "$values_dir/values.yaml" ]; then
    yq -r '.appConfig.buildId // ""' "$values_dir/values.yaml"
  fi
  rm -rf "$values_dir"
}

# Waits until all instances of an app are running and ready (and none of them is an instance from before an upgrade)
# wait_for_app_instances <flogo|bwce> <profile> <dataplane name> <app id> [old instance names]
wait_for_app_instances() {
  local counter=0 max_retry=60
  until tibcop "$1:list-app-instances" --app-id "$4" --dataplane-name "$3" --profile "$2" --json 2>/dev/null |
    jq -e --arg OLD " ${5:-} " 'length > 0 and all(.[]; .ready == true and .status == "Running"
      and ((" " + .instanceName + " ") as $NAME | $OLD | contains($NAME) | not))' >/dev/null 2>&1
  do
    sleep 10
    [[ counter -eq $max_retry ]] && echo "Failed! The app instances are not ready" && exit 1
    echo "Trying to see if the app instances are ready. Try #$counter"
    counter=$((counter + 1))
  done
  echo "App instances:"
  tibcop "$1:list-app-instances" --app-id "$4" --dataplane-name "$3" --profile "$2"
}

# Makes an app port public on the ingress linked to its capability and prints the public base URL
# set_app_endpoint_public <flogo|bwce> <profile> <dataplane name> <app id> <port> <service path>
set_app_endpoint_public() {
  local capability ingress fqdn payload_file
  capability=$(echo "$1" | awk '{print toupper($0)}')
  ingress=$(tibcop tplatform:list-resource-instances --dataplane-name "$3" --profile "$2" --json 2>/dev/null |
    jq -c --arg CAPABILITY "$capability" '[.[] | select(.type == "INGRESS_CONTROLLER")
      | select(any(."linked-capabilities"[]?; .capability == $CAPABILITY))][0]."instance-details" // empty')
  fqdn=$(echo "$ingress" | jq -r '.fqdn // empty' 2>/dev/null || true)
  if [ -z "$fqdn" ]; then
    echo "Failed! No ingress resource instance with an FQDN is linked to the $capability capability" >&2
    exit 1
  fi
  payload_file=$(mktemp)
  jq -n --argjson INGRESS "$ingress" --argjson PORT "$5" --arg SERVICE_PATH "$6" \
    '{ingressClassName: $INGRESS."ingress-class-name", ingressControllerName: $INGRESS."ingress-controller",
      ingressHostName: $INGRESS.fqdn,
      portServicePathMappings: [{port: $PORT, servicePath: $SERVICE_PATH, isPublic: true, isServiceDiscoveryEnabled: false}]}' > "$payload_file"
  tibcop "$1:update-app-release-endpoint-visibility" --app-id "$4" --visibility public --json-payload "$payload_file" \
    --dataplane-name "$3" --profile "$2" >&2
  rm -f "$payload_file"
  echo "https://$fqdn$6"
}
