#!/bin/bash
set -e
set -o pipefail
source 0-common-script-functions.sh
start_e2e=$(date +%s)

profile="${1:-initialProfile}"
# use for standalone to remove a specific version
version=v$(date +%s)

# Data Plane NAME
DP_NAME="${2:-Dataplane_$version}"
# Name of the Flogo app on the platform
APP_NAME="${3:-}"
# Delete the build of the app as well (it is kept when another app uses it)
DELETE_BUILD="${4:-true}"

echo "---------------  Undeploying a Flogo app --------------------------------";
echo "-- Profile: $profile"
echo "-------------------------------------------------------------------------";
echo "---- Settings: "
echo "-------------------------------------------------------------------------"
echo "----        Dataplane Name: $DP_NAME"
echo "----              App Name: $APP_NAME"
echo "----          Delete Build: $DELETE_BUILD"
echo "-------------------------------------------------------------------------"
if [ -z "$APP_NAME" ]; then
  echo "Failed! Provide the name of the Flogo app to undeploy"
  exit 1
fi
for tool in tibcop jq yq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Failed! $tool is required to undeploy apps"; exit 1; }
done

echo "Refreshing token for profile: $profile"
tibcop refresh-token --profile "$profile"

echo "Current apps in the dataplane:"
tibcop tplatform:list-apps --dataplane-name "$DP_NAME" --profile "$profile"

APP_ID=$(get_app_field "$profile" "$DP_NAME" "$APP_NAME" FLOGO app_id)
if [ -z "$APP_ID" ]; then
  echo "The Flogo app $APP_NAME is not deployed on the dataplane $DP_NAME, nothing to undeploy"
  exit 0
fi
echo "App ID: $APP_ID"
BUILD_ID=$(get_app_build_id flogo "$profile" "$DP_NAME" "$APP_ID")
echo "Build ID: ${BUILD_ID:-unknown}"

# Delete the app from the dataplane
# tibcop flogo:delete-app --app-id "$APP_ID" --dataplane-name dpname
echo "Running command:|tibcop flogo:delete-app --app-id \"$APP_ID\" --dataplane-name \"$DP_NAME\" --profile \"$profile\"|"
tibcop flogo:delete-app --app-id "$APP_ID" --dataplane-name "$DP_NAME" --profile "$profile"

counter=0
max_retry=30
until [ -z "$(get_app_field "$profile" "$DP_NAME" "$APP_NAME" FLOGO app_id)" ]
do
  sleep 5
  [[ counter -eq $max_retry ]] && echo "Failed! The Flogo app $APP_NAME is not deleted" && exit 1
  echo "Trying to see if the Flogo app is deleted. Try #$counter"
  counter=$((counter + 1))
done

# Delete the build of the app, unless another app uses it
if [ "$DELETE_BUILD" = true ] && [ -n "$BUILD_ID" ]; then
  BUILD_IN_USE_BY=""
  for OTHER_APP_ID in $(tibcop tplatform:list-apps --dataplane-name "$DP_NAME" --profile "$profile" --json | jq -r '.response[]? | select(.capability_id == "FLOGO") | .app_id'); do
    if [ "$(get_app_build_id flogo "$profile" "$DP_NAME" "$OTHER_APP_ID")" = "$BUILD_ID" ]; then
      BUILD_IN_USE_BY="$OTHER_APP_ID"
      break
    fi
  done
  if [ -n "$BUILD_IN_USE_BY" ]; then
    echo "Keeping the build $BUILD_ID, it is used by app $BUILD_IN_USE_BY"
  else
    # tibcop flogo:delete-build --build-id "$BUILD_ID" --dataplane-name dpname
    echo "Running command:|tibcop flogo:delete-build --build-id \"$BUILD_ID\" --dataplane-name \"$DP_NAME\" --profile \"$profile\"|"
    tibcop flogo:delete-build --build-id "$BUILD_ID" --dataplane-name "$DP_NAME" --profile "$profile"
  fi
fi

echo "Apps in the dataplane (After removing the Flogo app):"
tibcop tplatform:list-apps --dataplane-name "$DP_NAME" --profile "$profile"

# Timing
end_e2e=$(date +%s)
runtime_e2e=$((end_e2e-start_e2e))

# Calculate minutes
echo "-------------------------------------------------------------------------";
echo "-- It took $(convertsecs $runtime_e2e) to undeploy the Flogo app..."
echo "-------------------------------------------------------------------------";
