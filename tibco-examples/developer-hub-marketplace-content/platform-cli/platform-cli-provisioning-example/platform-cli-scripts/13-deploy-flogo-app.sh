#!/bin/bash
set -e
set -o pipefail
source 0-common-script-functions.sh

profile="${1:-initialProfile}"
start_e2e=$(date +%s)
version=v$(date +%s)
# Data Plane NAME
DP_NAME="${2:-Dataplane_$version}"
# Flogo app to deploy:
#  - a .flogo (or .json) app file is built on the dataplane (flogo:create-build)
#  - a .zip file (built locally with: flogobuild build-tp-deployment) is imported as a build (flogo:import-build)
APP_FILE="${3:-}"
# Name of the app on the platform (lowercase letters, digits and -), defaults to the name of the app file
APP_NAME="${4:-$(basename "${APP_FILE%.*}" | awk '{print tolower($0)}' | sed -e 's/[^a-z0-9-]/-/g' -e 's/^-*//' -e 's/-*$//')}"
# Port of the Flogo (REST) trigger
APP_PORT="${5:-9999}"
# Endpoint visibility (public or private)
APP_VISIBILITY="${6:-public}"
# Service path of the public endpoint
APP_SERVICE_PATH="${7:-/$APP_NAME}"
# App property overrides as a JSON object, e.g. '{"MyProperty":"MyValue"}'
APP_PROPS="${8:-}"
[ -n "$APP_PROPS" ] || APP_PROPS='{}'
# Flogo version to build a .flogo app file with (empty: the latest Flogo version on the dataplane)
FLOGO_VERSION="${9:-}"


echo "---------- Deploying a Flogo app  -----------------------------------";
echo "-- Profile: $profile"
echo "---------------------------------------------------------------------";
echo "---- Settings: "
echo "-------------------------------------------------------------------------"
echo "----     Dataplane Name: $DP_NAME"
echo "----           App File: $APP_FILE"
echo "----           App Name: $APP_NAME"
echo "----           App Port: $APP_PORT"
echo "----     App Visibility: $APP_VISIBILITY"
echo "----   App Service Path: $APP_SERVICE_PATH"
echo "----     App Properties: $APP_PROPS"
echo "----      Flogo Version: ${FLOGO_VERSION:-latest on the dataplane}"
echo "-------------------------------------------------------------------------"

# Step 1] Validation of the input and the environment
if [ ! -f "$APP_FILE" ]; then
  echo "Failed! Flogo app file not found: '$APP_FILE' (provide a .flogo, .json or .zip file)"
  exit 1
fi
if ! [[ "$APP_NAME" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]]; then
  echo "Failed! Invalid app name: '$APP_NAME' (use lowercase letters, digits and -)"
  exit 1
fi
if [ "$APP_VISIBILITY" != "public" ] && [ "$APP_VISIBILITY" != "private" ]; then
  echo "Failed! Invalid app visibility: '$APP_VISIBILITY' (use public or private)"
  exit 1
fi
if ! [[ "$APP_PORT" =~ ^[0-9]+$ ]]; then
  echo "Failed! Invalid app port: '$APP_PORT'"
  exit 1
fi
if ! echo "$APP_PROPS" | jq -e 'type == "object"' >/dev/null 2>&1; then
  echo "Failed! The app properties must be a JSON object: '$APP_PROPS'"
  exit 1
fi
for tool in tibcop jq yq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Failed! $tool is required to deploy apps"; exit 1; }
done

tibcop refresh-token --profile "$profile"

echo "Checking if dataplane exists..."
tibcop tplatform:validate --type=dataplane -n "$DP_NAME" -s "exists" --profile "$profile"

# Upgrade the app when an app with the same name exists
APP_ID=$(get_app_field "$profile" "$DP_NAME" "$APP_NAME" FLOGO app_id)
OLD_INSTANCES=""
if [ -n "$APP_ID" ]; then
  OLD_INSTANCES=$(get_app_instance_names flogo "$profile" "$DP_NAME" "$APP_ID")
  echo "The app $APP_NAME exists (App ID: $APP_ID), it will be upgraded"
else
  echo "The app $APP_NAME does not exist yet, it will be created"
fi


# Step 2] Create the Flogo app build
if [[ "$APP_FILE" == *.zip ]]; then
  # tibcop flogo:import-build ./MyApp.zip --dataplane-name dpname
  echo "Importing the Flogo build $APP_FILE..."
  if BUILD_OUTPUT=$(tibcop flogo:import-build "$APP_FILE" --dataplane-name "$DP_NAME" --profile "$profile" --json); then
    BUILD_ID=$(echo "$BUILD_OUTPUT" | jq -r '.buildId // empty')
  else
    # The build id is derived from the zip, so the same zip can only be imported once
    BUILD_ID=$(echo "$BUILD_OUTPUT" | sed -n "s/.*Build with id '\([0-9a-zA-Z-]*\)' already exists.*/\1/p" | head -1)
    if [ -n "$BUILD_ID" ]; then
      echo "The build $BUILD_ID already exists on the dataplane, reusing it"
    fi
  fi
else
  if [ -z "$FLOGO_VERSION" ]; then
    echo "Available Flogo versions:"
    tibcop flogo:list-flogo-versions --dataplane-name "$DP_NAME" --profile "$profile"
    FLOGO_VERSION=$(tibcop flogo:list-flogo-versions --dataplane-name "$DP_NAME" --profile "$profile" --json | jq -r '.buildtypeCatalog[0].buildtypeTag // empty')
    echo "Using Flogo version: $FLOGO_VERSION"
  fi
  # tibcop flogo:create-build ./MyApp.flogo --flogo-version 2.26.4-b497 --dataplane-name dpname
  echo "Creating the Flogo build from $APP_FILE..."
  BUILD_OUTPUT=$(tibcop flogo:create-build "$APP_FILE" --flogo-version "$FLOGO_VERSION" --dataplane-name "$DP_NAME" --profile "$profile" --json) || true
  BUILD_ID=$(echo "$BUILD_OUTPUT" | jq -r '.buildId // empty' 2>/dev/null || true)
  if [ -n "$BUILD_ID" ]; then
    echo "Waiting for the Flogo build $BUILD_ID..."
    counter=0
    max_retry=120
    BUILD_STATUS=""
    until [ "$BUILD_STATUS" = "Success" ]
    do
      BUILD_STATUS_JSON=$(tibcop flogo:get-build-status --build-id "$BUILD_ID" --no-loop --dataplane-name "$DP_NAME" --profile "$profile" --json 2>/dev/null || true)
      BUILD_STATUS=$(echo "$BUILD_STATUS_JSON" | jq -r '.status // empty' 2>/dev/null || true)
      [ "$BUILD_STATUS" = "Success" ] && break
      if [[ "$BUILD_STATUS" == Fail* ]]; then
        echo "Failed! The Flogo build $BUILD_ID failed: $(echo "$BUILD_STATUS_JSON" | jq -r '.failureReason // .message // "unknown reason"')"
        exit 1
      fi
      [[ counter -eq $max_retry ]] && echo "Failed! The Flogo build $BUILD_ID did not finish (status: $BUILD_STATUS)" && exit 1
      echo "Trying to see if the Flogo build is done ($(echo "$BUILD_STATUS_JSON" | jq -r '"status: \(.status // "unknown"), queued: \(.queued.queuedForSeconds // 0)s, building: \(.building.buildingForSeconds // 0)s"' 2>/dev/null || echo "status: unknown")). Try #$counter"
      counter=$((counter + 1))
      sleep 10
    done
  fi
fi
if [ -z "$BUILD_ID" ]; then
  echo "Failed! Could not create the Flogo build: $BUILD_OUTPUT"
  exit 1
fi
echo "Build ID: $BUILD_ID"


# Step 3] Generate and configure the helm values of the app
WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
echo "Generating the app values from build $BUILD_ID..."
tibcop flogo:generate-values-from-build --build-id "$BUILD_ID" --output-dir "$WORK_DIR" --dataplane-name "$DP_NAME" --profile "$profile"
VALUES_FILE="$WORK_DIR/values.yaml"

APP_NAME="$APP_NAME" APP_ID="$APP_ID" APP_PORT="$APP_PORT" APP_PROPS="$APP_PROPS" yq -i '
  .fullnameOverride = strenv(APP_NAME) |
  .appConfig.originalAppName = strenv(APP_NAME) |
  .appConfig.appId = strenv(APP_ID) |
  .replicaCount = 1 |
  .service.ports = [{"port": strenv(APP_PORT), "targetPort": strenv(APP_PORT)}] |
  .appProps = ((.appProps // {}) * env(APP_PROPS))' "$VALUES_FILE"
echo "App values:"
yq '{"fullnameOverride": .fullnameOverride, "appConfig": .appConfig, "replicaCount": .replicaCount, "service": .service.ports, "appProps": .appProps}' "$VALUES_FILE"


# Step 4] Deploy the app
# tibcop flogo:deploy-app-release ./values.yaml --eula --dataplane-name dpname
echo "Deploying the Flogo app $APP_NAME..."
if ! DEPLOY_OUTPUT=$(tibcop flogo:deploy-app-release "$VALUES_FILE" --eula --dataplane-name "$DP_NAME" --profile "$profile" --json); then
  echo "Failed! Could not deploy the Flogo app: $DEPLOY_OUTPUT"
  exit 1
fi
APP_ID=$(echo "$DEPLOY_OUTPUT" | jq -r 'if type == "object" then .appId // empty else . end')
echo "App ID: $APP_ID"

echo "Waiting for the Flogo app to be up..."
wait_for_app_instances flogo "$profile" "$DP_NAME" "$APP_ID" "$OLD_INSTANCES"

APP_NAMESPACE=$(get_app_field "$profile" "$DP_NAME" "$APP_NAME" FLOGO app_namespace)
INTERNAL_URL="http://$APP_NAME.$APP_NAMESPACE.svc.cluster.local:$APP_PORT"
PUBLIC_URL=""
# An upgrade resets the endpoint visibility, so it is set after every deployment
if [ "$APP_VISIBILITY" = "public" ]; then
  echo "Making port $APP_PORT of the Flogo app public on $APP_SERVICE_PATH..."
  PUBLIC_URL=$(set_app_endpoint_public flogo "$profile" "$DP_NAME" "$APP_ID" "$APP_PORT" "$APP_SERVICE_PATH")
fi

echo "App endpoints:"
tibcop flogo:list-app-endpoints --app-id "$APP_ID" --dataplane-name "$DP_NAME" --profile "$profile"


# Timing
end_e2e=$(date +%s)
runtime_e2e=$((end_e2e-start_e2e))

# Calculate minutes
echo "-------------------------------------------------------------------------";
echo "-- It took $(convertsecs $runtime_e2e) to deploy the Flogo app..."
echo "-------------------------------------------------------------------------";
echo "-------------------------------------------------------------------------"
echo "----     Dataplane Name: $DP_NAME"
echo "----           App Name: $APP_NAME"
echo "----             App ID: $APP_ID"
echo "----           Build ID: $BUILD_ID"
echo "----       Internal URL: $INTERNAL_URL"
echo "----         Public URL: ${PUBLIC_URL:-none (private app)}"
echo "-------------------------------------------------------------------------"
