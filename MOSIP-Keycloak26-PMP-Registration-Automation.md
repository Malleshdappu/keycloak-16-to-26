# MOSIP Partner Registration SPI for Keycloak 26.7.4

## 1. Overview

This guide describes the implementation of MOSIP PMP
self-registration with automatic partner role assignment
in Keycloak 26.7.4.

The legacy MOSIP Keycloak implementation uses a custom
registration SPI to assign partner roles during user
registration.

The legacy SPI requires adaptation to support the
Keycloak 26 Quarkus runtime and Jakarta APIs.

This implementation provides:

- MOSIP-specific registration fields.
- Automatic partner role assignment.
- Integration with existing MOSIP PMS onboarding.
- Maven-based SPI compilation.
- Automated Kubernetes deployment.
- Deployment verification.
- Backup and rollback procedures.

No Docker image rebuild or Helm chart modification is
required for the supported non-optimized Keycloak deployment.

> This is a proposed MOSIP-compatible extension.
> It is not an officially certified MOSIP release.
> Complete compatibility and security testing before
> production deployment.

---

## 2. Compatibility

| Component | Version |
|---|---|
| Legacy MOSIP Keycloak repository | v1.2.0.1 |
| Target Keycloak | 26.7.4 |
| PMS Backend | 1.2.2.2 |
| Java | 21 |
| Build Tool | Maven |
| Deployment Platform | Kubernetes |
| Workstation | Ubuntu / WSL |
| Keycloak Runtime | Quarkus |

The target environment must already have a functional
MOSIP realm, Keycloak deployment and PMS application.

---

## 3. Implementation Workflow

```mermaid
flowchart TD
    A[Prepare WSL Workstation] --> B[Clone MOSIP Keycloak Repository]
    B --> C[Inspect Legacy Registration SPI]
    C --> D[Create Keycloak 26 SPI Project]
    D --> E[Build SPI Using Maven]
    E --> F[Configure MOSIP User Profile]
    F --> G[Deploy SPI Using ConfigMap]
    G --> H[Configure Registration Flow]
    H --> I[Register Partner]
    I --> J[Automatic Role Assignment]
    J --> K[PMS Partner Registration]
    K --> L[PMP Dashboard Verification]
```

---

## 4. Prerequisites

### 4.1. Install Required Packages

**Execution location:** Ubuntu / WSL terminal

**Working directory:** Home directory

```bash
cd ~

sudo apt update

sudo apt install -y \
  git \
  curl \
  jq \
  unzip \
  zip \
  python3 \
  maven \
  openjdk-21-jdk \
  ca-certificates
```

Verify installed tools:

```bash
git --version

java -version

javac -version

mvn -version

jq --version

curl --version

kubectl version --client
```

Ensure Maven uses Java 21.

If kubectl is not installed, follow the official
Kubernetes installation documentation.

https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

### 4.2. Configure Kubernetes Access

**Execution location:** WSL terminal

```bash
mkdir -p ~/.kube
```

Place the authorized Kubernetes configuration file
in the appropriate location.

For example:

```bash
export KUBECONFIG="$HOME/.kube/config"
```

Verify cluster access:

```bash
kubectl config current-context

kubectl get nodes

kubectl get namespaces
```

Ensure the correct Kubernetes environment is selected
before performing any deployment operation.

---

## 5. Prepare the Workspace

**Execution location:** WSL terminal

**Working directory:** Home directory

```bash
cd ~

mkdir -p mosip-keycloak26

cd ~/mosip-keycloak26
```

All subsequent implementation files will be maintained
inside this workspace.

---

## 6. Clone the Original MOSIP Keycloak Repository

**Execution location:** WSL terminal

**Working directory:** ~/mosip-keycloak26

```bash
cd ~/mosip-keycloak26
```

Clone the official MOSIP Keycloak repository:

```bash
git clone \
  --branch v1.2.0.1 \
  --single-branch \
  https://github.com/mosip/keycloak.git \
  keycloak
```

Navigate to the repository:

```bash
cd ~/mosip-keycloak26/keycloak
```

Verify the repository version:

```bash
git remote -v

git describe --tags --exact-match

git rev-parse HEAD
```

Expected tag:

```text
v1.2.0.1
```

Record the commit ID for implementation traceability.

---

## 7. Analyze the Original MOSIP Registration SPI

### 7.1. Verify Original Registration Fields

**Execution location:** WSL terminal

**Working directory:** ~/mosip-keycloak26/keycloak

```bash
cd ~/mosip-keycloak26/keycloak
```

```bash
git grep -n 'user.attributes' \
  -- keycloak-artemis/theme/base/login/register.ftl
```

The legacy MOSIP registration theme uses custom
attributes with the user.attributes prefix.

Examples:

```text
user.attributes.organizationName
user.attributes.partnerType
user.attributes.address
user.attributes.phoneNumber
user.attributes.langCode
```

### 7.2. Verify Original Partner Types

```bash
git grep -nE \
'AUTH_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|CREDENTIAL_PARTNER|ABIS_PARTNER|SDK_PARTNER' \
-- keycloak-artemis/theme/base/login/register.ftl
```

The original registration theme contains the following
partner types:

| Partner Type | Keycloak Role |
|---|---|
| Authentication Partner | AUTH_PARTNER |
| Credential Partner | CREDENTIAL_PARTNER |
| Device Provider | DEVICE_PROVIDER |
| FTM Provider | FTM_PROVIDER |
| ABIS Partner | ABIS_PARTNER |
| SDK Partner | SDK_PARTNER |

The presence of a role in the legacy dropdown does not
automatically authorize public self-registration.

Verify the supported partner onboarding policy for
the deployed PMS release.

### 7.3. Locate the Original SPI JAR

```bash
cd ~/mosip-keycloak26/keycloak
```

```bash
find . -name 'spi-keycloak.jar'
```

Expected location:

```text
./keycloak-artemis/standalone/deployments/spi-keycloak.jar
```

Set the original JAR path:

```bash
OLD_JAR=keycloak-artemis/standalone/deployments/spi-keycloak.jar
```

Verify:

```bash
ls -lh "$OLD_JAR"

sha256sum "$OLD_JAR"

jar tf "$OLD_JAR"
```

### 7.4. Inspect the Original SPI Implementation

```bash
javap \
  -classpath "$OLD_JAR" \
  -p -c -s \
  info.mosip.keycloak.provider.CustomRegistrationProfile
```

The original role assignment mechanism performs
the equivalent of:

```java
String partnerType =
    form.getFirst("user.attributes.partnerType");

RoleModel role =
    context.getRealm().getRole(partnerType);

user.grantRole(role);
```

The new implementation preserves the role assignment
operation while adapting the registration field names
and APIs for Keycloak 26.

### 7.5. Compatibility Changes

| Legacy Implementation | Keycloak 26 Implementation |
|---|---|
| Java 8 | Java 21 |
| WildFly | Quarkus |
| javax.ws.rs | jakarta.ws.rs |
| user.attributes.partnerType | partnerType |
| Legacy registration theme | Declarative User Profile |
| Role from submitted form | Role from stored user attribute |
| standalone/deployments | /opt/keycloak/providers |
| Direct role lookup | Validated role allowlist |

The complete legacy validation behavior must be
reviewed before claiming full functional equivalence.

---

## 8. Create the Keycloak 26 SPI Project

**Execution location:** WSL terminal

**Working directory:** ~/mosip-keycloak26

```bash
cd ~/mosip-keycloak26

mkdir -p mosip-keycloak-registration-spi

cd mosip-keycloak-registration-spi
```

Create the required directories:

```bash
mkdir -p \
  src/main/java/info/mosip/keycloak/provider \
  src/main/resources/META-INF/services \
  config \
  deployment \
  backup \
  release \
  .github/workflows
```

Verify:

```bash
pwd

find . -type d
```

Expected project location:

```text
~/mosip-keycloak26/mosip-keycloak-registration-spi
```

---

## 9. Create the Java SPI Implementation

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

Create the Java source file:

```bash
cat > src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java <<'EOF'
package info.mosip.keycloak.provider;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;
import java.util.logging.Logger;

import jakarta.ws.rs.core.MultivaluedMap;

import org.keycloak.Config;
import org.keycloak.authentication.FormAction;
import org.keycloak.authentication.FormActionFactory;
import org.keycloak.authentication.FormContext;
import org.keycloak.authentication.ValidationContext;
import org.keycloak.forms.login.LoginFormsProvider;
import org.keycloak.models.AuthenticationExecutionModel;
import org.keycloak.models.KeycloakSession;
import org.keycloak.models.KeycloakSessionFactory;
import org.keycloak.models.RealmModel;
import org.keycloak.models.RoleModel;
import org.keycloak.models.UserModel;
import org.keycloak.models.utils.FormMessage;
import org.keycloak.provider.ProviderConfigProperty;

public class CustomRegistrationProfile
        implements FormAction, FormActionFactory {

    public static final String PROVIDER_ID =
            "mosip-partner-role-assignment";

    private static final Logger LOG =
            Logger.getLogger(
                CustomRegistrationProfile.class.getName()
            );

    private static final String PARTNER_TYPE =
            "partnerType";

    private static final Set<String> SUPPORTED_ROLES =
            Set.of(
                "AUTH_PARTNER",
                "CREDENTIAL_PARTNER",
                "DEVICE_PROVIDER",
                "FTM_PROVIDER",
                "ABIS_PARTNER",
                "SDK_PARTNER"
            );

    private Set<String> getAllowedRoles() {

        String configuredRoles =
                System.getenv("MOSIP_ALLOWED_PARTNER_ROLES");

        if (configuredRoles == null ||
                configuredRoles.isBlank()) {

            return Set.of();
        }

        return Arrays.stream(configuredRoles.split(","))
                .map(String::trim)
                .filter(SUPPORTED_ROLES::contains)
                .collect(Collectors.toUnmodifiableSet());
    }

    private boolean isPmpClient(FormContext context) {

        String clientId =
                System.getenv("MOSIP_PMP_CLIENT_ID");

        String realmName =
                System.getenv("MOSIP_REALM");

        if (clientId == null || clientId.isBlank() ||
                realmName == null || realmName.isBlank()) {

            return false;
        }

        return realmName.equals(
                    context.getRealm().getName()
                )
                &&
                clientId.equals(
                    context.getAuthenticationSession()
                           .getClient()
                           .getClientId()
                );
    }

    private void validateRequired(
            MultivaluedMap<String, String> form,
            List<FormMessage> errors,
            String field,
            String message) {

        String value = form.getFirst(field);

        if (value == null || value.isBlank()) {

            errors.add(
                new FormMessage(field, message)
            );
        }
    }

    @Override
    public void validate(ValidationContext context) {

        if (!isPmpClient(context)) {

            context.success();
            return;
        }

        MultivaluedMap<String, String> form =
                context.getHttpRequest()
                       .getDecodedFormParameters();

        List<FormMessage> errors =
                new ArrayList<>();

        validateRequired(
            form,
            errors,
            "organizationName",
            "Organization name is required"
        );

        validateRequired(
            form,
            errors,
            PARTNER_TYPE,
            "Partner type is required"
        );

        validateRequired(
            form,
            errors,
            "address",
            "Address is required"
        );

        validateRequired(
            form,
            errors,
            "phoneNumber",
            "Phone number is required"
        );

        validateRequired(
            form,
            errors,
            "langCode",
            "Language is required"
        );

        String partnerType =
                form.getFirst(PARTNER_TYPE);

        if (partnerType == null ||
                !getAllowedRoles().contains(partnerType) ||
                context.getRealm().getRole(partnerType)
                    == null) {

            errors.add(
                new FormMessage(
                    PARTNER_TYPE,
                    "Invalid or unsupported partner type"
                )
            );
        }

        if (!errors.isEmpty()) {

            LOG.warning(
                "MOSIP partner registration validation failed"
            );

            context.error("invalid_registration");

            context.validationError(form, errors);

            return;
        }

        context.success();
    }

    @Override
    public void success(FormContext context) {

        if (!isPmpClient(context)) {

            return;
        }

        UserModel user = context.getUser();

        if (user == null) {

            throw new IllegalStateException(
                "MOSIP registration user was not created"
            );
        }

        String partnerType =
                user.getFirstAttribute(PARTNER_TYPE);

        String submittedPartnerType =
                context.getHttpRequest()
                       .getDecodedFormParameters()
                       .getFirst(PARTNER_TYPE);

        if (partnerType == null ||
                !getAllowedRoles().contains(partnerType) ||
                !partnerType.equals(submittedPartnerType)) {

            throw new IllegalStateException(
                "Invalid MOSIP partner type"
            );
        }

        RoleModel role =
                context.getRealm().getRole(partnerType);

        if (role == null) {

            throw new IllegalStateException(
                "MOSIP partner role does not exist"
            );
        }

        user.grantRole(role);

        LOG.info(
            "MOSIP partner role assigned: " + partnerType
        );
    }

    @Override
    public String getId() {

        return PROVIDER_ID;
    }

    @Override
    public String getDisplayType() {

        return "MOSIP Partner Role Assignment";
    }

    @Override
    public String getHelpText() {

        return "Validates MOSIP partner registration "
                + "and assigns approved partner roles.";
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
    public FormAction create(KeycloakSession session) {

        return new CustomRegistrationProfile();
    }

    @Override
    public void buildPage(
            FormContext context,
            LoginFormsProvider form) {
    }

    @Override
    public boolean requiresUser() {

        return false;
    }

    @Override
    public boolean configuredFor(
            KeycloakSession session,
            RealmModel realm,
            UserModel user) {

        return true;
    }

    @Override
    public void setRequiredActions(
            KeycloakSession session,
            RealmModel realm,
            UserModel user) {
    }

    @Override
    public void init(Config.Scope config) {
    }

    @Override
    public void postInit(
            KeycloakSessionFactory factory) {
    }

    @Override
    public void close() {
    }
}
EOF
```

### 9.1. Implementation Behavior

The SPI:

- Applies only to the configured MOSIP realm.
- Applies only to the configured PMP client.
- Validates the required MOSIP registration fields.
- Restricts role assignment to explicitly approved roles.
- Verifies the role exists in Keycloak.
- Reads the stored partnerType attribute.
- Verifies the stored and submitted partner types match.
- Assigns the approved role automatically.
- Does not insert records directly into the PMS database.
- Does not replace native Keycloak password validation.

The SPI does not automatically assign administrator roles.

If no approved roles are configured, the targeted PMP
registration cannot pass partner role validation.

> This Java source is a proposed standardized implementation
> derived from the legacy behavior and the successful V2
> approach. It requires independent compilation, review
> and integration testing.

---

## 10. Register the SPI Provider

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

Create the provider registration file:

```bash
cat > src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory <<'EOF'
info.mosip.keycloak.provider.CustomRegistrationProfile
EOF
```

Verify:

```bash
cat src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory
```

Expected output:

```text
info.mosip.keycloak.provider.CustomRegistrationProfile
```

---

## 11. Create Maven Build Configuration

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

Create pom.xml:

```bash
cat > pom.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>

<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="
         http://maven.apache.org/POM/4.0.0
         https://maven.apache.org/xsd/maven-4.0.0.xsd">

    <modelVersion>4.0.0</modelVersion>

    <groupId>io.mosip.keycloak</groupId>
    <artifactId>mosip-keycloak-registration-spi</artifactId>
    <version>1.0.0-SNAPSHOT</version>
    <packaging>jar</packaging>

    <name>MOSIP Keycloak Registration SPI</name>

    <properties>
        <keycloak.version>26.7.4</keycloak.version>
        <maven.compiler.release>21</maven.compiler.release>
        <project.build.sourceEncoding>
            UTF-8
        </project.build.sourceEncoding>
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
EOF
```

Validate Maven configuration:

```bash
mvn validate
```

Maven downloads the required dependencies automatically.

There is no requirement to copy dependency JARs from
the running Keycloak pod.

---

## 12. Build the SPI JAR

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

Build:

```bash
mvn clean verify
```

Expected output:

```text
[INFO] BUILD SUCCESS
```

Verify generated JAR:

```bash
ls -lh target/*.jar
```

Expected filename:

```text
mosip-keycloak-registration-spi-1.0.0-SNAPSHOT.jar
```

Verify JAR contents:

```bash
jar tf \
target/mosip-keycloak-registration-spi-1.0.0-SNAPSHOT.jar
```

Expected entries include:

```text
META-INF/MANIFEST.MF
META-INF/services/org.keycloak.authentication.FormActionFactory
info/mosip/keycloak/provider/CustomRegistrationProfile.class
```

Do not proceed if the build fails.

A successful Maven build does not establish functional
compatibility unless actual tests are implemented and passed.

---

## 13. Create Automated Build Script

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > deployment/build.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT_DIR"

echo "Building MOSIP Keycloak Registration SPI..."

mvn --batch-mode clean verify

mkdir -p release

cp \
  target/mosip-keycloak-registration-spi-1.0.0-SNAPSHOT.jar \
  release/mosip-keycloak26-spi.jar

(
    cd release

    sha256sum mosip-keycloak26-spi.jar > SHA256SUMS

    sha256sum -c SHA256SUMS
)

echo "SPI BUILD COMPLETED"
EOF
```

Set executable permission:

```bash
chmod +x deployment/build.sh
```

Execute:

```bash
./deployment/build.sh
```

Expected output:

```text
[INFO] BUILD SUCCESS
mosip-keycloak26-spi.jar: OK
SPI BUILD COMPLETED
```

---

## 14. Configure Environment Variables

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

Create environment configuration:

```bash
cat > config/environment.env <<'EOF'
KEYCLOAK_NAMESPACE=keycloak26
KEYCLOAK_STATEFULSET=keycloak
KEYCLOAK_CONTAINER=keycloak
KEYCLOAK_VERSION=26.7.4
KEYCLOAK_REALM=mosip

KEYCLOAK_URL=https://iam.example.org/auth
PMP_URL=https://pmp.example.org
PMP_CLIENT_ID=mosip-pms-client

ALLOWED_PARTNER_ROLES=AUTH_PARTNER

SPI_CONFIGMAP=mosip-keycloak26-spi
SPI_JAR=release/mosip-keycloak26-spi.jar

REGISTRATION_FLOW=mosip-registration

PMS_NAMESPACE=pms
PMS_DEPLOYMENT=pms-partner

ADMIN_REALM=mosip
ADMIN_CLIENT_ID=mosip-registration-deployer

KUBE_CONTEXT=replace-with-approved-context
EOF
```

Update the actual environment values:

```bash
nano config/environment.env
```

Verify Kubernetes context:

```bash
kubectl config current-context
```

Update KUBE_CONTEXT with the approved context.

### Environment Parameters

| Parameter | Description |
|---|---|
| KEYCLOAK_NAMESPACE | Keycloak namespace |
| KEYCLOAK_STATEFULSET | Keycloak StatefulSet name |
| KEYCLOAK_CONTAINER | Keycloak container name |
| KEYCLOAK_VERSION | Target Keycloak version |
| KEYCLOAK_REALM | MOSIP realm |
| KEYCLOAK_URL | Keycloak external URL |
| PMP_URL | PMP application URL |
| PMP_CLIENT_ID | Actual PMP client ID |
| ALLOWED_PARTNER_ROLES | Approved self-registration roles |
| SPI_CONFIGMAP | SPI ConfigMap name |
| KUBE_CONTEXT | Approved Kubernetes context |

Authentication Partner is the initial enabled role
because this is the previously validated registration
scenario.

Additional roles must be approved and tested before
adding them to the allowlist.

Do not store passwords or client secrets in this file.

---

## 15. Create Automated Precheck Script

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > deployment/precheck.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT_DIR"

source config/environment.env

K=(kubectl --context "$KUBE_CONTEXT")

echo "Starting MOSIP SPI precheck..."

for cmd in kubectl jq curl sha256sum; do

    command -v "$cmd" >/dev/null || {
        echo "Missing command: $cmd"
        exit 1
    }

done

if [[ "$(kubectl config current-context)" != "$KUBE_CONTEXT" ]]; then

    echo "ERROR: Kubernetes context mismatch"

    exit 1

fi

"${K[@]}" get namespace "$KEYCLOAK_NAMESPACE"

STS=$("${K[@]}" get statefulset "$KEYCLOAK_STATEFULSET" \
    -n "$KEYCLOAK_NAMESPACE" -o json)

IMAGE=$(jq -er \
    --arg name "$KEYCLOAK_CONTAINER" \
    '.spec.template.spec.containers[]
     | select(.name == $name)
     | .image' <<< "$STS")

echo "Keycloak image: $IMAGE"

if [[ "$IMAGE" != *":${KEYCLOAK_VERSION}" ]]; then

    echo "ERROR: Keycloak version mismatch"

    exit 1

fi

if jq -e \
    --arg name "$KEYCLOAK_CONTAINER" \
    '.spec.template.spec.containers[]
     | select(.name == $name)
     | ((.command // []) + (.args // []))
     | any(contains("--optimized"))' \
    <<< "$STS" >/dev/null; then

    echo "ERROR: Optimized startup requires a different deployment procedure"

    exit 1

fi

jq -e '.spec.replicas > 0' <<< "$STS" >/dev/null

jq -e '
    (.spec.updateStrategy.type // "RollingUpdate")
        == "RollingUpdate"
    and
    (.spec.updateStrategy.rollingUpdate.partition // 0)
        == 0
' <<< "$STS" >/dev/null

"${K[@]}" rollout status \
    "statefulset/$KEYCLOAK_STATEFULSET" \
    -n "$KEYCLOAK_NAMESPACE" \
    --timeout=120s

(
    cd release

    sha256sum -c SHA256SUMS
)

ISSUER=$(curl -fsS \
    "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM/.well-known/openid-configuration" \
    | jq -er '.issuer')

[[ "$ISSUER" == "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM" ]]

"${K[@]}" get deployment "$PMS_DEPLOYMENT" \
    -n "$PMS_NAMESPACE"

echo "PRECHECK PASSED"
EOF
```

Execute:

```bash
chmod +x deployment/precheck.sh

./deployment/precheck.sh
```

Expected output:

```text
Keycloak image: quay.io/keycloak/keycloak:26.7.4
mosip-keycloak26-spi.jar: OK
PRECHECK PASSED
```

This script does not modify the Kubernetes cluster.

The operator must additionally verify the actual
Keycloak startup configuration, image digest, available
resources and maintenance window.

---

## 16. Configure MOSIP User Profile

Keycloak 26 supports declarative User Profile
configuration for custom registration attributes.

The following five attributes are required by the
MOSIP registration implementation:

| Attribute | Display Name |
|---|---|
| organizationName | Organization Name |
| partnerType | Partner Type |
| address | Address |
| phoneNumber | Phone Number |
| langCode | Language |

### 16.1. Back Up Existing User Profile

**Execution location:** Keycloak Admin Console

Navigate to:

Realm: mosip

Realm settings → User profile → JSON editor

Copy the complete existing JSON.

**Execution location:** WSL terminal

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi

umask 077

nano backup/user-profile-original.json
```

Paste the complete existing JSON and save.

Validate:

```bash
python3 -m json.tool \
  backup/user-profile-original.json >/dev/null \
  && echo "ORIGINAL JSON VALIDATION PASSED"
```

### 16.2. Create MOSIP Attribute Configuration

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

The following configuration contains only the five
additional MOSIP attributes.

It is not a complete Keycloak User Profile JSON.

The attribute names are based on the legacy MOSIP
registration form and previously successful Keycloak
26 registration.

The validation lengths, permissions and language
options below are proposed baseline settings.
Review them against the approved MOSIP configuration.

```bash
cat > config/mosip-registration-attributes.json <<'EOF'
[
  {
    "name": "organizationName",
    "displayName": "Organization Name",
    "validations": {
      "length": {
        "min": 1,
        "max": 255
      }
    },
    "annotations": {},
    "permissions": {
      "view": ["admin", "user"],
      "edit": ["admin", "user"]
    },
    "multivalued": false
  },
  {
    "name": "partnerType",
    "displayName": "Partner Type",
    "validations": {
      "options": {
        "options": [
          "AUTH_PARTNER"
        ]
      }
    },
    "annotations": {
      "inputType": "select",
      "inputOptionLabels": {
        "AUTH_PARTNER": "Authentication Partner"
      }
    },
    "permissions": {
      "view": ["admin", "user"],
      "edit": ["admin", "user"]
    },
    "multivalued": false
  },
  {
    "name": "address",
    "displayName": "Address",
    "validations": {
      "length": {
        "min": 1,
        "max": 500
      }
    },
    "annotations": {},
    "permissions": {
      "view": ["admin", "user"],
      "edit": ["admin", "user"]
    },
    "multivalued": false
  },
  {
    "name": "phoneNumber",
    "displayName": "Phone Number",
    "validations": {
      "length": {
        "min": 1,
        "max": 20
      }
    },
    "annotations": {},
    "permissions": {
      "view": ["admin", "user"],
      "edit": ["admin", "user"]
    },
    "multivalued": false
  },
  {
    "name": "langCode",
    "displayName": "Language",
    "validations": {
      "options": {
        "options": [
          "eng"
        ]
      }
    },
    "annotations": {
      "inputType": "select",
      "inputOptionLabels": {
        "eng": "English"
      }
    },
    "permissions": {
      "view": ["admin", "user"],
      "edit": ["admin", "user"]
    },
    "multivalued": false
  }
]
EOF
```

The custom SPI validates the required MOSIP fields
during PMP registration.

The attributes are not made mandatory for every realm
user, to avoid unnecessarily affecting other MOSIP
applications and existing users.

Review post-registration editing of partnerType.
Changing this attribute must never grant additional
roles or bypass PMS authorization.

### 16.3. Validate Additional Attributes

```bash
python3 -m json.tool \
config/mosip-registration-attributes.json >/dev/null
```

```bash
jq -r '.[].name' \
config/mosip-registration-attributes.json
```

Expected output:

```text
organizationName
partnerType
address
phoneNumber
langCode
```

### 16.4. Create Automated JSON Merge Script

```bash
cat > deployment/merge-user-profile.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT_DIR"

source config/environment.env

ORIGINAL="${1:-backup/user-profile-original.json}"

ADDITIONAL="config/mosip-registration-attributes.json"

OUTPUT="config/user-profile-final.json"

test -s "$ORIGINAL"

test -s "$ADDITIONAL"

jq -e '
    type == "object"
    and (.attributes | type == "array")
    and (
        [.attributes[].name] | length
    ) == (
        [.attributes[].name] | unique | length
    )
' "$ORIGINAL" >/dev/null

jq -e '
    type == "array"
    and (
        [.[].name] | sort
    ) == (
        [
            "organizationName",
            "partnerType",
            "address",
            "phoneNumber",
            "langCode"
        ] | sort
    )
' "$ADDITIONAL" >/dev/null

jq -e \
    --arg roles "$ALLOWED_PARTNER_ROLES" '
    (
        .[]
        | select(.name == "partnerType")
        | .validations.options.options
        | sort
    ) == (
        $roles | split(",") | sort
    )
' "$ADDITIONAL" >/dev/null

CONFLICTS=$(jq \
    --slurpfile extra "$ADDITIONAL" '
    [
        .attributes[]
        | . as $existing
        | $extra[0][]
        | select(
            .name == $existing.name
            and . != $existing
        )
        | .name
    ]
' "$ORIGINAL")

if [[ "$CONFLICTS" != "[]" ]]; then

    echo "ERROR: Existing attribute configuration conflict"

    echo "$CONFLICTS"

    exit 1

fi

jq --slurpfile extra "$ADDITIONAL" '
    (.attributes | map(.name)) as $existing
    |
    .attributes += (
        $extra[0]
        | map(
            select(
                .name as $name
                | ($existing | index($name)) == null
            )
        )
    )
' "$ORIGINAL" > "$OUTPUT"

python3 -m json.tool "$OUTPUT" >/dev/null

echo "USER PROFILE JSON GENERATED"

echo "Output: $OUTPUT"
EOF
```

Execute:

```bash
chmod +x deployment/merge-user-profile.sh

./deployment/merge-user-profile.sh
```

Expected output:

```text
USER PROFILE JSON GENERATED
Output: config/user-profile-final.json
```

Review the changes:

```bash
diff -u \
backup/user-profile-original.json \
config/user-profile-final.json
```

The diff should show only the additional MOSIP attributes.

The existing attributes, validations, permissions and
groups must remain unchanged.

### 16.5. Where the New Attributes Are Added

The new attributes are added inside the existing
attributes array.

Illustrative structure:

```json
{
  "attributes": [
    {
      "name": "username"
    },
    {
      "name": "email"
    },
    {
      "name": "firstName"
    },
    {
      "name": "lastName"
    },
    {
      "name": "organizationName"
    },
    {
      "name": "partnerType"
    },
    {
      "name": "address"
    },
    {
      "name": "phoneNumber"
    },
    {
      "name": "langCode"
    }
  ],
  "groups": []
}
```

The last five attributes are newly added.

The above JSON is a structural illustration only.
Do not paste it into Keycloak because it does not
contain the complete existing settings.

### 16.6. Apply User Profile Configuration

Display the generated complete JSON:

```bash
cat config/user-profile-final.json
```

Copy the complete output.

Navigate to:

Keycloak Admin Console
→ mosip
→ Realm settings
→ User profile
→ JSON editor

Replace the existing JSON with the generated complete
JSON and click Save.

No Keycloak restart is required.

The automated Admin REST API alternative is provided
in Section 20.

---

## 17. Create Automated SPI Deployment Script

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > deployment/deploy-spi.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT_DIR"

source config/environment.env

./deployment/precheck.sh

K=(kubectl --context "$KUBE_CONTEXT")

NS="$KEYCLOAK_NAMESPACE"

echo "Target context: $KUBE_CONTEXT"

echo "Target namespace: $NS"

read -rp "Type DEPLOY to continue: " CONFIRM

[[ "$CONFIRM" == "DEPLOY" ]] || exit 1

umask 077

BACKUP_DIR=$(mktemp -d "$ROOT_DIR/backup/deployment.XXXXXX")

"${K[@]}" get statefulset "$KEYCLOAK_STATEFULSET" \
    -n "$NS" -o json \
    > "$BACKUP_DIR/statefulset.json"

"${K[@]}" rollout history \
    "statefulset/$KEYCLOAK_STATEFULSET" \
    -n "$NS" \
    > "$BACKUP_DIR/rollout-history.txt"

CM=$("${K[@]}" get configmap "$SPI_CONFIGMAP" \
    -n "$NS" --ignore-not-found -o json)

if [[ -n "$CM" ]]; then

    printf '%s\n' "$CM" \
        > "$BACKUP_DIR/configmap.json"

    printf '%s\n' "$CM" \
        | jq -er '.binaryData["mosip-keycloak26-spi.jar"]' \
        | base64 -d \
        > "$BACKUP_DIR/previous-spi.jar"

    test -s "$BACKUP_DIR/previous-spi.jar"

fi

printf '%s\n' "$BACKUP_DIR" \
    > backup/latest-deployment.txt

HASH=$(sha256sum "$SPI_JAR" | awk '{print $1}')

PATCH=$(jq -n \
    --arg cm "$SPI_CONFIGMAP" \
    --arg container "$KEYCLOAK_CONTAINER" \
    --arg realm "$KEYCLOAK_REALM" \
    --arg client "$PMP_CLIENT_ID" \
    --arg roles "$ALLOWED_PARTNER_ROLES" \
    --arg hash "$HASH" '
{
  spec: {
    template: {
      metadata: {
        annotations: {
          "mosip.io/spi-sha256": $hash
        }
      },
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

printf '%s\n' "$PATCH" \
    > "$BACKUP_DIR/spi-patch.json"

"${K[@]}" patch statefulset "$KEYCLOAK_STATEFULSET" \
    -n "$NS" \
    --type=strategic \
    --patch "$PATCH" \
    --dry-run=server \
    -o name

"${K[@]}" create configmap "$SPI_CONFIGMAP" \
    -n "$NS" \
    --from-file=mosip-keycloak26-spi.jar="$SPI_JAR" \
    --dry-run=client \
    -o yaml \
    | "${K[@]}" apply -f -

"${K[@]}" patch statefulset "$KEYCLOAK_STATEFULSET" \
    -n "$NS" \
    --type=strategic \
    --patch "$PATCH"

"${K[@]}" rollout status \
    "statefulset/$KEYCLOAK_STATEFULSET" \
    -n "$NS" \
    --timeout=600s

echo "SPI DEPLOYMENT COMPLETED"

echo "Backup directory: $BACKUP_DIR"
EOF
```

Set permission:

```bash
chmod +x deployment/deploy-spi.sh
```

Validate syntax:

```bash
bash -n deployment/deploy-spi.sh
```

### 17.1. Verify Keycloak Deployment Before Installation

```bash
source config/environment.env
```

```bash
kubectl --context "$KUBE_CONTEXT" \
get statefulset "$KEYCLOAK_STATEFULSET" \
-n "$KEYCLOAK_NAMESPACE" -o json \
| jq '.spec.template.spec.containers[]
      | {name,image,command,args,volumeMounts}'
```

Ensure the deployment is compatible with provider
installation during standard Keycloak startup.

Inspect the existing providers directory:

```bash
kubectl --context "$KUBE_CONTEXT" \
exec -n "$KEYCLOAK_NAMESPACE" \
"${KEYCLOAK_STATEFULSET}-0" \
-c "$KEYCLOAK_CONTAINER" -- \
ls -lh /opt/keycloak/providers/
```

Do not proceed if another JAR already implements
the same provider ID.

The above pod name assumes the default StatefulSet
starting ordinal of zero.

### 17.2. Deploy the SPI

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
./deployment/deploy-spi.sh
```

Enter:

```text
DEPLOY
```

Expected output:

```text
PRECHECK PASSED
configmap/mosip-keycloak26-spi created
statefulset.apps/keycloak patched
SPI DEPLOYMENT COMPLETED
```

The script:

1. Performs pre-installation checks.
2. Backs up the StatefulSet.
3. Backs up any existing SPI ConfigMap.
4. Generates the Kubernetes patch.
5. Performs server-side dry-run validation.
6. Creates or updates the SPI ConfigMap.
7. Mounts the JAR into the Keycloak container.
8. Configures the required environment variables.
9. Waits for StatefulSet rollout completion.

A single-replica Keycloak deployment experiences
temporary downtime during the rollout.

---

## 18. Create Automated Verification Script

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > deployment/verify.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT_DIR"

source config/environment.env

K=(kubectl --context "$KUBE_CONTEXT")

NS="$KEYCLOAK_NAMESPACE"

LOCAL_HASH=$(sha256sum "$SPI_JAR" | awk '{print $1}')

CM_HASH=$("${K[@]}" get configmap "$SPI_CONFIGMAP" \
    -n "$NS" -o json \
    | jq -er '.binaryData["mosip-keycloak26-spi.jar"]' \
    | base64 -d \
    | sha256sum | awk '{print $1}')

[[ "$LOCAL_HASH" == "$CM_HASH" ]]

echo "ConfigMap checksum: PASSED"

"${K[@]}" rollout status \
    "statefulset/$KEYCLOAK_STATEFULSET" \
    -n "$NS" \
    --timeout=120s

STS=$("${K[@]}" get statefulset "$KEYCLOAK_STATEFULSET" \
    -n "$NS" -o json)

REPLICAS=$(jq -er '.spec.replicas' <<< "$STS")

START=$(jq -r '.spec.ordinals.start // 0' <<< "$STS")

[[ "$REPLICAS" -gt 0 ]]

for ((i=START; i<START+REPLICAS; i++)); do

    POD="${KEYCLOAK_STATEFULSET}-${i}"

    POD_HASH=$("${K[@]}" exec -n "$NS" "$POD" \
        -c "$KEYCLOAK_CONTAINER" -- \
        cat /opt/keycloak/providers/mosip-keycloak26-spi.jar \
        | sha256sum | awk '{print $1}')

    [[ "$LOCAL_HASH" == "$POD_HASH" ]]

    echo "$POD JAR checksum: PASSED"

    CLIENT=$("${K[@]}" exec -n "$NS" "$POD" \
        -c "$KEYCLOAK_CONTAINER" -- \
        printenv MOSIP_PMP_CLIENT_ID)

    [[ "$CLIENT" == "$PMP_CLIENT_ID" ]]

    REALM=$("${K[@]}" exec -n "$NS" "$POD" \
        -c "$KEYCLOAK_CONTAINER" -- \
        printenv MOSIP_REALM)

    [[ "$REALM" == "$KEYCLOAK_REALM" ]]

    ROLES=$("${K[@]}" exec -n "$NS" "$POD" \
        -c "$KEYCLOAK_CONTAINER" -- \
        printenv MOSIP_ALLOWED_PARTNER_ROLES)

    [[ "$ROLES" == "$ALLOWED_PARTNER_ROLES" ]]

    echo "$POD SPI configuration: PASSED"

done

ISSUER=$(curl -fsS \
    "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM/.well-known/openid-configuration" \
    | jq -er '.issuer')

[[ "$ISSUER" == "$KEYCLOAK_URL/realms/$KEYCLOAK_REALM" ]]

echo "Keycloak issuer: PASSED"

echo "SPI DEPLOYMENT VERIFICATION PASSED"
EOF
```

Execute:

```bash
chmod +x deployment/verify.sh

./deployment/verify.sh
```

Expected output:

```text
ConfigMap checksum: PASSED
keycloak-0 JAR checksum: PASSED
keycloak-0 SPI configuration: PASSED
Keycloak issuer: PASSED
SPI DEPLOYMENT VERIFICATION PASSED
```

### 18.1. Verify Provider Discovery

```bash
source config/environment.env
```

```bash
kubectl --context "$KUBE_CONTEXT" \
logs -n "$KEYCLOAK_NAMESPACE" \
"${KEYCLOAK_STATEFULSET}-0" \
-c "$KEYCLOAK_CONTAINER" \
| grep -Ei \
'mosip-partner-role-assignment|augmentation|exception|error'
```

Keycloak may report:

```text
KC-SERVICES0047:
mosip-partner-role-assignment is implementing
the internal SPI form-action.
```

This warning indicates the provider uses an internal
SPI that may change between Keycloak releases.

Verify provider availability through the Admin Console
or Admin REST API before configuring the registration flow.

---

## 19. Configure Registration Authentication Flow

**Execution location:** Keycloak Admin Console

This is the manual configuration method.

Alternatively, use the Admin REST API automation
described in Section 20.

### 19.1. Verify Realm Roles

Navigate to:

mosip → Realm roles

Verify that all approved partner roles exist.

For the initial implementation:

```text
AUTH_PARTNER
```

Do not create missing roles blindly. Verify the MOSIP
realm migration and role permissions first.

### 19.2. Verify PMP Client

Navigate to:

mosip → Clients → mosip-pms-client

Verify:

- Client is enabled.
- Existing authentication settings are preserved.
- Valid redirect URIs are restricted appropriately.
- Existing client scopes and protocol mappers are preserved.

Do not change the client authentication mechanism
unless required by the MOSIP deployment.

### 19.3. Duplicate Existing Registration Flow

Navigate to:

mosip → Authentication → Flows

Locate the currently bound registration flow.

Duplicate it with the name:

```text
mosip-registration
```

Do not modify or delete the original flow.

### 19.4. Add MOSIP SPI Execution

Open the new registration flow.

Inside the Registration Form subflow, select:

Add execution

Search for:

```text
MOSIP Partner Role Assignment
```

Add the execution.

Set the requirement to:

```text
Required
```

### 19.5. Verify Registration Flow Order

```text
mosip-registration
|
└── Registration Form
    |
    ├── Registration User Creation       REQUIRED
    ├── Profile Validation               REQUIRED
    ├── Password Validation              REQUIRED
    ├── Existing Security Executions     PRESERVED
    └── MOSIP Partner Role Assignment    REQUIRED
```

The custom SPI must execute after user creation
and native profile validation.

Preserve the existing CAPTCHA and security policy.

### 19.6. Bind the Registration Flow

Bind mosip-registration as the realm Registration flow.

Enable user registration only if permitted by the
existing MOSIP security policy.

No Keycloak restart is required.

---

## 20. Automate Keycloak Configuration Using Admin REST API

This section provides an alternative to manual
User Profile and registration flow configuration.

### 20.1. Prepare Automation Client

**Execution location:** Keycloak Admin Console

Create a dedicated confidential client:

```text
Client ID: mosip-registration-deployer
Client authentication: ON
Service accounts roles: ON
Standard flow: OFF
Direct access grants: OFF
```

Assign the minimum administrative permissions required
to read and modify User Profile and authentication flows.

The exact administrative permissions must be approved
by the environment administrator.

Do not use a permanent master administrator password
in deployment scripts.

### 20.2. Create Admin API Helper

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > deployment/admin-api.sh <<'EOF'
#!/usr/bin/env bash

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT_DIR"

source config/environment.env

ADMIN_API="$KEYCLOAK_URL/admin/realms/$KEYCLOAK_REALM"

get_admin_token() {

    TOKEN=$(curl -fsS \
        --max-time 30 \
        -X POST \
        "$KEYCLOAK_URL/realms/$ADMIN_REALM/protocol/openid-connect/token" \
        --data-urlencode "grant_type=client_credentials" \
        --data-urlencode "client_id=$ADMIN_CLIENT_ID" \
        --data-urlencode "client_secret@-" \
        <<< "$KC_CLIENT_SECRET" \
        | jq -er '.access_token')
}

api() {

    local method="$1"

    local path="$2"

    shift 2

    get_admin_token

    curl -fsS \
        --max-time 60 \
        -X "$method" \
        -H "Authorization: Bearer $TOKEN" \
        -H "Content-Type: application/json" \
        "$@" \
        "$ADMIN_API$path"
}

urlencode() {

    jq -rn --arg value "$1" '$value | @uri'
}
EOF
```

The helper obtains a fresh access token for each
Admin API operation.

For production, use an approved secret manager and
avoid exposing tokens in process arguments or logs.

### 20.3. Create Automated User Profile Configuration Script

```bash
cat > deployment/configure-user-profile.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/admin-api.sh"

if [[ -z "${KC_CLIENT_SECRET:-}" ]]; then

    read -rsp "Enter Keycloak deployment client secret: " \
        KC_CLIENT_SECRET

    echo

fi

trap 'unset KC_CLIENT_SECRET TOKEN' EXIT

umask 077

BACKUP_DIR=$(mktemp -d "$ROOT_DIR/backup/profile.XXXXXX")

api GET "/users/profile" \
    > "$BACKUP_DIR/user-profile.json"

./deployment/merge-user-profile.sh \
    "$BACKUP_DIR/user-profile.json"

diff -u \
    "$BACKUP_DIR/user-profile.json" \
    config/user-profile-final.json || {
        [[ "$?" -eq 1 ]] || exit 1
    }

read -rp "Type APPLY to update User Profile: " CONFIRM

[[ "$CONFIRM" == "APPLY" ]] || exit 1

api GET "/users/profile" \
    > "$BACKUP_DIR/current-user-profile.json"

diff -q \
    <(jq -S . "$BACKUP_DIR/user-profile.json") \
    <(jq -S . "$BACKUP_DIR/current-user-profile.json") \
    >/dev/null || {
        echo "ERROR: User Profile changed during deployment"
        exit 1
    }

api PUT "/users/profile" \
    --data-binary @config/user-profile-final.json

api GET "/users/profile" \
    > "$BACKUP_DIR/user-profile-after.json"

jq -e \
    --slurpfile expected config/user-profile-final.json '
    .attributes as $actual
    |
    all(
        $expected[0].attributes[];
        . as $attribute
        | any($actual[]; . == $attribute)
    )
' "$BACKUP_DIR/user-profile-after.json" >/dev/null

echo "USER PROFILE CONFIGURATION COMPLETED"

echo "Backup directory: $BACKUP_DIR"
EOF
```

Set permission:

```bash
chmod +x deployment/configure-user-profile.sh
```

Execute:

```bash
./deployment/configure-user-profile.sh
```

Enter the deployment client secret when prompted.

Review the JSON differences.

Enter:

```text
APPLY
```

Expected output:

```text
USER PROFILE JSON GENERATED
USER PROFILE CONFIGURATION COMPLETED
```

If Keycloak normalizes the JSON representation, the
strict verification may report a mismatch. Inspect
the returned configuration rather than blindly
reapplying the update.

### 20.4. Create Registration Flow Automation Script

```bash
cat > deployment/configure-registration-flow.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/admin-api.sh"

if [[ -z "${KC_CLIENT_SECRET:-}" ]]; then

    read -rsp "Enter Keycloak deployment client secret: " \
        KC_CLIENT_SECRET

    echo

fi

trap 'unset KC_CLIENT_SECRET TOKEN' EXIT

umask 077

BACKUP_DIR=$(mktemp -d "$ROOT_DIR/backup/flow.XXXXXX")

api GET "" > "$BACKUP_DIR/realm.json"

api GET "/authentication/flows" \
    > "$BACKUP_DIR/flows.json"

CURRENT_FLOW=$(jq -er '.registrationFlow' \
    "$BACKUP_DIR/realm.json")

PROVIDER_ID="mosip-partner-role-assignment"

FLOW_ENCODED=$(urlencode "$REGISTRATION_FLOW")

api GET "/authentication/form-action-providers" \
    | jq -e --arg provider "$PROVIDER_ID" '
        any(.[]; .id == $provider)
    ' >/dev/null

CLIENTS=$(api GET "/clients?clientId=$(urlencode "$PMP_CLIENT_ID")")

jq -e --arg client "$PMP_CLIENT_ID" '
    [
        .[]
        | select(.clientId == $client and .enabled == true)
    ] | length == 1
' <<< "$CLIENTS" >/dev/null

IFS=',' read -ra ROLES <<< "$ALLOWED_PARTNER_ROLES"

for ROLE in "${ROLES[@]}"; do

    case "$ROLE" in

        AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER)
            ;;

        *)
            echo "ERROR: Unsupported partner role: $ROLE"
            exit 1
            ;;

    esac

    api GET "/roles/$(urlencode "$ROLE")" \
        > "$BACKUP_DIR/role-$ROLE.json"

    jq -e '.composite == false' \
        "$BACKUP_DIR/role-$ROLE.json" >/dev/null

done

echo "Current registration flow: $CURRENT_FLOW"

echo "Target registration flow: $REGISTRATION_FLOW"

read -rp "Type CONFIGURE to continue: " CONFIRM

[[ "$CONFIRM" == "CONFIGURE" ]] || exit 1

if ! jq -e \
    --arg flow "$REGISTRATION_FLOW" '
    any(.[]; .alias == $flow)
' "$BACKUP_DIR/flows.json" >/dev/null; then

    CURRENT_ENCODED=$(urlencode "$CURRENT_FLOW")

    BODY=$(jq -n \
        --arg flow "$REGISTRATION_FLOW" \
        '{newName: $flow}')

    api POST \
        "/authentication/flows/$CURRENT_ENCODED/copy" \
        --data "$BODY"

fi

api GET \
    "/authentication/flows/$FLOW_ENCODED/executions" \
    > "$BACKUP_DIR/executions-before.json"

cat "$BACKUP_DIR/executions-before.json" \
    | jq '.[] | {
        id,
        alias,
        displayName,
        providerId,
        requirement,
        level,
        index
    }'

read -rp "Enter the Registration Form subflow alias: " \
    FORM_ALIAS

FORM_ENCODED=$(urlencode "$FORM_ALIAS")

api GET "/authentication/flows/$FORM_ENCODED/executions" \
    > "$BACKUP_DIR/form-executions.json"

jq -e '
    any(
        .[];
        .providerId == "registration-user-creation"
        and .requirement == "REQUIRED"
    )
' "$BACKUP_DIR/form-executions.json" >/dev/null

jq -e '
    any(
        .[];
        .providerId == "registration-profile-action"
        and .requirement == "REQUIRED"
    )
' "$BACKUP_DIR/form-executions.json" >/dev/null

jq -e '
    any(
        .[];
        .providerId == "registration-password-action"
        and .requirement == "REQUIRED"
    )
' "$BACKUP_DIR/form-executions.json" >/dev/null

COUNT=$(jq \
    --arg provider "$PROVIDER_ID" '
    [
        .[]
        | select(.providerId == $provider)
    ] | length
' "$BACKUP_DIR/executions-before.json")

if [[ "$COUNT" -eq 0 ]]; then

    api POST \
        "/authentication/flows/$FORM_ENCODED/executions/execution" \
        --data "$(jq -n \
            --arg provider "$PROVIDER_ID" \
            '{provider: $provider}')"

elif [[ "$COUNT" -ne 1 ]]; then

    echo "ERROR: Duplicate SPI executions"

    exit 1

fi

api GET "/authentication/flows/$FORM_ENCODED/executions" \
    > "$BACKUP_DIR/form-executions-after.json"

jq -e \
    --arg provider "$PROVIDER_ID" '
    [
        .[]
        | select(.providerId == $provider)
    ] | length == 1
' "$BACKUP_DIR/form-executions-after.json" >/dev/null

jq \
    --arg provider "$PROVIDER_ID" '
    .[]
    | select(.providerId == $provider)
    | .requirement = "REQUIRED"
' "$BACKUP_DIR/form-executions-after.json" \
    > "$BACKUP_DIR/spi-execution.json"

api PUT \
    "/authentication/flows/$FORM_ENCODED/executions" \
    --data-binary @"$BACKUP_DIR/spi-execution.json"

api GET \
    "/authentication/flows/$FLOW_ENCODED/executions" \
    > "$BACKUP_DIR/executions-after.json"

jq '.[] | {
    displayName,
    providerId,
    requirement,
    level,
    index
}' "$BACKUP_DIR/executions-after.json"

echo "Review execution order and all security executions."

echo "Confirm that the selected subflow belongs to the target flow."

read -rp "Type BIND to activate the registration flow: " CONFIRM

[[ "$CONFIRM" == "BIND" ]] || exit 1

BODY=$(jq -n \
    --arg flow "$REGISTRATION_FLOW" \
    '{registrationFlow: $flow}')

api PUT "" --data "$BODY"

api GET "" \
    | jq -e \
        --arg flow "$REGISTRATION_FLOW" '
        .registrationFlow == $flow
    ' >/dev/null

echo "REGISTRATION FLOW CONFIGURATION COMPLETED"

echo "Backup directory: $BACKUP_DIR"
EOF
```

Set permission:

```bash
chmod +x deployment/configure-registration-flow.sh
```

Execute:

```bash
./deployment/configure-registration-flow.sh
```

Enter the deployment client secret.

Enter:

```text
CONFIGURE
```

The script displays the available flow executions.

Enter the actual Registration Form subflow alias.

Review the final execution order.

Enter:

```text
BIND
```

Expected output:

```text
REGISTRATION FLOW CONFIGURATION COMPLETED
```

The script preserves the original registration flow
and does not automatically enable realm-wide
self-registration.

If the target flow is already active, review the
existing configuration before running this script.

The REST API automation must be validated against the
exact Keycloak version before unattended use.

---

## 21. Create Main Installation Script

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > install.sh <<'EOF'
#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$ROOT_DIR"

case "${1:-}" in

    --build)

        ./deployment/build.sh
        ;;

    --precheck)

        ./deployment/precheck.sh
        ;;

    --deploy)

        ./deployment/deploy-spi.sh

        ./deployment/verify.sh
        ;;

    --configure)

        ./deployment/configure-user-profile.sh

        ./deployment/configure-registration-flow.sh
        ;;

    --verify)

        ./deployment/verify.sh
        ;;

    --all)

        ./deployment/build.sh

        ./deployment/precheck.sh

        ./deployment/deploy-spi.sh

        ./deployment/verify.sh

        ./deployment/configure-user-profile.sh

        ./deployment/configure-registration-flow.sh

        ./deployment/verify.sh

        echo "MOSIP SPI TECHNICAL INSTALLATION COMPLETED"

        echo "Functional and security validation is still required."
        ;;

    *)

        echo "Usage:"

        echo "  ./install.sh --build"

        echo "  ./install.sh --precheck"

        echo "  ./install.sh --deploy"

        echo "  ./install.sh --configure"

        echo "  ./install.sh --verify"

        echo "  ./install.sh --all"

        exit 1
        ;;

esac
EOF
```

Set executable permissions:

```bash
chmod +x install.sh

chmod +x deployment/*.sh
```

Validate all shell scripts:

```bash
for SCRIPT in install.sh deployment/*.sh; do

    bash -n "$SCRIPT" || exit 1

done

echo "SHELL SYNTAX VALIDATION PASSED"
```

### 21.1. Installation Options

| Command | Purpose |
|---|---|
| ./install.sh --build | Compile SPI and generate checksum |
| ./install.sh --precheck | Verify environment compatibility |
| ./install.sh --deploy | Deploy SPI and verify Kubernetes |
| ./install.sh --configure | Configure User Profile and flow |
| ./install.sh --verify | Verify deployed SPI |
| ./install.sh --all | Execute all implementation stages |

### 21.2. Recommended First Installation

Execute each stage individually:

```bash
./install.sh --build
```

```bash
./install.sh --precheck
```

```bash
./install.sh --deploy
```

```bash
./install.sh --configure
```

```bash
./install.sh --verify
```

After individual stages have been tested successfully,
the combined installation command can be used:

```bash
./install.sh --all
```

The installer retains interactive approval checkpoints.

It is not a fully unattended production installer.

---

## 22. Verify MOSIP Backend Configuration

**Execution location:** WSL terminal

**Working directory:** Any directory

```bash
kubectl get configmap keycloak-host -A
```

Verify the Config Server configuration:

```bash
kubectl get configmap keycloak-host \
-n config-server -o yaml
```

Example expected configuration:

```yaml
data:
  keycloak-external-host: iam.example.org
  keycloak-internal-host: keycloak.keycloak26
  keycloak-internal-service-url: http://keycloak.keycloak26/auth/
  keycloak-internal-url: http://keycloak.keycloak26
```

The actual service name, namespace and context path
must match the deployed environment.

Verify Keycloak connectivity from PMS:

```bash
kubectl exec -n pms deployment/pms-partner -- \
curl -fsS \
http://keycloak.keycloak26/auth/realms/mosip/.well-known/openid-configuration
```

Expected result:

A valid OpenID Connect discovery JSON response.

Verify PMS pods and services:

```bash
kubectl get pods,svc,endpoints -n pms
```

No PMS property changes are required if the existing
Keycloak configuration is already correct.

---

## 23. Verify End-to-End Partner Registration

### 23.1. Open PMP Application

**Execution location:** Browser

Open the configured PMP URL in an Incognito window.

Click Register.

Verify the following fields:

| Field | Type |
|---|---|
| Username | Existing |
| Password | Existing |
| Confirm Password | Existing |
| Email | Existing |
| First Name | Existing |
| Last Name | Existing |
| Organization Name | MOSIP custom attribute |
| Partner Type | MOSIP custom attribute |
| Address | MOSIP custom attribute |
| Phone Number | MOSIP custom attribute |
| Language | MOSIP custom attribute |

### 23.2. Register Authentication Partner

Example test user:

```text
Username: mosip-spi-test01
Organization: Test Organization
Partner Type: Authentication Partner
Language: English
```

Provide valid test details and complete registration.

Complete policy group selection and consent wherever
required by the deployed PMS version.

### 23.3. Verify Automatic Role Assignment

**Execution location:** Keycloak Admin Console

Navigate to:

mosip → Users → mosip-spi-test01 → Role mapping

Expected role:

```text
AUTH_PARTNER
```

No manual role assignment should be required.

### 23.4. Verify PMS Database Registration

**Execution location:** pgAdmin Query Tool

**Database:** mosip_pms

Verify table structure:

```sql
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'pms'
AND table_name = 'partner'
ORDER BY ordinal_position;
```

If the partner identifier is stored in the id column
and corresponds to the registered username:

```sql
SELECT *
FROM pms.partner
WHERE id = 'mosip-spi-test01';
```

Expected result:

The registered partner record exists.

Do not insert or update partner records manually.

### 23.5. Verify PMS Logs

**Execution location:** WSL terminal

```bash
kubectl logs -n pms deployment/pms-partner \
--since=15m \
| grep -Ei \
'partners|user-consent|403|Access is denied|exception'
```

Investigate any authorization or registration errors.

### 23.6. Verify PMP Login

Logout and login using the registered credentials.

Expected Authentication Partner dashboard functionality:

- Partner Certificate
- Policies
- Authentication Services

Dashboard access does not replace MOSIP partner
approval, certificate or policy requirements.

---

## 24. Configure GitHub Actions

**Execution location:** WSL terminal

**Working directory:**
~/mosip-keycloak26/mosip-keycloak-registration-spi

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > .github/workflows/build.yml <<'EOF'
name: MOSIP Keycloak Registration SPI Build

on:
  push:
    branches:
      - main
      - develop
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

jobs:

  build:

    runs-on: ubuntu-latest

    steps:

      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Setup Java 21
        uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '21'
          cache: maven

      - name: Build SPI
        run: bash deployment/build.sh

      - name: Validate shell scripts
        run: |
          for script in install.sh deployment/*.sh; do
            bash -n "$script" || exit 1
          done

      - name: Upload SPI artifact
        uses: actions/upload-artifact@v4
        with:
          name: mosip-keycloak26-spi
          path: release/
EOF
```

GitHub Actions builds the SPI and uploads the artifact.

Production release pipelines should additionally
implement:

- Unit tests.
- Integration tests.
- Dependency vulnerability scanning.
- SBOM generation.
- Artifact signing.
- Approved action commit pinning.
- Versioned release publishing.

---

## 25. Create .gitignore

**Execution location:** WSL terminal

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
cat > .gitignore <<'EOF'
target/
backup/
release/
libs/
classes/
classes-*/
config/environment.env
config/user-profile-final.json
*.log
*.kubeconfig
kubeconfig
.env
EOF
```

Create a reusable environment template:

```bash
cp config/environment.env \
config/environment.env.example
```

Replace any environment-specific values in the
example file before committing it.

Never publish:

- Keycloak credentials.
- Client secrets.
- Access tokens.
- Kubernetes configuration files.
- Realm backups.
- User data.
- Database backups.

---

## 26. Final Repository Structure

```text
mosip-keycloak-registration-spi/
│
├── README.md
├── pom.xml
├── install.sh
├── .gitignore
│
├── src/
│   └── main/
│       ├── java/
│       │   └── info/mosip/keycloak/provider/
│       │       └── CustomRegistrationProfile.java
│       └── resources/
│           └── META-INF/services/
│               └── org.keycloak.authentication.FormActionFactory
│
├── config/
│   ├── environment.env.example
│   └── mosip-registration-attributes.json
│
├── deployment/
│   ├── build.sh
│   ├── precheck.sh
│   ├── merge-user-profile.sh
│   ├── deploy-spi.sh
│   ├── verify.sh
│   ├── admin-api.sh
│   ├── configure-user-profile.sh
│   └── configure-registration-flow.sh
│
└── .github/
    └── workflows/
        └── build.yml
```

The following directories are generated locally and
must not be committed:

```text
backup/
target/
release/
```

---

## 27. Rollback Procedure

Before installation, ensure that Keycloak and PMS
database backup and recovery procedures are available.

### 27.1. Restore Previous Registration Flow

**Execution location:** Keycloak Admin Console

Navigate to:

mosip → Authentication → Flows

Restore the previous Registration flow binding.

The original registration flow was preserved during
installation.

If necessary, disable the custom MOSIP execution.

### 27.2. Restore Original User Profile

**Execution location:** WSL terminal

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

For manual configuration:

```bash
cat backup/user-profile-original.json
```

For automated configuration, locate the appropriate
profile backup directory:

```bash
ls -ld backup/profile.*
```

Copy the complete original User Profile JSON into
the Keycloak Admin Console JSON editor.

Click Save.

### 27.3. Restore Previous StatefulSet

```bash
source config/environment.env
```

```bash
BACKUP_DIR=$(cat backup/latest-deployment.txt)

ls -lh "$BACKUP_DIR"
```

If an earlier SPI JAR exists, restore it first:

```bash
if [[ -s "$BACKUP_DIR/previous-spi.jar" ]]; then

    kubectl --context "$KUBE_CONTEXT" \
      create configmap "$SPI_CONFIGMAP" \
      -n "$KEYCLOAK_NAMESPACE" \
      --from-file=mosip-keycloak26-spi.jar="$BACKUP_DIR/previous-spi.jar" \
      --dry-run=client -o yaml \
      | kubectl --context "$KUBE_CONTEXT" apply -f -

fi
```

Generate a patch containing the original pod template:

```bash
jq '[
  {
    op: "replace",
    path: "/spec/template",
    value: .spec.template
  }
]' "$BACKUP_DIR/statefulset.json" \
> "$BACKUP_DIR/restore-template.json"
```

Review the patch and ensure no unrelated deployment
changes have occurred since the backup.

Restore the original template:

```bash
kubectl --context "$KUBE_CONTEXT" \
patch statefulset "$KEYCLOAK_STATEFULSET" \
-n "$KEYCLOAK_NAMESPACE" \
--type=json \
--patch-file "$BACKUP_DIR/restore-template.json"
```

Wait for rollout:

```bash
kubectl --context "$KUBE_CONTEXT" \
rollout status statefulset/"$KEYCLOAK_STATEFULSET" \
-n "$KEYCLOAK_NAMESPACE" \
--timeout=600s
```

If the SPI was newly installed and the restored
StatefulSet no longer references its ConfigMap,
remove the newly created ConfigMap after verification.

Verify existing MOSIP application authentication.

Do not automatically delete users or PMS records
created during the implementation.

---

## 28. Troubleshooting

| Issue | Possible Cause | Corrective Action |
|---|---|---|
| Maven build failure | Dependency or Java mismatch | Verify Java and Keycloak dependency versions |
| Provider not displayed | Missing service registration file | Verify JAR contents |
| Keycloak startup failure | Incompatible provider | Inspect logs and rollback |
| Registration fields missing | User Profile not configured | Verify complete JSON |
| Registration page reloads | Validation failure | Verify field names and submitted values |
| Role not assigned | SPI execution missing | Verify registration flow |
| Role not assigned | Client or realm mismatch | Verify SPI environment variables |
| Invalid partner type | Role not allowlisted | Review approved roles and dropdown values |
| PMP returns 403 | Missing role or token mapping | Verify user roles and client scopes |
| PMS registration fails | Policy group or backend issue | Verify PMS logs and onboarding requirements |
| Checksum mismatch | Incorrect mounted JAR | Verify ConfigMap and pod rollout |

---

## 29. Production Acceptance Checklist

### Build and Deployment

- [ ] Original MOSIP source version recorded.
- [ ] Complete legacy SPI behavior reviewed.
- [ ] Java implementation reviewed.
- [ ] Maven compilation successful.
- [ ] Unit and integration tests passed.
- [ ] SPI artifact signed and approved.
- [ ] User Profile JSON validated.
- [ ] Kubernetes precheck passed.
- [ ] Configuration and database backups verified.
- [ ] SPI deployment successful.
- [ ] All Keycloak replica checksums verified.
- [ ] Provider discovery verified.
- [ ] Registration flow verified.

### Functional Validation

- [ ] Authentication Partner registration successful.
- [ ] Automatic AUTH_PARTNER assignment.
- [ ] Automatic PMS partner registration.
- [ ] PMP login successful.
- [ ] Existing migrated user login successful.
- [ ] Additional approved partner types tested.
- [ ] PMS policy and certificate approval preserved.

### Security Validation

- [ ] Invalid partner type rejected.
- [ ] Administrator role injection rejected.
- [ ] Missing mandatory fields rejected.
- [ ] Duplicate username and email handled.
- [ ] Existing password policy preserved.
- [ ] CAPTCHA and email verification preserved.
- [ ] Unrelated MOSIP client registration unaffected.
- [ ] Post-registration attribute editing cannot escalate privileges.
- [ ] PMS authorization verified.
- [ ] Rollback tested successfully.

---

## 30. References

### MOSIP Repositories

- https://github.com/mosip/keycloak
- https://github.com/mosip/keycloak/tree/v1.2.0.1
- https://github.com/mosip/partner-management-services
- https://github.com/mosip/mosip-config
- https://github.com/mosip/mosip-infra

### MOSIP Documentation

- https://docs.mosip.io/
- https://docs.mosip.io/1.2.0/id-lifecycle-management/support-systems/partner-management-services/deploy/pms-configuration-guide

### Keycloak Documentation

- https://www.keycloak.org/docs/latest/server_development/
- https://www.keycloak.org/docs/latest/server_admin/
- https://www.keycloak.org/docs-api/latest/rest-api/index.html
- https://www.keycloak.org/server/configuration-provider

---

## 31. Conclusion

This implementation provides a repeatable approach
for adapting the legacy MOSIP partner registration
SPI to Keycloak 26.

The implementation uses Maven-based compilation,
declarative User Profile configuration, Kubernetes
deployment automation and Keycloak Admin REST APIs.

It preserves the existing MOSIP PMS registration
workflow and avoids manual partner role assignment
or direct PMS database modification.

Production adoption requires successful compatibility,
functional, operational and security validation.
