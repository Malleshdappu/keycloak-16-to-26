# MOSIP PMP Registration Automation with Keycloak 26.7.4

## 1. Overview

This guide provides a step-by-step procedure to enable MOSIP
Partner Management Portal (PMP) registration and automatic
partner role assignment with Keycloak 26.7.4.

The implementation adapts the original MOSIP registration SPI
to support the Keycloak 26 Quarkus architecture.

### Objectives

- Enable MOSIP partner registration with Keycloak 26.
- Automatically assign the corresponding partner role.
- Automatically configure Keycloak User Profile.
- Automatically configure the registration flow.
- Support existing PMS partner onboarding.
- Avoid manual role assignment.
- Avoid manual PMS database insertion.
- Avoid Docker image rebuild.
- Avoid Helm chart source modifications.
- Provide automated backup and revert functionality.

### Compatibility

| Component | Version |
| --- | --- |
| Original MOSIP Keycloak | v1.2.0.1 |
| Target Keycloak | 26.7.4 |
| PMS Backend | 1.2.2.2 |
| Java | 21 |
| Build Tool | Maven |
| Deployment | Kubernetes |
| Workstation | Ubuntu / WSL |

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

## 2. Implementation Workflow

```mermaid
flowchart TD
    A[Deploy Keycloak 26 and Complete Migration]
    A --> B[Prepare PMS Compatibility Requirements]
    B --> C[Create Keycloak Automation Client]
    C --> D[Configure Environment]
    D --> E[Execute install.sh]
    E --> F[Build and Deploy SPI]
    F --> G[Configure User Profile and Registration Flow]
    G --> H[Verify Technical Installation]
    H --> I[Update Applicable ConfigMaps and Secrets]
    I --> J[Restart MOSIP Application Pods]
    J --> K[Verify PMP Registration and Login]
```

---

## 3. Keycloak 26 Deployment

Before starting the PMS compatibility setup, ensure that
Keycloak 26.7.4 is deployed and the required MOSIP realm,
users, clients and roles have been migrated successfully.

In this implementation, Keycloak 26 is deployed in a separate
namespace without replacing the existing Keycloak deployment.

This helps retain the existing deployment for rollback.

Example:

```bash
NS=keycloak26
```

The namespace name `keycloak26` is not mandatory.

Users can select a namespace according to their deployment
and migration strategy.

| Namespace | Description |
| --- | --- |
| keycloak26 | Deploy Keycloak 26 in a separate namespace |
| keycloak-new | Deploy Keycloak 26 using a custom namespace |
| keycloak | Upgrade or replace the existing Keycloak deployment |

If the existing namespace is reused, follow the approved
migration procedure to avoid resource and database conflicts.

Based on the selected namespace, update the applicable
MOSIP configurations after completing the PMS compatibility
installation.

### Verify Keycloak Deployment

```bash
kubectl config current-context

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

Ensure that:

- Keycloak 26 is running and accessible.
- The MOSIP realm is available.
- The required MOSIP clients and roles exist.
- The external IAM URL points to Keycloak 26.

> This guide covers PMS compatibility after Keycloak 26
> deployment and migration. It does not perform the
> Keycloak version or database migration.

---

## 4. Keycloak 26 PMS Compatibility

The original MOSIP registration SPI was developed for the
older Keycloak architecture.

The following compatibility changes are required
for Keycloak 26.

| Component | Keycloak 16 | Keycloak 26 |
| --- | --- | --- |
| Architecture | WildFly | Quarkus |
| Java REST API | javax.ws.rs | jakarta.ws.rs |
| SPI deployment | standalone/deployments/ | /opt/keycloak/providers/ |
| User attributes | Legacy configuration | Declarative User Profile |
| Managed user attributes | Attributes tab | Details tab |
| Registration profile validation | registration-profile-action | Integrated into registration-user-creation |

The installer automatically generates a compatible Java SPI,
builds the JAR and configures the User Profile and
registration flow.

No manual Java source creation, Maven build or Docker
image rebuild is required.

The legacy MOSIP theme is not migrated by this installer.
A compatible built-in Keycloak theme can be used.

---

## 5. Prepare Ubuntu / WSL Environment

### 5.1 Install Required Packages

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

Verify Java and Maven:

```bash
java -version

mvn -version
```

Ensure Maven is using Java 21.

If kubectl is not installed, follow:

https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

### 5.2 Configure Kubernetes Access

Configure the kubeconfig provided by the administrator.

Example:

```bash
export KUBECONFIG="$HOME/.kube/config"
```

Verify connectivity:

```bash
kubectl config current-context

kubectl get nodes
```

Ensure the correct Kubernetes environment is selected.

### 5.3 Clone the Repository

```bash
cd ~

git clone https://github.com/YOUR-ORG/mosip-keycloak26-registration.git

cd mosip-keycloak26-registration
```

Replace `YOUR-ORG` with the actual GitHub organization.

---

## 6. Configure Keycloak API Access

The installer uses Keycloak Admin REST APIs to back up
and configure the User Profile, registration flow
and SPI execution.

A temporary automation client is required.

### 6.1 Create Keycloak Automation Client

Login to the Keycloak Admin Console.

Select the realm:

```text
mosip
```

Navigate to:

```text
Clients → Create client
```

Enter the following details:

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

Click Save.

### 6.2 Assign Required Permissions

Navigate to:

```text
Clients
  → mosip-registration-deployer
  → Service account roles
  → Assign role
```

Select `Filter by clients` and search for:

```text
realm-management
```

Assign the following roles:

| Role | Purpose |
| --- | --- |
| manage-realm | Read and modify User Profile and registration flows |
| view-clients | Verify the existing PMP client |

These are administrative permissions, not MOSIP partner roles.

### 6.3 Obtain Deployment Client Secret

Navigate to:

```text
Clients
  → mosip-registration-deployer
  → Credentials
  → Client secret
```

Copy the Client secret.

The installation and revert scripts request this secret
during execution.

> Use the secret of the newly created automation client,
> not the mosip-pms-client secret or Keycloak admin password.
>
> Do not store this secret in environment.env or GitHub.

### 6.4 Verify User Registration

Navigate to:

```text
Realm settings → Login
```

Ensure User registration is enabled according to the
approved MOSIP registration policy.

Verify that the approved partner roles already exist
in the MOSIP realm.

---

## 7. Configure Environment Details

Execution location: Ubuntu / WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Copy the environment template:

```bash
cp environment.env.example environment.env
```

Edit the file:

```bash
nano environment.env
```

### Example Configuration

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

Update the environment-specific values.

### Environment Configuration Reference

| Variable | Description |
| --- | --- |
| KUBE_CONTEXT | Target Kubernetes context name |
| KEYCLOAK_NAMESPACE | Namespace containing Keycloak 26 |
| KEYCLOAK_STATEFULSET | Keycloak StatefulSet name |
| KEYCLOAK_CONTAINER | Keycloak application container |
| KEYCLOAK_VERSION | Target Keycloak version |
| KEYCLOAK_URL | External IAM URL including /auth |
| KEYCLOAK_REALM | MOSIP realm name |
| PMP_CLIENT_ID | Existing PMP client |
| ADMIN_CLIENT_ID | Newly created automation client |
| PMP_URL | Partner Management Portal URL |
| ALLOWED_PARTNER_ROLES | Approved partner roles |
| LANG_CODES | Supported language codes |
| REGISTRATION_FLOW | New registration flow name |

Identify the Kubernetes context:

```bash
kubectl config current-context
```

Identify the Keycloak container:

```bash
kubectl get sts keycloak -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[*].name}'

echo
```

Update the StatefulSet name if it is different.

The `KEYCLOAK_NAMESPACE` value must match the namespace
where Keycloak 26 is deployed.

Save and exit the file.

---

## 8. Installation Files

The following files are required before installation.

| File | Description |
| --- | --- |
| [common.sh](./common.sh) | Common Keycloak Admin API functions |
| environment.env | Environment-specific configuration |
| [install.sh](./install.sh) | Automated SPI generation, build and deployment |
| [revert.sh](./revert.sh) | Restore the original Keycloak configuration |

The `common.sh` script is automatically loaded by
`install.sh` and `revert.sh`.

Do not execute common.sh separately.

### Installation Stages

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
| 9/10 | Apply modified User Profile and bind flow |
| 10/10 | Verify installation |

All these operations are performed automatically
by the installer.

---

## 9. Execute Installation

Before executing the installer, ensure:

- Keycloak 26 is running and accessible.
- Keycloak and PMS database backups are available.
- Keycloak uses supported non-optimized startup.
- The required MOSIP roles and clients exist.
- An approved maintenance window is available.

Keycloak will undergo a rollout during SPI deployment.

### 9.1 Set Executable Permissions

```bash
chmod +x common.sh install.sh revert.sh
```

Validate script syntax:

```bash
bash -n common.sh && \
bash -n install.sh && \
bash -n revert.sh && \
echo "Script syntax validation: PASSED"
```

### 9.2 Run Installation

```bash
./install.sh
```

Enter the client secret of:

```text
mosip-registration-deployer
```

The entered secret will not be displayed.

The installer prepares the original MOSIP source,
backs up the existing configuration, generates
the Java SPI and builds the JAR.

### 9.3 Confirm SPI Deployment

Review the displayed information:

- Target Kubernetes context.
- Target namespace.
- Approved partner roles.
- Backup directory.
- Modified User Profile configuration.
- Maven build and checksum results.

When prompted, enter:

```text
DEPLOY
```

The installer creates the SPI ConfigMap,
patches the Keycloak StatefulSet and waits
for the rollout to complete.

### 9.4 Confirm Registration Flow

The installer displays the registration form executions.

Example:

| Index | Execution | Requirement |
| --- | --- | --- |
| 0 | Registration User Profile Creation | REQUIRED |
| 1 | Password Validation | REQUIRED |
| 2 | reCAPTCHA | DISABLED |
| 3 | MOSIP Partner Role Assignment | REQUIRED |

Verify that the original registration and security
executions are preserved.

The reCAPTCHA configuration depends on the existing
environment settings.

When prompted, enter:

```text
BIND
```

The installer applies the modified User Profile
and activates the custom registration flow.

### 9.5 Expected Installation Output

```text
==========================================
MOSIP Keycloak 26 Registration Installer
==========================================

[1/10] Validating target environment
[2/10] Preparing original MOSIP source
[3/10] Backing up Keycloak configuration
[4/10] Generating Java SPI source
[5/10] Generating modified User Profile JSON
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

After successful installation, proceed with the
MOSIP configuration updates before accessing
the PMP portal.

---

## 10. Project Directory Structure and Generated Files

During installation, the required directories and
files are generated automatically.

```text
mosip-keycloak26-registration/
├── common.sh
├── environment.env
├── install.sh
├── revert.sh
├── backup/
├── legacy-keycloak/
├── project/
└── release/
```

### Generated Directories

| Directory | Description |
| --- | --- |
| backup/ | Original configurations and rollback files |
| legacy-keycloak/ | Original MOSIP Keycloak repository |
| project/ | Generated Java SPI source and Maven project |
| release/ | Final SPI JAR and checksum |

### Important Generated Files

| File | Description |
| --- | --- |
| statefulset.json | Original Keycloak StatefulSet backup |
| realm-original.json | Original realm configuration |
| user-profile-original.json | Original User Profile |
| user-profile-modified.json | Modified User Profile |
| user-profile-applied.json | Applied User Profile |
| original-flow.txt | Original registration flow name |
| active-installation | Active installation backup reference |
| project/pom.xml | Maven build configuration |
| project/src/ | Java SPI source and provider registration |
| project/target/ | Maven build output |
| release/mosip-keycloak26-spi.jar | Final generated SPI JAR |
| release/SHA256SUMS | SPI JAR checksum |

Each installation creates a unique backup directory.

Example:

```text
backup/
├── active-installation
└── install.7n4AI7/
```

Identify the active backup:

```bash
B=$(cat backup/active-installation)

ls -lh "$B"
```

Do not modify or delete the active backup directory.

---

## 11. Understand the Generated SPI Configuration

### 11.1 User Profile Changes

The installer preserves the existing User Profile
configuration and adds the required MOSIP attributes.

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

View the modified User Profile:

```bash
B=$(cat backup/active-installation)

jq . "$B/user-profile-modified.json"
```

Compare original and modified configurations:

```bash
diff -u \
  <(jq -S . "$B/user-profile-original.json") \
  <(jq -S . "$B/user-profile-modified.json")
```

The modified JSON contains User Profile configuration,
not existing users' personal data.

### 11.2 SPI ConfigMap

The generated SPI JAR is deployed using a Kubernetes ConfigMap.

Example:

```text
mosip-spi-152eca02c9ab5b4f
```

The suffix represents the first 16 characters of the
SHA-256 checksum of the generated SPI JAR.

This helps identify different SPI builds and prevents
accidental overwriting of an existing ConfigMap.

The suffix is not mandatory in Kubernetes.

The SPI JAR is mounted inside Keycloak at:

```text
/opt/keycloak/providers/mosip-keycloak26-spi.jar
```

No Docker image rebuild is required.

### 11.3 Automatic Partner Role Assignment

The custom Java SPI is implemented as a Keycloak FormAction.

Provider ID:

```text
mosip-partner-role-assignment
```

Display name:

```text
MOSIP Partner Role Assignment
```

Generated Java source:

```text
project/src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
```

The SPI validates the registration details, verifies
the PMP client and realm, validates the selected partner
type and assigns the corresponding approved Keycloak role.

Simplified role assignment logic:

```java
String partnerType = user.getFirstAttribute("partnerType");

RoleModel role = context.getRealm().getRole(partnerType);

// After validating the approved partner role:
user.grantRole(role);
```

Example:

| Selected Partner Type | Automatically Assigned Role |
| --- | --- |
| Authentication Partner | AUTH_PARTNER |
| FTM Provider | FTM_PROVIDER |
| Credential Partner | CREDENTIAL_PARTNER |
| Device Provider | DEVICE_PROVIDER |
| ABIS Partner | ABIS_PARTNER |
| SDK Partner | SDK_PARTNER |

The SPI handles Keycloak role assignment.

PMS handles the applicable partner onboarding
and database registration.

The custom SPI validation and role assignment are
restricted to the configured realm and PMP client.

The User Profile configuration itself is realm-wide.

---

## 12. Update MOSIP ConfigMaps, Secrets and Configurations

Perform this step after completing the PMS compatibility
installation successfully.

All applicable MOSIP services must communicate with
the intended Keycloak 26 deployment.

### 12.1 Configure Keycloak Internal URLs

Load the environment configuration:

```bash
source environment.env
```

Set the Keycloak namespace and Service name:

```bash
NS="$KEYCLOAK_NAMESPACE"

KC_SERVICE=keycloak
```

Update the Service name if it is different.

Generate the internal Keycloak URLs:

```bash
KC_INTERNAL_HOST="${KC_SERVICE}.${NS}"

KC_INTERNAL_URL="http://${KC_INTERNAL_HOST}"

KC_INTERNAL_SERVICE_URL="${KC_INTERNAL_URL}/auth/"
```

Verify:

```bash
echo "$KC_INTERNAL_HOST"

echo "$KC_INTERNAL_URL"

echo "$KC_INTERNAL_SERVICE_URL"
```

Example output:

```text
keycloak.keycloak26
http://keycloak.keycloak26
http://keycloak.keycloak26/auth/
```

The values depend on the selected namespace.

| Namespace | Internal Host | Internal URL |
| --- | --- | --- |
| keycloak26 | keycloak.keycloak26 | http://keycloak.keycloak26 |
| keycloak-new | keycloak.keycloak-new | http://keycloak.keycloak-new |
| keycloak | keycloak.keycloak | http://keycloak.keycloak |

If the existing namespace and Service name are reused,
internal URL changes may not be required.

### 12.2 Verify Keycloak ConfigMaps

Identify all Keycloak host ConfigMaps:

```bash
kubectl get cm -A \
  --field-selector metadata.name=keycloak-host \
  -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,INTERNAL-HOST:.data.keycloak-internal-host,INTERNAL-URL:.data.keycloak-internal-url'
```

Set the previous Keycloak hostname:

```bash
OLD_HOST=keycloak.keycloak
```

Identify other ConfigMaps containing the previous hostname:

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

Review the results and update only applicable ConfigMaps.

The search may also match the new hostname if it
contains the old hostname as a prefix.

### 12.3 Verify Keycloak Secrets

Identify Keycloak-related Secrets:

```bash
kubectl get secrets -A | grep -i keycloak
```

Identify Secrets containing Keycloak internal URL references:

```bash
kubectl get secrets -A -o json | jq -r \
  --arg old "$OLD_HOST" \
  --arg new "$KC_INTERNAL_HOST" '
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

The command displays only the namespace,
Secret name and matching configuration key.

Run this command only with authorized Secret access.

Update applicable Secret URL references.

Do not change existing passwords, client secrets or
database credentials unless they have changed during
the Keycloak migration.

### 12.4 Update Applicable ConfigMaps

For example, update the Keycloak host ConfigMaps in
the Config Server and PMS namespaces.

Retain the previous configuration for migration rollback.

```bash
for ns in config-server pms; do

  kubectl patch cm keycloak-host -n "$ns" \
    --type merge \
    -p "$(jq -n \
      --arg host "$KC_INTERNAL_HOST" \
      --arg url "$KC_INTERNAL_URL" \
      --arg service "$KC_INTERNAL_SERVICE_URL" \
      '{
        data: {
          "keycloak-internal-host": $host,
          "keycloak-internal-url": $url,
          "keycloak-internal-service-url": $service
        }
      }')" || break

done
```

Update other applicable ConfigMaps and Secrets based
on the verification results.

Expected configuration when the namespace is `keycloak26`:

```yaml
keycloak-external-host: iam.example.org
keycloak-external-url: https://iam.example.org
keycloak-internal-host: keycloak.keycloak26
keycloak-internal-url: http://keycloak.keycloak26
keycloak-internal-service-url: http://keycloak.keycloak26/auth/
```

Important:

- The internal host must not contain `http://`.
- The external IAM URL remains unchanged if the same
  hostname is reused.
- Do not modify configurations belonging to the old
  Keycloak deployment retained for rollback.

### 12.5 Update Applicable Application Configurations

Verify the Keycloak URL references in the mosip-config
repository and deployment configurations.

Search for the previous hostname in the environment branch:

```bash
grep -RnF \
  --include="*.properties" \
  "$OLD_HOST" .
```

Update applicable old Keycloak references based on
the selected namespace.

If the properties already use a common Keycloak URL
variable, update the source variable instead of
modifying each property individually.

Persist the changes in the corresponding Helm values
or configuration repository.

---

## 13. Restart MOSIP Application Pods

After updating the applicable ConfigMaps, Secrets
and application configurations, restart the MOSIP
application pods that use these configurations.

Restart Config Server first:

```bash
kubectl rollout restart deployment/config-server \
  -n config-server

kubectl rollout status deployment/config-server \
  -n config-server --timeout=300s
```

Restart all application deployments in the affected
MOSIP namespaces.

Example:

```bash
for ns in kernel pms ida; do

  kubectl rollout restart deployment -n "$ns"

done
```

Include other affected application namespaces, such as
WebSub, Resident and Registration Processor, according
to the target environment.

Restart affected application StatefulSets separately
if they consume the updated configurations.

Perform restarts during an approved maintenance window.

Do not restart Kubernetes system components, databases
or the old Keycloak deployment retained for rollback.

Ensure all restarted application pods are Running
and Ready before accessing the PMP portal.

```bash
kubectl get pods -A
```

---

## 14. Verify PMP Portal

After completing the SPI installation, configuration
updates and pod restarts, verify the PMP portal.

### 14.1 Verify Registration Page

Open the PMP portal in an Incognito or InPrivate window.

Example:

```text
https://pmp.example.org
```

Click Register.

Verify the following registration fields:

- Username
- Email
- First Name
- Last Name
- Password
- Confirm Password
- Organization Name
- Partner Type
- Address
- Phone Number
- Language

### 14.2 Register a New Partner

Example:

```text
Username: mosip-auth-test01
Organization Name: Test Organization
Partner Type: Authentication Partner
Language: English
```

Provide valid registration details and a unique email.

Click Register and complete the applicable PMS
onboarding requirements.

### 14.3 Verify Automatic Role Assignment

Open the Keycloak Admin Console.

Navigate to:

```text
mosip
  → Users
  → Newly registered user
  → Role mapping
```

Expected role:

```text
AUTH_PARTNER
```

The corresponding partner role should be assigned
automatically without manual intervention.

### 14.4 Verify User Attributes

Navigate to:

```text
mosip
  → Users
  → Newly registered user
  → Details
```

Verify the following attributes:

```text
organizationName
partnerType
address
phoneNumber
langCode
```

### 14.5 Verify PMS Database

Connect to the `mosip_pms` database using pgAdmin.

Verify the registered partner using its actual partner ID:

```sql
SELECT *
FROM pms.partner
WHERE id = 'replace-with-actual-partner-id';
```

Expected result:

The partner record exists after successful PMS onboarding.

The partner ID may differ from the Keycloak username.

No manual database insertion is required.

### 14.6 Verify PMP Login

Logout and login using the newly registered credentials.

Verify that the partner can access the PMP dashboard
and functionality associated with the assigned role.

Example successful result:

```text
Partner Certificate

Partner Type:
Authentication Partner

Upload CA Signed Partner Certificate
```

<!--
![Successful PMP Registration](images/pmp-registration-success.png)
-->

### Expected Final Result

| Validation | Expected Result |
| --- | --- |
| SPI installation | PASSED |
| User Profile configuration | PASSED |
| Registration flow | PASSED |
| Partner registration | PASSED |
| Automatic role assignment | PASSED |
| User attributes | PASSED |
| PMS partner onboarding | PASSED |
| PMP login | PASSED |

Record the actual result for each approved partner type.

Before production use, verify existing user login,
invalid partner role rejection, required fields,
password validation and existing security policies.

Verify that changing partnerType after registration
does not grant additional roles.

---

## 15. File Persistence and Reinstallation

| File or Directory | During Next Installation | After Revert |
| --- | --- | --- |
| common.sh | Reused | Retained |
| environment.env | Reused | Retained |
| install.sh | Reused | Retained |
| revert.sh | Reused | Retained |
| backup/ | New unique backup created | Retained |
| active-installation | Created | Removed |
| legacy-keycloak/ | Existing repository reused | Retained |
| project/src/ | Regenerated | Retained |
| project/target/ | Cleaned and rebuilt | Retained |
| release/ | Regenerated | Retained |
| SPI ConfigMap | Created | Removed |

No manual cleanup is required before every installation.

If an active installation exists, complete the
revert procedure before performing a fresh installation.

---

## 16. Revert to Previous Configuration

If the custom registration SPI is no longer required
or needs to be removed, execute the revert procedure.

```bash
cd ~/mosip-keycloak26-registration

./revert.sh
```

Enter the deployment client secret.

Review the target environment and backup directory.

Confirm that no unrelated configuration changes
will be overwritten.

When prompted, enter:

```text
REVERT
```

Expected output:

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

Verify:

```bash
test ! -f backup/active-installation &&
echo "No active installation"
```

### Important Notes

- Revert restores the previous Keycloak 26 configuration.
- Original backup files are retained.
- Existing users, roles and PMS database records are retained.
- Users and role assignments created during testing
  are not automatically removed.
- PostgreSQL databases and PVCs are not deleted.
- Cluster-wide migration ConfigMaps and Secrets are not reverted.
- Revert does not downgrade Keycloak 26 to Keycloak 16.

If the automation client has been disabled,
restore its authorized access before executing revert.sh.

---

## 17. Optional Cleanup

Cleanup is optional.

Perform cleanup only after a successful revert
and when generated files are no longer required.

Execute from the project directory:

```bash
cd ~/mosip-keycloak26-registration
```

### Remove Generated Files

```bash
if [[ ! -f backup/active-installation ]]; then
  rm -rf legacy-keycloak/ project/ release/
else
  echo "Active installation exists. Run revert.sh first."
fi
```

These directories will be generated again
during the next installation.

### Remove Historical Backups

If historical backups are no longer required:

```bash
if [[ ! -f backup/active-installation ]]; then
  rm -rf backup/
else
  echo "Cannot remove active installation backup."
fi
```

Removing the backup directory permanently deletes
the saved configuration and installation history.

Retaining historical backups is recommended.

### Remove Manual Script Backup

If not required:

```bash
rm -f install.sh.bkp
```

The local cleanup commands do not delete
Kubernetes resources or database records.

---

## 18. Repository Structure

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

The generated files and environment-specific
configurations should not be committed.

Add the following entries to `.gitignore`:

```gitignore
environment.env
backup/
legacy-keycloak/
project/
release/
*.bkp
*.log
*.kubeconfig
.env
```

Do not publish client secrets, passwords, access tokens
or generated configuration backups.

After completing installation and functional verification,
disable the temporary automation client or revoke its
credentials according to the approved security policy.

---

## 19. Implementation Result

The custom MOSIP registration SPI was successfully
installed on Keycloak 26.7.4 deployed in a separate
Kubernetes namespace.

After completing the PMS compatibility setup,
updating the applicable Keycloak configurations and
restarting the MOSIP application pods, the registered
partner successfully accessed the PMP portal.

The Partner Certificate page displayed the organization
details and Authentication Partner type.

The installation and revert procedures were
successfully validated.

Complete automatic role mapping inspection, PMS database
verification and testing of all approved partner types
before production adoption.

---

## 20. References

- [MOSIP Keycloak Repository](https://github.com/mosip/keycloak/tree/v1.2.0.1)
- [MOSIP Partner Management Services](https://github.com/mosip/partner-management-services)
- [MOSIP Configuration Repository](https://github.com/mosip/mosip-config)
- [Keycloak Server Developer Guide](https://www.keycloak.org/docs/latest/server_development/)
- [Keycloak Admin REST API](https://www.keycloak.org/docs-api/latest/rest-api/index.html)

---

## 21. Conclusion

This implementation provides an automated approach to
support MOSIP PMP registration with Keycloak 26.7.4.

The installer automatically generates and deploys the
compatible SPI, configures the User Profile and
registration flow, and supports automatic assignment
of approved partner roles.

After completing the PMS compatibility setup,
update the applicable MOSIP configurations,
restart the application pods and verify the PMP portal.

The implementation avoids Docker image rebuilds,
Helm chart source modifications, manual partner role
assignment and manual PMS database insertion.
