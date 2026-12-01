#!/bin/bash
set -e
echo "--------------------- End To End Platform Script -----------------------";
start_e2e=$(date +%s)
source 0-common-script-functions.sh

# Run a login
# tibcop login --profile "<Your_CLI_Profile>"

# Script Variables
# Use Case (cant use _ in the name) (Name can be maximum 17 characters long)
use_case="Test"
version=v$(date +%s)
# Use a specific version, for example to uninstall an existing version v1758725294
# version="v1765976027"
# Platform CLI Profile to use
platform_cli_profile="<Your_CLI_Profile>"

# Base FQDN for all services, e.g. mydomain.com
fqdn_base="<Your_EndPoint_URL>"

# Script configuration

# Set to true to skip all user interaction, e.g. EMS then does not wait for the dataplane activation to be set up but
# stops when there is none (also the case when the script does not run in a terminal)
non_interactive=false

do_install_dataplane=false
do_install_dev_hub=false
do_install_flogo=false
do_install_bwce=false
do_install_bw5ce=false
do_install_ems=false

#do_install_dataplane=true
#do_install_dev_hub=true
#do_install_flogo=true
#do_install_bwce=true
#do_install_bw5ce=true
#do_install_ems=true

do_deploy_flogo_app=false
do_deploy_bwce_app=false

#do_deploy_flogo_app=true
#do_deploy_bwce_app=true

do_undeploy_flogo_app=false
do_undeploy_bwce_app=false

#do_undeploy_flogo_app=true
#do_undeploy_bwce_app=true

do_remove_dev_hub=false
do_remove_flogo=false
do_remove_bwce=false
do_remove_bw5ce=false
do_remove_ems=false
do_remove_dataplane=false

#do_remove_dev_hub=true
#do_remove_flogo=true
#do_remove_bwce=true
#do_remove_bw5ce=true
#do_remove_ems=true
#do_remove_dataplane=true

echo "-------------------------------------------------------------------------";
echo "----- CONFIGURATION: Profile: $platform_cli_profile";
echo "-------------------------------------------------------------------------";
echo "---     do_install_dataplane: $do_install_dataplane";
echo "---       do_install_dev_hub: $do_install_dev_hub";
echo "---         do_install_flogo: $do_install_flogo";
echo "---          do_install_bwce: $do_install_bwce";
echo "---         do_install_bw5ce: $do_install_bw5ce";
echo "---           do_install_ems: $do_install_ems";
echo "---      do_deploy_flogo_app: $do_deploy_flogo_app";
echo "---       do_deploy_bwce_app: $do_deploy_bwce_app";
echo "---    do_undeploy_flogo_app: $do_undeploy_flogo_app";
echo "---     do_undeploy_bwce_app: $do_undeploy_bwce_app";
echo "---        do_remove_dev_hub: $do_remove_dev_hub";
echo "---          do_remove_flogo: $do_remove_flogo";
echo "---          do_remove_bw5ce: $do_remove_bw5ce";
echo "---           do_remove_bwce: $do_remove_bwce";
echo "---            do_remove_ems: $do_remove_ems";
echo "---      do_remove_dataplane: $do_remove_dataplane";
echo "---          non_interactive: $non_interactive";
echo "-------------------------------------------------------------------------";
use_case_lower=$(echo "$use_case" | awk '{print tolower($0)}')

#################################
# Dataplane Configuration
#################################
# Dataplane Name (to create or remove)
dataplane_name="${use_case}_${version}"
# dataplane_name="TEST"
# Dataplane Description
dataplane_description="$use_case $version"
# Dataplane Namespace
dataplane_ns="$use_case_lower-ns-$version"
# Dataplane Service Account
dataplane_sa="$use_case_lower-sa-$version"

#################################
# Developer Hub Configuration
#################################
# Developer Hub FQDN
dev_hub_fqdn="$version-$use_case_lower-dev-hub.$fqdn_base"
# Developer Hub Name
dev_hub_name="DevHub_$use_case-$version"
# Developer Hub resource instance name for storage
dev_hub_ri_name_storage="StorageResourceDevHub_$version"
# Developer Hub resource instance name for ingress
dev_hub_ri_name_ingress="IngressResourceDevHub_$version"
# Developer Hub Storage Class Name
dev_hub_storage_class_name="gp2"
# Developer Hub Ingress Class Name (the name of the Kubernetes IngressClass, lowercase)
# Traefik needs two cluster prerequisites, or the FQDN falls through a *.$fqdn_base wildcard to another ingress controller (404):
#   external-dns must publish the traefik hosts (--ingress-class=traefik) and traefik needs a default TLSStore
#   holding the wildcard certificate. Use the same ingress class for all capabilities.
dev_hub_ingress_class_name="traefik"
# Developer Hub Ingress Controller (the CLI value is capitalised: Traefik or Nginx)
dev_hub_ingress_controller="Traefik"
# Developer Hub Kubernetes secret file, applied to the dataplane namespace (must define the tibco-hub-secrets Secret)
dev_hub_secret_file="tibco-hub-secret.yaml"

#################################
# Flogo Configuration
#################################
# Flogo resource instance name for storage
flogo_ri_name_storage="StorageResourceIntegration_$version"
# Flogo resource instance name for ingress
flogo_ri_name_ingress="IngressResourceFlogo_$version"
# Flogo Storage Class Name
flogo_storage_class_name="efs-sc"
# Flogo Ingress Class Name
flogo_ingress_class_name="traefik"
# Flogo Ingress Controller
flogo_ingress_controller="Traefik"
# Flogo FQDN
flogo_fqdn="$version-$use_case_lower-flogo.$fqdn_base"
# Flogo Path Prefix
flogo_path_prefix="/tibco/flogo/$version"

#################################
# BWCE Configuration
#################################
# bwce resource instance name for storage
# Flogo and BWCE share the same storage resource, so we use the same name
bwce_ri_name_storage="$flogo_ri_name_storage"
# bwce_ri_name_storage="StorageResourceBWCE_$version"
# bwce resource instance name for ingress
bwce_ri_name_ingress="IngressResourceBWCE_$version"
# bwce Storage Class Name
bwce_storage_class_name="efs-sc"
# bwce Ingress Class Name
bwce_ingress_class_name="traefik"
# bwce Ingress Controller
bwce_ingress_controller="Traefik"
# bwce FQDN
bwce_fqdn="$version-$use_case_lower-bwce.$fqdn_base"
# bwce Path Prefix
bwce_path_prefix="/tibco/bwce/$version"

#################################
# BW5CE Configuration
#################################
# bw5ce resource instance name for storage
# Flogo and BW5CE share the same storage resource, so we use the same name
bw5ce_ri_name_storage="$flogo_ri_name_storage"
# bw5ce_ri_name_storage="StorageResourceBW5CE_$version"
# bw5ce resource instance name for ingress
bw5ce_ri_name_ingress="IngressResourceBW5CE_$version"
# bw5ce Storage Class Name
bw5ce_storage_class_name="efs-sc"
# bw5ce Ingress Class Name
bw5ce_ingress_class_name="traefik"
# bw5ce Ingress Controller
bw5ce_ingress_controller="Traefik"
# bw5ce FQDN
bw5ce_fqdn="$version-$use_case_lower-bw5ce.$fqdn_base"
# bw5ce Path Prefix
bw5ce_path_prefix="/tibco/bw5ce/$version"

#################################
# EMS Configuration
#################################
# EMS server name (lowercase letters, digits and -), the EMS instance is named <ems_name>-<ems_use>
ems_name="$use_case_lower-ems"
# EMS server environment label shown on the capability card (e.g. dev, prod, qa)
ems_use="dev"
# EMS server sizing (small, medium or large)
ems_sizing="small"
# EMS resource instance name for the message data storage
ems_ri_name_msg_storage="StorageResourceEMS_$version"
# EMS message data Storage Class Name (block storage, e.g. ebs-gp3 or gp2)
ems_msg_storage_class_name="ebs-gp3"
# EMS resource instance name for the logs storage (the same name shares the message data storage resource)
ems_ri_name_log_storage="$ems_ri_name_msg_storage"
# EMS logs Storage Class Name
ems_log_storage_class_name="$ems_msg_storage_class_name"
# EMS storage types: storageClass (a volume per EMS pod) or sharedStorageClass (one volume shared by the EMS pods,
# needs a storage class that supports ReadWriteMany, e.g. efs-sc)
ems_msg_storage_type="storageClass"
ems_log_storage_type="storageClass"
# EMS needs activation before it is provisioned. Set the URL of your TIBCO Activation Service to create an activation
# server with this name on the dataplane. Leave the URL empty to link the global activation server with this name,
# or to use the license file that is uploaded for the dataplane (Control Plane UI: Data Plane > Activation). Without
# activation the script waits for you to set it up (e.g. upload a license file), or stops when non_interactive=true
ems_activation_server_name="ActivationServer_$version"
ems_activation_server_url=""

#################################
# Flogo App Configuration
#################################
# Flogo app to deploy: a .flogo (or .json) file is built on the dataplane,
# a .zip file (built with: flogobuild build-tp-deployment) is imported as a build
flogo_app_file="<Your_Flogo_App_File>"
# Flogo app name on the platform (lowercase letters, digits and -), also used to undeploy the app
flogo_app_name="$use_case_lower-flogo-app"
# Port of the Flogo (REST) trigger
flogo_app_port="9999"
# Endpoint visibility (public or private) and the service path of the public endpoint
flogo_app_visibility="public"
flogo_app_service_path="/$use_case_lower/flogo-app"
# App property overrides as a JSON object, e.g. '{"MyProperty":"MyValue"}'
flogo_app_props='{}'
# Flogo version to build a .flogo file with (empty: the latest Flogo version on the dataplane)
flogo_app_flogo_version=""
# Delete the build of the app when undeploying it
flogo_app_delete_build=true

#################################
# BWCE App Configuration
#################################
# BusinessWorks EAR file to deploy (exported with the bwcf edition, so it contains manifest-bwce.json)
bwce_app_ear="<Your_BWCE_EAR_File>"
# BWCE app name on the platform (lowercase letters, digits and -), also used to undeploy the app
bwce_app_name="$use_case_lower-bwce-app"
# Port of the HTTP connector (empty: the port of the endpoint in the EAR)
bwce_app_port=""
# Endpoint visibility (public or private) and the service path of the public endpoint
bwce_app_visibility="public"
bwce_app_service_path="/$use_case_lower/bwce-app"
# Application profile (empty: the default profile of the EAR) and its property overrides as a JSON object
bwce_app_profile=""
bwce_app_props='{}'
# BWCE version and base image tag of the build (empty: the latest BWCE version on the dataplane)
bwce_app_bwce_version=""
bwce_app_base_image_tag=""
# Delete the build of the app when undeploying it
bwce_app_delete_build=true

#################################
# Configuration check
#################################
# Stop before anything is changed when a value that the selected steps need is still a placeholder
config_ok=true
check_placeholder() {
  if [[ "$1" == *"<Your_"* ]]; then
    echo "-- CONFIGURATION ERROR: $2"
    config_ok=false
  fi
}
check_placeholder "$platform_cli_profile" "Set platform_cli_profile to your TIBCO Platform CLI profile (see: tibcop list-profiles)"
if [ "$do_install_dev_hub" = true ] || [ "$do_install_flogo" = true ] || [ "$do_install_bwce" = true ] || [ "$do_install_bw5ce" = true ]; then
  check_placeholder "$fqdn_base" "Set fqdn_base to the base domain of the capability URLs, e.g. mydomain.com"
fi
if [ "$do_install_dev_hub" = true ] && grep -q "<Put your" "$dev_hub_secret_file" 2>/dev/null; then
  echo "-- CONFIGURATION ERROR: Put your base64 encoded GitHub token in $dev_hub_secret_file (or set dev_hub_secret_file to your own secret file)"
  config_ok=false
fi
if [ "$do_deploy_flogo_app" = true ]; then
  check_placeholder "$flogo_app_file" "Set flogo_app_file to the .flogo, .json or .zip file of your Flogo app"
fi
if [ "$do_deploy_bwce_app" = true ]; then
  check_placeholder "$bwce_app_ear" "Set bwce_app_ear to the EAR file of your BusinessWorks app"
fi
if [ "$config_ok" != true ]; then
  echo "-- Fix the configuration in $(basename "$0") and run it again"
  exit 1
fi

if [ "$do_install_dataplane" = true ]; then
  echo "Installing Dataplane..."
  ./1-register-dataplane.sh "$platform_cli_profile" "$dataplane_name" "$dataplane_description" "$dataplane_ns" "$dataplane_sa"
fi

if [ "$do_install_dev_hub" = true ]; then
  echo "Installing TIBCO Developer Hub..."
  ./2-install-dev-hub.sh "$platform_cli_profile" "$dataplane_name" "$dataplane_ns" "$dev_hub_name" "$dev_hub_fqdn" "$dev_hub_ri_name_storage" "$dev_hub_ri_name_ingress" "$dev_hub_storage_class_name" "$dev_hub_ingress_class_name" "$dev_hub_ingress_controller" "$dev_hub_secret_file"
fi

if [ "$do_install_flogo" = true ]; then
  echo "Installing Flogo..."
  ./3-install-flogo.sh "$platform_cli_profile" "$dataplane_name" "$flogo_path_prefix" "$flogo_fqdn" "$flogo_ri_name_storage" "$flogo_ri_name_ingress" "$flogo_storage_class_name" "$flogo_ingress_class_name" "$flogo_ingress_controller"
fi

if [ "$do_install_bwce" = true ]; then
  echo "Installing BWCE..."
  ./4-install-bwce.sh "$platform_cli_profile" "$dataplane_name" "$bwce_path_prefix" "$bwce_fqdn" "$bwce_ri_name_storage" "$bwce_ri_name_ingress" "$bwce_storage_class_name" "$bwce_ingress_class_name" "$bwce_ingress_controller"
fi

if [ "$do_install_bw5ce" = true ]; then
  echo "Installing BW5CE..."
  ./5-install-bw5ce.sh "$platform_cli_profile" "$dataplane_name" "$bw5ce_path_prefix" "$bw5ce_fqdn" "$bw5ce_ri_name_storage" "$bw5ce_ri_name_ingress" "$bw5ce_storage_class_name" "$bw5ce_ingress_class_name" "$bw5ce_ingress_controller"
fi

if [ "$do_install_ems" = true ]; then
  echo "Installing EMS..."
  ./6-install-ems.sh "$platform_cli_profile" "$dataplane_name" "$ems_name" "$ems_use" "$ems_sizing" "$ems_ri_name_msg_storage" "$ems_msg_storage_class_name" "$ems_ri_name_log_storage" "$ems_log_storage_class_name" "$ems_msg_storage_type" "$ems_log_storage_type" "$ems_activation_server_name" "$ems_activation_server_url" "$non_interactive"
fi

if [ "$do_deploy_flogo_app" = true ]; then
  echo "Deploying Flogo App..."
  ./13-deploy-flogo-app.sh "$platform_cli_profile" "$dataplane_name" "$flogo_app_file" "$flogo_app_name" "$flogo_app_port" "$flogo_app_visibility" "$flogo_app_service_path" "$flogo_app_props" "$flogo_app_flogo_version"
fi

if [ "$do_deploy_bwce_app" = true ]; then
  echo "Deploying BWCE App..."
  ./14-deploy-bwce-app.sh "$platform_cli_profile" "$dataplane_name" "$bwce_app_ear" "$bwce_app_name" "$bwce_app_port" "$bwce_app_visibility" "$bwce_app_service_path" "$bwce_app_profile" "$bwce_app_props" "$bwce_app_bwce_version" "$bwce_app_base_image_tag"
fi

if [ "$do_undeploy_flogo_app" = true ]; then
  echo "Undeploying Flogo App..."
  ./15-undeploy-flogo-app.sh "$platform_cli_profile" "$dataplane_name" "$flogo_app_name" "$flogo_app_delete_build"
fi

if [ "$do_undeploy_bwce_app" = true ]; then
  echo "Undeploying BWCE App..."
  ./16-undeploy-bwce-app.sh "$platform_cli_profile" "$dataplane_name" "$bwce_app_name" "$bwce_app_delete_build"
fi



if [ "$do_remove_dev_hub" = true ]; then
  echo "Removing TIBCO Developer Hub..."
  ./7-remove-dev-hub-from-dataplane.sh "$platform_cli_profile" "$dataplane_name" "$dev_dev_hub_name"
fi

if [ "$do_remove_flogo" = true ]; then
  echo "Removing Flogo..."
  ./8-remove-flogo-from-dataplane.sh "$platform_cli_profile" "$dataplane_name"
fi

if [ "$do_remove_bwce" = true ]; then
  echo "Removing BWCE..."
  ./9-remove-bwce-from-dataplane.sh "$platform_cli_profile" "$dataplane_name"
fi

if [ "$do_remove_bw5ce" = true ]; then
  echo "Removing BW5CE..."
  ./10-remove-bw5ce-from-dataplane.sh "$platform_cli_profile" "$dataplane_name"
fi

if [ "$do_remove_ems" = true ]; then
  echo "Removing EMS..."
  ./11-remove-ems-from-dataplane.sh "$platform_cli_profile" "$dataplane_name"
fi

if [ "$do_remove_dataplane" = true ]; then
  echo "Removing Dataplane..."
  ./12-unregister-dataplane.sh "$platform_cli_profile" "$dataplane_name"
fi



# Timing
end_e2e=$(date +%s)
runtime_e2e=$((end_e2e-start_e2e))


# Calculate minutes
echo "-------------------------------------------------------------------------";
echo "--------------   END TO END PLATFORM SCRIPT SUCCESSFUL !!----------------";
echo "-------------------------------------------------------------------------";
echo "----- CONFIGURATION: Profile: $platform_cli_profile";
echo "-------------------------------------------------------------------------";
echo "---     do_install_dataplane: $do_install_dataplane";
echo "---       do_install_dev_hub: $do_install_dev_hub";
echo "---         do_install_flogo: $do_install_flogo";
echo "---          do_install_bwce: $do_install_bwce";
echo "---         do_install_bw5ce: $do_install_bw5ce";
echo "---           do_install_ems: $do_install_ems";
echo "---      do_deploy_flogo_app: $do_deploy_flogo_app";
echo "---       do_deploy_bwce_app: $do_deploy_bwce_app";
echo "---    do_undeploy_flogo_app: $do_undeploy_flogo_app";
echo "---     do_undeploy_bwce_app: $do_undeploy_bwce_app";
echo "---        do_remove_dev_hub: $do_remove_dev_hub";
echo "---          do_remove_flogo: $do_remove_flogo";
echo "---          do_remove_bw5ce: $do_remove_bw5ce";
echo "---           do_remove_bwce: $do_remove_bwce";
echo "---            do_remove_ems: $do_remove_ems";
echo "---      do_remove_dataplane: $do_remove_dataplane";
echo "---          non_interactive: $non_interactive";
echo "-------------------------------------------------------------------------";


echo "-------------------------------------------------------------------------";
echo "-- It took $(convertsecs $runtime_e2e) to run the platform cli..."
echo "-------------------------------------------------------------------------";

