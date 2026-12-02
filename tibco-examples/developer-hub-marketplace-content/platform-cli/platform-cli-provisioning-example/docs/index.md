# TIBCO Platform Commandline Interface(CLI) Example

**Documentation**

[https://docs.tibco.com/pub/platform-cp/latest/doc/html/Default.htm#UserGuide/tibco-platform-cli-overview.htm](https://docs.tibco.com/pub/platform-cp/latest/doc/html/Default.htm#UserGuide/tibco-platform-cli-overview.htm)

**GitHub Repository:**

[https://github.com/TIBCOSoftware/tibco-developer-hub/tree/main/tibco-examples/developer-hub-marketplace-content/platform-cli/platform-cli-provisioning-example/platform-cli-scripts](https://github.com/TIBCOSoftware/tibco-developer-hub/tree/main/tibco-examples/developer-hub-marketplace-content/platform-cli/platform-cli-provisioning-example/platform-cli-scripts)

## TIBCO Platform CLI

TIBCO Platform CLI is a command-line tool to interact with TIBCO Control Plane from command-line. You can manage data planes and capabilities from CLI. It allows the execution of commands through a terminal using interactive command-line prompts or a script.

## Benefits of TIBCO Platform CLI

- You can interact with the TIBCO Control Plane and data planes from a terminal.
- You can record the commands in a script. Then you can run repeatable tasks by running a script.
- The CLI for the TIBCO Platform enables you to create platform environments (Data plane, Capabilities, and Apps) automatically in a scripted and repeatable way.
- You can quickly regenerate TIBCO Control Plane environments if they are destroyed.

## Example Description

This example allows you to script out (any) of the following steps:

1. Register a dataplane
2. Install the Developer Hub
3. Install the Flogo Capability
4. Install the BWCE Capability
5. Install the BW5CE Capability
6. Install the EMS (Enterprise Message Service) Capability
7. Remove the Developer Hub from a dataplane
8. Remove the Flogo Capability from a dataplane
9. Remove the BWCE Capability from a dataplane
10. Remove the BW5CE Capability from a dataplane
11. Remove the EMS Capability from a dataplane
12. Unregister a dataplane
13. Deploy a Flogo app
14. Deploy a BW6 (BusinessWorks 6) app
15. Undeploy a Flogo app
16. Undeploy a BWCE app

In this way you can quickly setup environments on the TIBCO Platform

## Prerequisites

- A TIBCO Control Plane subscription and a user with the **Data Plane Manager** and **Capability Manager** permissions.
- The TIBCO Platform CLI (`tibcop`) **version 1.22 or later is required**. Download it from [https://www.tibco.com/downloads/12464](https://www.tibco.com/downloads/12464) and check the installed version with `tibcop --version` (it prints e.g. `@tibco/tp-cli/1.22.0 ...`). The scripts check the version first and stop with an error when `tibcop` is missing or older. The scripts are tested with CLI 1.22 against TIBCO Control Plane 1.22.
  - The scripts sign in with your CLI profile (`--profile`). From CLI 1.22, the environment variables `TIBCOP_CLI_CPURL` and `TIBCOP_CLI_OAUTH_TOKEN` can't be combined with `--profile`, so the scripts unset them.
- A Kubernetes cluster for the dataplane, with `kubectl` and `helm` connected to it (the current kube context). Registering a dataplane runs the helm commands that the Control Plane generates, and unregistering it cleans them up again.
- Storage classes and an ingress controller on the cluster. The defaults in **run_tibco_platform_scripts.sh** are for AWS EKS (the storage classes `gp2`, `ebs-gp3` and `efs-sc`, and Traefik). Change them to the ones of your cluster (`kubectl get storageclass,ingressclass`).
- `bash` and [jq](https://jqlang.org/). The app scripts also need [yq](https://github.com/mikefarah/yq) and `unzip`.

## Quick start

1. Install the TIBCO Platform CLI **1.22 or later** from [https://www.tibco.com/downloads/12464](https://www.tibco.com/downloads/12464), and check it with `tibcop --version`.
2. Sign in with the CLI. The first time, `tibcop initialize` creates a profile: it asks for the URL of your Control Plane and opens the browser to sign in. After that, `tibcop login --profile "<Your_CLI_Profile>"` signs in again, and `tibcop list-profiles` shows your profiles.
3. Connect `kubectl` to the dataplane cluster and check it with `kubectl config current-context`.
4. Go to the **platform-cli-scripts** folder. The scripts must run from there.
5. In **run_tibco_platform_scripts.sh**, set `platform_cli_profile`, `fqdn_base` and `use_case` (see [Configuration](#configuration)). Then set the `do_*` flags of the steps you want to run to `true`, for example `do_install_dataplane=true` and `do_install_flogo=true`.
6. Run `./run_tibco_platform_scripts.sh`. It stops before it changes anything when the CLI is older than 1.22, or when a value that the selected steps need still has its placeholder.
7. The dataplane is named `<use_case>_<version>`, where the version is `v` followed by a timestamp (the script prints it). To remove the environment later, set `version` to that version (e.g. `version="v1765976027"`), set the install flags back to `false`, set the `do_remove_*` flags to `true` and run the script again.

## Configuration

To get started open the file **run_tibco_platform_scripts.sh** and configure the following section

```shell
# Run a login
# tibcop login --profile "<Your_CLI_Profile>"

# Script Variables
# Use Case (cant use _ in the name) (Name can be maximum 17 characters long)
use_case="Test"
version=v$(date +%s)
# Use a specific version, for example to uninstall an existing version
# version="v1750842261"
# Platform CLI Profile to use
platform_cli_profile="<Your_CLI_Profile>"

# Base FQDN for all services, e.g. mydomain.com
fqdn_base="<Your_EndPoint_URL>"
```

Provide a use-case, your base URL and specify your CLI profile, for more information on profiles see: [Using Profiles](https://docs.tibco.com/pub/platform-cp/latest/doc/html/Default.htm#CLI/authentication.htm?TocPath=TIBCO%2520Platform%2520CLI%257C_____5)

Optionally you can specify the platform cli to use and your kube config file in **0-common-script-functions.sh**

```shell
# TIBCO Platform CLI to Use
# export PATH=/PlatformCLI/tibcop/bin:$PATH

# Kubeconfig file to use
# export KUBECONFIG=$PWD/cluster.yaml
```

Speficy the steps you want to execute in **run_tibco_platform_scripts.sh**

```shell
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
```

The capabilities use **Traefik** as ingress controller by default. Each capability has an ingress class name (the Kubernetes IngressClass, e.g. `traefik`) and an ingress controller (the CLI value, `Traefik` or `Nginx`) in **run_tibco_platform_scripts.sh**:

```bash
dev_hub_ingress_class_name="traefik"
dev_hub_ingress_controller="Traefik"
```

For Traefik, make sure your cluster has external-dns publishing the Traefik hosts (`--ingress-class=traefik`) and a default Traefik TLSStore holding your wildcard certificate; otherwise the capability URLs fall through to another ingress controller and return a 404. To use NGINX instead, set the ingress class names to `nginx` and the ingress controllers to `Nginx`.

When you install the TIBCO Developer hub and you want to provide a GitHub token, configure the file **tibco-hub-secret.yaml**. The secret file is set with `dev_hub_secret_file` in **run_tibco_platform_scripts.sh**, so you can point it at your own copy that is kept out of version control. The path is relative to the scripts folder (run the scripts from there), or absolute. The Secret must be named `tibco-hub-secrets`, and the script stops when it still contains the placeholder token. To base64 encode your token, run `echo -n "<Your_GitHub_Token>" | base64`.

```bash
dev_hub_secret_file="tibco-hub-secret.yaml"
```

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: tibco-hub-secrets
type: Opaque
data:
  GITHUB_TOKEN: <Put your base64 encoded GitHub token here>
```

## Installing EMS

The EMS (TIBCO Enterprise Message Service) capability runs an EMS fault tolerant server-group on the dataplane. Configure it in **run_tibco_platform_scripts.sh**:

```bash
ems_name="$use_case_lower-ems"
ems_sizing="small"
ems_ri_name_msg_storage="StorageResourceEMS_$version"
ems_msg_storage_class_name="ebs-gp3"
ems_ri_name_log_storage="$ems_ri_name_msg_storage"
ems_log_storage_class_name="$ems_msg_storage_class_name"
ems_activation_server_name="ActivationServer_$version"
ems_activation_server_url=""
```

- `ems_name` is the EMS server name (lowercase letters, digits and `-`). It is the name of the EMS capability instance on the Control Plane, and it is used for the Kubernetes resource names. `ems_sizing` is `small`, `medium` or `large`.
- The message data and the logs each need a storage resource instance, and EMS stores them on the storage class of that resource instance. When the log storage has the same name as the message data storage, they share one resource instance. Use block storage (e.g. `ebs-gp3` or `gp2`) for the message data: it is the main factor in the EMS performance. The storage cannot be changed once EMS is running: you have to remove and install EMS again.
- The CLI (1.22) has no options for the environment label, the production checkbox or the shared log storage of the Control Plane UI. Older CLI versions had `--ems-use` and `--ems-{msg,log}-storage-{name,type}`; CLI 1.22 rejects them (`Nonexistent flags`).
- EMS needs **activation** before it is provisioned. Without it the EMS pre-install job fails ("EMS Requires Dataplane Activation to be configured") and the Control Plane rolls the installation back. `tibcop` then only shows `504 Gateway Time-out` followed by `TypeError: first argument must be a string or instance of Error`, or `CP-20000 Provisioning capability failed … Failed to provision chart(s)`. **6-install-ems.sh** uses the activation server of the dataplane when it has one. Otherwise, when `ems_activation_server_url` is set to the URL of your TIBCO Activation Service, it creates an activation server resource instance with the name `ems_activation_server_name` on the dataplane (`tibcop tplatform:create-activation-server-resource-instance`). When the URL is empty, it links the global (subscription level) activation server with that name to the dataplane (`tibcop tplatform:link-resource-instance-to-dataplane`).
- If the dataplane still has no activation, the script **waits for you to set it up**. In the Control Plane UI, go to Data Planes > your dataplane > Data Plane configuration > Activation and upload a license file (or click Use Global License File), or add a TIBCO Activation Service URL. The CLI has no command for license files; the REST alternative is `PUT /cp/api/v1/data-planes/{id}/license`. Then press Enter and the script checks again. You can also type `c` to continue anyway, `s` to skip the EMS installation, or `q` to quit. The script detects a license file by the secret `cp-license-file-secret` that the Control Plane deploys in the dataplane namespace, so it needs `kubectl` access to the dataplane cluster (the current kube context, the same one used to register the dataplane). Without that access it can't check the license file, and Enter continues the installation.
- With `non_interactive=true` (or when the script does not run in a terminal) the script does not wait: it stops with an error when the dataplane has no activation, and continues when it can't check the license file. When the provisioning fails, the script stops with the commands to find the cause on the dataplane. After a `504 Gateway Time-out` it first checks for a few minutes whether the EMS capability instance appears, since the installation can still be running.
- The default EMS admin user has no password, so set up the EMS administration before you expose the server to clients.

**11-remove-ems-from-dataplane.sh** removes the EMS capability (`tibcop tplatform:delete-capability-instance --id EMS`), which also removes its persistent volume claims. It does nothing when the dataplane has no EMS capability.

## Unregistering a dataplane

**12-unregister-dataplane.sh** unregisters the dataplane on the Control Plane and then cleans up its namespace on the cluster. Run it with the kube context of the dataplane cluster:

```bash
./12-unregister-dataplane.sh "<Your_CLI_Profile>" "<Your_Dataplane>" [settle_seconds=60] [max_attempts=3]
```

- It does nothing when the dataplane is not registered (anymore), so you can run it again after a failure.
- It waits (up to 2 minutes) until the dataplane has no capabilities left, and stops when capabilities remain: remove them first (scripts 7 to 11).
- Before unregistering, it gets the cluster cleanup commands (`tibcop tplatform:list-dataplane-commands --operation delete`, read-only) and writes them to **unregister-dp.sh**. The Control Plane no longer has these commands once the dataplane is unregistered.
- It stops before unregistering when the namespace of the dataplane is not in the current kube context.
- It waits `settle_seconds` before unregistering. The Control Plane still cleans up a removed capability (for example EMS) after it reports the capability deleted, and an unregister during that cleanup can fail. When unregistering fails, the script prints the error of the Control Plane, waits and tries again (`max_attempts` times). It checks the result with `tibcop tplatform:validate -s not-exists`, because `tibcop tplatform:unregister-dataplane` exits with 0 when it fails.
- A failed unregister can leave the dataplane **red** on the Control Plane with part of its infrastructure removed. Run the script again; if that keeps failing, use **Force Delete Data Plane** in the Control Plane UI and then run `bash unregister-dp.sh` with the kube context of the dataplane cluster.

## Deploying and undeploying apps

The main script runs the steps in this order: install the capabilities, deploy the apps, undeploy the apps and then remove the capabilities. So you can, for example, create a dataplane with the Flogo and BWCE capabilities and deploy your apps on it in one run.

The app scripts need [jq](https://jqlang.org/) and [yq](https://github.com/mikefarah/yq) next to the TIBCO Platform CLI (and unzip for the BWCE EAR check). Configure the apps in **run_tibco_platform_scripts.sh**:

```shell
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
```

The deploy scripts:

- **13-deploy-flogo-app.sh** creates a Flogo build on the dataplane from a **.flogo** file (`tibcop flogo:create-build`), or imports a build zip that you created locally with `flogobuild build-tp-deployment` (`tibcop flogo:import-build`). Importing a local build is useful when the dataplane cannot run build jobs, or when the app uses a newer Flogo version than the dataplane provides.
- **14-deploy-bwce-app.sh** creates a BWCE build from the EAR (`tibcop bwce:create-build`). The EAR must be exported with the container edition (`bwe,bwcf`) so it contains **manifest-bwce.json**.
- Both scripts generate the helm values from the build, set the app name, the port, one replica and the property overrides, deploy the app (`deploy-app-release`) and wait until the app instances are ready.
- When an app with the same name exists, it is upgraded.
- A public app gets its port exposed on the ingress that is linked to the capability, on the service path. The script prints the internal URL (`http://<app>.<namespace>.svc.cluster.local:<port>`) and the public URL (`https://<capability fqdn><service path>`).

The undeploy scripts (**15-undeploy-flogo-app.sh** and **16-undeploy-bwce-app.sh**) find the app by its name, delete it and (when `*_delete_build=true`) delete its build, unless another app uses that build.

You can also run the scripts on their own, for example:

```shell
./13-deploy-flogo-app.sh "<Your_CLI_Profile>" "<Your_Dataplane>" ./MyApp.flogo my-flogo-app 9999 public /my/flogo-app '{"MyProperty":"MyValue"}'
./14-deploy-bwce-app.sh "<Your_CLI_Profile>" "<Your_Dataplane>" ./MyApp.application_1.0.0.ear my-bwce-app "" public /my/bwce-app
./15-undeploy-flogo-app.sh "<Your_CLI_Profile>" "<Your_Dataplane>" my-flogo-app
./16-undeploy-bwce-app.sh "<Your_CLI_Profile>" "<Your_Dataplane>" my-bwce-app
```

## Running the script

Then run the script from the **platform-cli-scripts** folder:

```shell
./run_tibco_platform_scripts.sh
```

The script stops at the first step that fails. The install steps wait until the dataplane, capability or app is up.

The scripts write two files to the scripts folder: **register-dp.sh** (the helm commands to register the dataplane, including its credentials) and **unregister-dp.sh** (the commands to clean up the cluster). Don't commit them: the **.gitignore** of the scripts folder excludes them.
