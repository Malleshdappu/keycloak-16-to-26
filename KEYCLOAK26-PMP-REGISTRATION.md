# MOSIP PMP Registration Automation with Keycloak 26.7.4

## 1. Overview

This guide provides a step-by-step procedure to automate
MOSIP Partner Management Portal (PMP) registration and
automatic partner role assignment using Keycloak 26.7.4.

The implementation adapts the original MOSIP registration
SPI to support the Keycloak 26 Quarkus architecture.

### Objectives

- Enable MOSIP partner registration.
- Automatically assign the corresponding partner role.
- Support existing PMS partner onboarding.
- Automatically configure Keycloak User Profile.
- Automatically configure Keycloak registration flow.
- Avoid manual role assignment.
- Avoid manual PMS database insertion.
- Avoid Docker image rebuild.
- Avoid Helm chart modifications.
- Provide backup and revert functionality.

### Supported Partner Types

| Partner Type | Keycloak Role |
|---|---|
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
    A[Prepare WSL Environment] --> B[Configure Keycloak API Access]
    B --> C[Configure Environment Variables]
    C --> D[Execute install.sh]
    D --> E[Clone Original MOSIP Repository]
    E --> F[Generate Java SPI and Maven Configuration]
    F --> G[Backup Existing Configuration]
    G --> H[Build and Deploy SPI]
    H --> I[Modify User Profile JSON]
    I --> J[Configure Registration Flow]
    J --> K[Partner Registration]
    K --> L[Automatic Role Assignment]
    L --> M[PMS Onboarding and Login]
```

### Compatibility

| Component | Version |
|---|---|
| Original MOSIP Keycloak | v1.2.0.1 |
| Target Keycloak | 26.7.4 |
| PMS Backend | 1.2.2.2 |
| Java | 21 |
| Deployment | Kubernetes |
| Workstation | Ubuntu WSL |

> This guide covers fresh SPI installation on an existing
> MOSIP environment running Keycloak 26.7.4.
>
> It does not install the complete MOSIP platform or
> migrate the Keycloak database.
>
> The revised installer requires live validation before
> production use.

---

## 2. Prepare the WSL Environment

### 2.1 Install Required Packages

Execution location: Ubuntu WSL terminal.

```bash
cd ~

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

Expected output:

```text
Java version: 21
Apache Maven 3.x.x
```

If kubectl is not installed, follow:

https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

### 2.2 Verify Kubernetes Access

Configure the kubeconfig provided by the Kubernetes
administrator.

```bash
export KUBECONFIG="$HOME/.kube/config"
```

Verify connectivity:

```bash
kubectl config current-context

kubectl get nodes

kubectl get sts -A
```

Identify the Keycloak namespace and StatefulSet.

Example:

```text
NAMESPACE    NAME       READY
keycloak26   keycloak   1/1
```

Ensure the correct Kubernetes environment is selected.

### 2.3 Create Working Directory

```bash
cd ~

mkdir -p mosip-keycloak26-registration

cd ~/mosip-keycloak26-registration
```

All implementation files will be maintained inside
this directory.

There is no requirement to manually clone the original
MOSIP Keycloak repository.

The installation script handles it automatically.

---

## 3. Configure Keycloak API Access

The installation script uses Keycloak Admin REST APIs
to perform the following operations:

- Download the existing User Profile JSON.
- Back up the existing realm configuration.
- Verify partner roles.
- Modify User Profile JSON.
- Duplicate the registration flow.
- Add the MOSIP SPI execution.
- Bind the new registration flow.

A temporary service account client is required to
perform these operations.

### 3.1 Create Keycloak Automation Client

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
|---|---|
| Client type | OpenID Connect |
| Client ID | mosip-registration-deployer |
| Name | MOSIP Registration Deployer |

Click Next.

Configure:

| Setting | Value |
|---|---|
| Client authentication | ON |
| Authorization | OFF |
| Standard flow | OFF |
| Direct access grants | OFF |
| Service accounts roles | ON |

Complete the client creation and click Save.

### 3.2 Assign Required Permissions

Open the newly created client:

```text
Clients
  → mosip-registration-deployer
  → Service account roles
```

Click:

```text
Assign role
```

In the role selection window:

1. Select Filter by clients.
2. Search for realm-management.
3. Select the manage-realm role.
4. Select the view-clients role.
5. Click Assign.

The assigned roles should include:

```text
realm-management    manage-realm
realm-management    view-clients
```

### Why These Permissions Are Required

| Permission | Purpose |
|---|---|
| manage-realm | Read and modify User Profile and authentication flows |
| view-clients | Verify the existing PMP client |

These are administrative permissions, not MOSIP
partner roles.

Do not assign AUTH_PARTNER, FTM_PROVIDER or other
partner roles to this automation client.

The permissions above are the proposed baseline for
the installer. Fine-grained administrative policies
may affect access in the target environment.

If an API returns HTTP 403, verify the applicable
permissions with the Keycloak administrator.

Do not assign realm-admin simply to bypass the error.

### 3.3 Obtain Client Secret

Navigate to:

```text
Clients
  → mosip-registration-deployer
  → Credentials
```

Copy the Client secret.

The installation script will request this secret
during execution.

Do not save the secret in README.md, environment.env
or GitHub.

### 3.4 Verify Existing Registration Policy

Navigate to:

```text
Realm settings → Login
```

Verify that User registration is enabled according
to the approved MOSIP registration policy.

The installer will not automatically enable public
self-registration.

Ensure the configured partner roles already exist
in the MOSIP realm.

> The automation client has administrative access.
> Disable it or revoke its credentials after completing
> installation and verification.

---

## 4. Configure Environment Details

Execution location: Ubuntu WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Create the environment configuration file:

```bash
cat > environment.env <<'EOF'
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
EOF
```

Edit the file:

```bash
nano environment.env
```

Update the environment-specific values.

### Environment Configuration Reference

| Variable | Description |
|---|---|
| KUBE_CONTEXT | Target Kubernetes context Name | command: kubectl config current-context |
| KEYCLOAK_NAMESPACE | Keycloak namespace |
| KEYCLOAK_STATEFULSET | Keycloak StatefulSet name |
| KEYCLOAK_CONTAINER | Keycloak container name |
| KEYCLOAK_VERSION | Target Keycloak version |
| KEYCLOAK_URL | External Keycloak URL including /auth |
| KEYCLOAK_REALM | MOSIP realm name |
| PMP_CLIENT_ID | Existing PMP client ID |
| ADMIN_CLIENT_ID | Temporary automation client |
| PMP_URL | Partner Management Portal URL |
| ALLOWED_PARTNER_ROLES | Approved partner roles |
| LANG_CODES | Supported MOSIP language codes |
| REGISTRATION_FLOW | New registration flow name |

Identify the Kubernetes context using:

```bash
kubectl config current-context
```

Identify the container name using:

```bash
kubectl get sts keycloak -n keycloak26 \
-o jsonpath='{.spec.template.spec.containers[*].name}'

echo
```

### Example Configuration

```bash
KEYCLOAK_NAMESPACE=keycloak26
KEYCLOAK_STATEFULSET=keycloak
KEYCLOAK_CONTAINER=keycloak

KEYCLOAK_URL=https://iam.dst-stage.mosip.net/auth
KEYCLOAK_REALM=mosip

PMP_CLIENT_ID=mosip-pms-client

PMP_URL=https://pmp.dst-stage.mosip.net
```

### Partner Type Configuration

The installer generates the partner type dropdown
from ALLOWED_PARTNER_ROLES.

For example:

```bash
ALLOWED_PARTNER_ROLES=AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER
```

When FTM Provider is selected, the SPI assigns:

```text
FTM_PROVIDER
```

When Authentication Partner is selected, the SPI assigns:

```text
AUTH_PARTNER
```

The same mechanism applies to the remaining approved
partner types.

Review all six roles before enabling them.

ABIS and SDK partner onboarding may require additional
administrative approval depending on the PMS version.

Save and exit nano:

```text
Ctrl + O
Enter
Ctrl + X
```

---

## 5. Create Common API Helper Script

Execution location: Ubuntu WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

The installer and revert script use the same Keycloak
Admin REST API helper.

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

read -rsp "Enter Keycloak deployment client secret: " SECRET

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
        | jq -er '.access_token')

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

This script obtains a fresh access token whenever
an Admin REST API operation is performed.

Do not execute common.sh separately.

It is automatically loaded by install.sh and revert.sh.

---

## 6. Create End-to-End Installation Script

Execution location: Ubuntu WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

### 6.1 What install.sh Performs

| Stage | Operation |
|---|---|
| 1 | Validate environment |
| 2 | Clone original MOSIP repository |
| 3 | Generate Java SPI source |
| 4 | Generate Maven configuration |
| 5 | Back up existing Keycloak configuration |
| 6 | Generate modified User Profile JSON |
| 7 | Build SPI JAR |
| 8 | Deploy SPI using ConfigMap |
| 9 | Configure registration flow |
| 10 | Apply User Profile JSON |
| 11 | Verify installation |

There is no requirement to manually create Java
source files or pom.xml.

The following script creates them automatically.

### 6.2 Create install.sh

Copy and execute the complete command below.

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

# -----------------------------------------
# Stage 1: Prepare directories
# -----------------------------------------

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
# Stage 2: Validate target environment
# -----------------------------------------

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

"${K[@]}" rollout status \
    sts/"$KEYCLOAK_STATEFULSET" \
    --timeout=120s

curl -fsS \
"$KEYCLOAK_URL/realms/$KEYCLOAK_REALM/.well-known/openid-configuration" \
| jq -e \
    --arg issuer "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM" \
    '.issuer == $issuer' >/dev/null

# -----------------------------------------
# Stage 3: Clone original MOSIP repository
# -----------------------------------------

echo "[2/10] Preparing original MOSIP source"

if [[ ! -d legacy-keycloak ]]; then

    git clone \
        --branch v1.2.0.1 \
        --single-branch \
        https://github.com/mosip/keycloak.git \
        legacy-keycloak

fi

[[ "$(git -C legacy-keycloak describe --tags --exact-match)" == "v1.2.0.1" ]]

git -C legacy-keycloak rev-parse HEAD \
    > "$B/legacy-commit.txt"

LEGACY_JAR=legacy-keycloak/keycloak-artemis/standalone/deployments/spi-keycloak.jar

test -s "$LEGACY_JAR"

javap \
    -classpath "$LEGACY_JAR" \
    -p -c \
    info.mosip.keycloak.provider.CustomRegistrationProfile \
    > "$B/original-spi.txt"

# -----------------------------------------
# Stage 4: Back up Keycloak configuration
# -----------------------------------------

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
# Stage 5: Generate Java SPI source
# -----------------------------------------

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

# Register the provider

cat > project/src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory <<'EOF'
info.mosip.keycloak.provider.CustomRegistrationProfile
EOF

# -----------------------------------------
# Stage 6: Generate Maven configuration
# -----------------------------------------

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
# Stage 7: Modify User Profile JSON
# -----------------------------------------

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

print("Modified User Profile JSON generated")

PY

python3 -m json.tool \
    "$B/user-profile-modified.json" >/dev/null

# -----------------------------------------
# Stage 8: Build SPI JAR
# -----------------------------------------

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

echo "=========================================="
echo "Target context: $KUBE_CONTEXT"
echo "Target namespace: $KEYCLOAK_NAMESPACE"
echo "Approved roles: $ALLOWED_PARTNER_ROLES"
echo "Backup directory: $B"
echo "=========================================="

diff -u \
    "$B/user-profile-original.json" \
    "$B/user-profile-modified.json" \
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
# Stage 9: Deploy SPI into Keycloak
# -----------------------------------------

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
# Stage 10: Configure registration flow
# -----------------------------------------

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

# Automatically identify Registration Form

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
        "registration-profile-action",
        "registration-password-action"
    } <= required:

        candidates.append(execution["alias"])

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
# Stage 11: Apply modified User Profile
# -----------------------------------------

echo "[9/10] Applying modified User Profile JSON"

api GET /users/profile \
    > "$B/user-profile-current.json"

diff -q \
    <(jq -S . "$B/user-profile-original.json") \
    <(jq -S . "$B/user-profile-current.json")

[[ "$(api GET "" | jq -r '.registrationFlow')" == "$OLD_FLOW" ]]

touch "$B/profile-change-attempted"

api PUT /users/profile \
    --data-binary @"$B/user-profile-modified.json"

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

# Bind new registration flow

touch "$B/flow-binding-attempted"

api PUT "" \
    --data "$(jq -n \
        --arg flow "$REGISTRATION_FLOW" \
        '{registrationFlow: $flow}')"

# -----------------------------------------
# Stage 12: Final technical verification
# -----------------------------------------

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
echo "Backup directory: $B"
echo "PMP URL: $PMP_URL"
echo "Complete functional registration testing."
echo "=========================================="

INSTALL
```

---

## 7. Create Revert Script

The revert script restores the Keycloak configuration
that existed before installing the custom SPI.

It uses the backups generated by install.sh.

### 7.1 What Gets Restored

| Component | Revert Operation |
|---|---|
| Registration flow | Restore original flow binding |
| User Profile JSON | Restore original JSON |
| Keycloak StatefulSet | Restore original pod template |
| SPI ConfigMap | Remove newly created ConfigMap |
| Custom registration flow | Remove newly created flow |

The revert script does not delete existing users,
partner roles or PMS database records.

It restores the previous Keycloak 26 configuration.

It does not downgrade Keycloak 26 to Keycloak 16.

### 7.2 Create revert.sh

Execution location: Ubuntu WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

```bash
cat > revert.sh <<'REVERT'
#!/usr/bin/env bash

set -Eeuo pipefail

cd "$(dirname "$0")"

source ./common.sh

echo "=========================================="
echo "MOSIP SPI Revert Procedure"
echo "=========================================="

test -s backup/active-installation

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

# Restore original registration flow and User Profile
# before removing the SPI provider.

if [[ -f "$B/flow-binding-attempted" ]]; then

    echo "Restoring original registration flow"

    api PUT "" \
        --data "$(jq -n \
            --arg flow "$OLD_FLOW" \
            '{registrationFlow: $flow}')"

fi

if [[ -f "$B/profile-change-attempted" ]]; then

    echo "Restoring original User Profile JSON"

    api PUT /users/profile \
        --data-binary @"$B/user-profile-original.json"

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

# Verify the ConfigMap is no longer referenced

"${K[@]}" get sts "$KEYCLOAK_STATEFULSET" -o json \
    | jq -e --arg cm "$CM" '
        all(
            .spec.template.spec.volumes[]?;
            (.configMap.name // "") != $cm
        )
    ' >/dev/null

# Remove newly created ConfigMap

if [[ -f "$B/configmap-created" ]]; then

    "${K[@]}" delete configmap "$CM" \
        --ignore-not-found

fi

# Verify original flow binding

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

### 7.3 Important Revert Information

If the Keycloak pod is unavailable, the Admin REST API
may also be unavailable.

In that situation, restore the original StatefulSet
first using the following recovery commands:

```bash
cd ~/mosip-keycloak26-registration

source environment.env

B=$(cat backup/active-installation)
```

Generate the original StatefulSet template patch:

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

Review the patch and confirm no unrelated deployment
changes have occurred.

Restore the original StatefulSet:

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

If a failed StatefulSet pod prevents rollback from
progressing, inspect the pod and follow the approved
Kubernetes StatefulSet recovery procedure.

After Keycloak becomes available, execute revert.sh
to complete the remaining restoration operations.

---

## 8. Execute Installation

Execution location: Ubuntu WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

### 8.1 Set Executable Permissions

```bash
chmod +x install.sh revert.sh common.sh
```

Validate script syntax:

```bash
for SCRIPT in common.sh install.sh revert.sh; do

    bash -n "$SCRIPT" || exit 1

done

echo "Script syntax validation passed"
```

### 8.2 Verify Required Files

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

These are the only files required before installation.

The installer automatically generates the remaining
files and directories.

### 8.3 Execute Installation Script

Before running the installer, ensure:

- Keycloak and PMS database backups are available.
- Keycloak uses supported non-optimized startup.
- No other provider uses the same provider ID.
- All configured partner roles are approved.
- A maintenance window is available.

Execute:

```bash
./install.sh
```

Enter the deployment client secret when prompted:

```text
Enter Keycloak deployment client secret:
```

Review the displayed environment and User Profile
JSON changes.

When prompted, enter:

```text
DEPLOY
```

The installer builds and deploys the SPI.

A single-replica Keycloak deployment will experience
temporary downtime during the rollout.

Review the registration flow configuration.

When prompted, enter:

```text
BIND
```

The installer applies the modified User Profile JSON
and activates the new registration flow.

### 8.4 Expected Installation Output

Illustrative successful output:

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

statefulset rolling update complete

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

Do not rerun install.sh blindly if installation fails.

Review the error and use revert.sh if changes were
already applied.

---

## 9. Understand the Generated User Profile JSON

The installer automatically downloads the complete
existing Keycloak User Profile JSON using the Admin API.

It preserves the existing configuration and adds the
required MOSIP attributes.

### 9.1 Locate Backup Files

```bash
cd ~/mosip-keycloak26-registration

B=$(cat backup/active-installation)

ls -lh "$B"
```

Important JSON files:

| File | Purpose |
|---|---|
| user-profile-original.json | Complete original User Profile backup |
| user-profile-modified.json | Original JSON with additional MOSIP attributes |
| user-profile-applied.json | Configuration returned by Keycloak after applying changes |
| realm-original.json | Original realm configuration |
| flows-original.json | Original authentication flow configuration |
| statefulset.json | Original Kubernetes StatefulSet configuration |

### 9.2 View Original User Profile

```bash
cat "$B/user-profile-original.json"
```

### 9.3 View Modified User Profile

```bash
cat "$B/user-profile-modified.json"
```

### 9.4 Compare Original and Modified JSON

```bash
diff -u \
"$B/user-profile-original.json" \
"$B/user-profile-modified.json"
```

The installer adds the following attributes:

| Attribute | Input Type |
|---|---|
| organizationName | Text |
| partnerType | Dropdown |
| address | Text |
| phoneNumber | Text |
| langCode | Dropdown |

Example of the generated partnerType attribute:

```json
{
  "name": "partnerType",
  "displayName": "Partner Type",
  "validations": {
    "options": {
      "options": [
        "AUTH_PARTNER",
        "CREDENTIAL_PARTNER",
        "DEVICE_PROVIDER",
        "FTM_PROVIDER",
        "ABIS_PARTNER",
        "SDK_PARTNER"
      ]
    }
  },
  "annotations": {
    "inputType": "select",
    "inputOptionLabels": {
      "AUTH_PARTNER": "Authentication Partner",
      "CREDENTIAL_PARTNER": "Credential Partner",
      "DEVICE_PROVIDER": "Device Provider",
      "FTM_PROVIDER": "FTM Provider",
      "ABIS_PARTNER": "ABIS Partner",
      "SDK_PARTNER": "SDK Partner"
    }
  },
  "permissions": {
    "view": ["admin", "user"],
    "edit": ["admin", "user"]
  },
  "multivalued": false
}
```

This is one attribute from the complete generated
User Profile JSON.

Do not manually replace the entire User Profile with
this example.

The installer applies the complete modified JSON
automatically.

The proposed validation rules and permissions must
be reviewed against the target MOSIP configuration.

Changing partnerType after registration must not
change authorization or grant additional roles.

---

## 10. Verify the Implementation

The installer already performs Kubernetes rollout,
JAR checksum, provider discovery, User Profile and
registration flow verification.

Only the following functional checks are required
after successful installation.

### 10.1 Verify Registration Page

Open the PMP portal in an Incognito window.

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

Verify that the approved partner types appear in the
Partner Type dropdown.

### 10.2 Register a Partner

Example:

```text
Username: mosip-ftm-test01
Organization Name: Test Organization
Partner Type: FTM Provider
Language: English
```

Complete the registration process using valid test
details.

Complete any policy group selection, consent or other
onboarding requirements applicable to the partner type.

### 10.3 Verify Automatic Role Assignment

Open the Keycloak Admin Console.

Navigate to:

```text
mosip
  → Users
  → mosip-ftm-test01
  → Role mapping
```

Expected role:

```text
FTM_PROVIDER
```

The role must be assigned automatically.

Do not add the role manually.

Repeat the test using Authentication Partner and
other approved partner types.

### 10.4 Verify PMS Database Registration

Execution location: pgAdmin.

Connect to the mosip_pms database.

Verify the partner table structure:

```sql
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'pms'
AND table_name = 'partner';
```

Query the registered partner using its actual partner
identifier:

```sql
SELECT *
FROM pms.partner
WHERE id = 'replace-with-actual-partner-id';
```

Expected result:

A partner record exists after successful PMS onboarding.

The partner identifier may differ from the Keycloak
username.

No manual database insertion is required.

### 10.5 Verify PMP Login

Logout from PMP.

Login using the newly registered partner credentials.

Verify that the partner can access the dashboard and
the functionality associated with the assigned role.

Expected final result:

```text
Partner registration       : PASSED
Automatic role assignment  : PASSED
PMS partner registration   : PASSED
PMP login                  : PASSED
Dashboard access           : PASSED
```

Record the actual result for each approved partner type.

Before production use, also verify existing users,
invalid partner types, password validation, CAPTCHA,
email verification and unrelated MOSIP applications.

---

## 11. Revert to Previous Configuration

If the new SPI implementation causes unexpected issues,
restore the previous configuration.

Execution location: Ubuntu WSL terminal.

```bash
cd ~/mosip-keycloak26-registration
```

Execute:

```bash
./revert.sh
```

Enter the Keycloak deployment client secret.

Review the target environment and backup directory.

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

statefulset rolling update complete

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

Verify that existing MOSIP applications can
authenticate successfully.

The original backup files are retained.

Users and PMS records created after installation
are not automatically removed.

If the automation client was disabled after installation,
an authorized administrator must re-enable it or restore
its approved access before executing revert.sh.

---

## 12. Publish to GitHub

### 12.1 Create .gitignore

```bash
cat > .gitignore <<'EOF'
environment.env
backup/
release/
project/
legacy-keycloak/
*.log
*.kubeconfig
.env
EOF
```

### 12.2 Create Environment Template

```bash
cp environment.env environment.env.example
```

Replace environment-specific values in the example
file with placeholders.

Do not include internal hostnames, passwords,
client secrets or Kubernetes credentials.

### 12.3 Repository Structure

The published repository contains only:

```text
mosip-keycloak26-registration/
│
├── README.md
├── environment.env.example
├── common.sh
├── install.sh
├── revert.sh
└── .gitignore
```

The following directories are automatically generated
during installation:

```text
legacy-keycloak/
project/
release/
backup/
```

### 12.4 Future Installation

For a new environment, clone the published repository:

```bash
git clone \
https://github.com/YOUR-ORG/mosip-keycloak26-registration.git
```

Navigate to the project directory:

```bash
cd mosip-keycloak26-registration
```

Prepare the environment configuration:

```bash
cp environment.env.example environment.env

nano environment.env
```

Complete the prerequisites and Keycloak API access
configuration described in this guide.

Execute:

```bash
chmod +x *.sh

./install.sh
```

To restore the previous configuration:

```bash
./revert.sh
```

No manual Java source creation, Maven configuration,
SPI compilation, User Profile modification or
registration flow creation is required.

---

## 13. References

### MOSIP

- https://github.com/mosip/keycloak
- https://github.com/mosip/keycloak/tree/v1.2.0.1
- https://github.com/mosip/partner-management-services
- https://github.com/mosip/mosip-config
- https://docs.mosip.io/

### Keycloak

- https://www.keycloak.org/docs/latest/server_development/
- https://www.keycloak.org/docs/latest/server_admin/
- https://www.keycloak.org/docs-api/latest/rest-api/index.html

### Kubernetes

- https://kubernetes.io/docs/concepts/configuration/configmap/
- https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/

---

## 14. Conclusion

This implementation provides an automated approach
for supporting MOSIP PMP partner registration with
Keycloak 26.7.4.

The installation script automatically generates the
required source code, builds the SPI, backs up existing
configuration, deploys the SPI and configures Keycloak.

The revert script restores the previous configuration
using the generated backups.

The implementation avoids Docker image rebuilds,
Helm chart modifications, manual partner role
assignment and manual PMS database insertion.

Complete functional, compatibility, security and
rollback testing before production adoption.
