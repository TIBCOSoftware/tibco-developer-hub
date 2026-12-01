#!/bin/bash
set -e
set -o pipefail
source 0-common-script-functions.sh

profile="${1:-initialProfile}"
start_e2e=$(date +%s)
version=v$(date +%s)
# Data Plane NAME
DP_NAME="${2:-Dataplane_$version}"
# BusinessWorks EAR file to deploy (exported with the bwcf edition, so it contains manifest-bwce.json)
EAR_FILE="${3:-}"
# Name of the app on the platform (lowercase letters, digits and -), defaults to the name of the EAR (MyApp.application_1.0.0.ear: myapp)
APP_NAME="${4:-$(basename "$EAR_FILE" .ear | sed -e 's/_[0-9][0-9.]*$//' -e 's/\.application$//' | awk '{print tolower($0)}' | sed -e 's/[^a-z0-9-]/-/g' -e 's/^-*//' -e 's/-*$//')}"
# Port of the HTTP connector (empty: the port of the endpoint in the EAR)
APP_PORT="${5:-}"
# Endpoint visibility (public or private)
APP_VISIBILITY="${6:-public}"
# Service path of the public endpoint
APP_SERVICE_PATH="${7:-/$APP_NAME}"
# Application profile (empty: the default profile of the EAR)
BW_PROFILE="${8:-}"
# App property overrides for the application profile as a JSON object, e.g. '{"MyProperty":"MyValue"}'
APP_PROPS="${9:-}"
[ -n "$APP_PROPS" ] || APP_PROPS='{}'
# BWCE version and base image tag of the build (empty: the latest BWCE version on the dataplane and its first base image)
BWCE_VERSION="${10:-}"
BWCE_BASE_IMAGE_TAG="${11:-}"


echo "---------- Deploying a BWCE app  ------------------------------------";
echo "-- Profile: $profile"
echo "---------------------------------------------------------------------";
echo "---- Settings: "
echo "-------------------------------------------------------------------------"
echo "----      Dataplane Name: $DP_NAME"
echo "----            EAR File: $EAR_FILE"
echo "----            App Name: $APP_NAME"
echo "----            App Port: ${APP_PORT:-from the EAR}"
echo "----      App Visibility: $APP_VISIBILITY"
echo "----    App Service Path: $APP_SERVICE_PATH"
echo "----         App Profile: ${BW_PROFILE:-default profile of the EAR}"
echo "----      App Properties: $APP_PROPS"
echo "----        BWCE Version: ${BWCE_VERSION:-latest on the dataplane}"
echo "---- BWCE Base Image Tag: ${BWCE_BASE_IMAGE_TAG:-first base image of the BWCE version}"
echo "-------------------------------------------------------------------------"

# Step 1] Validation of the input and the environment
if [ ! -f "$EAR_FILE" ]; then
  echo "Failed! EAR file not found: '$EAR_FILE'"
  exit 1
fi
if ! unzip -l "$EAR_FILE" 2>/dev/null | grep 'manifest-bwce.json' >/dev/null; then
  echo "Failed! $EAR_FILE is not a BWCE EAR (no manifest-bwce.json)."
  echo "Set the edition of the application to bwcf (container) before exporting the EAR,"
  echo "for example with: bwdesign system:setedition -f -name <Module>,<Module>.application -t bwe,bwcf"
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
if [ -n "$APP_PORT" ] && ! [[ "$APP_PORT" =~ ^[0-9]+$ ]]; then
  echo "Failed! Invalid app port: '$APP_PORT'"
  exit 1
fi
if ! echo "$APP_PROPS" | jq -e 'type == "object"' >/dev/null 2>&1; then
  echo "Failed! The app properties must be a JSON object: '$APP_PROPS'"
  exit 1
fi
for tool in tibcop jq yq unzip; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Failed! $tool is required to deploy apps"; exit 1; }
done

tibcop refresh-token --profile "$profile"

echo "Checking if dataplane exists..."
tibcop tplatform:validate --type=dataplane -n "$DP_NAME" -s "exists" --profile "$profile"

# Upgrade the app when an app with the same name exists
APP_ID=$(get_app_field "$profile" "$DP_NAME" "$APP_NAME" BWCE app_id)
OLD_INSTANCES=""
if [ -n "$APP_ID" ]; then
  OLD_INSTANCES=$(get_app_instance_names bwce "$profile" "$DP_NAME" "$APP_ID")
  echo "The app $APP_NAME exists (App ID: $APP_ID), it will be upgraded"
else
  echo "The app $APP_NAME does not exist yet, it will be created"
fi


# Step 2] Create the BWCE app build
if [ -z "$BWCE_VERSION" ] || [ -z "$BWCE_BASE_IMAGE_TAG" ]; then
  echo "Available BWCE versions:"
  tibcop bwce:list-bwceversions --dataplane-name "$DP_NAME" --profile "$profile"
  BWCE_VERSIONS=$(tibcop bwce:list-bwceversions --dataplane-name "$DP_NAME" --profile "$profile" --json)
  if [ -z "$BWCE_VERSION" ]; then
    BWCE_VERSION=$(echo "$BWCE_VERSIONS" | jq -r '.buildtypeCatalog[0].buildtypeTag // empty')
  fi
  if [ -z "$BWCE_BASE_IMAGE_TAG" ]; then
    BWCE_BASE_IMAGE_TAG=$(echo "$BWCE_VERSIONS" | jq -r --arg VERSION "$BWCE_VERSION" '[.buildtypeCatalog[] | select(.buildtypeTag == $VERSION)][0].baseImages[0].imageTag // empty')
  fi
  echo "Using BWCE version: $BWCE_VERSION (base image tag: $BWCE_BASE_IMAGE_TAG)"
fi
if [ -z "$BWCE_VERSION" ] || [ -z "$BWCE_BASE_IMAGE_TAG" ]; then
  echo "Failed! No BWCE version (and base image) found on the dataplane $DP_NAME"
  exit 1
fi

# tibcop bwce:create-build ./MyApp.application_1.0.0.ear --bwce-version 6.12.0-HF3 --base-image-tag 284-6.12.0-V105-HF-003-al --dataplane-name dpname
echo "Creating the BWCE build from $EAR_FILE..."
BUILD_OUTPUT=$(tibcop bwce:create-build "$EAR_FILE" --bwce-version "$BWCE_VERSION" --base-image-tag "$BWCE_BASE_IMAGE_TAG" --dataplane-name "$DP_NAME" --profile "$profile" --json) || true
BUILD_ID=$(echo "$BUILD_OUTPUT" | jq -r 'if type == "object" then .buildId // empty else . end' 2>/dev/null || true)
if [ -z "$BUILD_ID" ]; then
  # bwce:create-build can fail without output, the debug output shows the reason
  echo "Failed! Could not create the BWCE build: $BUILD_OUTPUT"
  tibcop bwce:create-build "$EAR_FILE" --bwce-version "$BWCE_VERSION" --base-image-tag "$BWCE_BASE_IMAGE_TAG" --dataplane-name "$DP_NAME" --profile "$profile" --debug 2>&1 | tail -20 || true
  exit 1
fi
echo "Build ID: $BUILD_ID"


# Step 3] Generate and configure the helm values of the app
WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
echo "Generating the app values from build $BUILD_ID..."
tibcop bwce:generate-values-from-build --build-id "$BUILD_ID" --output-dir "$WORK_DIR" --dataplane-name "$DP_NAME" --profile "$profile"
VALUES_FILE="$WORK_DIR/values.yaml"

if [ -z "$APP_PORT" ]; then
  APP_PORT=$(yq -r '.service.ports[0].port // ""' "$VALUES_FILE")
  if [ -z "$APP_PORT" ]; then
    echo "Failed! The EAR has no HTTP endpoint, provide the app port"
    exit 1
  fi
  echo "Using the port of the EAR endpoint: $APP_PORT"
fi
if [ -z "$BW_PROFILE" ]; then
  BW_PROFILE=$(yq -r '.appConfig.bwProfile // "default.substvar"' "$VALUES_FILE")
fi

APP_NAME="$APP_NAME" APP_ID="$APP_ID" APP_PORT="$APP_PORT" APP_PROPS="$APP_PROPS" BW_PROFILE="$BW_PROFILE" yq -i '
  .fullnameOverride = strenv(APP_NAME) |
  .appConfig.originalAppName = strenv(APP_NAME) |
  .appConfig.appId = strenv(APP_ID) |
  .replicaCount = 1 |
  .service.ports = [{"port": strenv(APP_PORT), "targetPort": strenv(APP_PORT)}] |
  .appConfig.bwProfile = strenv(BW_PROFILE) |
  .appProps[strenv(BW_PROFILE)] = ((.appProps[strenv(BW_PROFILE)] // {}) * env(APP_PROPS))' "$VALUES_FILE"
echo "App values:"
yq '{"fullnameOverride": .fullnameOverride, "appConfig": .appConfig, "replicaCount": .replicaCount, "service": .service.ports, "appProps": .appProps}' "$VALUES_FILE"


# Step 4] Deploy the app
# tibcop bwce:deploy-app-release ./values.yaml --eula --dataplane-name dpname
echo "Deploying the BWCE app $APP_NAME..."
if ! DEPLOY_OUTPUT=$(tibcop bwce:deploy-app-release "$VALUES_FILE" --eula --dataplane-name "$DP_NAME" --profile "$profile" --json); then
  echo "Failed! Could not deploy the BWCE app: $DEPLOY_OUTPUT"
  exit 1
fi
APP_ID=$(echo "$DEPLOY_OUTPUT" | jq -r 'if type == "object" then .appId // empty else . end')
echo "App ID: $APP_ID"

echo "Waiting for the BWCE app to be up..."
wait_for_app_instances bwce "$profile" "$DP_NAME" "$APP_ID" "$OLD_INSTANCES"

APP_NAMESPACE=$(get_app_field "$profile" "$DP_NAME" "$APP_NAME" BWCE app_namespace)
INTERNAL_URL="http://$APP_NAME.$APP_NAMESPACE.svc.cluster.local:$APP_PORT"
PUBLIC_URL=""
# An upgrade resets the endpoint visibility, so it is set after every deployment
if [ "$APP_VISIBILITY" = "public" ]; then
  echo "Making port $APP_PORT of the BWCE app public on $APP_SERVICE_PATH..."
  PUBLIC_URL=$(set_app_endpoint_public bwce "$profile" "$DP_NAME" "$APP_ID" "$APP_PORT" "$APP_SERVICE_PATH")
fi

echo "App endpoints:"
tibcop bwce:list-app-endpoints --app-id "$APP_ID" --dataplane-name "$DP_NAME" --profile "$profile"


# Timing
end_e2e=$(date +%s)
runtime_e2e=$((end_e2e-start_e2e))

# Calculate minutes
echo "-------------------------------------------------------------------------";
echo "-- It took $(convertsecs $runtime_e2e) to deploy the BWCE app..."
echo "-------------------------------------------------------------------------";
echo "-------------------------------------------------------------------------"
echo "----     Dataplane Name: $DP_NAME"
echo "----           App Name: $APP_NAME"
echo "----             App ID: $APP_ID"
echo "----           Build ID: $BUILD_ID"
echo "----       Internal URL: $INTERNAL_URL"
echo "----         Public URL: ${PUBLIC_URL:-none (private app)}"
echo "-------------------------------------------------------------------------"
