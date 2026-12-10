# MOSIP PMP Registration Automation with Keycloak 26.7.4

## 1. Overview

This guide provides a step-by-step procedure to enable MOSIP
Partner Management Portal (PMP) registration and automatic
partner role assignment using Keycloak 26.7.4.

The implementation adapts the original MOSIP registration SPI
to support the Keycloak 26 Quarkus architecture.

### Objectives

- Enable MOSIP partner registration with Keycloak 26.
- Automatically assign the corresponding partner role.
- Automatically configure Keycloak User Profile.
- Automatically configure Keycloak registration flow.
- Support configurable MOSIP Keycloak source versions.
- Support user-defined Kubernetes namespaces.
- Avoid manual role assignment.
- Avoid manual PMS database insertion.
- Avoid Docker image rebuild.
- Avoid Helm chart source modifications.
- Provide automated backup and revert functionality.

### Compatibility

| Component | Version |
| --- | --- |
| Original MOSIP Keycloak | v1.2.0.1 (configurable) |
| Target Keycloak | 26.7.4 |
| PMS Backend | 1.2.2.2 |
| Java | 21 |
| Build Tool | Maven |
| Deployment | Kubernetes |
| Workstation | Ubuntu / WSL |

The implementation has been validated using MOSIP Keycloak
v1.2.0.1 as the source version.

Other source versions can be configured according to the
existing deployment and require compatibility verification.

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

### Implementation Workflow

```mermaid
flowchart TD
    A[Deploy Keycloak 26 and Complete Migration]
    A --> B[Prepare PMS Compatibility Requirements]
    B --> C[Create Keycloak Automation Client]
    C --> D[Create Environment Configuration]
    D --> E[Create Installation and Revert Scripts]
    E --> F[Execute install.sh]
    F --> G[Prepare Original MOSIP Source]
    G --> H[Build and Deploy SPI]
    H --> I[Configure User Profile and Registration Flow]
    I --> J[Verify Technical Installation]
    J --> K[Update ConfigMaps and Secrets]
    K --> L[Restart MOSIP Application Pods]
    L --> M[Verify PMP Registration and Login]
```

---

## 2. Keycloak 26 Deployment

Before starting the PMS compatibility setup, ensure that
Keycloak 26.7.4 is deployed and the required MOSIP realm,
users, clients and roles have been migrated successfully.

In this implementation, Keycloak 26 is deployed in a separate
namespace without replacing the existing Keycloak deployment.

This allows the existing deployment to be retained for rollback.

### 2.1 Select Keycloak Namespace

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

Based on the selected namespace and Service name, update
the applicable MOSIP configurations after completing
the PMS compatibility installation.

### 2.2 Verify Keycloak Deployment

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
> deployment and migration.
>
> It does not perform the Keycloak version or database migration.

---

## 3. Keycloak 26 PMS Compatibility

The original MOSIP registration SPI was developed for
the older Keycloak architecture.

The following compatibility changes are required
to support Keycloak 26.

| Component | Keycloak 16 | Keycloak 26 |
| --- | --- | --- |
| Architecture | WildFly | Quarkus |
| Java REST API | javax.ws.rs | jakarta.ws.rs |
| SPI deployment | standalone/deployments/ | /opt/keycloak/providers/ |
| User attributes | Legacy configuration | Declarative User Profile |
| Managed user attributes | Attributes tab | Details tab |
| Registration profile validation | registration-profile-action | Integrated into registration-user-creation |

The installer automatically generates a compatible Java SPI,
builds the JAR, configures the User Profile and updates
the registration flow.

No manual Java source creation, Maven configuration
or Docker image rebuild is required.

The legacy MOSIP theme is not migrated by this installer.
A compatible built-in Keycloak theme can be used.

---

## 4. Prepare Ubuntu / WSL Environment

Execution location: Ubuntu or WSL terminal.

### 4.1 Install Required Packages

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

Expected example:

```text
Java version: 21
Apache Maven 3.x.x
```

If kubectl is not installed, follow:

https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

### 4.2 Configure Kubernetes Access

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

### 4.3 Create Working Directory

```bash
cd ~

mkdir -p mosip-keycloak26-registration

cd ~/mosip-keycloak26-registration
```

All implementation files will be created inside this directory.

The following four files will be created in the upcoming steps:

```text
common.sh
environment.env
install.sh
revert.sh
```

There is no requirement to clone a separate implementation
repository.

The installer automatically clones the configured original
MOSIP Keycloak repository.

Original repository:

https://github.com/mosip/keycloak

---

## 5. Configure Keycloak API Access

The installation script uses Keycloak Admin REST APIs
to back up and configure the User Profile,
registration flow and SPI execution.

A temporary automation client is required.

### 5.1 Create Keycloak Automation Client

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

### 5.2 Assign Required Permissions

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

Assign the following roles:

| Role | Purpose |
| --- | --- |
| manage-realm | Read and modify User Profile and authentication flows |
| view-clients | Verify the existing PMP client |

These are administrative permissions,
not MOSIP partner roles.

### 5.3 Obtain Deployment Client Secret

Navigate to:

```text
Clients
  → mosip-registration-deployer
  → Credentials
  → Client secret
```

Copy the Client secret.

The installation and revert scripts request
this secret during execution.

> Use the secret of the newly created automation client,
> not the mosip-pms-client secret or Keycloak admin password.
>
> Do not store this secret in environment.env or GitHub.

### 5.4 Verify User Registration

Navigate to:

```text
Realm settings → Login
```

Ensure User registration is enabled according to the
approved MOSIP registration policy.

Verify that the required partner roles already exist
in the MOSIP realm.

---

## 6. Create Environment Configuration

Execution location: Ubuntu / WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Create the environment configuration file:

```bash
cat > environment.env <<'EOF'
# Kubernetes context
KUBE_CONTEXT=replace-with-your-context

# Original MOSIP Keycloak source
MOSIP_KEYCLOAK_REPO=https://github.com/mosip/keycloak.git
MOSIP_KEYCLOAK_VERSION=v1.2.0.1

# Target Keycloak deployment
KEYCLOAK_NAMESPACE=keycloak26
KEYCLOAK_STATEFULSET=keycloak
KEYCLOAK_CONTAINER=keycloak
KEYCLOAK_VERSION=26.7.4

# Keycloak URL and realm
KEYCLOAK_URL=https://iam.example.org/auth
KEYCLOAK_REALM=mosip

# Keycloak clients
PMP_CLIENT_ID=mosip-pms-client
ADMIN_CLIENT_ID=mosip-registration-deployer

# Partner Management Portal
PMP_URL=https://pmp.example.org

# Approved partner roles
ALLOWED_PARTNER_ROLES=AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER

# Supported languages
LANG_CODES=eng

# Custom registration flow
REGISTRATION_FLOW=mosip-registration
EOF
```

Edit the file:

```bash
nano environment.env
```

Update the environment-specific values.

### 6.1 Environment Configuration Reference

| Variable | Description |
| --- | --- |
| KUBE_CONTEXT | Target Kubernetes context name |
| MOSIP_KEYCLOAK_REPO | Original MOSIP Keycloak repository |
| MOSIP_KEYCLOAK_VERSION | Original MOSIP Keycloak source tag |
| KEYCLOAK_NAMESPACE | Namespace containing Keycloak 26 |
| KEYCLOAK_STATEFULSET | Keycloak StatefulSet name |
| KEYCLOAK_CONTAINER | Keycloak application container |
| KEYCLOAK_VERSION | Target Keycloak version |
| KEYCLOAK_URL | External IAM URL including /auth |
| KEYCLOAK_REALM | MOSIP realm name |
| PMP_CLIENT_ID | Existing PMP client ID |
| ADMIN_CLIENT_ID | Newly created automation client |
| PMP_URL | Partner Management Portal URL |
| ALLOWED_PARTNER_ROLES | Approved partner roles |
| LANG_CODES | Supported language codes |
| REGISTRATION_FLOW | New registration flow name |

Identify the Kubernetes context:

```bash
kubectl config current-context
```

Identify the Keycloak StatefulSet:

```bash
kubectl get sts -n "$NS"
```

Identify the Keycloak container:

```bash
kubectl get sts keycloak -n "$NS" \
  -o jsonpath='{.spec.template.spec.containers[*].name}'

echo
```

Update the StatefulSet name in the command if it is different.

The `KEYCLOAK_NAMESPACE` value must match the namespace
where Keycloak 26 is deployed.

### 6.2 Configure Original MOSIP Keycloak Version

Users can select the original MOSIP Keycloak source version
based on their existing deployment.

Example:

```bash
MOSIP_KEYCLOAK_VERSION=v1.2.0.1
```

For another version, modify the same variable.

Example source selections:

| Original Source Version | Configuration |
| --- | --- |
| v1.2.0.1 | MOSIP_KEYCLOAK_VERSION=v1.2.0.1 |
| v1.2.0.2, if available | MOSIP_KEYCLOAK_VERSION=v1.2.0.2 |
| v1.3.0, if available | MOSIP_KEYCLOAK_VERSION=v1.3.0 |

List available repository tags:

```bash
git ls-remote --tags --refs \
  https://github.com/mosip/keycloak.git
```

Select the actual MOSIP Keycloak component version,
which may differ from the MOSIP platform version.

The installer automatically clones the selected version
into the `keycloak/` directory.

No manual Git clone is required.

If the existing `keycloak/` directory contains a different
source version, the installer stops to prevent using
the wrong source.

The original source is used for inspecting the MOSIP SPI.

The compatible Keycloak 26 Java SPI is generated from
the implementation embedded in install.sh.

Other source versions must contain the expected SPI JAR
and Java class. Selecting a different source version does
not automatically adapt the generated SPI to a different
registration implementation.

### 6.3 Configure Approved Partner Types

If only Authentication Partner registration is approved:

```bash
ALLOWED_PARTNER_ROLES=AUTH_PARTNER
```

If all six partner types are approved:

```bash
ALLOWED_PARTNER_ROLES=AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER
```

The installer generates the partner type dropdown
based on the configured roles.

Save and exit nano:

```text
Ctrl + O
Enter
Ctrl + X
```

Set file permissions:

```bash
chmod 600 environment.env
```

---

## 7. Create Common API Helper Script

The common.sh script provides shared Keycloak Admin API
functions for installation and revert.

Execution location: Ubuntu / WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Create common.sh:

```bash
cat > common.sh <<'BASH'
#!/usr/bin/env bash

set -Eeuo pipefail

umask 077

cd "$(dirname "${BASH_SOURCE[0]}")"

source environment.env

K=(
    kubectl
    --context "$KUBE_CONTEXT"
    -n "$KEYCLOAK_NAMESPACE"
)

API="$KEYCLOAK_URL/admin/realms/$KEYCLOAK_REALM"

if [[ "$(kubectl config current-context)" != "$KUBE_CONTEXT" ]]; then

    echo "ERROR: Kubernetes context mismatch"

    exit 1

fi

echo "Obtain the deployment client secret from:"
echo "Realm: $KEYCLOAK_REALM"
echo "Clients → $ADMIN_CLIENT_ID → Credentials"

read -rsp "Enter client secret for '$ADMIN_CLIENT_ID': " SECRET

echo

trap 'unset SECRET TOKEN' EXIT

enc() {

    jq -rn --arg value "$1" '$value | @uri'

}

api() {

    local method="$1"

    local path="$2"

    shift 2

    TOKEN=$(printf '%s' "$SECRET" | curl -fsS \
        --max-time 30 \
        "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM/protocol/openid-connect/token" \
        --data-urlencode "grant_type=client_credentials" \
        --data-urlencode "client_id=$ADMIN_CLIENT_ID" \
        --data-urlencode client_secret@- \
        | jq -er '.access_token') || return 1

    printf 'Authorization: Bearer %s\n' "$TOKEN" \
        | curl -fsS \
        --max-time 60 \
        -X "$method" \
        -H @- \
        -H "Content-Type: application/json" \
        "$@" \
        "$API$path"

}
BASH
```

The script obtains a fresh access token whenever a
Keycloak Admin API operation is performed.

Do not execute common.sh separately.

It is automatically loaded by install.sh and revert.sh.

---

## 8. Create Installation Script

The installation script automatically performs
the complete PMS compatibility setup.

### Installation Stages

| Stage | Operation |
| --- | --- |
| 1/10 | Validate target environment |
| 2/10 | Prepare original MOSIP Keycloak source |
| 3/10 | Back up Keycloak configuration |
| 4/10 | Generate Java SPI source and Maven configuration |
| 5/10 | Generate modified User Profile JSON |
| 6/10 | Build SPI JAR using Maven |
| 7/10 | Deploy SPI into Keycloak |
| 8/10 | Configure registration flow |
| 9/10 | Apply User Profile and bind registration flow |
| 10/10 | Verify installation |

Execution location: Ubuntu / WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Copy and execute the complete command below to create install.sh.

```bash
cat > install.sh <<'INSTALL'
#!/usr/bin/env bash

set -Eeuo pipefail

cd "$(dirname "$0")"

source ./common.sh

trap 'echo "ERROR: Installation stopped at line $LINENO. Review the backup and run revert.sh if changes were applied."' ERR

echo "=========================================="
echo "MOSIP Keycloak 26 Registration Installer"
echo "=========================================="

# Prepare directories

mkdir -p \
    backup \
    release \
    project/src/main/java/info/mosip/keycloak/provider \
    project/src/main/resources/META-INF/services

if [[ -f backup/active-installation ]]; then

    echo "Existing installation or incomplete deployment detected."

    echo "Review the existing installation before continuing."

    exit 1

fi

B=$(mktemp -d "$PWD/backup/install.XXXXXX")

echo "Backup directory: $B"

# -----------------------------------------
# Stage 1: Validate target environment
# -----------------------------------------

echo
echo "[1/10] Validating target environment"

"${K[@]}" get sts "$KEYCLOAK_STATEFULSET" \
    -o json > "$B/statefulset.json"

jq -e \
    --arg c "$KEYCLOAK_CONTAINER" \
    --arg v "$KEYCLOAK_VERSION" '
    .spec.replicas > 0
    and
    (.spec.updateStrategy.type // "RollingUpdate")
        == "RollingUpdate"
    and
    (.spec.updateStrategy.rollingUpdate.partition // 0)
        == 0
    and
    any(
        .spec.template.spec.containers[];
        .name == $c
        and (.image | endswith(":" + $v))
        and (
            ((.command // []) + (.args // []))
            | all(contains("--optimized") | not)
        )
    )
' "$B/statefulset.json" >/dev/null

jq -e '
    all(
        .spec.template.spec.volumes[]?;
        .name != "mosip-keycloak26-spi"
    )
' "$B/statefulset.json" >/dev/null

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

curl -fsS \
"$KEYCLOAK_URL/realms/$KEYCLOAK_REALM/.well-known/openid-configuration" \
| jq -e \
    --arg issuer "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM" \
    '.issuer == $issuer' >/dev/null

# -----------------------------------------
# Stage 2: Prepare original MOSIP source
# -----------------------------------------

echo
echo "[2/10] Preparing original MOSIP Keycloak source"

echo "Source repository: $MOSIP_KEYCLOAK_REPO"
echo "Source version: $MOSIP_KEYCLOAK_VERSION"
echo "Target version: $KEYCLOAK_VERSION"

# Clone the configured MOSIP Keycloak version

if [[ ! -d keycloak ]]; then

    git clone \
        --branch "$MOSIP_KEYCLOAK_VERSION" \
        --single-branch \
        "$MOSIP_KEYCLOAK_REPO" \
        keycloak

else

    echo "Existing Keycloak source directory found."

fi

# Verify the source repository

CURRENT_REPO=$(git -C keycloak remote get-url origin)

if [[ "$CURRENT_REPO" != "$MOSIP_KEYCLOAK_REPO" ]]; then

    echo "ERROR: Keycloak source repository mismatch."
    echo "Expected repository: $MOSIP_KEYCLOAK_REPO"
    echo "Current repository: $CURRENT_REPO"

    exit 1

fi

# Verify the source version

CURRENT_VERSION=$(git -C keycloak describe --tags --exact-match || true)

if [[ "$CURRENT_VERSION" != "$MOSIP_KEYCLOAK_VERSION" ]]; then

    echo "ERROR: Keycloak source version mismatch."
    echo "Expected version: $MOSIP_KEYCLOAK_VERSION"
    echo "Current version: ${CURRENT_VERSION:-Unknown}"

    echo "Move or remove the existing keycloak directory and retry."

    exit 1

fi

# Record the source commit

git -C keycloak rev-parse HEAD \
    > "$B/source-commit.txt"

# Locate the original MOSIP registration SPI

SOURCE_JAR=keycloak/keycloak-artemis/standalone/deployments/spi-keycloak.jar

if [[ ! -s "$SOURCE_JAR" ]]; then

    echo "ERROR: Original registration SPI JAR not found."
    echo "Verify the SPI location for $MOSIP_KEYCLOAK_VERSION."

    exit 1

fi

javap \
    -classpath "$SOURCE_JAR" \
    -p -c \
    info.mosip.keycloak.provider.CustomRegistrationProfile \
    > "$B/original-spi.txt"

echo "[PASS] Original MOSIP Keycloak source prepared successfully."

# -----------------------------------------
# Stage 3: Back up Keycloak configuration
# -----------------------------------------

echo
echo "[3/10] Backing up Keycloak configuration"

api GET "" > "$B/realm-original.json"

api GET /users/profile \
    > "$B/user-profile-original.json"

api GET /authentication/flows \
    > "$B/flows-original.json"

OLD_FLOW=$(jq -er '.registrationFlow' \
    "$B/realm-original.json")

printf '%s\n' "$OLD_FLOW" \
    > "$B/original-flow.txt"

api GET \
"/authentication/flows/$(enc "$OLD_FLOW")/executions" \
    > "$B/original-executions.json"

cp environment.env "$B/environment-original.env"

jq -e '.registrationAllowed == true' \
    "$B/realm-original.json" >/dev/null

jq -e \
    --arg flow "$REGISTRATION_FLOW" '
    all(.[]; .alias != $flow)
' "$B/flows-original.json" >/dev/null

api GET "/clients?clientId=$(enc "$PMP_CLIENT_ID")" \
    | jq -e --arg client "$PMP_CLIENT_ID" '
        [
            .[]
            | select(.clientId == $client and .enabled)
        ] | length == 1
    ' >/dev/null

# Verify approved partner roles

IFS=',' read -ra ROLES <<< "$ALLOWED_PARTNER_ROLES"

for ROLE in "${ROLES[@]}"; do

    case "$ROLE" in

        AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER)
            ;;

        *)
            echo "Unsupported partner role: $ROLE"
            exit 1
            ;;

    esac

    api GET "/roles/$(enc "$ROLE")" \
        | jq -e '.composite == false' >/dev/null

    echo "Role verified: $ROLE"

done

# -----------------------------------------
# Stage 4: Generate Java SPI source
# -----------------------------------------

echo
echo "[4/10] Generating Java SPI source"

cat > project/src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java <<'JAVA'
package info.mosip.keycloak.provider;

import java.util.*;
import jakarta.ws.rs.core.MultivaluedMap;

import org.keycloak.Config;
import org.keycloak.authentication.*;
import org.keycloak.forms.login.LoginFormsProvider;
import org.keycloak.models.*;
import org.keycloak.models.utils.FormMessage;
import org.keycloak.provider.ProviderConfigProperty;

public class CustomRegistrationProfile
        implements FormAction, FormActionFactory {

    private static final Set<String> SUPPORTED =
        Set.of(
            "AUTH_PARTNER",
            "CREDENTIAL_PARTNER",
            "DEVICE_PROVIDER",
            "FTM_PROVIDER",
            "ABIS_PARTNER",
            "SDK_PARTNER"
        );

    private boolean applies(FormContext c) {

        return Objects.equals(
            System.getenv("MOSIP_REALM"),
            c.getRealm().getName()
        ) &&
        Objects.equals(
            System.getenv("MOSIP_PMP_CLIENT_ID"),
            c.getAuthenticationSession()
             .getClient()
             .getClientId()
        );
    }

    private boolean allowed(FormContext c, String role) {

        return role != null
            && SUPPORTED.contains(role)
            && Arrays.asList(
                System.getenv().getOrDefault(
                    "MOSIP_ALLOWED_PARTNER_ROLES", ""
                ).split(",")
            ).contains(role)
            && c.getRealm().getRole(role) != null
            && !c.getRealm().getRole(role).isComposite();
    }

    @Override
    public void validate(ValidationContext c) {

        if (!applies(c)) {

            c.success();
            return;
        }

        MultivaluedMap<String, String> f =
            c.getHttpRequest()
             .getDecodedFormParameters();

        List<FormMessage> errors = new ArrayList<>();

        for (String field : List.of(
            "organizationName",
            "partnerType",
            "address",
            "phoneNumber",
            "langCode")) {

            if (f.getFirst(field) == null ||
                f.getFirst(field).isBlank()) {

                errors.add(
                    new FormMessage(field, "Required field")
                );
            }
        }

        if (!allowed(c, f.getFirst("partnerType"))) {

            errors.add(
                new FormMessage(
                    "partnerType",
                    "Invalid partner type"
                )
            );
        }

        if (!errors.isEmpty()) {

            c.error("invalid_registration");
            c.validationError(f, errors);

            return;
        }

        c.success();
    }

    @Override
    public void success(FormContext c) {

        if (!applies(c)) {
            return;
        }

        UserModel u = c.getUser();

        String role = u == null
            ? null
            : u.getFirstAttribute("partnerType");

        if (!allowed(c, role) ||
            !Objects.equals(
                role,
                c.getHttpRequest()
                 .getDecodedFormParameters()
                 .getFirst("partnerType")
            )) {

            throw new IllegalStateException(
                "Invalid MOSIP partner registration role"
            );
        }

        u.grantRole(c.getRealm().getRole(role));
    }

    @Override
    public String getId() {

        return "mosip-partner-role-assignment";
    }

    @Override
    public String getDisplayType() {

        return "MOSIP Partner Role Assignment";
    }

    @Override
    public String getHelpText() {

        return "Assigns approved MOSIP partner roles";
    }

    @Override
    public String getReferenceCategory() {

        return null;
    }

    @Override
    public boolean isConfigurable() {

        return false;
    }

    @Override
    public boolean isUserSetupAllowed() {

        return false;
    }

    @Override
    public AuthenticationExecutionModel.Requirement[]
        getRequirementChoices() {

        return new AuthenticationExecutionModel.Requirement[] {
            AuthenticationExecutionModel.Requirement.REQUIRED,
            AuthenticationExecutionModel.Requirement.DISABLED
        };
    }

    @Override
    public List<ProviderConfigProperty>
        getConfigProperties() {

        return List.of();
    }

    @Override
    public FormAction create(KeycloakSession s) {

        return new CustomRegistrationProfile();
    }

    @Override
    public void buildPage(
        FormContext c,
        LoginFormsProvider f) {
    }

    @Override
    public boolean requiresUser() {

        return false;
    }

    @Override
    public boolean configuredFor(
        KeycloakSession s,
        RealmModel r,
        UserModel u) {

        return true;
    }

    @Override
    public void setRequiredActions(
        KeycloakSession s,
        RealmModel r,
        UserModel u) {
    }

    @Override
    public void init(Config.Scope c) {
    }

    @Override
    public void postInit(KeycloakSessionFactory f) {
    }

    @Override
    public void close() {
    }
}
JAVA

# Register the SPI provider

cat > project/src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory <<'EOF'
info.mosip.keycloak.provider.CustomRegistrationProfile
EOF

# Generate Maven configuration

cat > project/pom.xml <<'XML'
<project xmlns="http://maven.apache.org/POM/4.0.0">

    <modelVersion>4.0.0</modelVersion>

    <groupId>io.mosip.keycloak</groupId>
    <artifactId>mosip-keycloak-registration-spi</artifactId>
    <version>1.0.0</version>
    <packaging>jar</packaging>

    <properties>
        <keycloak.version>26.7.4</keycloak.version>
        <maven.compiler.release>21</maven.compiler.release>
        <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
    </properties>

    <dependencies>

        <dependency>
            <groupId>org.keycloak</groupId>
            <artifactId>keycloak-core</artifactId>
            <version>${keycloak.version}</version>
            <scope>provided</scope>
        </dependency>

        <dependency>
            <groupId>org.keycloak</groupId>
            <artifactId>keycloak-server-spi</artifactId>
            <version>${keycloak.version}</version>
            <scope>provided</scope>
        </dependency>

        <dependency>
            <groupId>org.keycloak</groupId>
            <artifactId>keycloak-server-spi-private</artifactId>
            <version>${keycloak.version}</version>
            <scope>provided</scope>
        </dependency>

        <dependency>
            <groupId>org.keycloak</groupId>
            <artifactId>keycloak-services</artifactId>
            <version>${keycloak.version}</version>
            <scope>provided</scope>
        </dependency>

        <dependency>
            <groupId>jakarta.ws.rs</groupId>
            <artifactId>jakarta.ws.rs-api</artifactId>
            <version>3.1.0</version>
            <scope>provided</scope>
        </dependency>

    </dependencies>

    <build>
        <plugins>
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-compiler-plugin</artifactId>
                <version>3.13.0</version>
                <configuration>
                    <release>21</release>
                </configuration>
            </plugin>
        </plugins>
    </build>

</project>
XML

# -----------------------------------------
# Stage 5: Generate modified User Profile
# -----------------------------------------

echo
echo "[5/10] Generating modified User Profile JSON"

python3 - \
    "$B/user-profile-original.json" \
    "$B/user-profile-modified.json" \
    "$ALLOWED_PARTNER_ROLES" \
    "$LANG_CODES" <<'PY'

import json
import sys

original_file = sys.argv[1]
modified_file = sys.argv[2]

roles = sys.argv[3].split(',')
languages = sys.argv[4].split(',')

assert roles and all(roles)
assert len(roles) == len(set(roles))
assert languages and all(languages)

with open(original_file) as f:
    profile = json.load(f)

labels = {
    "AUTH_PARTNER": "Authentication Partner",
    "CREDENTIAL_PARTNER": "Credential Partner",
    "DEVICE_PROVIDER": "Device Provider",
    "FTM_PROVIDER": "FTM Provider",
    "ABIS_PARTNER": "ABIS Partner",
    "SDK_PARTNER": "SDK Partner",
    "eng": "English"
}

fields = [
    ("organizationName", "Organization Name", 255, None),
    ("partnerType", "Partner Type", None, roles),
    ("address", "Address", 500, None),
    ("phoneNumber", "Phone Number", 20, None),
    ("langCode", "Language", None, languages)
]

attributes = profile["attributes"]

existing_names = [a["name"] for a in attributes]

assert len(existing_names) == len(set(existing_names))

for name, label, max_length, options in fields:

    attribute = {
        "name": name,
        "displayName": label,
        "validations": {},
        "annotations": {},
        "permissions": {
            "view": ["admin", "user"],
            "edit": ["admin", "user"]
        },
        "multivalued": False
    }

    if options:

        attribute["validations"] = {
            "options": {
                "options": options
            }
        }

        attribute["annotations"] = {
            "inputType": "select",
            "inputOptionLabels": {
                value: labels.get(value, value)
                for value in options
            }
        }

    else:

        attribute["validations"] = {
            "length": {
                "min": 1,
                "max": max_length
            }
        }

    if name in existing_names:

        existing = next(
            a for a in attributes
            if a["name"] == name
        )

        if existing != attribute:

            raise SystemExit(
                "Existing User Profile conflict: " + name
            )

    else:

        attributes.append(attribute)

        print("Added attribute:", name)

with open(modified_file, "w") as f:

    json.dump(profile, f, indent=2)
    f.write("\n")

print("Modified User Profile JSON generated")

PY

python3 -m json.tool \
    "$B/user-profile-modified.json" >/dev/null

# -----------------------------------------
# Stage 6: Build SPI JAR
# -----------------------------------------

echo
echo "[6/10] Building SPI JAR using Maven"

mvn -f project/pom.xml \
    --batch-mode \
    -Dkeycloak.version="$KEYCLOAK_VERSION" \
    clean verify

cp \
    project/target/mosip-keycloak-registration-spi-1.0.0.jar \
    release/mosip-keycloak26-spi.jar

(
    cd release

    sha256sum mosip-keycloak26-spi.jar > SHA256SUMS

    sha256sum -c SHA256SUMS
)

HASH=$(sha256sum release/mosip-keycloak26-spi.jar \
    | awk '{print $1}')

CM="mosip-spi-${HASH:0:16}"

# Review before changing the environment

echo
echo "=========================================="
echo "Target context: $KUBE_CONTEXT"
echo "Target namespace: $KEYCLOAK_NAMESPACE"
echo "Source version: $MOSIP_KEYCLOAK_VERSION"
echo "Target version: $KEYCLOAK_VERSION"
echo "Approved roles: $ALLOWED_PARTNER_ROLES"
echo "Backup directory: $B"
echo "=========================================="

# Format JSON files for readable comparison

jq -S . "$B/user-profile-original.json" \
    > "$B/user-profile-original-formatted.json"

jq -S . "$B/user-profile-modified.json" \
    > "$B/user-profile-modified-formatted.json"

diff -u \
    "$B/user-profile-original-formatted.json" \
    "$B/user-profile-modified-formatted.json" \
    || [[ $? == 1 ]]

read -rp \
"Confirm approved roles, database backups and maintenance window. Type DEPLOY: " CONFIRM

[[ "$CONFIRM" == "DEPLOY" ]]

# Confirm fresh ConfigMap

[[ -z $("${K[@]}" get cm "$CM" \
    --ignore-not-found -o name) ]]

# Record installation before changing resources

printf '%s\n' "$B" > backup/active-installation

printf '%s\n' "$CM" > "$B/configmap-name"

# -----------------------------------------
# Stage 7: Deploy SPI into Keycloak
# -----------------------------------------

echo
echo "[7/10] Deploying SPI into Keycloak"

"${K[@]}" create configmap "$CM" \
    --from-file=mosip-keycloak26-spi.jar=release/mosip-keycloak26-spi.jar

touch "$B/configmap-created"

PATCH=$(jq -n \
    --arg cm "$CM" \
    --arg container "$KEYCLOAK_CONTAINER" \
    --arg realm "$KEYCLOAK_REALM" \
    --arg client "$PMP_CLIENT_ID" \
    --arg roles "$ALLOWED_PARTNER_ROLES" '
{
    spec: {
        template: {
            spec: {
                volumes: [{
                    name: "mosip-keycloak26-spi",
                    configMap: {
                        name: $cm
                    }
                }],
                containers: [{
                    name: $container,
                    env: [
                        {
                            name: "MOSIP_REALM",
                            value: $realm
                        },
                        {
                            name: "MOSIP_PMP_CLIENT_ID",
                            value: $client
                        },
                        {
                            name: "MOSIP_ALLOWED_PARTNER_ROLES",
                            value: $roles
                        }
                    ],
                    volumeMounts: [{
                        name: "mosip-keycloak26-spi",
                        mountPath: "/opt/keycloak/providers/mosip-keycloak26-spi.jar",
                        subPath: "mosip-keycloak26-spi.jar",
                        readOnly: true
                    }]
                }]
            }
        }
    }
}')

printf '%s\n' "$PATCH" > "$B/spi-patch.json"

"${K[@]}" patch sts "$KEYCLOAK_STATEFULSET" \
    --type=strategic \
    -p "$PATCH" \
    --dry-run=server \
    -o name

touch "$B/statefulset-change-attempted"

"${K[@]}" patch sts "$KEYCLOAK_STATEFULSET" \
    --type=strategic \
    -p "$PATCH"

"${K[@]}" rollout status \
    sts/"$KEYCLOAK_STATEFULSET" \
    --timeout=600s

# Verify mounted JAR in all replicas

START=$(jq -r '.spec.ordinals.start // 0' \
    "$B/statefulset.json")

REPLICAS=$(jq -r '.spec.replicas' \
    "$B/statefulset.json")

for ((i=START; i<START+REPLICAS; i++)); do

    POD="${KEYCLOAK_STATEFULSET}-${i}"

    POD_HASH=$("${K[@]}" exec "$POD" \
        -c "$KEYCLOAK_CONTAINER" -- \
        cat /opt/keycloak/providers/mosip-keycloak26-spi.jar \
        | sha256sum | awk '{print $1}')

    [[ "$HASH" == "$POD_HASH" ]]

    echo "$POD SPI checksum verified"

done

# Verify provider discovery

api GET /authentication/form-action-providers \
    | jq -e '
        any(.[]; .id == "mosip-partner-role-assignment")
    ' >/dev/null

# -----------------------------------------
# Stage 8: Configure registration flow
# -----------------------------------------

echo
echo "[8/10] Configuring registration flow"

api POST \
    "/authentication/flows/$(enc "$OLD_FLOW")/copy" \
    --data "$(jq -n \
        --arg flow "$REGISTRATION_FLOW" \
        '{newName: $flow}')"

touch "$B/flow-created"

FLOW_PATH="/authentication/flows/$(enc "$REGISTRATION_FLOW")/executions"

api GET "$FLOW_PATH" \
    > "$B/registration-executions.json"

# Automatically identify the Registration Form
# Compatible with Keycloak 26

FORM=$(python3 - "$B/registration-executions.json" <<'PY'

import json
import sys

with open(sys.argv[1]) as f:
    executions = json.load(f)

candidates = []

for i, execution in enumerate(executions):

    if not execution.get("authenticationFlow"):
        continue

    level = execution["level"]

    children = []

    for child in executions[i + 1:]:

        if child["level"] <= level:
            break

        if child["level"] == level + 1:
            children.append(child)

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

PY
)

FORM_PATH="/authentication/flows/$(enc "$FORM")/executions"

api POST "$FORM_PATH/execution" \
    --data '{"provider":"mosip-partner-role-assignment"}'

api GET "$FORM_PATH" \
    | jq -e '
        [
            .[]
            | select(
                .providerId == "mosip-partner-role-assignment"
            )
        ]
        | if length == 1
          then .[0] | .requirement = "REQUIRED"
          else error("Unexpected provider count")
          end
    ' > "$B/spi-execution.json"

api PUT "$FORM_PATH" \
    --data-binary @"$B/spi-execution.json"

api GET "$FORM_PATH" \
    > "$B/registration-form-final.json"

jq -e '
    any(
        .[];
        .providerId == "mosip-partner-role-assignment"
        and .requirement == "REQUIRED"
    )
' "$B/registration-form-final.json" >/dev/null

jq '.[] | {
    displayName,
    providerId,
    requirement,
    index
}' "$B/registration-form-final.json"

read -rp \
"Confirm native validation and security executions are preserved. Type BIND: " CONFIRM

[[ "$CONFIRM" == "BIND" ]]

# -----------------------------------------
# Stage 9: Apply modified User Profile
# -----------------------------------------

echo
echo "[9/10] Applying modified User Profile JSON"

api GET /users/profile \
    > "$B/user-profile-current.json"

diff -q \
    <(jq -S . "$B/user-profile-original.json") \
    <(jq -S . "$B/user-profile-current.json")

[[ "$(api GET "" | jq -r '.registrationFlow')" == "$OLD_FLOW" ]]

touch "$B/profile-change-attempted"

api PUT /users/profile \
    --data-binary @"$B/user-profile-modified.json" \
    > "$B/user-profile-put-response.json"

api GET /users/profile \
    > "$B/user-profile-applied.json"

jq -e \
    --slurpfile expected "$B/user-profile-modified.json" '
    .attributes as $actual
    |
    all(
        $expected[0].attributes[];
        . as $attribute
        | any($actual[]; . == $attribute)
    )
' "$B/user-profile-applied.json" >/dev/null

echo "[PASS] Modified User Profile JSON applied successfully."

# Bind new registration flow

touch "$B/flow-binding-attempted"

api PUT "" \
    --data "$(jq -n \
        --arg flow "$REGISTRATION_FLOW" \
        '{registrationFlow: $flow}')"

# -----------------------------------------
# Stage 10: Final technical verification
# -----------------------------------------

echo
echo "[10/10] Verifying installation"

api GET "" \
    | jq -e \
        --arg flow "$REGISTRATION_FLOW" '
        .registrationFlow == $flow
    ' >/dev/null

"${K[@]}" rollout status \
    sts/"$KEYCLOAK_STATEFULSET" \
    --timeout=120s

touch "$B/installation-completed"

echo
echo "=========================================="
echo "MOSIP SPI TECHNICAL INSTALLATION PASSED"
echo "=========================================="
echo "SPI build                : PASSED"
echo "Configuration backup     : PASSED"
echo "Keycloak deployment      : PASSED"
echo "SPI checksum             : PASSED"
echo "User Profile             : PASSED"
echo "Registration flow        : PASSED"
echo "=========================================="
echo "Source version: $MOSIP_KEYCLOAK_VERSION"
echo "Target version: $KEYCLOAK_VERSION"
echo "Backup directory: $B"
echo "PMP URL: $PMP_URL"
echo "Complete MOSIP configuration updates and functional testing."
echo "=========================================="

INSTALL
```

The installer automatically generates the Java source,
Maven configuration, User Profile JSON and SPI JAR.

---

## 9. Create Revert Script

The revert script restores the Keycloak configuration
that existed before installing the custom MOSIP SPI.

### Revert Operations

| Component | Revert Operation |
| --- | --- |
| Registration flow | Restore original flow binding |
| User Profile | Restore original User Profile JSON |
| Keycloak StatefulSet | Restore original pod template |
| Custom registration flow | Remove newly created flow |
| SPI ConfigMap | Remove newly created ConfigMap |

Execution location: Ubuntu / WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Create revert.sh:

```bash
cat > revert.sh <<'REVERT'
#!/usr/bin/env bash

set -Eeuo pipefail

cd "$(dirname "$0")"

source ./common.sh

echo "=========================================="
echo "MOSIP SPI Revert Procedure"
echo "=========================================="

if [[ ! -s backup/active-installation ]]; then

    echo "ERROR: Active installation backup not found."

    exit 1

fi

B=$(cat backup/active-installation)

test -s "$B/statefulset.json"

test -s "$B/user-profile-original.json"

test -s "$B/original-flow.txt"

cmp -s environment.env "$B/environment-original.env" || {

    echo "ERROR: Environment configuration changed."

    echo "Review the original environment before reverting."

    exit 1

}

OLD_FLOW=$(cat "$B/original-flow.txt")

CM=$(cat "$B/configmap-name")

echo "Target context: $KUBE_CONTEXT"

echo "Target namespace: $KEYCLOAK_NAMESPACE"

echo "Backup directory: $B"

echo "Original registration flow: $OLD_FLOW"

echo "SPI ConfigMap: $CM"

read -rp \
"Confirm no unrelated configuration changes. Type REVERT: " CONFIRM

[[ "$CONFIRM" == "REVERT" ]]

# Restore original registration flow

if [[ -f "$B/flow-binding-attempted" ]]; then

    echo "Restoring original registration flow"

    api PUT "" \
        --data "$(jq -n \
            --arg flow "$OLD_FLOW" \
            '{registrationFlow: $flow}')"

fi

# Restore original User Profile

if [[ -f "$B/profile-change-attempted" ]]; then

    echo "Restoring original User Profile JSON"

    api PUT /users/profile \
        --data-binary @"$B/user-profile-original.json" \
        > "$B/user-profile-revert-response.json"

fi

# Delete the copied registration flow

if [[ -f "$B/flow-created" ]]; then

    FLOW_ID=$(api GET /authentication/flows \
        | jq -r \
            --arg flow "$REGISTRATION_FLOW" '
            .[]
            | select(.alias == $flow)
            | .id
        ')

    if [[ -n "$FLOW_ID" ]]; then

        api DELETE "/authentication/flows/$FLOW_ID"

    fi

fi

# Restore original StatefulSet

if [[ -f "$B/statefulset-change-attempted" ]]; then

    echo "Restoring original StatefulSet"

    jq '[
        {
            op: "replace",
            path: "/spec/template",
            value: .spec.template
        }
    ]' "$B/statefulset.json" \
        > "$B/restore-statefulset.json"

    "${K[@]}" patch sts "$KEYCLOAK_STATEFULSET" \
        --type=json \
        --patch-file "$B/restore-statefulset.json"

    "${K[@]}" rollout status \
        sts/"$KEYCLOAK_STATEFULSET" \
        --timeout=600s

fi

# Verify that the SPI ConfigMap is no longer referenced

"${K[@]}" get sts "$KEYCLOAK_STATEFULSET" -o json \
    | jq -e --arg cm "$CM" '
        all(
            .spec.template.spec.volumes[]?;
            (.configMap.name // "") != $cm
        )
    ' >/dev/null

# Remove newly created SPI ConfigMap

if [[ -f "$B/configmap-created" ]]; then

    "${K[@]}" delete configmap "$CM" \
        --ignore-not-found

fi

# Verify original registration flow

api GET "" \
    | jq -e \
        --arg flow "$OLD_FLOW" '
        .registrationFlow == $flow
    ' >/dev/null

# Verify original User Profile

api GET /users/profile \
    > "$B/user-profile-restored.json"

diff -q \
    <(jq -S . "$B/user-profile-original.json") \
    <(jq -S . "$B/user-profile-restored.json")

# Verify Keycloak connectivity

curl -fsS \
"$KEYCLOAK_URL/realms/$KEYCLOAK_REALM/.well-known/openid-configuration" \
| jq -e \
    --arg issuer "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM" '
    .issuer == $issuer
' >/dev/null

touch "$B/revert-completed"

rm -f backup/active-installation

echo
echo "=========================================="
echo "REVERT COMPLETED SUCCESSFULLY"
echo "=========================================="
echo "Original registration flow : RESTORED"
echo "Original User Profile      : RESTORED"
echo "Original StatefulSet       : RESTORED"
echo "SPI ConfigMap              : REMOVED"
echo "Keycloak connectivity      : PASSED"
echo "=========================================="

REVERT
```

The revert script is required only when the custom MOSIP
registration SPI needs to be removed.

---

## 10. Execute Installation

Execution location: Ubuntu / WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Before installation, ensure:

- Keycloak 26 is running and accessible.
- The required MOSIP realm, clients and roles exist.
- Keycloak and PMS database backups are available.
- Keycloak uses supported non-optimized startup.
- All configured partner roles are approved.
- An approved maintenance window is available.

Keycloak will undergo a rollout during SPI deployment.

A single-replica deployment may experience temporary downtime.

### 10.1 Verify Required Files

```bash
ls -lh
```

Expected files:

```text
common.sh
environment.env
install.sh
revert.sh
```

These are the only four implementation files required
before installation.

### 10.2 Set Executable Permissions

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

### 10.3 Run Installation

```bash
./install.sh
```

Enter the deployment client secret when prompted:

```text
Enter client secret for 'mosip-registration-deployer':
```

The entered secret will not be displayed.

The installer prepares the configured original MOSIP Keycloak
source, backs up the existing configuration, generates
the Java SPI and builds the JAR using Maven.

### 10.4 Confirm SPI Deployment

Review the displayed information:

- Target Kubernetes context.
- Target namespace.
- Original MOSIP Keycloak source version.
- Target Keycloak version.
- Approved partner roles.
- Backup directory.
- Original and modified User Profile differences.
- Maven build and checksum results.

When prompted, enter:

```text
DEPLOY
```

The installer automatically creates the SPI ConfigMap,
patches the Keycloak StatefulSet and waits for the rollout.

### 10.5 Confirm Registration Flow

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

The reCAPTCHA requirement depends on the existing environment.

Do not disable existing security controls.

When prompted, enter:

```text
BIND
```

The installer applies the modified User Profile
and activates the custom registration flow.

### 10.6 Expected Installation Output

```text
==========================================
MOSIP Keycloak 26 Registration Installer
==========================================

[1/10] Validating target environment

Checking existing Keycloak deployment readiness...

[PASS] Keycloak deployment is ready.
[INFO] Readiness check only. No pod restart performed.

[2/10] Preparing original MOSIP Keycloak source

Source repository: https://github.com/mosip/keycloak.git
Source version: v1.2.0.1
Target version: 26.7.4

Cloning into 'keycloak'...

[PASS] Original MOSIP Keycloak source prepared successfully.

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

Modified User Profile JSON generated

[6/10] Building SPI JAR using Maven

[INFO] BUILD SUCCESS

mosip-keycloak26-spi.jar: OK

[7/10] Deploying SPI into Keycloak

keycloak-0 SPI checksum verified

[8/10] Configuring registration flow

[9/10] Applying modified User Profile JSON

[PASS] Modified User Profile JSON applied successfully.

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

Source version: v1.2.0.1
Target version: 26.7.4
```

After successful installation, proceed with the MOSIP
configuration updates and application pod restarts
before performing PMP functional verification.

If an active or incomplete installation exists,
review the installation status before rerunning install.sh.

---

## 11. Generated Files and Directories

After installation, the following directories
and files are automatically generated.

```text
mosip-keycloak26-registration/
├── common.sh
├── environment.env
├── install.sh
├── revert.sh
├── backup/
├── keycloak/
├── project/
└── release/
```

### Generated Directories

| Directory | Description |
| --- | --- |
| backup/ | Original Keycloak configurations and rollback files |
| keycloak/ | Original MOSIP Keycloak source repository |
| project/ | Generated Java SPI source and Maven project |
| release/ | Final generated SPI JAR and checksum |

### 11.1 Backup Directory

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
| user-profile-applied.json | Applied User Profile |
| environment-original.env | Original environment configuration |
| configmap-name | Generated SPI ConfigMap name |
| source-commit.txt | Original MOSIP Keycloak source commit |
| original-spi.txt | Original SPI inspection output |

Do not modify or delete the active installation backup.

### 11.2 Original MOSIP Keycloak Repository

Example directory structure for MOSIP Keycloak v1.2.0.1:

```text
keycloak/
├── LICENSE
├── README.md
├── keycloak-artemis/
├── keycloak-init/
└── keycloak-jboss/
```

The installer clones the repository and version configured
in environment.env.

Verify the cloned version:

```bash
git -C keycloak describe --tags --exact-match
```

Expected example:

```text
v1.2.0.1
```

The original MOSIP registration SPI is inspected from:

```text
keycloak/keycloak-artemis/standalone/deployments/spi-keycloak.jar
```

If a different source version has a different SPI location
or implementation, compatibility changes may be required.

### 11.3 Generated Java SPI Project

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
| src/main/java/ | Generated Java SPI implementation |
| src/main/resources/ | Keycloak SPI provider registration |
| target/ | Maven compilation and build output |

Generated Maven artifact:

```text
project/target/mosip-keycloak-registration-spi-1.0.0.jar
```

### 11.4 Release Directory

```text
release/
├── SHA256SUMS
└── mosip-keycloak26-spi.jar
```

Verify the JAR checksum:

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

## 12. Understand the PMS Compatibility Implementation

### 12.1 User Profile Changes

The installer downloads the existing Keycloak User Profile JSON.

It preserves the original configuration and adds
the required MOSIP registration attributes.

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

View the original User Profile:

```bash
B=$(cat backup/active-installation)

jq . "$B/user-profile-original.json"
```

View the modified User Profile:

```bash
jq . "$B/user-profile-modified.json"
```

Compare the original and modified configurations:

```bash
diff -u \
  <(jq -S . "$B/user-profile-original.json") \
  <(jq -S . "$B/user-profile-modified.json")
```

The existing default User Profile configuration is preserved.

### 12.2 SPI ConfigMap

The generated SPI JAR is deployed using a Kubernetes ConfigMap.

Example:

```text
mosip-spi-152eca02c9ab5b4f
```

The suffix represents the first 16 characters of
the SHA-256 checksum of the generated JAR.

It helps identify different SPI builds and prevents
accidental overwriting of an existing ConfigMap.

The checksum suffix is not mandatory in Kubernetes.

The JAR is mounted inside the Keycloak container at:

```text
/opt/keycloak/providers/mosip-keycloak26-spi.jar
```

The installer patches the Keycloak StatefulSet directly.

No Docker image rebuild or Helm chart source modification
is required.

Ensure that future Helm upgrades or GitOps reconciliation
preserve the required SPI configuration.

### 12.3 Automatic Partner Role Assignment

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

The SPI performs the following operations:

1. Verifies the configured MOSIP realm.
2. Verifies the configured PMP client.
3. Validates the registration details.
4. Reads the selected partner type.
5. Verifies that the role is approved.
6. Assigns the corresponding Keycloak role.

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
| Credential Partner | CREDENTIAL_PARTNER |
| Device Provider | DEVICE_PROVIDER |
| FTM Provider | FTM_PROVIDER |
| ABIS Partner | ABIS_PARTNER |
| SDK Partner | SDK_PARTNER |

The SPI handles Keycloak role assignment.

PMS handles the applicable partner onboarding
and database registration.

The custom SPI validation and role assignment are restricted
to the configured realm and PMP client.

The User Profile configuration itself is realm-wide.

---

## 13. Update MOSIP ConfigMaps, Secrets and Configurations

Perform this step after completing the PMS compatibility
installation successfully.

All applicable MOSIP services must communicate with
the intended Keycloak 26 deployment.

### 13.1 Configure Keycloak Internal URLs

Load the environment configuration:

```bash
source environment.env
```

Verify the Kubernetes context:

```bash
kubectl config current-context

echo "$KUBE_CONTEXT"
```

Ensure both context names match before proceeding.

Set the namespace and Service name:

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

Expected example:

```text
keycloak.keycloak26
http://keycloak.keycloak26
http://keycloak.keycloak26/auth/
```

The values depend on the selected namespace and Service name.

| Namespace | Internal Host | Internal URL |
| --- | --- | --- |
| keycloak26 | keycloak.keycloak26 | http://keycloak.keycloak26 |
| keycloak-new | keycloak.keycloak-new | http://keycloak.keycloak-new |
| keycloak | keycloak.keycloak | http://keycloak.keycloak |

If the existing namespace and Service name are reused,
internal URL changes may not be required.

### 13.2 Verify Keycloak ConfigMaps

Identify Keycloak host ConfigMaps across all namespaces:

```bash
kubectl get cm -A \
  --field-selector metadata.name=keycloak-host \
  -o custom-columns='NAMESPACE:.metadata.namespace,NAME:.metadata.name,INTERNAL-HOST:.data.keycloak-internal-host,INTERNAL-URL:.data.keycloak-internal-url'
```

Set the previous Keycloak hostname:

```bash
OLD_HOST=keycloak.keycloak
```

Update OLD_HOST if the previous Keycloak Service
used a different name or namespace.

Identify other ConfigMaps containing the previous hostname:

```bash
kubectl get cm -A -o json | jq -r \
  --arg old "$OLD_HOST" '
  .items[] |
  .metadata as $m |
  (.data // {}) | to_entries[] |
  select(
    .value |
    test(
      "(^|[^a-zA-Z0-9_.-])" +
      ($old | split(".") | join("\\.")) +
      "([^a-zA-Z0-9_-]|$)"
    )
  ) |
  [$m.namespace, $m.name, .key] | @tsv
'
```

Review and update the applicable ConfigMaps.

### 13.3 Verify Keycloak Secrets

Identify Keycloak-related Secrets:

```bash
kubectl get secrets -A | grep -i keycloak
```

Identify Secrets containing the previous Keycloak hostname:

```bash
kubectl get secrets -A -o json | jq -r \
  --arg old "$OLD_HOST" '
  .items[] |
  .metadata as $m |
  (.data // {}) | to_entries[] |
  select(
    (.value | @base64d) |
    test(
      "(^|[^a-zA-Z0-9_.-])" +
      ($old | split(".") | join("\\.")) +
      "([^a-zA-Z0-9_-]|$)"
    )
  ) |
  [$m.namespace, $m.name, .key] | @tsv
'
```

The command displays only the namespace, Secret name
and matching configuration key.

It does not display decoded Secret values.

Run this command only with authorized Secret access.

Update applicable Keycloak URL references.

Do not modify existing passwords, client secrets or
database credentials unless they have actually changed
during migration.

### 13.4 Update Applicable ConfigMaps

Retain the original configuration values for
migration rollback before applying changes.

For example, update the keycloak-host ConfigMaps in
the Config Server and PMS namespaces:

```bash
for namespace in config-server pms; do

  kubectl patch cm keycloak-host -n "$namespace" \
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

Include other applicable namespaces based on the
ConfigMap verification results.

Verify:

```bash
kubectl get cm keycloak-host -n config-server -o yaml

kubectl get cm keycloak-host -n pms -o yaml
```

Expected example:

```yaml
keycloak-external-host: iam.example.org
keycloak-external-url: https://iam.example.org
keycloak-internal-host: keycloak.keycloak26
keycloak-internal-url: http://keycloak.keycloak26
keycloak-internal-service-url: http://keycloak.keycloak26/auth/
```

Important:

- The internal host must contain only the hostname,
  without http://.
- The external IAM URL remains unchanged if the same
  hostname is reused.
- Do not modify configurations belonging to the old
  Keycloak deployment retained for rollback.

### 13.5 Update Applicable Secrets

If a Secret contains an old Keycloak URL,
update the corresponding URL key.

Example for a Secret key containing only the
internal Keycloak base URL:

```bash
kubectl patch secret SECRET_NAME \
  -n SECRET_NAMESPACE \
  --type merge \
  -p "$(jq -n \
    --arg key "SECRET_KEY" \
    --arg url "$KC_INTERNAL_URL" \
    '{stringData: {($key): $url}}')"
```

Replace SECRET_NAME, SECRET_NAMESPACE and SECRET_KEY
with the actual values identified during verification.

Use the appropriate hostname, base URL or service URL
depending on the original configuration.

If a Secret contains a complete configuration file,
update only the applicable Keycloak reference within
that file.

Skip this step if no Secret changes are required.

### 13.6 Update Applicable Application Configurations

Verify the Keycloak URL references in the mosip-config
repository and deployment configurations.

Navigate to the mosip-config repository used by
the target environment.

Search for the previous Keycloak hostname:

```bash
grep -RnF \
  --include="*.properties" \
  "$OLD_HOST" .
```

Review the results and update applicable old references
according to the selected namespace.

The search may also match a new hostname that contains
the old hostname as a prefix.

If the properties already use a common Keycloak URL variable,
update the source variable instead of modifying each property.

Persist applicable changes in the corresponding Helm
values or configuration repository.

---

## 14. Restart MOSIP Application Pods

After updating all applicable ConfigMaps, Secrets
and application configurations, restart the MOSIP
application pods.

### Restart Config Server

```bash
kubectl rollout restart deployment/config-server \
  -n config-server

kubectl rollout status deployment/config-server \
  -n config-server --timeout=300s
```

Verify the Config Server runtime Keycloak configuration:

```bash
kubectl exec -n config-server deployment/config-server -- \
  printenv | grep -Ei 'KEYCLOAK.*(URL|HOST)='
```

Expected example:

```properties
SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_INTERNAL_URL=http://keycloak.keycloak26
SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_INTERNAL_HOST=keycloak.keycloak26
SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_EXTERNAL_HOST=iam.example.org
SPRING_CLOUD_CONFIG_SERVER_OVERRIDES_KEYCLOAK_EXTERNAL_URL=https://iam.example.org
```

The internal host and URL must point to the selected
Keycloak 26 namespace and Service.

### Restart MOSIP Applications

Restart all application deployments in the applicable
MOSIP namespaces.

Example:

```bash
for namespace in kernel pms ida; do

  kubectl rollout restart deployment -n "$namespace"

done
```

Include all other applicable MOSIP application namespaces
according to the target environment.

Restart application StatefulSets separately if they
consume the updated configurations.

Perform restarts during an approved maintenance window.

Do not restart Kubernetes system components, databases
or the old Keycloak deployment retained for rollback.

Verify pod status:

```bash
kubectl get pods -A
```

Ensure all restarted application pods are Running
and Ready before verifying the PMP portal.

---

## 15. Verify PMP Portal

After completing the PMS compatibility installation,
configuration updates and application pod restarts,
verify the PMP portal.

### 15.1 Verify Registration Page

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

### 15.2 Register a New Partner

Example:

```text
Username: mosip-auth-test01

Organization Name: Test Organization

Partner Type: Authentication Partner

Language: English
```

Provide valid registration details and a unique email address.

Click Register.

Complete the applicable PMS onboarding requirements.

### 15.3 Verify Automatic Role Assignment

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

The corresponding role should be assigned automatically.

Do not assign the role manually during verification.

### 15.4 Verify User Attributes

Navigate to:

```text
mosip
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

In Keycloak 26, managed user attributes are displayed
under the Details page.

### 15.5 Verify PMS Database

Connect to the mosip_pms database using pgAdmin.

Verify the registered partner using its actual partner ID:

```sql
SELECT *
FROM pms.partner
WHERE id = 'replace-with-actual-partner-id';
```

Expected:

A partner record exists after completing PMS onboarding.

The partner ID may differ from the Keycloak username.

No manual database insertion is required.

### 15.6 Verify PMP Login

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

Add the successful PMP portal screenshot here if required.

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
invalid partner role rejection, existing security policies
and non-PMP registration behavior.

Verify that changing the partnerType attribute after
registration does not grant additional roles.

---

## 16. Revert to Previous Configuration

Perform this step only if the custom MOSIP registration SPI
is no longer required.

Execution location: Ubuntu / WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Execute:

```bash
./revert.sh
```

Enter the deployment client secret.

Review the target environment and backup directory.

The environment.env file must match the configuration
used during the original installation.

Ensure that no unrelated configuration changes
will be overwritten.

When prompted, enter:

```text
REVERT
```

Expected output:

```text
==========================================
MOSIP SPI Revert Procedure
==========================================

Restoring original registration flow
Restoring original User Profile JSON
Restoring original StatefulSet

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
source environment.env

kubectl get pods -n "$KEYCLOAK_NAMESPACE"

test ! -f backup/active-installation &&
echo "No active installation"
```

### Important Notes

- Revert restores the previous Keycloak 26 configuration.
- The original backup files are retained.
- Existing Keycloak users, clients and roles are retained.
- Users and role assignments created during testing
  are not automatically removed.
- PMS database records are not deleted.
- PostgreSQL databases and PVCs are not deleted.
- Cluster-wide migration ConfigMaps and Secrets are not reverted.
- Revert does not downgrade Keycloak 26 to Keycloak 16.

If the automation client has been disabled,
restore its authorized access before executing revert.sh.

---

## 17. Optional Cleanup and Reinstallation

No manual cleanup is required before every installation.

The installer automatically generates a new backup,
regenerates the SPI source and rebuilds the Maven artifact.

| File or Directory | Next Installation | After Revert |
| --- | --- | --- |
| common.sh | Reused | Retained |
| environment.env | Reused | Retained |
| install.sh | Reused | Retained |
| revert.sh | Reused | Retained |
| backup/ | New unique backup created | Retained |
| active-installation | Created | Removed |
| keycloak/ | Reused if repository and version match | Retained |
| project/ | Regenerated and rebuilt | Retained |
| release/ | Regenerated | Retained |
| SPI ConfigMap | Created | Removed |

### 17.1 Change the Original MOSIP Keycloak Version

If a different source version is required for a new
installation, complete revert first if an installation
is currently active.

Edit environment.env:

```bash
nano environment.env
```

Example:

```bash
MOSIP_KEYCLOAK_REPO=https://github.com/mosip/keycloak.git
MOSIP_KEYCLOAK_VERSION=v1.3.0
```

Use an available and compatible source tag.

If the existing keycloak/ directory contains another
version, remove or move it after confirming that no
local changes need to be retained.

For example:

```bash
if [[ ! -f backup/active-installation ]]; then

    rm -rf keycloak/

else

    echo "Active installation exists. Run revert.sh first."

fi
```

Execute the installer:

```bash
./install.sh
```

The installer automatically clones the newly configured
source version.

No changes to install.sh are required if the selected
source version contains the expected SPI structure
and implementation.

### 17.2 Remove Generated Files

Perform cleanup only after successful revert
and when the generated files are no longer required.

```bash
cd ~/mosip-keycloak26-registration
```

```bash
if [[ ! -f backup/active-installation ]]; then

    rm -rf keycloak/ project/ release/

    echo "Generated files removed successfully."

else

    echo "Active installation exists. Run revert.sh first."

fi
```

The installer generates these directories again
during the next installation.

### 17.3 Remove Historical Backups (Optional)

Remove historical backups only if they are no longer required.

```bash
if [[ ! -f backup/active-installation ]]; then

    rm -rf backup/

else

    echo "Cannot remove active installation backup."

fi
```

Removing the backup directory permanently deletes
the saved configurations and installation history.

Retaining historical backups is recommended.

### Final Implementation Files

```text
mosip-keycloak26-registration/
├── common.sh
├── environment.env
├── install.sh
└── revert.sh
```

To perform a fresh installation again:

```bash
./install.sh
```

---

## 18. Implementation Result

The custom MOSIP registration SPI was successfully installed
using MOSIP Keycloak v1.2.0.1 as the source and Keycloak
26.7.4 as the target.

Keycloak 26 was deployed in a separate Kubernetes namespace,
retaining the previous Keycloak deployment for rollback.

After completing the PMS compatibility setup, updating
the applicable Keycloak configurations and restarting
the MOSIP application pods, the registered partner
successfully accessed the PMP portal.

The Partner Certificate page displayed the organization
details and Authentication Partner type.

The installation and revert procedures were successfully
validated for the tested implementation.

Complete direct role mapping inspection, PMS database
verification, testing of all approved partner types
and security validation before production adoption.

The configurable source version enhancement requires
validation when selecting other MOSIP Keycloak versions.

Disable the temporary automation client or revoke
its credentials after completing verification.

Keep the generated backups and credentials secure.

Do not publish environment-specific configurations,
passwords, client secrets or access tokens.

---

## 19. References

- [MOSIP Keycloak Repository](https://github.com/mosip/keycloak)
- [Original MOSIP Keycloak v1.2.0.1](https://github.com/mosip/keycloak/tree/v1.2.0.1)
- [MOSIP Keycloak Releases](https://github.com/mosip/keycloak/releases)
- [MOSIP Partner Management Services](https://github.com/mosip/partner-management-services)
- [MOSIP Configuration Repository](https://github.com/mosip/mosip-config)
- [Keycloak Server Developer Guide](https://www.keycloak.org/docs/latest/server_development/)
- [Keycloak Admin REST API](https://www.keycloak.org/docs-api/latest/rest-api/index.html)

---

## 20. Conclusion

This implementation provides an automated approach
to support MOSIP PMP registration with Keycloak 26.7.4.

All implementation files are created directly by following
the steps provided in this guide.

The original MOSIP Keycloak repository and source version
can be configured through environment.env.

The installer automatically:

- Clones the configured original MOSIP Keycloak repository.
- Inspects the original MOSIP registration SPI.
- Generates compatible Java SPI source code.
- Backs up existing Keycloak configuration.
- Builds and deploys the SPI JAR.
- Configures the User Profile.
- Configures the registration flow.
- Supports automatic assignment of approved partner roles.

After completing the PMS compatibility setup,
update the applicable MOSIP configurations,
restart the application pods and verify the PMP portal.

The implementation avoids Docker image rebuilds,
Helm chart source modifications, manual role assignment
and manual PMS database insertion.
