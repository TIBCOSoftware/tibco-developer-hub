#!/bin/bash
set -e
source 0-common-script-functions.sh

profile="${1:-initialProfile}"
start_e2e=$(date +%s)
version=v$(date +%s)
# Data Plane NAME
DP_NAME="${2:-Dataplane_$version}"
# EMS server name (lowercase letters, digits and -), used for the Kubernetes resource names and the EMS_TCP_URL
EMS_NAME="${3:-ems-$version}"
# EMS server environment label shown on the capability card (e.g. dev, prod, qa), the instance is named <EMS_NAME>-<EMS_USE>
# (the 1.22 Control Plane ignores it from the CLI, the instance is then named <EMS_NAME>)
EMS_USE="${4:-dev}"
# EMS server sizing: small, medium or large
EMS_SIZING="${5:-small}"

# Storage Resource Instance (and its Storage Class) for the EMS message data
RESOURCE_INSTANCE_NAME_MSG_STORAGE="${6:-StorageResourceEMSMsg_$version}"
RESOURCE_INSTANCE_MSG_STORAGE_CLASS="${7:-ebs-gp3}"
# Storage Resource Instance (and its Storage Class) for the EMS logs, defaults to the message data storage
RESOURCE_INSTANCE_NAME_LOG_STORAGE="${8:-$RESOURCE_INSTANCE_NAME_MSG_STORAGE}"
RESOURCE_INSTANCE_LOG_STORAGE_CLASS="${9:-$RESOURCE_INSTANCE_MSG_STORAGE_CLASS}"
# EMS storage types: storageClass (a volume per EMS pod) or sharedStorageClass (one volume shared by the EMS pods,
# needs a storage class that supports ReadWriteMany, e.g. efs-sc)
EMS_MSG_STORAGE_TYPE="${10:-storageClass}"
EMS_LOG_STORAGE_TYPE="${11:-storageClass}"

# EMS needs activation before it is provisioned: a TIBCO Activation Service URL or a license file on the dataplane.
# With an URL, an activation server resource instance with this name is created on the dataplane. Without an URL, a
# global (subscription level) activation server with this name is linked to the dataplane, if it exists.
ACTIVATION_SERVER_NAME="${12:-ActivationServer_$version}"
ACTIVATION_SERVER_URL="${13:-}"
# When the dataplane has no activation, the script waits for the user to set it up (e.g. upload a license file).
# Set to true to skip all user interaction: then the script stops when the dataplane has no activation. This is also
# the case when the script does not run in a terminal.
NON_INTERACTIVE="${14:-false}"
[ -t 0 ] || NON_INTERACTIVE=true


echo "---------- Installing The EMS capability  ---------------------------";
echo "-- Profile: $profile"
echo "---------------------------------------------------------------------";
tibcop refresh-token --profile "$profile"
echo "---- Settings: "
echo "-------------------------------------------------------------------------"
echo "----                      Dataplane Name: $DP_NAME"
echo "----                     EMS Server Name: $EMS_NAME"
echo "----              EMS Server Environment: $EMS_USE"
echo "----                   EMS Server Sizing: $EMS_SIZING"
echo "---- Resource Instance Name for Msg Data: $RESOURCE_INSTANCE_NAME_MSG_STORAGE"
echo "----              Msg Data Storage Class: $RESOURCE_INSTANCE_MSG_STORAGE_CLASS"
echo "----               Msg Data Storage Type: $EMS_MSG_STORAGE_TYPE"
echo "----     Resource Instance Name for Logs: $RESOURCE_INSTANCE_NAME_LOG_STORAGE"
echo "----                  Logs Storage Class: $RESOURCE_INSTANCE_LOG_STORAGE_CLASS"
echo "----                   Logs Storage Type: $EMS_LOG_STORAGE_TYPE"
echo "----              Activation Server Name: $ACTIVATION_SERVER_NAME"
echo "----               Activation Server URL: ${ACTIVATION_SERVER_URL:-<not set>}"
echo "----                     Non Interactive: $NON_INTERACTIVE"
echo "-------------------------------------------------------------------------"

# Step 1] Validation of the environment and the input
if ! [[ "$EMS_NAME" =~ ^[a-z]([-a-z0-9]*[a-z0-9])?$ ]]; then
  echo "ERROR: The EMS server name '$EMS_NAME' must consist of lowercase letters, digits and '-', and start with a letter"
  exit 1
fi
for storage_type in "$EMS_MSG_STORAGE_TYPE" "$EMS_LOG_STORAGE_TYPE"; do
  if [ "$storage_type" != "storageClass" ] && [ "$storage_type" != "sharedStorageClass" ]; then
    echo "ERROR: The EMS storage type '$storage_type' must be storageClass or sharedStorageClass"
    exit 1
  fi
done

# List Dataplanes
echo "Current dataplanes:"
tibcop tplatform:list-dataplanes --profile "$profile"

# Validate that dataplane name exist to install EMS
echo "Checking if dataplane exists..."
tibcop tplatform:validate --type=dataplane -n "$DP_NAME" -s "exists" --profile "$profile"

DATAPLANE_ID=$(tibcop tplatform:list-dataplanes --json --profile "$profile" | jq --arg NAME "$DP_NAME" '.[] | select(.name == $NAME) | .id' | sed 's/"//g')
echo "Dataplane ID: $DATAPLANE_ID"


# Step 2] Setup prerequisites
echo "Available Resources:"
tibcop tplatform:list-resources --profile "$profile"
echo "Current resources instance:"
tibcop tplatform:list-resource-instances --dataplane-name "$DP_NAME" --profile "$profile"

# Returns the id of the resource instance with the given name on the dataplane (empty when it does not exist)
get_resource_instance_id() {
  tibcop tplatform:list-resource-instances --dataplane-name "$DP_NAME" --json --profile "$profile" | jq -r --arg NAME "$1" '[.[] | select(.name == $NAME)][0].id // empty'
}

# Creates the storage resource instance, unless it exists already (the message data and the logs can share one)
ensure_storage_resource_instance() {
  local ri_name="$1"
  local storage_class="$2"
  local ri_id
  ri_id=$(get_resource_instance_id "$ri_name")
  if [ -z "$ri_id" ]; then
    echo "Creating storage resource instance $ri_name (storage class: $storage_class)..." >&2
    tibcop tplatform:create-storage-resource-instance --dataplane-name "$DP_NAME" --name "$ri_name" --storage-class-name "$storage_class" --description Storage_For_EMS --profile "$profile" >&2
    ri_id=$(get_resource_instance_id "$ri_name")
  else
    echo "Using the existing storage resource instance $ri_name" >&2
  fi
  if [ -z "$ri_id" ]; then
    echo "ERROR: Could not find the storage resource instance $ri_name" >&2
    exit 1
  fi
  echo "$ri_id"
}

MSG_STORAGE_RESOURCE_ID=$(ensure_storage_resource_instance "$RESOURCE_INSTANCE_NAME_MSG_STORAGE" "$RESOURCE_INSTANCE_MSG_STORAGE_CLASS")
LOG_STORAGE_RESOURCE_ID=$(ensure_storage_resource_instance "$RESOURCE_INSTANCE_NAME_LOG_STORAGE" "$RESOURCE_INSTANCE_LOG_STORAGE_CLASS")
echo "Msg Data Storage Resource ID: $MSG_STORAGE_RESOURCE_ID"
echo "Logs Storage Resource ID: $LOG_STORAGE_RESOURCE_ID"

# Activation: a dataplane can have one activation server
# Returns the id of the activation server of the dataplane (empty when there is none)
get_activation_server_id() {
  tibcop tplatform:list-resource-instances --dataplane-name "$DP_NAME" --json --profile "$profile" | jq -r '[.[] | select(.type == "ACTIVATION_SERVER")][0].id // empty'
}

echo "Checking on the activation server of the dataplane..."
ACTIVATION_SERVER_ID=$(get_activation_server_id)
if [ -n "$ACTIVATION_SERVER_ID" ]; then
  echo "The dataplane already has an activation server (ID: $ACTIVATION_SERVER_ID)"
elif [ -n "$ACTIVATION_SERVER_URL" ]; then
  echo "Creating activation server resource instance $ACTIVATION_SERVER_NAME..."
  tibcop tplatform:create-activation-server-resource-instance --dataplane-name "$DP_NAME" --name "$ACTIVATION_SERVER_NAME" --url "$ACTIVATION_SERVER_URL" --scope DATAPLANE --description Activation_Server_For_EMS --profile "$profile"
  ACTIVATION_SERVER_ID=$(get_resource_instance_id "$ACTIVATION_SERVER_NAME")
  echo "Activation Server Resource ID: $ACTIVATION_SERVER_ID"
else
  GLOBAL_ACTIVATION_SERVER_ID=$(tibcop tplatform:list-resource-instances --json --profile "$profile" | jq -r --arg NAME "$ACTIVATION_SERVER_NAME" '[.[] | select(.type == "ACTIVATION_SERVER" and .scope == "SUBSCRIPTION" and .name == $NAME)][0].id // empty')
  if [ -n "$GLOBAL_ACTIVATION_SERVER_ID" ]; then
    echo "Linking the global activation server $ACTIVATION_SERVER_NAME (ID: $GLOBAL_ACTIVATION_SERVER_ID) to the dataplane..."
    tibcop tplatform:link-resource-instance-to-dataplane --dataplane-name "$DP_NAME" --resource-type ACTIVATION_SERVER --resource-instance-id "$GLOBAL_ACTIVATION_SERVER_ID" --profile "$profile"
  fi
fi

# The Control Plane deploys the license file of a dataplane as the secret cp-license-file-secret in the dataplane
# namespace. Prints yes or no, or unknown when kubectl can't reach the dataplane namespace (no access, other cluster)
has_license_file() {
  local namespaces ns
  namespaces=$(tibcop tplatform:list-resource-instances --dataplane-name "$DP_NAME" --json --profile "$profile" | jq -r '.[] | select(.type == "NAMESPACE") | .name')
  if [ -z "$namespaces" ] || ! command -v kubectl >/dev/null 2>&1; then
    echo "unknown"
    return
  fi
  for ns in $namespaces; do
    if ! kubectl get namespace "$ns" --request-timeout=20s >/dev/null 2>&1; then
      echo "unknown"
      return
    fi
    if kubectl get secret cp-license-file-secret -n "$ns" --request-timeout=20s >/dev/null 2>&1; then
      echo "yes"
      return
    fi
  done
  echo "no"
}

# Prints how the dataplane is activated: activation server, license file, none or unknown
get_activation() {
  if [ -n "$(get_activation_server_id)" ]; then
    echo "activation server"
    return
  fi
  case "$(has_license_file)" in
    yes) echo "license file" ;;
    no) echo "none" ;;
    *) echo "unknown" ;;
  esac
}

# Without activation the EMS pre-install job fails ("EMS Requires Dataplane Activation to be configured") and the
# Control Plane rolls the installation back, so give the user the time to set up the activation
echo "Checking on the activation of the dataplane..."
ACTIVATION=$(get_activation)
while [ "$ACTIVATION" = "none" ] || [ "$ACTIVATION" = "unknown" ]; do
  echo "-------------------------------------------------------------------------"
  if [ "$ACTIVATION" = "none" ]; then
    echo "-- WARNING: The dataplane $DP_NAME has no activation (no activation server and no license file)."
  else
    echo "-- WARNING: The dataplane $DP_NAME has no activation server, and kubectl can't check its license file."
  fi
  echo "--          EMS needs activation, without it the EMS installation fails. To set it up, in the Control Plane UI"
  echo "--          go to Data Planes > $DP_NAME > Data Plane configuration > Activation, and upload a license file"
  echo "--          (In-Product Activation, or click Use Global License File), or add a TIBCO Activation Service URL."
  echo "--          Or set the activation server URL input of this script."
  echo "-------------------------------------------------------------------------"
  if [ "$NON_INTERACTIVE" = true ]; then
    if [ "$ACTIVATION" = "none" ]; then
      echo "ERROR: Non interactive mode: not installing EMS on the dataplane $DP_NAME without activation"
      exit 1
    fi
    echo "Non interactive mode: installing EMS without a checked activation..."
    break
  fi
  if [ "$ACTIVATION" = "none" ]; then
    read -r -p "Press Enter to check again when the activation is set up, 'c' to continue anyway, 's' to skip the EMS installation or 'q' to quit: " answer || answer="q"
  else
    read -r -p "Press Enter to continue when the activation is set up, 's' to skip the EMS installation or 'q' to quit: " answer || answer="q"
    [ -z "$answer" ] && answer="c"
  fi
  case "$answer" in
    "") ;;
    c|C) break ;;
    s|S) echo "Skipping the EMS installation"; exit 0 ;;
    q|Q) echo "Quitting"; exit 1 ;;
    *) echo "Unknown answer: $answer" ;;
  esac
  ACTIVATION=$(get_activation)
done
echo "EMS Activation: $ACTIVATION"
echo "New resources:"
tibcop tplatform:list-resource-instances --dataplane-name "$DP_NAME" --profile "$profile"


# Step 3] Install EMS
# Prints a field of the EMS capability instance, named <EMS_NAME>-<EMS_USE> or <EMS_NAME> (empty when there is none)
get_ems_capability_field() {
  tibcop tplatform:list-capability-instances --dataplane-id="$DATAPLANE_ID" --json --profile "$profile" 2>/dev/null | jq -r --arg NAME "$EMS_NAME" --arg USE "$EMS_USE" --arg FIELD "$1" '[.[]? | select(.capability == "EMS")] | ((map(select(.name == ($NAME + "-" + $USE) or .name == $NAME)) + .)[0][$FIELD]) // empty' 2>/dev/null || true
}

echo tibcop tplatform:provision-capability --dataplane-name "$DP_NAME" --capability EMS --msg-data-resource-instance-id "$MSG_STORAGE_RESOURCE_ID" --log-data-resource-instance-id "$LOG_STORAGE_RESOURCE_ID" --ems-name "$EMS_NAME" --ems-use "$EMS_USE" --ems-sizing "$EMS_SIZING" --ems-msg-storage-name "$RESOURCE_INSTANCE_MSG_STORAGE_CLASS" --ems-msg-storage-type "$EMS_MSG_STORAGE_TYPE" --ems-log-storage-name "$RESOURCE_INSTANCE_LOG_STORAGE_CLASS" --ems-log-storage-type "$EMS_LOG_STORAGE_TYPE" --profile "$profile" --debug
provision_log=$(mktemp)
tibcop tplatform:provision-capability --dataplane-name "$DP_NAME" --capability EMS --msg-data-resource-instance-id "$MSG_STORAGE_RESOURCE_ID" --log-data-resource-instance-id "$LOG_STORAGE_RESOURCE_ID" --ems-name "$EMS_NAME" --ems-use "$EMS_USE" --ems-sizing "$EMS_SIZING" --ems-msg-storage-name "$RESOURCE_INSTANCE_MSG_STORAGE_CLASS" --ems-msg-storage-type "$EMS_MSG_STORAGE_TYPE" --ems-log-storage-name "$RESOURCE_INSTANCE_LOG_STORAGE_CLASS" --ems-log-storage-type "$EMS_LOG_STORAGE_TYPE" --profile "$profile" --debug 2>&1 | tee "$provision_log"
provision_rc=${PIPESTATUS[0]}
if [ "$provision_rc" -ne 0 ]; then
  # The Control Plane waits for the installation on the dataplane, so its gateway can time out (504) while it still runs
  if grep -q "504 Gateway Time-out" "$provision_log"; then
    echo "The Control Plane timed out (504), the EMS installation can still be running. Checking for the EMS capability instance..."
    for try in $(seq 1 18); do
      [ -n "$(get_ems_capability_field id)" ] && break
      echo "Waiting for the EMS capability instance. Try #$try"
      sleep 10
    done
  fi
  if [ -z "$(get_ems_capability_field id)" ]; then
    rm -f "$provision_log"
    echo "-------------------------------------------------------------------------"
    echo "-- ERROR: Provisioning the EMS capability failed (EMS activation: $ACTIVATION)."
    echo "--        Without activation the EMS pre-install job fails and the Control Plane rolls the installation back."
    echo "--        With kubectl access to the dataplane namespace, find the cause with:"
    echo "--          kubectl get events -n <namespace> | grep -iE 'preinstall|BackoffLimitExceeded'"
    echo "--          kubectl logs deploy/provisioner-agent -c provisioner-agent -n <namespace> | grep 'install failed'"
    echo "-------------------------------------------------------------------------"
    exit 1
  fi
fi
rm -f "$provision_log"


# Step 4] Wait for the EMS Capability to be up
echo "Linked Capabilities:"
tibcop tplatform:list-resource-instances --dataplane-name "$DP_NAME" --profile "$profile"

echo "Capability Instances:"
tibcop tplatform:list-capability-instances --dataplane-id="$DATAPLANE_ID" --profile "$profile"

CAPABILITY_ID=$(get_ems_capability_field id)
EMS_INSTANCE_NAME=$(get_ems_capability_field name)
echo "Capability ID: $CAPABILITY_ID"
if [ -z "$CAPABILITY_ID" ]; then
  echo "ERROR: Could not find the EMS capability instance on the dataplane"
  exit 1
fi

echo "Waiting for the EMS Capability to be up..."
counter=0
max_retry=120
until tibcop tplatform:validate --type capability --dataplane-id="$DATAPLANE_ID" --id "$CAPABILITY_ID" --state "green" --profile "$profile"
do
   sleep 3
   [[ counter -eq $max_retry ]] && echo "Failed!" && exit 1
   echo "Trying to see if the EMS Capability is up. Try #$counter"
   counter=$((counter + 1))
done


# Timing
end_e2e=$(date +%s)
runtime_e2e=$((end_e2e-start_e2e))

# Calculate minutes
echo "-------------------------------------------------------------------------";
echo "-- It took $(convertsecs $runtime_e2e) to create the EMS Capability..."
echo "-------------------------------------------------------------------------";
echo "-------------------------------------------------------------------------"
echo "----        Dataplane Name: $DP_NAME"
echo "----       EMS Server Name: $EMS_NAME"
echo "----          EMS Instance: ${EMS_INSTANCE_NAME:-$EMS_NAME}"
echo "-------------------------------------------------------------------------"
echo "-- The EMS connection URLs are on the EMS capability in the Control Plane UI."
echo "-- The default admin user has no password: set up the EMS administration before exposing the server."
