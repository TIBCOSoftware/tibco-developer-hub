#!/bin/bash
set -e
source 0-common-script-functions.sh
start_e2e=$(date +%s)

profile="${1:-initialProfile}"
# use for standalone to remove a specific version
version=v$(date +%s)

# Data Plane NAME
DP_NAME="${2:-Dataplane_$version}"

echo "---------------  Removing EMS from a Dataplane --------------------------";
echo "-- Profile: $profile"
echo "-------------------------------------------------------------------------";
echo "---- Settings: "
echo "-------------------------------------------------------------------------"
echo "----        Dataplane Name: $DP_NAME"
echo "-------------------------------------------------------------------------"
echo "Refreshing token for profile: $profile"
tibcop refresh-token --profile "$profile"

echo "Current dataplanes:"
tibcop tplatform:list-dataplanes --profile "$profile"

echo "Current capability instances in the dataplane:"
tibcop tplatform:list-capability-instances --dataplane-name="$DP_NAME" --profile "$profile"

DATAPLANE_ID=$(tibcop tplatform:list-dataplanes --json --profile "$profile" | jq --arg NAME "$DP_NAME" '.[] | select(.name == $NAME) | .id' | sed 's/"//g')
echo "Dataplane ID: $DATAPLANE_ID"

# The EMS instance name depends on how it was provisioned (<ems name>, or <ems name>-<label>), so look it up by its capability
CAPABILITY_ID=$(tibcop tplatform:list-capability-instances --dataplane-id="$DATAPLANE_ID" --json --profile "$profile" | jq -r '[.[] | select(.capability == "EMS")][0].id // empty')
echo "Capability ID: $CAPABILITY_ID"
if [ -z "$CAPABILITY_ID" ]; then
  echo "There is no EMS capability on the dataplane $DP_NAME, nothing to remove"
  exit 0
fi

# Delete the EMS capability instance from the dataplane (the delete takes the capability id: EMS)
# The EMS uninstall also removes the persistent volume claims of the EMS message data and logs
echo "Runnning command:|tibcop tplatform:delete-capability-instance --id EMS --dataplane-name=\"$DP_NAME\" --debug --profile \"$profile\"|"
tibcop tplatform:delete-capability-instance --id EMS --dataplane-name="$DP_NAME" --debug --profile "$profile"

echo "Capability instances in the dataplane (After removing EMS):"
tibcop tplatform:list-capability-instances --dataplane-name="$DP_NAME" --profile "$profile"
