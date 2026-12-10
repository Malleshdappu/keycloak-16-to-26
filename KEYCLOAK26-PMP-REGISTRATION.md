# MOSIP PMP Registration Automation with Keycloak 26.7.4

## 1. Overview

This guide provides a step-by-step procedure to enable MOSIP
Partner Management Portal (PMP) registration and automatic
partner role assignment using Keycloak 26.7.4.

The implementation adapts the original MOSIP registration SPI
to support the Keycloak 26 Quarkus architecture.

The installation process automatically generates the required Java
SPI source code, builds the JAR, deploys it into Keycloak,
configures the User Profile and updates the registration flow.

### Objectives

- Enable MOSIP partner registration with Keycloak 26.
- Automatically assign the corresponding partner role.
- Support existing PMS partner onboarding.
- Automatically configure Keycloak User Profile.
- Automatically configure Keycloak registration flow.
- Preserve existing Keycloak configurations.
- Support user-defined Kubernetes namespaces.
- Avoid manual partner role assignment.
- Avoid manual PMS database insertion.
- Avoid Docker image rebuild.
- Avoid Helm chart source modifications.
- Provide automated backup and revert functionality.

### Compatibility

| Component | Version |
| --- | --- |
| Original MOSIP Keycloak | v1.2.0.1 |
| Original Keycloak Architecture | WildFly |
| Target Keycloak | 26.7.4 |
| Target Keycloak Architecture | Quarkus |
| PMS Backend | 1.2.2.2 |
| Java | 21 |
| Build Tool | Maven |
| Deployment | Kubernetes |
| Workstation | Ubuntu / WSL |

> This guide assumes that Keycloak 26.7.4 is already deployed
> and the required MOSIP realm, users, clients and roles have
> been migrated successfully.
>
> This guide does not perform Keycloak database migration
> or install the complete MOSIP platform.

### Supported Partner Types

| Partner Type | Keycloak Role |
| --- | --- |
| Authentication Partner | AUTH_PARTNER |
| Credential Partner | CREDENTIAL_PARTNER |
| Device Provider | DEVICE_PROVIDER |
| FTM Provider | FTM_PROVIDER |
| ABIS Partner | ABIS_PARTNER |
| SDK Partner | SDK_PARTNER |

Enable only the partner types approved for self-registration
in the target MOSIP environment.

---

## 2. Keycloak 16 and Keycloak 26 Compatibility

The original MOSIP registration SPI was developed for
the older Keycloak architecture.

The implementation requires compatibility changes
to support Keycloak 26.

| Component | Keycloak 16 | Keycloak 26 |
| --- | --- | --- |
| Architecture | WildFly | Quarkus |
| Java REST API | javax.ws.rs | jakarta.ws.rs |
| Custom SPI deployment | standalone/deployments/ | /opt/keycloak/providers/ |
| User attribute configuration | Legacy configuration | Declarative User Profile |
| User attribute visibility | Attributes tab | Details tab for managed attributes |
| Registration profile validation | registration-profile-action | Integrated into registration-user-creation |
| Authentication execution representation | Legacy implementation | Updated Admin REST API representation |
| MOSIP theme | Legacy MOSIP theme | Compatible custom theme or built-in theme |

The installer generates a compatible Java SPI using
Keycloak 26 dependencies.

The existing Keycloak Docker image does not need to be rebuilt.

---

## 3. Keycloak 26 Deployment Namespace

Keycloak 26 can be deployed in a separate Kubernetes namespace
or in the existing Keycloak namespace, depending on the
migration strategy.

In this implementation, Keycloak 26 is deployed in a separate
namespace to retain the existing Keycloak deployment for rollback.

Example:

```bash
NS=keycloak26
```

The namespace name `keycloak26` is not mandatory.

Users can select any valid Kubernetes namespace name.

### 3.1 Deployment Options

| Deployment Option | Example Namespace | Description |
| --- | --- | --- |
| Separate namespace | keycloak26 | Deploy Keycloak 26 separately from the existing Keycloak deployment |
| Custom namespace | keycloak-new | Deploy Keycloak 26 in a user-defined namespace |
| Existing namespace | keycloak | Upgrade or replace the existing Keycloak deployment |

A separate namespace is recommended when the existing
Keycloak deployment needs to be retained for rollback.

If the existing namespace is reused, carefully review
the StatefulSets, Services, Helm releases, database
configuration and resource conflicts.

Do not connect an older Keycloak version to a database
schema already upgraded by Keycloak 26 unless the migration
procedure explicitly supports it.

### 3.2 Configure Target Namespace and Service

Execution location: Ubuntu / WSL terminal.

Select the namespace where Keycloak 26 is deployed.

```bash
export NS=keycloak26

export KC_SERVICE=keycloak

export KC_STATEFULSET=keycloak
```

Modify these values according to your environment.

Verify the Kubernetes context:

```bash
kubectl config current-context
```

Verify Keycloak resources:

```bash
kubectl get pods -n "$NS"

kubectl get svc -n "$NS"

kubectl get sts -n "$NS"
```

Expected example:

```text
NAME                      READY   STATUS
keycloak-0                1/1     Running
keycloak-postgresql-0     1/1     Running
```

### 3.3 Generate Keycloak Internal URLs

The internal Keycloak hostname depends on the selected
namespace and Kubernetes Service name.

```bash
export KEYCLOAK_INTERNAL_HOST="${KC_SERVICE}.${NS}"

export KEYCLOAK_INTERNAL_URL="http://${KEYCLOAK_INTERNAL_HOST}"

export KEYCLOAK_INTERNAL_SERVICE_URL="${KEYCLOAK_INTERNAL_URL}/auth/"
```

Verify:

```bash
echo "Internal Host: $KEYCLOAK_INTERNAL_HOST"

echo "Internal URL: $KEYCLOAK_INTERNAL_URL"

echo "Internal Service URL: $KEYCLOAK_INTERNAL_SERVICE_URL"
```

Example output:

```text
Internal Host: keycloak.keycloak26
Internal URL: http://keycloak.keycloak26
Internal Service URL: http://keycloak.keycloak26/auth/
```

### 3.4 Namespace-Based Configuration Examples

Assuming the Kubernetes Service name is `keycloak`:

| Namespace | Internal Host | Internal URL |
| --- | --- | --- |
| keycloak26 | keycloak.keycloak26 | http://keycloak.keycloak26 |
| keycloak-new | keycloak.keycloak-new | http://keycloak.keycloak-new |
| keycloak | keycloak.keycloak | http://keycloak.keycloak |

The external IAM hostname and URL can remain unchanged
when the existing external hostname is reused.

Example:

```text
https://iam.example.org/auth
```

The internal URL changes according to the selected
namespace and Service name.

Ensure that external IAM traffic is routed to the intended
Keycloak 26 deployment after migration.

Avoid routing the same IAM hostname to both old and new
Keycloak deployments simultaneously.

---

## 4. Implementation Workflow

```mermaid
flowchart TD
    A[Existing Keycloak 26 Deployment] --> B[Select Namespace and Service]
    B --> C[Verify ConfigMaps and Secrets]
    C --> D[Update Applicable Configurations]
    D --> E[Restart Affected MOSIP Services]
    E --> F[Prepare Ubuntu or WSL]
    F --> G[Create Automation Client]
    G --> H[Configure environment.env]
    H --> I[Execute install.sh]
    I --> J[Backup Existing Configuration]
    J --> K[Generate Java SPI]
    K --> L[Generate User Profile JSON]
    L --> M[Build SPI Using Maven]
    M --> N[Deploy SPI Using ConfigMap]
    N --> O[Configure Registration Flow]
    O --> P[Apply User Profile]
    P --> Q[Technical Verification]
    Q --> R[Partner Registration]
    R --> S[Automatic Role Assignment]
    S --> T[PMS Onboarding and Portal Access]
```

---

## 5. Post-Migration Configuration Verification

This is an important step after migrating from Keycloak 16
to Keycloak 26.

All affected MOSIP services must communicate with the
intended Keycloak 26 deployment.

If Keycloak 26 is deployed using a different namespace
or Service name, the applicable ConfigMaps, Secrets,
application properties and deployment configurations
must be updated.

If the existing namespace and Service name are reused,
internal URL changes may not be required. However,
configuration and connectivity verification is still required.

Before modifying configurations, retain the previous values
and prepare a separate migration rollback procedure.

### 5.1 Identify Keycloak Host ConfigMaps

```bash
kubectl get cm -A \
  --field-selector metadata.name=keycloak-host \
  -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,INTERNAL-HOST:.data.keycloak-internal-host,INTERNAL-URL:.data.keycloak-internal-url'
```

Review all ConfigMaps returned by the command.

Example:

```text
NAMESPACE       NAME             INTERNAL-HOST
config-server   keycloak-host    keycloak.keycloak
pms             keycloak-host    keycloak.keycloak26
keycloak26      keycloak-host    keycloak.keycloak26
```

Update only the ConfigMaps belonging to services that
must communicate with the new Keycloak deployment.

### 5.2 Identify ConfigMaps Containing Old Keycloak References

Set the previous Keycloak Service hostname.

```bash
OLD_HOST=keycloak.keycloak
```

Search ConfigMaps:

```bash
kubectl get cm -A -o json | jq -r \
  --arg old "$OLD_HOST" '
  .items[] |
  .metadata as $m |
  (.data // {}) | to_entries[] |
  select(.value | contains($old)) |
  [$m.namespace, $m.name, .key] | @tsv
' | column -t
```

The command displays:

- Namespace
- ConfigMap name
- Configuration key

Review the results carefully.

A partial hostname search may also match the new hostname.
For example, `keycloak.keycloak` is part of
`keycloak.keycloak26`.

Do not update a configuration without checking its actual value.

### 5.3 Identify Keycloak-Related Secrets

List Secrets with Keycloak-related names:

```bash
kubectl get secrets -A | grep -i keycloak
```

Identify Secrets containing old or new internal
Keycloak host references:

```bash
kubectl get secrets -A -o json | jq -r \
  --arg old "$OLD_HOST" \
  --arg new "$KEYCLOAK_INTERNAL_HOST" '
  .items[] |
  .metadata as $m |
  (.data // {}) | to_entries[] |
  select(
    (.value | @base64d) |
    (contains($old) or contains($new))
  ) |
  [$m.namespace, $m.name, .key] | @tsv
' | column -t
```

This command displays only the Secret namespace,
name and matching configuration key.

Run this command only with authorized Secret access.

Review and update applicable URL references.

Do not modify the following unless they have actually
changed during migration:

- Client secrets
- Keycloak administrator passwords
- PostgreSQL passwords
- Encryption keys
- Certificates

Do not print or publish decoded Secret values.

### 5.4 Update Applicable ConfigMaps

For example, update the Config Server and PMS
Keycloak host ConfigMaps.

Verify that the ConfigMaps exist:

```bash
kubectl get cm keycloak-host -n config-server

kubectl get cm keycloak-host -n pms
```

Confirm the target values:

```bash
echo "$KEYCLOAK_INTERNAL_HOST"

echo "$KEYCLOAK_INTERNAL_URL"

echo "$KEYCLOAK_INTERNAL_SERVICE_URL"
```

Update the applicable ConfigMaps:

```bash
for namespace in config-server pms; do

  echo "Updating Keycloak configuration in $namespace"

  kubectl patch cm keycloak-host -n "$namespace" \
    --type merge \
    -p "$(jq -n \
      --arg host "$KEYCLOAK_INTERNAL_HOST" \
      --arg url "$KEYCLOAK_INTERNAL_URL" \
      --arg service "$KEYCLOAK_INTERNAL_SERVICE_URL" \
      '{
        data: {
          "keycloak-internal-host": $host,
          "keycloak-internal-url": $url,
          "keycloak-internal-service-url": $service
        }
      }')"

done
```

Add other affected namespaces to the loop only
after reviewing their configurations.

Verify:

```bash
for namespace in config-server pms; do

  echo "========== $namespace =========="

  kubectl get cm keycloak-host \
    -n "$namespace" -o yaml

done
```

Expected example when `NS=keycloak26`:

```yaml
keycloak-internal-host: keycloak.keycloak26
keycloak-internal-url: http://keycloak.keycloak26
keycloak-internal-service-url: http://keycloak.keycloak26/auth/
keycloak-external-host: iam.example.org
keycloak-external-url: https://iam.example.org
```

The `keycloak-internal-host` must contain only
the hostname, without `http://`.

Correct:

```text
keycloak.keycloak26
```

Incorrect:

```text
http://keycloak.keycloak26
```

Retain the existing external hostname and URL
if they have not changed.

Persist the applicable changes in the corresponding
Helm values or configuration management repository
to avoid losing them during future upgrades.

### 5.5 Verify mosip-config Repository

Navigate to the mosip-config repository.

Verify the environment branch:

```bash
git branch --show-current
```

Search for the previous Keycloak hostname:

```bash
grep -RnF \
  --include="*.properties" \
  "$OLD_HOST" .
```

Review properties related to:

```properties
keycloak.internal.url
mosip.iam.token_endpoint
mosip.iam.adapter.issuerURL
mosip.iam.admin-url
```

For example, properties may use:

```properties
mosip.iam.token_endpoint=${keycloak.internal.url}/auth/realms/mosip/protocol/openid-connect/token
```

If the properties reference a common Keycloak URL variable,
update the source variable instead of modifying each property.

Review the actual properties used by your MOSIP version.

### 5.6 Restart Config Server

Updating a ConfigMap does not automatically update
environment variables inside existing containers.

Restart Config Server after making applicable changes.

```bash
kubectl rollout restart deployment/config-server \
  -n config-server
```

Wait for the rollout:

```bash
kubectl rollout status deployment/config-server \
  -n config-server --timeout=300s
```

### 5.7 Verify Config Server Runtime Configuration

```bash
kubectl exec -n config-server deployment/config-server -- \
  printenv | grep -Ei 'KEYCLOAK.*(URL|HOST)='
```

Expected example:

```properties
SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_INTERNAL_URL=http://keycloak.keycloak26

SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_INTERNAL_HOST=keycloak.keycloak26

SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_EXTERNAL_URL=https://iam.example.org

SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_EXTERNAL_HOST=iam.example.org
```

The internal values must match the selected namespace
and Service name.

Verify that Config Server is not supplying old Keycloak
URLs to the affected applications.

### 5.8 Identify Affected Workloads

Identify workloads directly referencing the
keycloak-host ConfigMap:

```bash
kubectl get deployments,statefulsets,daemonsets -A \
  -o json | jq -r '
  .items[] |
  select(
    .spec.template.spec |
    tostring |
    contains("keycloak-host")
  ) |
  [
    .metadata.namespace,
    .kind,
    .metadata.name
  ] | @tsv
' | column -t
```

Services receiving configurations from Config Server
may also require restarting even if they are not
listed by this command.

### 5.9 Restart Affected MOSIP Services

Restart affected services during an approved
maintenance window.

Restart AuthManager if its Keycloak configuration
has changed:

```bash
kubectl rollout restart deployment/authmanager -n kernel

kubectl rollout status deployment/authmanager \
  -n kernel --timeout=300s
```

Restart PMS Partner:

```bash
kubectl rollout restart deployment/pms-partner -n pms

kubectl rollout status deployment/pms-partner \
  -n pms --timeout=300s
```

Other services may require restarting based on
their configuration.

| Service | Namespace | Restart Requirement |
| --- | --- | --- |
| Config Server | config-server | After configuration changes |
| AuthManager | kernel | If affected |
| PMS Partner | pms | If affected |
| PMS Policy | pms | If affected |
| IDA Services | ida | If affected |
| WebSub | Environment specific | If affected |
| Resident Services | resident | If affected |
| Registration Processor | Environment specific | If affected |

Do not restart every pod in the cluster unnecessarily.

### 5.10 Verify Services and Endpoints

```bash
kubectl get pods -n "$NS"

kubectl get pods -n kernel | grep authmanager

kubectl get pods -n pms | grep pms-partner
```

Verify Keycloak Service endpoints:

```bash
kubectl get svc,endpoints -n "$NS"
```

Verify backend service endpoints:

```bash
kubectl get endpoints authmanager -n kernel

kubectl get endpoints pms-partner -n pms
```

Expected:

- Keycloak 26 pods are Running and Ready.
- Keycloak Service has available endpoints.
- AuthManager Service has available endpoints.
- PMS Partner Service has available endpoints.

The old Keycloak Service may have no endpoints
if the old deployment has been scaled down.

### 5.11 Verify PMS to Keycloak Connectivity

If curl is available in the application container:

```bash
kubectl exec -n pms deployment/pms-partner \
  -c pms-partner -- \
  curl -sS --max-time 10 \
  -o /dev/null \
  -w 'HTTP Status: %{http_code}\n' \
  "${KEYCLOAK_INTERNAL_SERVICE_URL}realms/mosip/.well-known/openid-configuration"
```

If curl is not available, use the existing Istio sidecar:

```bash
kubectl exec -n pms deployment/pms-partner \
  -c istio-proxy -- \
  curl -sS --max-time 10 \
  -o /dev/null \
  -w 'HTTP Status: %{http_code}\n' \
  "${KEYCLOAK_INTERNAL_SERVICE_URL}realms/mosip/.well-known/openid-configuration"
```

Expected output:

```text
HTTP Status: 200
```

This confirms network connectivity from the PMS pod
to Keycloak.

The connectivity test alone does not confirm that the
PMS application uses the correct runtime URL.

---

## 6. Prepare the Ubuntu / WSL Environment

### 6.1 Install Required Packages

Execution location: Ubuntu or WSL terminal.

```bash
sudo apt update

sudo apt install -y \
  git \
  curl \
  jq \
  python3 \
  maven \
  openjdk-21-jdk \
  ca-certificates
```

Verify:

```bash
java -version

mvn -version
```

Expected:

```text
Java version: 21
Apache Maven 3.x.x
```

Ensure Maven is also using Java 21.

If kubectl is not installed, follow:

https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

### 6.2 Configure Kubernetes Access

Configure the kubeconfig provided by the administrator.

Example:

```bash
export KUBECONFIG="$HOME/.kube/config"
```

Verify connectivity:

```bash
kubectl config current-context

kubectl get nodes

kubectl get sts -A
```

Ensure the correct Kubernetes context is selected.

### 6.3 Clone the Repository

```bash
cd ~

git clone https://github.com/YOUR-ORG/mosip-keycloak26-registration.git

cd mosip-keycloak26-registration
```

Replace `YOUR-ORG` with the actual GitHub organization.

Verify the repository files:

```bash
ls -lh
```

Expected:

```text
README.md
common.sh
environment.env.example
install.sh
revert.sh
.gitignore
```

There is no requirement to manually clone the original
MOSIP Keycloak repository or create Java source files.

The installation script handles these operations automatically.

---

## 7. Configure Keycloak API Access

The installation script uses Keycloak Admin REST APIs to:

- Download existing Keycloak configuration.
- Back up the User Profile.
- Verify existing partner roles.
- Modify User Profile JSON.
- Copy the original registration flow.
- Add the custom SPI execution.
- Bind the new registration flow.

A temporary service account client is required
to perform these operations.

### 7.1 Create Keycloak Automation Client

Execution location: Keycloak Admin Console.

Login to the Keycloak Admin Console.

Select the realm:

```text
mosip
```

Navigate to:

```text
Clients → Create client
```

Enter:

| Field | Value |
| --- | --- |
| Client type | OpenID Connect |
| Client ID | mosip-registration-deployer |
| Name | MOSIP Registration Deployer |

Click Next.

Configure:

| Setting | Value |
| --- | --- |
| Client authentication | ON |
| Authorization | OFF |
| Standard flow | OFF |
| Direct access grants | OFF |
| Service accounts roles | ON |

Save the client.

### 7.2 Assign Required Permissions

Navigate to:

```text
Clients
  → mosip-registration-deployer
  → Service account roles
  → Assign role
```

Select `Filter by clients`.

Search for:

```text
realm-management
```

Assign:

```text
manage-realm
view-clients
```

### Permission Details

| Permission | Purpose |
| --- | --- |
| manage-realm | Read and modify User Profile and authentication flows |
| view-clients | Verify the existing PMP client |

These are administrative permissions,
not MOSIP partner roles.

Do not assign AUTH_PARTNER, FTM_PROVIDER or
other partner roles to this automation client.

If an Admin API returns HTTP 403, review the
applicable administrative permissions.

Do not assign realm-admin simply to bypass errors.

### 7.3 Obtain Deployment Client Secret

Navigate to:

```text
Clients
  → mosip-registration-deployer
  → Credentials
  → Client secret
```

Copy the client secret.

The installer and revert script request this secret
during execution.

This is not:

- The Keycloak administrator password.
- The mosip-pms-client secret.
- The PostgreSQL password.

Do not store the client secret in environment.env,
README.md or GitHub.

### 7.4 Verify User Registration

Navigate to:

```text
Realm settings → Login
```

Verify that User registration is enabled according
to the approved MOSIP registration policy.

The installer does not automatically enable
public self-registration.

Verify that all configured partner roles
already exist in the MOSIP realm.

After installation and verification, disable the
temporary automation client or revoke its credentials
according to the security policy.

Authorized access must be restored if revert
is required later.

---

## 8. Configure Environment Details

Execution location: Ubuntu / WSL terminal.

Navigate to the project directory.

```bash
cd ~/mosip-keycloak26-registration
```

Copy the environment template:

```bash
cp environment.env.example environment.env

chmod 600 environment.env
```

Edit:

```bash
nano environment.env
```

### 8.1 Example Environment Configuration

```bash
KUBE_CONTEXT=replace-with-your-context

KEYCLOAK_NAMESPACE=keycloak26
KEYCLOAK_STATEFULSET=keycloak
KEYCLOAK_CONTAINER=keycloak
KEYCLOAK_VERSION=26.7.4

KEYCLOAK_URL=https://iam.example.org/auth
KEYCLOAK_REALM=mosip

PMP_CLIENT_ID=mosip-pms-client
ADMIN_CLIENT_ID=mosip-registration-deployer

PMP_URL=https://pmp.example.org

ALLOWED_PARTNER_ROLES=AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER

LANG_CODES=eng

REGISTRATION_FLOW=mosip-registration
```

Update all environment-specific values.

The namespace must match the namespace selected
during Keycloak 26 deployment.

Examples:

```bash
KEYCLOAK_NAMESPACE=keycloak26
```

Or:

```bash
KEYCLOAK_NAMESPACE=keycloak-new
```

Or:

```bash
KEYCLOAK_NAMESPACE=keycloak
```

### 8.2 Environment Configuration Reference

| Variable | Description |
| --- | --- |
| KUBE_CONTEXT | Target Kubernetes context name |
| KEYCLOAK_NAMESPACE | Namespace containing Keycloak 26 |
| KEYCLOAK_STATEFULSET | Keycloak StatefulSet name |
| KEYCLOAK_CONTAINER | Keycloak application container name |
| KEYCLOAK_VERSION | Target Keycloak version |
| KEYCLOAK_URL | External IAM URL including /auth |
| KEYCLOAK_REALM | MOSIP realm |
| PMP_CLIENT_ID | Existing PMP client |
| ADMIN_CLIENT_ID | Temporary automation client |
| PMP_URL | Partner Management Portal URL |
| ALLOWED_PARTNER_ROLES | Approved partner roles |
| LANG_CODES | Supported language codes |
| REGISTRATION_FLOW | Custom registration flow name |

Identify the Kubernetes context:

```bash
kubectl config current-context
```

Identify the StatefulSet container:

```bash
kubectl get sts "$KC_STATEFULSET" -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[*].name}'

echo
```

### 8.3 Partner Type Configuration

The installer generates the partner type dropdown
using `ALLOWED_PARTNER_ROLES`.

For example, if only Authentication Partner
registration is permitted:

```bash
ALLOWED_PARTNER_ROLES=AUTH_PARTNER
```

If all six supported partner types are approved:

```bash
ALLOWED_PARTNER_ROLES=AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER
```

Review the approved roles carefully.

Some partner types may require additional administrative
approval depending on the PMS onboarding policy.

Save and exit nano:

```text
Ctrl + O
Enter
Ctrl + X
```

---

## 9. Installation Scripts

The implementation uses the following files.

| File | Description |
| --- | --- |
| [common.sh](./common.sh) | Common Keycloak API functions |
| [environment.env.example](./environment.env.example) | Environment configuration template |
| [install.sh](./install.sh) | Automated SPI installation |
| [revert.sh](./revert.sh) | Restore original Keycloak configuration |

### 9.1 common.sh

This script performs the following operations:

- Loads environment.env.
- Validates the Kubernetes context.
- Requests the automation client secret.
- Generates Keycloak Admin API access tokens.
- Provides common API functions.

Do not execute common.sh separately.

It is automatically loaded by install.sh
and revert.sh.

### 9.2 install.sh

The installer performs ten stages.

| Stage | Operation |
| --- | --- |
| 1/10 | Validate target environment |
| 2/10 | Prepare original MOSIP source |
| 3/10 | Back up Keycloak configuration |
| 4/10 | Generate Java SPI source and Maven configuration |
| 5/10 | Generate modified User Profile JSON |
| 6/10 | Build SPI JAR using Maven |
| 7/10 | Deploy SPI into Keycloak |
| 8/10 | Configure registration flow |
| 9/10 | Apply User Profile and bind registration flow |
| 10/10 | Verify installation |

### 9.3 revert.sh

The revert script restores the original configuration
using the automatically generated backups.

It restores:

- Original registration flow.
- Original User Profile.
- Original StatefulSet pod template.

It removes:

- Newly created registration flow.
- Newly created SPI ConfigMap.
- Active installation reference.

The revert script does not downgrade Keycloak 26
to Keycloak 16.

---

## 10. Execute Installation

### 10.1 Prerequisites

Before executing the installer, ensure:

- Keycloak 26 is running and accessible.
- The required MOSIP realm, clients and roles exist.
- Keycloak and PMS database backups are available.
- Post-migration configuration verification is completed.
- Affected services have been restarted.
- Keycloak uses supported non-optimized startup.
- All configured partner roles are approved.
- No conflicting SPI provider exists.
- No conflicting custom registration flow exists.
- An approved maintenance window is available.

A single-replica Keycloak deployment may experience
temporary downtime during SPI deployment.

### 10.2 Set Executable Permissions

```bash
chmod +x common.sh install.sh revert.sh
```

Validate the script syntax:

```bash
for SCRIPT in common.sh install.sh revert.sh; do
  bash -n "$SCRIPT" || exit 1
done

echo "Script syntax validation: PASSED"
```

Bash syntax validation does not replace Java compilation,
API compatibility or functional testing.

### 10.3 Verify Required Files

```bash
ls -lh
```

The following four implementation files
are required before installation:

```text
common.sh
environment.env
install.sh
revert.sh
```

The installer automatically generates
the remaining directories and files.

### 10.4 Execute Installation

```bash
./install.sh
```

Enter the client secret for:

```text
mosip-registration-deployer
```

The entered secret is not displayed in the terminal.

### 10.5 Review Configuration Changes

The installer displays:

- Target Kubernetes context.
- Target Keycloak namespace.
- Approved partner roles.
- Backup directory.
- Original and modified User Profile differences.
- Maven build result.
- SPI JAR checksum verification.

Review all changes.

When prompted, enter:

```text
DEPLOY
```

The installer creates the SPI ConfigMap,
patches the Keycloak StatefulSet and waits
for the rollout to complete.

### 10.6 Review Registration Flow

The installer displays the registration form executions.

Example:

| Index | Execution | Requirement |
| --- | --- | --- |
| 0 | Registration User Profile Creation | REQUIRED |
| 1 | Password Validation | REQUIRED |
| 2 | reCAPTCHA | DISABLED |
| 3 | MOSIP Partner Role Assignment | REQUIRED |

The existing native registration and security
executions must be preserved.

The reCAPTCHA requirement depends on the
original environment configuration.

Do not disable existing security controls
to match the example.

After reviewing the registration flow, enter:

```text
BIND
```

The installer applies the modified User Profile
and binds the custom registration flow.

### 10.7 Expected Installation Output

```text
==========================================
MOSIP Keycloak 26 Registration Installer
==========================================

[1/10] Validating target environment

[2/10] Preparing original MOSIP source

[3/10] Backing up Keycloak configuration

Role verified: AUTH_PARTNER
Role verified: CREDENTIAL_PARTNER
Role verified: DEVICE_PROVIDER
Role verified: FTM_PROVIDER
Role verified: ABIS_PARTNER
Role verified: SDK_PARTNER

[4/10] Generating Java SPI source

[5/10] Generating modified User Profile JSON

Added attribute: organizationName
Added attribute: partnerType
Added attribute: address
Added attribute: phoneNumber
Added attribute: langCode

[6/10] Building SPI JAR using Maven

[INFO] BUILD SUCCESS

mosip-keycloak26-spi.jar: OK

[7/10] Deploying SPI into Keycloak

keycloak-0 SPI checksum verified

[8/10] Configuring registration flow

[9/10] Applying modified User Profile JSON

[10/10] Verifying installation

==========================================
MOSIP SPI TECHNICAL INSTALLATION PASSED
==========================================

SPI build                : PASSED
Configuration backup     : PASSED
Keycloak deployment      : PASSED
SPI checksum             : PASSED
User Profile             : PASSED
Registration flow        : PASSED

==========================================
```

The exact output may differ depending on the
configured namespace, roles and existing attributes.

Do not rerun install.sh blindly if installation fails.

Review the error and execute revert.sh if
configuration changes were already applied.

---

## 11. Project Directory Structure and Generated Files

After executing install.sh, the following directories
and files are generated automatically.

```text
mosip-keycloak26-registration/
├── README.md
├── common.sh
├── environment.env
├── install.sh
├── revert.sh
├── backup/
├── legacy-keycloak/
├── project/
└── release/
```

### 11.1 Generated Directories

| Directory | Description |
| --- | --- |
| backup/ | Original Keycloak configuration and rollback files |
| legacy-keycloak/ | Original MOSIP Keycloak source repository |
| project/ | Generated Java SPI and Maven project |
| release/ | Final SPI JAR and checksum |

No manual creation of these directories is required.

### 11.2 Backup Directory

Every installation creates a separate backup directory
with a unique name.

Example:

```text
backup/
├── active-installation
└── install.7n4AI7/
```

The backup directory name changes for each installation.

Identify the active installation:

```bash
cat backup/active-installation
```

View the active backup files:

```bash
B=$(cat backup/active-installation)

ls -lh "$B"
```

Important backup files:

| File | Description |
| --- | --- |
| statefulset.json | Original Keycloak StatefulSet |
| realm-original.json | Original realm configuration |
| flows-original.json | Original authentication flows |
| original-flow.txt | Original registration flow name |
| original-executions.json | Original registration executions |
| user-profile-original.json | Original User Profile |
| user-profile-modified.json | Modified User Profile |
| user-profile-applied.json | User Profile returned after applying changes |
| environment-original.env | Original environment configuration |
| legacy-commit.txt | Original MOSIP source commit |
| original-spi.txt | Original SPI inspection output |
| spi-patch.json | Kubernetes deployment patch |
| configmap-name | Generated SPI ConfigMap name |

The backup directory also contains tracking files
used by the revert script.

Available files depend on the completed installation stage.

Do not modify or delete an active installation backup.

### 11.3 Original MOSIP Keycloak Repository

```text
legacy-keycloak/
├── LICENSE
├── README.md
├── keycloak-artemis/
├── keycloak-init/
└── keycloak-jboss/
```

The installer clones the original MOSIP Keycloak
v1.2.0.1 repository.

Source:

https://github.com/mosip/keycloak/tree/v1.2.0.1

The original implementation is inspected and
retained as a reference.

### 11.4 Generated Maven Project

```text
project/
├── pom.xml
├── src/
│   └── main/
│       ├── java/
│       └── resources/
└── target/
```

| File or Directory | Description |
| --- | --- |
| pom.xml | Maven dependencies and build configuration |
| src/main/java/ | Generated Java SPI source code |
| src/main/resources/ | Keycloak SPI provider registration |
| target/ | Maven compilation and build output |

Generated Maven artifact:

```text
project/target/mosip-keycloak-registration-spi-1.0.0.jar
```

No separate manual Maven build is required.

### 11.5 Release Directory

```text
release/
├── SHA256SUMS
└── mosip-keycloak26-spi.jar
```

| File | Description |
| --- | --- |
| mosip-keycloak26-spi.jar | Final SPI JAR deployed into Keycloak |
| SHA256SUMS | SHA-256 checksum of the generated JAR |

Verify the checksum:

```bash
(
  cd release
  sha256sum -c SHA256SUMS
)
```

Expected:

```text
mosip-keycloak26-spi.jar: OK
```

---

## 12. SPI ConfigMap and Deployment

The installer packages the generated SPI JAR
into a Kubernetes ConfigMap.

Example:

```text
mosip-spi-152eca02c9ab5b4f
```

The suffix represents the first 16 characters
of the SHA-256 checksum of the generated SPI JAR.

It is not a random Kubernetes identifier.

### Why Is the Checksum Used?

- Identifies the generated SPI JAR.
- Distinguishes different SPI builds.
- Prevents accidental overwriting of an existing ConfigMap.
- Supports installation tracking.
- Supports rollback.
- Updates the StatefulSet pod template when the reference changes.

The suffix may change when the generated JAR changes.

Checksum-based naming is an implementation choice,
not a mandatory Kubernetes requirement.

### Verify the ConfigMap

```bash
source environment.env
```

```bash
kubectl --context "$KUBE_CONTEXT" \
  get cm -n "$KEYCLOAK_NAMESPACE" | grep mosip-spi
```

Identify the exact ConfigMap name:

```bash
B=$(cat backup/active-installation)

cat "$B/configmap-name"
```

Verify the JAR checksum:

```bash
sha256sum release/mosip-keycloak26-spi.jar
```

The SPI JAR is mounted inside Keycloak at:

```text
/opt/keycloak/providers/mosip-keycloak26-spi.jar
```

The installer automatically:

- Creates the ConfigMap.
- Patches the StatefulSet.
- Mounts the SPI JAR.
- Waits for the Keycloak rollout.
- Verifies the SPI JAR checksum.
- Verifies provider availability.

No Docker image rebuild is required.

The StatefulSet patch is applied directly to Kubernetes.

Review how this patch will be preserved during future
Helm upgrades or GitOps reconciliation.

---

## 13. User Profile JSON Configuration

The installer downloads the complete existing
Keycloak User Profile JSON.

It preserves the existing attributes and configurations
and adds the required MOSIP registration attributes.

### 13.1 User Profile Changes

Example:

| Attribute | Operation |
| --- | --- |
| username | Retained |
| email | Retained |
| firstName | Retained |
| lastName | Retained |
| organizationName | Added |
| partnerType | Added |
| address | Added |
| phoneNumber | Added |
| langCode | Added |

The actual number of attributes depends
on the existing environment configuration.

The modified JSON contains User Profile configuration,
not existing users' personal data.

### 13.2 View Original User Profile

```bash
B=$(cat backup/active-installation)

jq . "$B/user-profile-original.json"
```

### 13.3 View Modified User Profile

```bash
jq . "$B/user-profile-modified.json"
```

### 13.4 Compare Original and Modified JSON

```bash
diff -u \
  <(jq -S . "$B/user-profile-original.json") \
  <(jq -S . "$B/user-profile-modified.json")
```

Formatting both JSON files makes the comparison
more readable and avoids unnecessary formatting differences.

### 13.5 View Modified Attribute Names

```bash
jq -r '.attributes[].name' \
  "$B/user-profile-modified.json"
```

Expected example:

```text
username
email
firstName
lastName
organizationName
partnerType
address
phoneNumber
langCode
```

### 13.6 MOSIP Registration Attributes

| Attribute | Display Name | Input Type |
| --- | --- | --- |
| organizationName | Organization Name | Text |
| partnerType | Partner Type | Dropdown |
| address | Address | Text |
| phoneNumber | Phone Number | Text |
| langCode | Language | Dropdown |

### 13.7 Verify User Profile in Keycloak

Navigate to:

```text
Keycloak Admin Console
  → mosip
  → Realm settings
  → User profile
```

Verify that all expected attributes are available.

The User Profile configuration is realm-wide.

The custom SPI validation and role assignment are
restricted to the configured PMP client and realm.

Other registration and profile update flows
must also be tested.

---

## 14. How Automatic Partner Role Assignment Works

The custom Java SPI is implemented as a Keycloak FormAction.

Provider ID:

```text
mosip-partner-role-assignment
```

Display name:

```text
MOSIP Partner Role Assignment
```

Generated Java source location:

```text
project/src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
```

### 14.1 SPI Execution

The SPI performs the following operations:

1. Verifies the configured MOSIP realm.
2. Verifies the PMP client ID.
3. Validates the required MOSIP registration fields.
4. Reads the selected partnerType.
5. Verifies the role against the approved role list.
6. Verifies that the corresponding realm role exists.
7. Assigns the approved role to the registered user.

Simplified role assignment logic:

```java
String partnerType = user.getFirstAttribute("partnerType");

RoleModel role = context.getRealm().getRole(partnerType);

// After validating the selected partner role:
user.grantRole(role);
```

The actual SPI contains additional validation.

### 14.2 Role Assignment Workflow

```mermaid
flowchart TD
    A[User Opens PMP Registration] --> B[Enter Registration Details]
    B --> C[Select Partner Type]
    C --> D[Native Keycloak Validation]
    D --> E[Custom MOSIP SPI Validation]
    E --> F{Approved Partner Role?}
    F -->|No| G[Reject Registration]
    F -->|Yes| H[Create User]
    H --> I[Assign Corresponding Role]
    I --> J[Complete Keycloak Authentication]
    J --> K[PMS Login Redirect]
    K --> L[PMS Onboarding]
    L --> M[PMP Portal Access]
```

### 14.3 Example

If the user selects:

```text
Authentication Partner
```

The SPI assigns:

```text
AUTH_PARTNER
```

If the user selects:

```text
FTM Provider
```

The SPI assigns:

```text
FTM_PROVIDER
```

The SPI handles Keycloak role assignment.

PMS remains responsible for partner onboarding
and creating applicable partner database records.

Changing partnerType after registration must not
automatically grant additional roles or change
authorization unexpectedly.

Review the User Profile edit permissions and
the approved partner role policy before production use.

---

## 15. Functional Verification

Technical installation success must be followed
by functional registration testing.

### 15.1 Verify Registration Page

Open the PMP portal:

```text
https://pmp.example.org
```

Use an Incognito or InPrivate browser window.

Click Register.

Verify that the registration page contains:

- Username
- Password
- Confirm Password
- Email
- First Name
- Last Name
- Organization Name
- Partner Type
- Address
- Phone Number
- Language

Verify that the Partner Type dropdown contains
only the approved partner types.

### 15.2 Register a New Partner

Example:

```text
Username: mosip-auth-test01
Organization Name: Test Organization
Partner Type: Authentication Partner
Language: English
```

Provide a unique username and valid test email.

Complete all required registration details.

Click Register.

Complete any additional onboarding steps
required by PMS.

### 15.3 Verify Automatic Role Assignment

Navigate to:

```text
Keycloak Admin Console
  → mosip
  → Users
  → Newly registered user
  → Role mapping
```

Expected role:

```text
AUTH_PARTNER
```

The role should be assigned automatically.

Do not manually assign the role during this test.

### 15.4 Verify User Attributes

Navigate to:

```text
Keycloak Admin Console
  → mosip
  → Users
  → Newly registered user
  → Details
```

Verify:

```text
organizationName
partnerType
address
phoneNumber
langCode
```

In Keycloak 26, managed user attributes
are displayed under the Details page.

### 15.5 Verify PMS Database

Execution location: pgAdmin.

Connect to:

```text
mosip_pms
```

Verify the partner table structure:

```sql
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'pms'
AND table_name = 'partner';
```

Verify the registered partner using the actual partner ID:

```sql
SELECT *
FROM pms.partner
WHERE id = 'replace-with-actual-partner-id';
```

Expected:

A partner record exists after successful PMS onboarding.

The partner ID may differ from the Keycloak username.

No manual database insertion is required.

### 15.6 Verify PMP Portal Access

Verify that the registered partner can:

- Access the PMP dashboard.
- Access the Partner Certificate page.
- View the correct organization name.
- View the correct partner type.
- Access functionality associated with the assigned role.
- Logout and login again.

Example expected result:

```text
Partner Certificate

Partner Type:
Authentication Partner

Upload CA Signed Partner Certificate
```

### 15.7 Verify All Approved Partner Types

| Partner Type | Expected Role | Test Result |
| --- | --- | --- |
| Authentication Partner | AUTH_PARTNER | Record result |
| Credential Partner | CREDENTIAL_PARTNER | Record result |
| Device Provider | DEVICE_PROVIDER | Record result |
| FTM Provider | FTM_PROVIDER | Record result |
| ABIS Partner | ABIS_PARTNER | Record result |
| SDK Partner | SDK_PARTNER | Record result |

Before production adoption, also verify:

- Existing user login.
- Invalid partner type rejection.
- Required registration field validation.
- Password validation.
- Email verification.
- CAPTCHA where enabled.
- Non-PMP registration.
- Unauthorized role assignment prevention.
- Existing MOSIP application functionality.

---

## 16. Troubleshooting

### 16.1 KER-ACP-005 — No Healthy Upstream

Error observed during partner registration:

```json
{
  "errors": [
    {
      "errorCode": "KER-ACP-005",
      "message": "Error occur while parsing error from response Unrecognized token 'no'"
    }
  ]
}
```

Actual downstream response:

```text
no healthy upstream
```

PMS logs:

```text
No servers available for service: keycloak.keycloak
```

```text
LoadBalancer does not contain an instance for the service
keycloak.keycloak
```

#### Root Cause

In the tested environment, the PMS application was still
communicating with the old Keycloak Service.

The old Keycloak deployment was scaled down,
and its Service had no healthy endpoints.

The browser could open the Keycloak 26 registration page,
but PMS failed during authorization code processing.

#### Resolution

Follow Section 5:

1. Identify affected Keycloak ConfigMaps and Secrets.
2. Update applicable internal Keycloak references.
3. Verify mosip-config properties.
4. Restart Config Server.
5. Verify Config Server runtime environment variables.
6. Restart affected AuthManager and PMS services.
7. Retry registration using a fresh browser session.

No SPI revert or JAR rebuild is required for this
specific configuration-related failure.

#### Verify PMS Logs

```bash
kubectl logs -n pms deployment/pms-partner \
  -c pms-partner --since=10m |
grep -iE \
  'No servers available|OIDC service|KER-ACP-005|no healthy upstream'
```

After resolving the configuration issue,
the old Keycloak connection errors should no longer
appear during new registration attempts.

### 16.2 ConfigMap Updated but Old URL Still Used

Updating a ConfigMap does not automatically refresh
environment variables inside existing containers.

Verify the ConfigMap:

```bash
kubectl get cm keycloak-host -n config-server -o yaml
```

Verify the running Config Server environment:

```bash
kubectl exec -n config-server deployment/config-server -- \
  printenv | grep -Ei 'KEYCLOAK.*(URL|HOST)='
```

If the values differ, restart Config Server
and affected dependent services.

If the runtime environment is correct but PMS
still uses the old URL, verify the actual application
properties delivered by Config Server.

Identify the PMS configuration profile and branch:

```bash
kubectl exec -n pms deployment/pms-partner \
  -c pms-partner -- printenv |
grep -Ei \
  'spring_config_url_env|active_profile_env|spring_config_label_env|spring_application_name'
```

Review the corresponding application configuration.

### 16.3 Unable to Identify a Unique Registration Form

Error:

```text
Unable to identify a unique Registration Form
```

Cause:

The older installer checks for the
registration-profile-action provider.

This legacy provider is no longer used in the
Keycloak 26 default registration flow.

Resolution:

The registration discovery logic must verify:

```python
if {
    "registration-user-creation",
    "registration-password-action"
} <= required:
```

Do not continue if the installer cannot identify
a unique registration form.

### 16.4 KeyError: 'alias'

Error:

```text
KeyError: 'alias'
```

Cause:

The Keycloak 26 authentication execution representation
uses displayName for the subflow.

Resolution:

Replace:

```python
candidates.append(execution["alias"])
```

With:

```python
candidates.append(execution["displayName"])
```

Both registration discovery compatibility corrections
are required for the tested Keycloak 26 implementation.

### 16.5 No Newline at End of File

Message:

```text
\ No newline at end of file
```

This is a formatting message generated by
the diff command.

It does not indicate invalid JSON.

Use formatted JSON comparison:

```bash
diff -u \
  <(jq -S . "$B/user-profile-original.json") \
  <(jq -S . "$B/user-profile-modified.json")
```

### 16.6 Stage 10 Appears on the Same Line as JSON

Example:

```text
... "unmanagedAttributePolicy":"ENABLED"}[10/10] Verifying installation
```

Cause:

The User Profile API response does not contain
a trailing newline.

This is only an output formatting issue.

Add a newline before the stage message:

```bash
echo
echo "[10/10] Verifying installation"
```

Alternatively, save the API response to the backup
directory and display a success message after verification.

No pod restart or SPI reinstall is required
for this formatting correction.

### 16.7 curl Not Available Inside PMS Container

Error:

```text
exec: "curl": executable file not found in $PATH
```

This indicates that curl is not installed
inside the application container.

It does not indicate a network failure.

Use the existing Istio sidecar as described in Section 5.11.

### 16.8 Keycloak Theme and Browser Session Errors

| Error | Cause / Resolution |
| --- | --- |
| Failed to find LOGIN theme mosip | Legacy theme unavailable; use a supported theme or migrate the theme |
| Failed to find ADMIN theme mosip | Select a supported admin theme |
| already_logged_in | Use a fresh private browser session |
| email_in_use | Verify whether the email or user already exists |
| cookie_not_found | Start a fresh registration session |
| invalid_token | Authenticate again |

The legacy MOSIP theme is not migrated
by this installer.

Keycloak can use compatible built-in themes
to display the configured User Profile fields.

### 16.9 IDA WebSub Errors

Example errors:

```text
KER-WSC-101
Error registering topic to hub
```

```text
KER-WSC-105
Error subscribing at hub
```

Verify WebSub resources:

```bash
kubectl get pods,svc,endpoints -A | grep -i websub
```

Identify the WebSub deployment:

```bash
kubectl get deployments -A | grep -i websub
```

Review WebSub application logs, Kafka dependencies,
authentication configuration and service connectivity.

These errors require separate investigation.

Do not automatically treat WebSub failures
as custom registration SPI failures.

---

## 17. File Persistence and Reinstallation

Not all generated files are removed after revert.

| File or Directory | During Next Installation | After Revert |
| --- | --- | --- |
| common.sh | Reused | Retained |
| environment.env | Reused | Retained |
| install.sh | Reused | Retained |
| revert.sh | Reused | Retained |
| backup/ | New unique backup created | Retained |
| backup/active-installation | Created during deployment | Removed |
| legacy-keycloak/ | Existing repository reused | Retained |
| project/src/ | Regenerated | Retained |
| project/target/ | Cleaned and rebuilt by Maven | Retained |
| release/ | JAR and checksum regenerated | Retained |
| SPI ConfigMap | Created | Removed |

No manual cleanup is required before every installation.

If an active or incomplete deployment exists,
the installer stops to prevent accidental overwriting
of the existing installation backup.

Review the active installation and execute revert.sh
before attempting a fresh installation.

The installer does not intentionally delete
existing Keycloak users, clients, roles, databases or PVCs.

---

## 18. Revert to Previous Configuration

Execute the revert procedure if the custom registration
SPI is no longer required or causes unexpected issues.

### 18.1 Execute Revert

Navigate to the project directory:

```bash
cd ~/mosip-keycloak26-registration
```

Verify the active installation:

```bash
cat backup/active-installation
```

Execute:

```bash
./revert.sh
```

Enter the deployment client secret for:

```text
mosip-registration-deployer
```

Review:

- Target Kubernetes context.
- Target Keycloak namespace.
- Backup directory.
- Original registration flow.
- SPI ConfigMap name.

The environment.env configuration must match the
original installation configuration.

Ensure no unrelated configuration changes will
be overwritten during restoration.

When prompted, enter:

```text
REVERT
```

### 18.2 Expected Revert Output

```text
==========================================
REVERT COMPLETED SUCCESSFULLY
==========================================

Original registration flow : RESTORED
Original User Profile      : RESTORED
Original StatefulSet       : RESTORED
SPI ConfigMap              : REMOVED
Keycloak connectivity      : PASSED

==========================================
```

### 18.3 Verify Revert

```bash
source environment.env
```

```bash
kubectl --context "$KUBE_CONTEXT" \
  get pods -n "$KEYCLOAK_NAMESPACE"
```

Verify that the active installation reference
has been removed:

```bash
test ! -f backup/active-installation &&
echo "No active installation"
```

Expected:

```text
No active installation
```

The original backup files are retained.

### Important Revert Information

The revert procedure:

- Restores the previous Keycloak 26 configuration.
- Removes the custom registration SPI configuration.
- Removes the generated SPI ConfigMap.
- Retains historical backup directories.
- Does not downgrade Keycloak 26 to Keycloak 16.
- Does not delete users created during testing.
- Does not remove previously assigned partner roles.
- Does not remove PMS database records.
- Does not delete PostgreSQL databases or PVCs.
- Does not restore cluster-wide migration ConfigMaps or Secrets.

Keycloak version migration rollback must be handled
through a separate approved migration procedure.

If the automation client was disabled,
restore its authorized access before running revert.sh.

---

## 19. Emergency Recovery

Use this procedure only if Keycloak becomes unavailable
after SPI deployment and the Admin REST API cannot be reached.

Do not use emergency recovery for normal
application configuration or formatting issues.

### 19.1 Verify Active Backup

```bash
cd ~/mosip-keycloak26-registration

source environment.env
```

Verify:

```bash
test -s backup/active-installation || {
  echo "ERROR: Active installation backup not found"
  exit 1
}
```

```bash
B=$(cat backup/active-installation)

test -s "$B/statefulset.json" || {
  echo "ERROR: Original StatefulSet backup not found"
  exit 1
}
```

Verify the target environment:

```bash
echo "Context: $KUBE_CONTEXT"

echo "Namespace: $KEYCLOAK_NAMESPACE"

echo "StatefulSet: $KEYCLOAK_STATEFULSET"

echo "Backup: $B"
```

### 19.2 Generate Restore Patch

```bash
jq '[
  {
    op: "replace",
    path: "/spec/template",
    value: .spec.template
  }
]' "$B/statefulset.json" \
> "$B/emergency-restore.json"
```

Review the generated patch.

Confirm no unrelated StatefulSet changes
will be overwritten.

### 19.3 Restore Original StatefulSet

```bash
kubectl --context "$KUBE_CONTEXT" \
  -n "$KEYCLOAK_NAMESPACE" \
  patch sts "$KEYCLOAK_STATEFULSET" \
  --type=json \
  --patch-file "$B/emergency-restore.json"
```

Wait for the rollout:

```bash
kubectl --context "$KUBE_CONTEXT" \
  -n "$KEYCLOAK_NAMESPACE" \
  rollout status sts/"$KEYCLOAK_STATEFULSET" \
  --timeout=600s
```

After Keycloak becomes available,
complete the remaining restoration:

```bash
./revert.sh
```

If the backup is missing or the rollout does not
complete, stop and investigate.

Do not create a fake backup or manually remove
the active installation tracking file.

---

## 20. Optional Cleanup

Cleanup is optional.

If the generated files are no longer required,
remove them after a successful revert.

### 20.1 Revert Active Installation

```bash
./revert.sh
```

If no active installation exists,
verify the previous revert completed successfully.

```bash
test ! -f backup/active-installation &&
echo "No active installation"
```

### 20.2 Remove Generated Files

Execute from the correct project directory:

```bash
cd ~/mosip-keycloak26-registration
```

```bash
if [[ -f backup/active-installation ]]; then

  echo "ERROR: Active installation exists. Run revert.sh first."

else

  rm -rf legacy-keycloak/ project/ release/

  echo "Generated files removed successfully."

fi
```

The installer automatically generates these directories
again during the next installation.

### 20.3 Remove Historical Backups (Optional)

Remove historical backups only if they are
no longer required.

```bash
if [[ -f backup/active-installation ]]; then

  echo "ERROR: Cannot remove active installation backup."

else

  rm -rf backup/

fi
```

This permanently deletes the saved configurations
and installation history.

Retaining historical backups is recommended.

### 20.4 Remove Manual Script Backup

If not required:

```bash
rm -f install.sh.bkp
```

The install.sh.bkp file is a manually created backup.

It is not required by the installer.

### Final Directory Structure

```text
mosip-keycloak26-registration/
├── README.md
├── common.sh
├── environment.env
├── environment.env.example
├── install.sh
├── revert.sh
└── .gitignore
```

The local cleanup commands do not delete
Kubernetes resources or database records.

---

## 21. Script Compatibility and Output Improvements

This section is intended for repository maintainers
updating older versions of the installation scripts.

Ensure the following corrections are incorporated
before publishing the updated scripts.

### 21.1 Improve Deployment Client Secret Prompt

File:

```text
common.sh
```

Replace the generic secret prompt with:

```bash
echo "Obtain the deployment client secret from:"
echo "Realm: $KEYCLOAK_REALM"
echo "Clients → $ADMIN_CLIENT_ID → Credentials"

read -rsp \
  "Enter client secret for '$ADMIN_CLIENT_ID': " SECRET

echo
```

Keep the existing API authentication logic unchanged.

### 21.2 Improve Initial Readiness Check

File:

```text
install.sh
```

The initial rollout status command checks
the existing Keycloak deployment readiness.

It does not restart Keycloak.

Use:

```bash
echo "Checking existing Keycloak deployment readiness..."

if "${K[@]}" rollout status \
    sts/"$KEYCLOAK_STATEFULSET" \
    --timeout=120s >/dev/null; then

    echo "[PASS] Keycloak deployment is ready."
    echo "[INFO] Readiness check only. No pod restart performed."

else

    echo "[FAIL] Keycloak deployment is not ready."
    exit 1

fi
```

Retain the actual rollout verification performed
during SPI deployment.

### 21.3 Correct Registration Form Discovery

File:

```text
install.sh
```

The corrected Python logic:

```python
required = {
    child.get("providerId")
    for child in children
    if child.get("requirement") == "REQUIRED"
}

if {
    "registration-user-creation",
    "registration-password-action"
} <= required:

    candidates.append(execution["displayName"])

if len(candidates) != 1:
    raise SystemExit(
        "Unable to identify a unique Registration Form"
    )

print(candidates[0])
```

Corrections:

- Remove the obsolete registration-profile-action check.
- Replace execution["alias"] with execution["displayName"].

These compatibility corrections have been validated
during the successful installation.

### 21.4 Improve User Profile JSON Comparison

Replace the raw JSON comparison with:

```bash
jq -S . "$B/user-profile-original.json" \
  > "$B/user-profile-original-formatted.json"

jq -S . "$B/user-profile-modified.json" \
  > "$B/user-profile-modified-formatted.json"

diff -u \
  "$B/user-profile-original-formatted.json" \
  "$B/user-profile-modified-formatted.json" \
  || [[ $? == 1 ]]
```

This displays actual configuration differences
instead of comparing one-line JSON with formatted JSON.

The original backup files remain unchanged.

### 21.5 Add Newline to Generated JSON

In the Python User Profile generation block:

```python
with open(modified_file, "w") as f:
    json.dump(profile, f, indent=2)
    f.write("\n")
```

### 21.6 Improve User Profile API Output

Instead of displaying the complete User Profile JSON
in a single line, save the API response.

```bash
api PUT /users/profile \
    --data-binary @"$B/user-profile-modified.json" \
    > "$B/user-profile-put-response.json"
```

Retain the existing GET request and jq verification.

After successful verification, display:

```bash
echo "[PASS] Modified User Profile JSON applied successfully."
```

Do not display the success message before
the existing verification checks pass.

### 21.7 Correct Final Stage Formatting

```bash
echo

echo "[10/10] Verifying installation"
```

Expected output:

```text
[9/10] Applying modified User Profile JSON

[PASS] Modified User Profile JSON applied successfully.

[10/10] Verifying installation
```

### 21.8 ConfigMap Naming

Existing implementation:

```bash
HASH=$(sha256sum release/mosip-keycloak26-spi.jar \
    | awk '{print $1}')

CM="mosip-spi-${HASH:0:16}"
```

Example:

```text
mosip-spi-152eca02c9ab5b4f
```

An optional descriptive prefix:

```bash
CM="mosip-registration-spi-${HASH:0:16}"
```

Example:

```text
mosip-registration-spi-152eca02c9ab5b4f
```

Changing the prefix is optional.

The ConfigMap name must remain consistent throughout
installation tracking, deployment and rollback.

Do not manually rename an actively deployed ConfigMap.

### 21.9 Validate Updated Scripts

```bash
for SCRIPT in common.sh install.sh revert.sh; do

  bash -n "$SCRIPT" || exit 1

done

echo "Script syntax validation: PASSED"
```

Output formatting changes do not require reinstalling
an already working SPI.

Validate the complete revised scripts in a
non-production environment before publishing them.

---

## 22. Publish to GitHub

### 22.1 Repository Structure

Maintain the following files in GitHub:

```text
mosip-keycloak26-registration/
├── README.md
├── common.sh
├── environment.env.example
├── install.sh
├── revert.sh
└── .gitignore
```

### 22.2 Configure .gitignore

```bash
cat > .gitignore <<'EOF'
environment.env
backup/
legacy-keycloak/
project/
release/
*.bkp
*.log
*.kubeconfig
.env
EOF
```

The generated directories and sensitive
environment configurations should not be committed.

### 22.3 Environment Template

Maintain environment.env.example with
placeholder values.

Do not publish:

- Actual client secrets.
- Kubernetes credentials.
- Environment-specific sensitive configurations.
- Configuration backups.
- Database passwords.
- Access tokens.

### 22.4 Push Files to GitHub

Review the files:

```bash
git status
```

Add only the required files:

```bash
git add README.md \
  common.sh \
  environment.env.example \
  install.sh \
  revert.sh \
  .gitignore
```

Review:

```bash
git diff --cached --stat
```

Commit:

```bash
git commit -m "Add Keycloak 26 MOSIP PMP registration automation"
```

Push to the required GitHub branch:

```bash
git push origin "$(git branch --show-current)"
```

Review any previously tracked generated or sensitive files
separately. Adding entries to .gitignore does not remove
files that are already tracked by Git.

---

## 23. Implementation Validation Status

The following results were observed in the tested
MOSIP environment using Keycloak 26.7.4.

| Validation | Result |
| --- | --- |
| Keycloak 26 separate namespace deployment | PASSED |
| Java SPI compilation | PASSED |
| Configuration backup | PASSED |
| SPI ConfigMap deployment | PASSED |
| Keycloak StatefulSet rollout | PASSED |
| SPI checksum verification | PASSED |
| User Profile configuration | PASSED |
| Registration flow configuration | PASSED |
| MOSIP registration fields | PASSED |
| Keycloak internal connectivity | PASSED |
| Post-migration configuration correction | PASSED |
| PMP portal access | PASSED |
| Authentication Partner Certificate page access | PASSED |
| Revert procedure | PASSED |
| Direct automatic role mapping verification | Requires recorded verification |
| PMS database record verification | Requires recorded verification |
| All approved partner type tests | Pending complete verification |
| Security and regression testing | Pending complete verification |

### Observed Issue

After successful SPI installation, PMP registration
failed with:

```text
KER-ACP-005
no healthy upstream
```

PMS logs confirmed that the application was
still referencing the old Keycloak Service.

### Resolution Applied

- Updated affected Keycloak configurations.
- Corrected the internal Keycloak hostname.
- Verified Config Server runtime environment variables.
- Restarted Config Server.
- Restarted affected MOSIP backend services.
- Retested partner registration.

### Final Observed Result

The registered partner successfully accessed
the PMP portal.

The Partner Certificate page displayed:

```text
Partner Type: Authentication Partner
```

The organization and registered username
were displayed successfully.

A screenshot of the successful implementation
can be added below.

<!--
![Successful PMP Registration](images/pmp-registration-success.png)
-->

Mask personal information and environment-specific details
before publishing screenshots.

---

## 24. Quick Installation Reference

For future environments, complete the following steps.

### Step 1: Select Keycloak Namespace

```bash
export NS=keycloak26

export KC_SERVICE=keycloak
```

### Step 2: Verify Post-Migration Configuration

Follow Section 5.

Update applicable ConfigMaps, Secrets and application
properties according to the selected namespace.

Restart affected services and verify connectivity.

### Step 3: Clone Repository

```bash
git clone https://github.com/YOUR-ORG/mosip-keycloak26-registration.git

cd mosip-keycloak26-registration
```

### Step 4: Create Automation Client

```text
Realm: mosip
Client ID: mosip-registration-deployer
```

Assign the required administrative permissions
as described in Section 7.

### Step 5: Configure Environment

```bash
cp environment.env.example environment.env

nano environment.env
```

### Step 6: Install

```bash
chmod +x common.sh install.sh revert.sh

./install.sh
```

Enter the deployment client secret.

Review and confirm:

```text
DEPLOY
```

Review the registration flow and confirm:

```text
BIND
```

### Step 7: Functional Verification

Open the PMP portal.

Register a partner and verify automatic role assignment,
PMS onboarding and successful portal access.

### Step 8: Revert (If Required)

```bash
./revert.sh
```

Confirm:

```text
REVERT
```

### Step 9: Optional Cleanup

Follow Section 20 only if generated files
and historical backups are no longer required.

---

## 25. References

### MOSIP

- [MOSIP Keycloak Repository](https://github.com/mosip/keycloak)
- [Original MOSIP Keycloak v1.2.0.1](https://github.com/mosip/keycloak/tree/v1.2.0.1)
- [MOSIP Partner Management Services](https://github.com/mosip/partner-management-services)
- [MOSIP Configuration Repository](https://github.com/mosip/mosip-config)
- [MOSIP Documentation](https://docs.mosip.io/)

### Keycloak

- [Keycloak Upgrade Guide](https://www.keycloak.org/docs/latest/upgrading/)
- [Keycloak Server Developer Guide](https://www.keycloak.org/docs/latest/server_development/)
- [Keycloak Server Administration Guide](https://www.keycloak.org/docs/latest/server_admin/)
- [Keycloak Admin REST API](https://www.keycloak.org/docs-api/latest/rest-api/index.html)

### Kubernetes

- [Kubernetes ConfigMaps](https://kubernetes.io/docs/concepts/configuration/configmap/)
- [Updating Configuration via ConfigMaps](https://kubernetes.io/docs/tutorials/configuration/updating-configuration-via-a-configmap/)
- [Kubernetes Secrets](https://kubernetes.io/docs/concepts/configuration/secret/)
- [Kubernetes StatefulSets](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/)

---

## 26. Conclusion

This implementation provides an automated approach
for enabling MOSIP PMP registration with Keycloak 26.7.4.

Keycloak 26 can be deployed in a separate namespace,
a user-defined namespace or the existing namespace.

The namespace and Service name are configurable
according to the deployment strategy.

The installer automatically:

- Prepares the original MOSIP source.
- Backs up the existing Keycloak configuration.
- Generates compatible Java SPI source code.
- Builds the SPI using Maven.
- Deploys the SPI using a Kubernetes ConfigMap.
- Configures the User Profile.
- Configures the registration flow.
- Enables automatic assignment of approved partner roles.
- Performs technical installation verification.

The revert script restores the original Keycloak
configuration using the generated backups.

Post-migration configuration verification is essential
to ensure affected MOSIP services communicate with
the intended Keycloak 26 deployment.

The implementation avoids Docker image rebuilds,
Helm chart source modifications, manual partner role
assignment and manual PMS database insertion.

Complete functional, compatibility, security and
rollback testing before production adoption.
