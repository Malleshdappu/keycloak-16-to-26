# MOSIP PMP Registration Automation with Keycloak 26.7.4

## Introduction

This document provides a step-by-step implementation guide for automating MOSIP Partner Management Portal (PMP) registration and automatic partner role assignment using Keycloak 26.7.4.

The implementation adapts the legacy MOSIP Keycloak registration SPI to support the new Keycloak Quarkus architecture.

The objective is to allow partners to register through the PMP portal, automatically receive the corresponding Keycloak role, complete PMS onboarding and log in to the PMP portal.

### Key Features

- Supports MOSIP partner registration fields.
- Supports six configurable MOSIP partner types.
- Automatically assigns the selected partner role.
- Automates SPI compilation using Maven.
- Automates Kubernetes deployment.
- Automates Keycloak User Profile configuration.
- Automates registration flow configuration.
- Provides backup and rollback procedures.
- No Docker image rebuild.
- No Helm chart modifications.
- No manual partner role assignment.
- No manual PMS database insertion.

> Note: This is a proposed MOSIP-compatible extension, not an official MOSIP release. Authentication Partner registration was successfully tested using the previous SPI implementation. The revised automation and remaining partner types require validation.

---

## 1. Understanding the Implementation

Before starting the implementation, understand the following components.

| Component | Description |
|---|---|
| PMP | Partner Management Portal used by partners for registration and login |
| PMS | Partner Management Service responsible for managing partner records |
| Keycloak | Identity and access management service |
| SPI | Service Provider Interface used to extend Keycloak functionality |
| Maven | Java build tool used to compile the SPI |
| JAR | Compiled Java extension loaded by Keycloak |
| ConfigMap | Kubernetes resource used to provide the SPI JAR to the Keycloak container |
| User Profile | Keycloak configuration defining registration fields |
| Registration Flow | Sequence of actions executed during user registration |
| Admin REST API | API used to automate Keycloak configuration |

### 1.1 Implementation Architecture

```mermaid
flowchart TD
    A[Partner Management Portal] --> B[Keycloak Registration Page]
    B --> C[Enter Registration Details]
    C --> D[Select Partner Type]
    D --> E[Keycloak Native Validation]
    E --> F[MOSIP Registration SPI]
    F --> G[Automatic Partner Role Assignment]
    G --> H[PMS Onboarding]
    H --> I[PMS Database]
    I --> J[PMP Dashboard]
```

### 1.2 Installation Workflow

```mermaid
flowchart TD
    A[Prepare WSL] --> B[Clone Original MOSIP Repository]
    B --> C[Create SPI Project]
    C --> D[Create Java Source]
    D --> E[Create Maven Configuration]
    E --> F[Configure Environment]
    F --> G[Prepare Keycloak API Access]
    G --> H[Execute install.sh]
    H --> I[Build and Deploy SPI]
    I --> J[Configure User Profile]
    J --> K[Configure Registration Flow]
    K --> L[Verify Partner Registration]
```

---

## 2. Prerequisites

### 2.1 Software and Environment Requirements

| Component | Requirement |
|---|---|
| Operating System | Ubuntu / WSL |
| Java | OpenJDK 21 |
| Maven | Maven 3.x |
| Keycloak | 26.7.4 |
| Legacy MOSIP Keycloak | v1.2.0.1 |
| PMS Backend | 1.2.2.2 |
| Kubernetes | Existing running cluster |
| kubectl | Configured cluster access |
| Keycloak Realm | Existing MOSIP realm |
| Keycloak Administrator | Authorized administrative access |
| PMP Portal | Existing working deployment |

### 2.2 Important Information

This guide considers a fresh installation of the MOSIP registration SPI.

The following components must already be available:

- Kubernetes cluster.
- Keycloak 26.7.4 deployment.
- MOSIP realm and partner roles.
- MOSIP PMS backend.
- Partner Management Portal.

This document does not cover the complete installation of MOSIP, Kubernetes or Keycloak database migration.

All terminal commands must be executed from the Ubuntu WSL terminal unless otherwise specified.

---

## 3. Prepare the WSL Environment

### 3.1 Install Required Packages

Execution location: Ubuntu WSL terminal.

Working directory: Home directory.

Open Ubuntu WSL and execute:

```bash
cd ~

sudo apt update

sudo apt install -y \
  git \
  curl \
  jq \
  python3 \
  maven \
  openjdk-21-jdk
```

These packages are required to download the source code, compile the SPI, process JSON and communicate with Keycloak APIs.

### 3.2 Verify Installed Packages

```bash
git --version

java -version

javac -version

mvn -version

jq --version

curl --version

kubectl version --client
```

Expected Java output:

```text
openjdk version "21..."
```

Expected Maven output:

```text
Apache Maven 3.x.x
Java version: 21...
```

Ensure Maven is using Java 21 before continuing.

If Java 21 is unavailable in your Ubuntu package repository, install an approved JDK 21 distribution.

If kubectl is not installed, follow:

https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

### 3.3 Configure Kubernetes Access

Create the Kubernetes configuration directory:

```bash
mkdir -p ~/.kube
```

Place the kubeconfig file provided by your Kubernetes administrator in:

```text
~/.kube/config
```

Configure permissions:

```bash
chmod 600 ~/.kube/config

export KUBECONFIG="$HOME/.kube/config"
```

Verify Kubernetes connectivity:

```bash
kubectl config current-context

kubectl get nodes

kubectl get namespaces
```

Expected result:

```text
NAME              STATUS
control-plane-1   Ready
agent-1           Ready
agent-2           Ready
agent-3           Ready
```

The actual node names depend on your environment.

Verify Keycloak:

```bash
kubectl get sts -n keycloak26

kubectl get pods -n keycloak26

kubectl get svc -n keycloak26
```

Expected StatefulSet output:

```text
NAME       READY
keycloak   1/1
```

Expected pod output:

```text
NAME         READY   STATUS
keycloak-0   1/1     Running
```

Record the Kubernetes context name. It will be required during environment configuration.

Do not proceed if the selected Kubernetes cluster is incorrect or Keycloak is unhealthy.

---

## 4. Clone the Original MOSIP Keycloak Repository

### 4.1 Create the Working Directory

Execution location: Ubuntu WSL terminal.

```bash
cd ~

mkdir -p mosip-keycloak26

cd ~/mosip-keycloak26
```

### 4.2 Clone the MOSIP Repository

If the MOSIP Keycloak repository is not available locally, clone it using the following command:

```bash
git clone \
  --branch v1.2.0.1 \
  --single-branch \
  https://github.com/mosip/keycloak.git
```

Navigate to the cloned repository:

```bash
cd ~/mosip-keycloak26/keycloak
```

Verify:

```bash
git remote -v

git describe --tags --exact-match

git rev-parse HEAD
```

Expected tag:

```text
v1.2.0.1
```

The original repository is used as a reference to understand the existing MOSIP registration implementation.

The new SPI will be developed in a separate directory. No modifications are required in the original MOSIP repository.

### 4.3 Verify the Original Registration Fields

Execute:

```bash
git grep -n 'user.attributes' \
  -- keycloak-artemis/theme/base/login/register.ftl
```

The original MOSIP registration page uses custom attributes such as:

```text
user.attributes.organizationName
user.attributes.partnerType
user.attributes.address
user.attributes.phoneNumber
user.attributes.langCode
```

Keycloak 26 declarative User Profile uses the corresponding attribute names without the legacy prefix.

| Legacy Keycloak | Keycloak 26 |
|---|---|
| user.attributes.organizationName | organizationName |
| user.attributes.partnerType | partnerType |
| user.attributes.address | address |
| user.attributes.phoneNumber | phoneNumber |
| user.attributes.langCode | langCode |

### 4.4 Verify Original MOSIP Partner Types

```bash
git grep -nE \
'AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER' \
-- keycloak-artemis/theme/base/login/register.ftl
```

The original registration theme contains the following partner types:

| Partner Type | Keycloak Role |
|---|---|
| Authentication Partner | AUTH_PARTNER |
| Credential Partner | CREDENTIAL_PARTNER |
| Device Provider | DEVICE_PROVIDER |
| FTM Provider | FTM_PROVIDER |
| ABIS Partner | ABIS_PARTNER |
| SDK Partner | SDK_PARTNER |

### 4.5 Verify the Original SPI JAR

```bash
find . -name 'spi-keycloak.jar'
```

Expected location:

```text
./keycloak-artemis/standalone/deployments/spi-keycloak.jar
```

Verify the JAR:

```bash
ls -lh \
keycloak-artemis/standalone/deployments/spi-keycloak.jar
```

Inspect the original registration provider:

```bash
javap \
  -p -c \
  -classpath keycloak-artemis/standalone/deployments/spi-keycloak.jar \
  info.mosip.keycloak.provider.CustomRegistrationProfile
```

The original SPI performs role assignment based on the selected partner type.

The equivalent logic is:

```java
String partnerType =
    form.getFirst("user.attributes.partnerType");

RoleModel role =
    context.getRealm().getRole(partnerType);

user.grantRole(role);
```

The legacy SPI cannot be directly reused with Keycloak 26 because of differences in Java APIs and the Keycloak runtime.

### 4.6 Compatibility Changes

| Legacy Implementation | New Implementation |
|---|---|
| WildFly | Quarkus |
| Java 8 | Java 21 |
| javax.ws.rs | jakarta.ws.rs |
| Legacy registration theme | Declarative User Profile |
| user.attributes.partnerType | partnerType |
| Legacy deployment directory | /opt/keycloak/providers |
| Direct role lookup | Validated partner role allowlist |

Do not deploy the original SPI JAR into Keycloak 26.

---

## 5. Create the New SPI Project

### 5.1 Create Project Directory

Execution location: Ubuntu WSL terminal.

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
  backup \
  release
```

Verify the working directory:

```bash
pwd
```

Expected location:

```text
/home/<username>/mosip-keycloak26/mosip-keycloak-registration-spi
```

### 5.2 Understand the Project Directories

| Directory | Purpose |
|---|---|
| src/main/java | Java SPI source code |
| src/main/resources | Keycloak provider registration metadata |
| config | Environment-specific configuration |
| backup | Existing configuration backups |
| release | Generated SPI JAR and checksum |
| target | Maven-generated build files |

The target directory will be created automatically during Maven compilation.

---

## 6. Create the Java SPI Implementation

Execution location: Ubuntu WSL terminal.

Working directory:

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

### 6.1 Create Java Source File

The following Java implementation is responsible for:

- Identifying the configured MOSIP realm.
- Identifying the PMP client.
- Validating MOSIP registration fields.
- Validating the selected partner type.
- Checking the approved partner role list.
- Verifying that the role exists in Keycloak.
- Automatically assigning the selected partner role.

Copy and execute the complete command below.

```bash
cat > src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java <<'JAVA'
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

    private static final Set<String> SUPPORTED = Set.of(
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
                "Invalid MOSIP registration role"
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
    public List<ProviderConfigProperty> getConfigProperties() {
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
```

### 6.2 Create Keycloak Provider Registration File

Keycloak requires a service registration file to identify and load the custom Java provider.

Execute:

```bash
cat > src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory <<'EOF'
info.mosip.keycloak.provider.CustomRegistrationProfile
EOF
```

Verify:

```bash
find src -type f
```

Expected output:

```text
src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory
```

Verify provider configuration:

```bash
cat src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory
```

Expected output:

```text
info.mosip.keycloak.provider.CustomRegistrationProfile
```

---

## 7. Create Maven Build Configuration

Execution location: Ubuntu WSL terminal.

Working directory:

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

Maven downloads the required Keycloak libraries and compiles the Java source into a JAR.

The Keycloak dependencies are marked as provided because the Keycloak runtime already supplies these libraries.

### 7.1 Create pom.xml

```bash
cat > pom.xml <<'XML'
<project xmlns="http://maven.apache.org/POM/4.0.0">

    <modelVersion>4.0.0</modelVersion>

    <groupId>io.mosip.keycloak</groupId>
    <artifactId>mosip-keycloak-registration-spi</artifactId>
    <version>1.0.0-SNAPSHOT</version>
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
            </plugin>
        </plugins>
    </build>

</project>
XML
```

Verify:

```bash
ls -lh pom.xml
```

> Note: Do not execute a separate Maven build command at this stage. The install.sh script will automatically compile the SPI and generate the JAR during installation.

---

## 8. Configure the Target Environment

Execution location: Ubuntu WSL terminal.

Working directory:

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

### 8.1 Create Environment Configuration Template

```bash
cat > config/environment.env.example <<'ENV'
KUBE_CONTEXT=replace-with-approved-context

NS=keycloak26
STS=keycloak
CONTAINER=keycloak

KC_URL=https://iam.example.org/auth
REALM=mosip

PMP_CLIENT=mosip-pms-client
ADMIN_CLIENT=mosip-registration-deployer

ALLOWED_PARTNER_ROLES=AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER

LANG_CODES=eng
ENV
```

Create the actual environment configuration:

```bash
cp config/environment.env.example \
   config/environment.env
```

Edit the configuration:

```bash
nano config/environment.env
```

### 8.2 Understand Environment Variables

| Variable | Description |
|---|---|
| KUBE_CONTEXT | Kubernetes context name |
| NS | Keycloak namespace |
| STS | Keycloak StatefulSet name |
| CONTAINER | Keycloak container name |
| KC_URL | Keycloak external URL |
| REALM | MOSIP realm name |
| PMP_CLIENT | PMP Keycloak client ID |
| ADMIN_CLIENT | Client used for installation automation |
| ALLOWED_PARTNER_ROLES | Approved partner registration roles |
| LANG_CODES | Supported MOSIP language codes |

### 8.3 Identify Kubernetes Context

```bash
kubectl config current-context
```

Copy the actual output into KUBE_CONTEXT.

### 8.4 Identify Keycloak Namespace and StatefulSet

```bash
kubectl get sts -A
```

Example output:

```text
NAMESPACE    NAME       READY
keycloak26   keycloak   1/1
```

Based on this example:

```bash
NS=keycloak26
STS=keycloak
```

### 8.5 Identify Keycloak Container Name

```bash
kubectl get sts keycloak -n keycloak26 \
-o jsonpath='{.spec.template.spec.containers[*].name}'

echo
```

Example output:

```text
keycloak
```

Based on this example:

```bash
CONTAINER=keycloak
```

### 8.6 Configure Keycloak URL

Replace the example URL with your actual Keycloak URL.

For example:

```bash
KC_URL=https://iam.dst-stage.mosip.net/auth
```

Do not include a trailing slash.

### 8.7 Configure Supported Partner Types

The SPI supports the following six partner types:

| Partner Type | Role |
|---|---|
| Authentication Partner | AUTH_PARTNER |
| Credential Partner | CREDENTIAL_PARTNER |
| Device Provider | DEVICE_PROVIDER |
| FTM Provider | FTM_PROVIDER |
| ABIS Partner | ABIS_PARTNER |
| SDK Partner | SDK_PARTNER |

The configuration contains all six supported partner roles:

```bash
ALLOWED_PARTNER_ROLES=AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER
```

The installer automatically generates the partner type dropdown based on this configuration.

For example, when a user selects FTM Provider during registration, the SPI assigns FTM_PROVIDER automatically.

No separate Java source modification or User Profile JSON modification is required for the initial installation.

Important:

- All configured roles must already exist in the MOSIP realm.
- Enable only partner types approved for self-registration.
- Verify the actual permissions of each role.
- ABIS and SDK onboarding may require administrator approval depending on the PMS release.
- The previous implementation was tested successfully with AUTH_PARTNER. Other partner types require end-to-end validation.

### 8.8 Configure Language Codes

```bash
LANG_CODES=eng
```

The installer uses this configuration to generate the language dropdown.

Use the language codes supported by your deployed MOSIP environment.

Save the environment configuration in nano:

```text
Ctrl + O
Enter
Ctrl + X
```

Verify:

```bash
cat config/environment.env
```

Do not store passwords or client secrets in this file.

---

## 9. Configure Keycloak API Access

Execution location: Keycloak Admin Console in the browser.

The installer needs authorized access to Keycloak to automatically configure the User Profile and registration flow.

For this purpose, create a dedicated temporary service account client.

This is a one-time prerequisite.

### 9.1 Open Keycloak Admin Console

Open your Keycloak administration URL and log in using an authorized administrator account.

Select the realm:

```text
mosip
```

### 9.2 Create Automation Client

Navigate to:

```text
Clients → Create client
```

Enter:

| Field | Value |
|---|---|
| Client type | OpenID Connect |
| Client ID | mosip-registration-deployer |
| Name | MOSIP Registration Deployer |

Click Next.

### 9.3 Configure Client Capabilities

Configure the following settings:

| Setting | Value |
|---|---|
| Client authentication | ON |
| Service accounts roles | ON |
| Standard flow | OFF |
| Direct access grants | OFF |

Complete the client creation and click Save.

### 9.4 Assign Service Account Permissions

Open the newly created client:

```text
Clients
  → mosip-registration-deployer
  → Service account roles
  → Assign role
```

Select:

```text
Filter by clients
```

Locate:

```text
realm-management
```

Assign the approved administrative permissions required for realm configuration and client lookup.

Typical permissions are:

```text
manage-realm
view-clients
```

Verify the required permissions with your Keycloak administrator.

The manage-realm permission is powerful. Use a temporary deployment client and revoke its credentials after successful installation.

### 9.5 Obtain Client Secret

Navigate to:

```text
Clients
  → mosip-registration-deployer
  → Credentials
```

Copy the Client secret securely.

The installation script will request this secret during execution.

Do not store it in GitHub, README.md or environment.env.

### 9.6 Verify Existing Registration Policy

Ensure that user registration is already enabled according to your approved MOSIP configuration.

The installer does not automatically enable public registration.

Before continuing, verify:

- Keycloak and PMS database backups are available.
- A maintenance window is approved.
- PMP client redirect URIs are appropriately restricted.
- The approved partner roles are safe for self-registration.
- Keycloak uses non-optimized startup.
- No existing provider uses the same SPI provider ID.

A single-replica Keycloak deployment will experience temporary downtime during the installation rollout.

---

## 10. Create the Automated Installation Script

Execution location: Ubuntu WSL terminal.

Working directory:

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

### 10.1 Understand the Installation Script

The install.sh script performs all required installation operations in the correct order.

| Stage | Operation |
|---|---|
| 1 | Read environment configuration |
| 2 | Verify Kubernetes context |
| 3 | Verify Keycloak version and deployment |
| 4 | Authenticate with Keycloak Admin REST API |
| 5 | Back up existing configuration |
| 6 | Verify approved partner roles |
| 7 | Generate User Profile attributes |
| 8 | Compile SPI using Maven |
| 9 | Generate JAR checksum |
| 10 | Create Kubernetes ConfigMap |
| 11 | Mount SPI JAR into Keycloak |
| 12 | Wait for Keycloak rollout |
| 13 | Verify deployed JAR |
| 14 | Verify SPI provider availability |
| 15 | Duplicate registration flow |
| 16 | Identify Registration Form subflow |
| 17 | Add MOSIP SPI execution |
| 18 | Set SPI execution to Required |
| 19 | Apply User Profile configuration |
| 20 | Bind registration flow |
| 21 | Verify final configuration |

You do not need to execute these operations separately.

The script supports a fresh SPI installation and stops if conflicting configuration already exists.

### 10.2 Create install.sh

Copy the complete script below, including the first cat command and the closing BASH line.

```bash
cat > install.sh <<'BASH'
#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(dirname "$0")"

source config/environment.env

K=(kubectl --context "$KUBE_CONTEXT" -n "$NS")

echo "=========================================="
echo "MOSIP Keycloak Registration SPI Installer"
echo "=========================================="

# Validate Kubernetes context

[[ $(kubectl config current-context) == "$KUBE_CONTEXT" ]]

# Create backup directory

B=$(mktemp -d "$PWD/backup/install.XXXXXX")

echo "Backup directory: $B"

# Read Keycloak client secret

read -rsp 'Deployment client secret: ' SECRET
echo

trap 'unset SECRET TOKEN' EXIT

API="$KC_URL/admin/realms/$REALM"

# URL encoding helper

enc() {
    jq -rn --arg x "$1" '$x|@uri'
}

# Keycloak Admin REST API helper

api() {

    local method=$1
    local path=$2

    shift 2

    TOKEN=$(printf '%s' "$SECRET" | curl -fsS \
        --max-time 30 \
        "$KC_URL/realms/$REALM/protocol/openid-connect/token" \
        --data-urlencode grant_type=client_credentials \
        --data-urlencode "client_id=$ADMIN_CLIENT" \
        --data-urlencode client_secret@- \
        | jq -er .access_token)

    printf 'Authorization: Bearer %s\n' "$TOKEN" \
        | curl -fsS \
        --max-time 60 \
        -X "$method" \
        -H @- \
        -H 'Content-Type: application/json' \
        "$@" \
        "$API$path"
}

# Validate Keycloak StatefulSet

echo "Validating Keycloak deployment..."

"${K[@]}" get sts "$STS" -o json > "$B/sts.json"

jq -e --arg c "$CONTAINER" '
    .spec.replicas > 0
    and
    (.spec.updateStrategy.type // "RollingUpdate") == "RollingUpdate"
    and
    (.spec.updateStrategy.rollingUpdate.partition // 0) == 0
    and
    any(
        .spec.template.spec.containers[];
        .name == $c
        and (.image | endswith(":26.7.4"))
        and (
            ((.args // []) + (.command // []))
            | all(contains("--optimized") | not)
        )
    )
' "$B/sts.json" >/dev/null

"${K[@]}" rollout status sts/"$STS" --timeout=120s

# Verify Keycloak issuer

curl -fsS \
"$KC_URL/realms/$REALM/.well-known/openid-configuration" \
| jq -e \
    --arg i "$KC_URL/realms/$REALM" \
    '.issuer == $i' >/dev/null

# Back up Keycloak configuration

echo "Backing up Keycloak configuration..."

api GET '' > "$B/realm.json"

jq -e '.registrationAllowed == true' \
    "$B/realm.json" >/dev/null || {
        echo "Self-registration is disabled."
        echo "Obtain approval before continuing."
        exit 1
    }

api GET /users/profile > "$B/profile.json"

api GET /authentication/flows > "$B/flows.json"

OLD=$(jq -er .registrationFlow "$B/realm.json")

FLOW=mosip-registration

# Ensure target flow does not already exist

jq -e --arg f "$FLOW" \
'all(.[]; .alias != $f)' \
"$B/flows.json" >/dev/null

# Verify PMP client

api GET "/clients?clientId=$(enc "$PMP_CLIENT")" \
| jq -e --arg c "$PMP_CLIENT" '
    [
        .[]
        | select(.clientId == $c and .enabled)
    ] | length == 1
' >/dev/null

# Verify configured partner roles

echo "Validating MOSIP partner roles..."

IFS=, read -ra roles <<< "$ALLOWED_PARTNER_ROLES"

for role in "${roles[@]}"; do

    case "$role" in

        AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER)
            ;;

        *)
            echo "Unsupported role: $role"
            exit 1
            ;;

    esac

    api GET "/roles/$(enc "$role")" \
        | jq -e '.composite == false' >/dev/null

    echo "Role verified: $role"

done

# Generate MOSIP User Profile configuration

echo "Generating MOSIP User Profile..."

python3 - \
    "$B/profile.json" \
    "$B/profile-new.json" \
    "$ALLOWED_PARTNER_ROLES" \
    "$LANG_CODES" <<'PY'

import json
import sys

p = json.load(open(sys.argv[1]))

roles = sys.argv[3].split(',')
langs = sys.argv[4].split(',')

assert roles and all(roles)
assert len(set(roles)) == len(roles)
assert all(langs)

labels = dict(
    AUTH_PARTNER='Authentication Partner',
    CREDENTIAL_PARTNER='Credential Partner',
    DEVICE_PROVIDER='Device Provider',
    FTM_PROVIDER='FTM Provider',
    ABIS_PARTNER='ABIS Partner',
    SDK_PARTNER='SDK Partner'
)

attrs = p['attributes']

names = [a['name'] for a in attrs]

assert len(names) == len(set(names))

fields = [
    ('organizationName', 'Organization Name', 255, None),
    ('partnerType', 'Partner Type', None, roles),
    ('address', 'Address', 500, None),
    ('phoneNumber', 'Phone Number', 20, None),
    ('langCode', 'Language', None, langs)
]

for name, label, maxlen, options in fields:

    a = dict(
        name=name,
        displayName=label,

        validations={
            'options': {
                'options': options
            }
        } if options else {
            'length': {
                'min': 1,
                'max': maxlen
            }
        },

        annotations={
            'inputType': 'select',
            'inputOptionLabels': {
                v: labels.get(v, v)
                for v in options
            }
        } if options else {},

        permissions={
            'view': ['admin', 'user'],
            'edit': ['admin', 'user']
        },

        multivalued=False
    )

    if name in names:

        if next(
            x for x in attrs if x['name'] == name
        ) != a:

            raise SystemExit(
                'Existing attribute conflict: ' + name
            )

    else:

        attrs.append(a)

json.dump(
    p,
    open(sys.argv[2], 'w'),
    indent=2
)

PY

# Build SPI using Maven

echo "Building SPI using Maven..."

mvn --batch-mode clean verify

cp \
target/mosip-keycloak-registration-spi-1.0.0-SNAPSHOT.jar \
release/mosip-keycloak26-spi.jar

# Generate and verify checksum

(
    cd release

    sha256sum mosip-keycloak26-spi.jar > SHA256SUMS

    sha256sum -c SHA256SUMS
)

HASH=$(sha256sum release/mosip-keycloak26-spi.jar \
    | cut -d' ' -f1)

CM="mosip-spi-${HASH:0:16}"

# Verify versioned ConfigMap does not already exist

[[ -z $("${K[@]}" get cm "$CM" \
    --ignore-not-found -o name) ]]

"${K[@]}" get pods

printf 'Target: %s / %s; roles: %s\n' \
    "$KUBE_CONTEXT" \
    "$NS" \
    "$ALLOWED_PARTNER_ROLES"

# Review User Profile changes

diff -u "$B/profile.json" "$B/profile-new.json" \
    || [[ $? == 1 ]]

read -rp \
'Confirm approved roles, backups and maintenance window. Type DEPLOY: ' OK

[[ $OK == DEPLOY ]]

# Create versioned SPI ConfigMap

echo "Creating SPI ConfigMap..."

"${K[@]}" create cm "$CM" \
    --from-file=mosip-keycloak26-spi.jar=release/mosip-keycloak26-spi.jar

printf '%s\n' "$CM" > "$B/configmap-name"

# Generate StatefulSet patch

PATCH=$(jq -n \
    --arg cm "$CM" \
    --arg c "$CONTAINER" \
    --arg realm "$REALM" \
    --arg client "$PMP_CLIENT" \
    --arg roles "$ALLOWED_PARTNER_ROLES" '
{
    spec: {
        template: {
            spec: {
                volumes: [
                    {
                        name: "mosip-keycloak26-spi",
                        configMap: {
                            name: $cm
                        }
                    }
                ],
                containers: [
                    {
                        name: $c,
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
                        volumeMounts: [
                            {
                                name: "mosip-keycloak26-spi",
                                mountPath: "/opt/keycloak/providers/mosip-keycloak26-spi.jar",
                                subPath: "mosip-keycloak26-spi.jar",
                                readOnly: true
                            }
                        ]
                    }
                ]
            }
        }
    }
}')

# Validate Kubernetes patch

"${K[@]}" patch sts "$STS" \
    --type=strategic \
    -p "$PATCH" \
    --dry-run=server

# Deploy SPI

echo "Deploying SPI into Keycloak..."

"${K[@]}" patch sts "$STS" \
    --type=strategic \
    -p "$PATCH"

# Wait for Keycloak rollout

"${K[@]}" rollout status sts/"$STS" \
    --timeout=600s

# Verify mounted SPI JAR

echo "Verifying deployed SPI JAR..."

START=$(jq -r '.spec.ordinals.start // 0' "$B/sts.json")

N=$(jq -r .spec.replicas "$B/sts.json")

for ((i=START; i<START+N; i++)); do

    POD_HASH=$("${K[@]}" exec "$STS-$i" \
        -c "$CONTAINER" -- \
        cat /opt/keycloak/providers/mosip-keycloak26-spi.jar \
        | sha256sum | cut -d' ' -f1)

    [[ "$POD_HASH" == "$HASH" ]]

    echo "$STS-$i SPI checksum verified"

done

# Verify provider availability

api GET /authentication/form-action-providers \
| jq -e '
    any(.[]; .id == "mosip-partner-role-assignment")
' >/dev/null

# Duplicate existing registration flow

echo "Configuring registration flow..."

api POST \
"/authentication/flows/$(enc "$OLD")/copy" \
--data "$(jq -n --arg f "$FLOW" '{newName:$f}')"

F="/authentication/flows/$(enc "$FLOW")/executions"

api GET "$F" > "$B/executions.json"

# Automatically identify Registration Form subflow

FORM=$(python3 - "$B/executions.json" <<'PY'

import json
import sys

x = json.load(open(sys.argv[1]))

candidates = []

for i, e in enumerate(x):

    if not e.get('authenticationFlow'):
        continue

    level = e['level']

    children = []

    for a in x[i+1:]:

        if a['level'] <= level:
            break

        if a['level'] == level + 1:
            children.append(a)

    required = {
        a.get('providerId')
        for a in children
        if a.get('requirement') == 'REQUIRED'
    }

    if {
        'registration-user-creation',
        'registration-profile-action',
        'registration-password-action'
    } <= required:

        candidates.append(e['alias'])

assert len(candidates) == 1, \
    'Cannot uniquely identify native registration form'

print(candidates[0])

PY
)

echo "Registration Form identified: $FORM"

P="/authentication/flows/$(enc "$FORM")/executions"

# Add MOSIP role assignment execution

api POST "$P/execution" \
    --data '{"provider":"mosip-partner-role-assignment"}'

# Set MOSIP execution to REQUIRED

api GET "$P" \
| jq -e '
    [
        .[]
        | select(.providerId == "mosip-partner-role-assignment")
    ]
    | if length == 1
      then .[0] | .requirement = "REQUIRED"
      else error("Unexpected SPI count")
      end
' > "$B/execution.json"

api PUT "$P" \
    --data-binary @"$B/execution.json"

# Verify registration flow

api GET "$F" > "$B/executions-after.json"

jq -e '
    any(
        .[];
        .providerId == "mosip-partner-role-assignment"
        and .requirement == "REQUIRED"
    )
' "$B/executions-after.json" >/dev/null

jq '.[] | {
    displayName,
    providerId,
    requirement,
    level,
    index
}' "$B/executions-after.json"

# Confirm registration flow configuration

read -rp \
'Verify native validation, SPI order and security executions are preserved. Type BIND: ' OK

[[ $OK == BIND ]]

# Verify no concurrent User Profile changes

api GET /users/profile > "$B/profile-current.json"

diff -q \
    <(jq -S . "$B/profile.json") \
    <(jq -S . "$B/profile-current.json")

[[ $(api GET '' | jq -r .registrationFlow) == "$OLD" ]]

# Apply MOSIP User Profile configuration

echo "Applying MOSIP User Profile..."

api PUT /users/profile \
    --data-binary @"$B/profile-new.json"

api GET /users/profile > "$B/profile-after.json"

jq -e \
    --slurpfile p "$B/profile-new.json" '
    .attributes as $a
    |
    all(
        $p[0].attributes[];
        . as $v
        | any($a[]; . == $v)
    )
' "$B/profile-after.json" >/dev/null

# Bind new registration flow

echo "Binding MOSIP registration flow..."

api PUT '' \
    --data "$(jq -n \
        --arg f "$FLOW" \
        '{registrationFlow:$f}')"

# Verify active registration flow

api GET '' \
| jq -e \
    --arg f "$FLOW" \
    '.registrationFlow == $f' >/dev/null

echo "=========================================="
echo "TECHNICAL INSTALLATION PASSED"
echo "Functional testing required"
echo "Backup: $B"
echo "=========================================="

BASH
```

### 10.3 Set Executable Permission

```bash
chmod +x install.sh
```

### 10.4 Validate Script Syntax

```bash
bash -n install.sh && echo "Script syntax validation passed"
```

Expected output:

```text
Script syntax validation passed
```

This command validates Bash syntax only.

It does not build the SPI or modify Kubernetes.

---

## 11. Execute the Automated Installation

Execution location: Ubuntu WSL terminal.

Working directory:

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

### 11.1 Verify Required Files

```bash
ls -lh install.sh pom.xml config/environment.env

find src -type f
```

Ensure all required files are available before proceeding.

### 11.2 Execute Installation

```bash
./install.sh
```

The installer prompts for the Keycloak deployment client secret.

```text
Deployment client secret:
```

Paste the client secret obtained in Step 9.

The secret will not be displayed on the terminal.

### 11.3 Approve Deployment

The installer verifies the environment, checks the configured partner roles, generates the User Profile configuration and compiles the SPI.

Review the displayed changes.

When prompted:

```text
Confirm approved roles, backups and maintenance window. Type DEPLOY:
```

Enter:

```text
DEPLOY
```

The installer will create the ConfigMap, mount the SPI JAR and perform the Keycloak StatefulSet rollout.

### 11.4 Approve Registration Flow

The installer automatically creates the new registration flow and adds the MOSIP SPI execution.

Review the displayed execution order.

The registration form must preserve the existing native validation and security executions.

When prompted:

```text
Verify native validation, SPI order and security executions are preserved. Type BIND:
```

Enter:

```text
BIND
```

The installer applies the User Profile configuration and activates the new registration flow.

### 11.5 Expected Installation Output

The following is an illustrative successful installation output.

```text
==========================================
MOSIP Keycloak Registration SPI Installer
==========================================

Validating Keycloak deployment...

Backing up Keycloak configuration...

Validating MOSIP partner roles...

Role verified: AUTH_PARTNER
Role verified: CREDENTIAL_PARTNER
Role verified: DEVICE_PROVIDER
Role verified: FTM_PROVIDER
Role verified: ABIS_PARTNER
Role verified: SDK_PARTNER

Generating MOSIP User Profile...

Building SPI using Maven...

[INFO] BUILD SUCCESS

mosip-keycloak26-spi.jar: OK

Creating SPI ConfigMap...

Deploying SPI into Keycloak...

statefulset rolling update complete

Verifying deployed SPI JAR...

keycloak-0 SPI checksum verified

Configuring registration flow...

Registration Form identified: ...

Applying MOSIP User Profile...

Binding MOSIP registration flow...

==========================================
TECHNICAL INSTALLATION PASSED
Functional testing required
Backup: /home/user/.../backup/install.xxxxxx
==========================================
```

Record the backup directory displayed at the end.

If any stage fails, stop and investigate the error.

Do not rerun the installer blindly because some resources may already have been created.

---

## 12. Understand the Automated Configuration

The installer performs the following Keycloak configuration automatically.

This section is provided for understanding and verification only.

No manual configuration is required.

### 12.1 User Profile Configuration

The installer adds the following MOSIP attributes to the existing Keycloak User Profile.

| Attribute | Display Name | Input Type |
|---|---|---|
| organizationName | Organization Name | Text |
| partnerType | Partner Type | Dropdown |
| address | Address | Text |
| phoneNumber | Phone Number | Text |
| langCode | Language | Dropdown |

The existing Keycloak attributes are preserved.

The partner type dropdown is generated using the ALLOWED_PARTNER_ROLES environment variable.

For example:

```text
Partner Type
    Authentication Partner
    Credential Partner
    Device Provider
    FTM Provider
    ABIS Partner
    SDK Partner
```

Only the configured and approved partner types are included.

### 12.2 Registration Flow Configuration

Before installation, Keycloak uses its existing registration flow.

The installer duplicates that flow and creates:

```text
mosip-registration
```

The installer automatically identifies the Registration Form subflow and adds the MOSIP Partner Role Assignment execution.

The resulting structure should be similar to:

```text
mosip-registration
│
└── Registration Form
    │
    ├── Registration User Creation
    ├── Profile Validation
    ├── Password Validation
    ├── Existing Security Executions
    └── MOSIP Partner Role Assignment
```

The native user creation, profile validation and password validation executions remain Required.

The MOSIP Partner Role Assignment execution is also configured as Required.

Existing CAPTCHA and security executions are preserved.

The original registration flow is not deleted.

### 12.3 Automatic Role Assignment

When a user selects FTM Provider:

```text
Selected Partner Type: FTM Provider
Stored Attribute: FTM_PROVIDER
Assigned Keycloak Role: FTM_PROVIDER
```

When a user selects Authentication Partner:

```text
Selected Partner Type: Authentication Partner
Stored Attribute: AUTH_PARTNER
Assigned Keycloak Role: AUTH_PARTNER
```

The same mechanism applies to all configured and approved partner types.

The SPI does not grant additional roles when a user edits their profile after registration.

---

## 13. Verify Kubernetes Deployment

Execution location: Ubuntu WSL terminal.

### 13.1 Verify Keycloak Pods

```bash
kubectl get pods -n keycloak26
```

Expected output:

```text
NAME         READY   STATUS    RESTARTS
keycloak-0   1/1     Running   0
```

### 13.2 Verify SPI ConfigMap

```bash
kubectl get configmap -n keycloak26 \
| grep mosip-spi
```

Expected output:

```text
mosip-spi-xxxxxxxxxxxxxxxx
```

The ConfigMap name contains part of the generated JAR checksum.

### 13.3 Verify Mounted SPI JAR

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
ls -lh /opt/keycloak/providers/mosip-keycloak26-spi.jar
```

Expected result:

```text
/opt/keycloak/providers/mosip-keycloak26-spi.jar
```

### 13.4 Verify SPI Environment Variables

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
printenv MOSIP_REALM
```

Expected output:

```text
mosip
```

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
printenv MOSIP_PMP_CLIENT_ID
```

Expected output:

```text
mosip-pms-client
```

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
printenv MOSIP_ALLOWED_PARTNER_ROLES
```

Expected output when all six roles are approved:

```text
AUTH_PARTNER,CREDENTIAL_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,ABIS_PARTNER,SDK_PARTNER
```

### 13.5 Verify Keycloak Logs

```bash
kubectl logs -n keycloak26 keycloak-0 \
| grep -Ei 'mosip|provider|augmentation|exception|error'
```

Keycloak may display the following warning:

```text
KC-SERVICES0047:
mosip-partner-role-assignment is implementing
the internal SPI form-action.
```

This warning indicates that the custom provider uses an internal Keycloak SPI.

Internal SPI interfaces may change between Keycloak releases.

Review any additional errors or exceptions.

### 13.6 Verify Keycloak Connectivity

```bash
source config/environment.env
```

```bash
curl -fsS \
"$KC_URL/realms/$REALM/.well-known/openid-configuration" \
| jq -r '.issuer'
```

Expected output:

```text
https://iam.example.org/auth/realms/mosip
```

The actual hostname depends on your environment.

---

## 14. Verify Keycloak Configuration

Execution location: Keycloak Admin Console.

The following steps are verification only.

Do not manually add attributes, roles or authentication executions.

### 14.1 Verify User Profile

Log in to the Keycloak Admin Console.

Navigate to:

```text
mosip
  → Realm settings
  → User profile
```

Verify the following attributes are available:

- organizationName
- partnerType
- address
- phoneNumber
- langCode

Open the partnerType attribute and verify that the configured partner types are available.

### 14.2 Verify Registration Flow

Navigate to:

```text
mosip
  → Authentication
  → Flows
```

Verify the following flow exists:

```text
mosip-registration
```

Open the flow.

Verify:

```text
MOSIP Partner Role Assignment
```

The requirement must be:

```text
Required
```

### 14.3 Verify Registration Flow Binding

Verify that mosip-registration is bound as the realm registration flow.

No additional Keycloak restart is required after User Profile or registration flow configuration.

---

## 15. Verify MOSIP PMS Connectivity

Execution location: Ubuntu WSL terminal.

### 15.1 Verify Keycloak Host Configuration

```bash
kubectl get configmap keycloak-host -A
```

Verify that the existing MOSIP services reference the correct Keycloak 26 deployment.

### 15.2 Verify PMS Pods

```bash
kubectl get pods -n pms

kubectl get svc -n pms

kubectl get endpoints -n pms
```

Ensure PMS pods are running and the required services have healthy endpoints.

### 15.3 Verify Keycloak Connectivity from PMS

If the PMS container includes curl:

```bash
kubectl exec -n pms deployment/pms-partner -- \
curl -fsS \
http://keycloak.keycloak26/auth/realms/mosip/.well-known/openid-configuration
```

Expected result:

A valid OpenID Connect discovery JSON response.

Use the actual internal Keycloak service address if it differs from the example.

No PMS configuration changes are required if the existing Keycloak connectivity is already working.

---

## 16. Verify End-to-End Partner Registration

### 16.1 Open PMP Portal

Execution location: Browser.

Open the PMP portal in an Incognito window.

For example:

```text
https://pmp.example.org
```

Click Register.

### 16.2 Verify Registration Fields

The registration page should contain the following fields.

| Field | Description |
|---|---|
| Username | Partner login username |
| Password | Partner login password |
| Confirm Password | Password confirmation |
| Email | Partner email address |
| First Name | Partner first name |
| Last Name | Partner last name |
| Organization Name | Partner organization |
| Partner Type | Selected partner category |
| Address | Organization address |
| Phone Number | Contact number |
| Language | Preferred language |

### 16.3 Register an Authentication Partner

Enter valid test details.

Example:

```text
Username: mosip-auth-test01
Organization Name: Test Organization
Partner Type: Authentication Partner
Language: eng
```

Complete the registration process.

Complete policy group selection and consent if required by the deployed PMS version.

### 16.4 Verify Automatic Authentication Partner Role

Open the Keycloak Admin Console.

Navigate to:

```text
mosip
  → Users
  → mosip-auth-test01
  → Role mapping
```

Expected role:

```text
AUTH_PARTNER
```

The role must be assigned automatically.

Do not assign the role manually.

### 16.5 Register an FTM Provider

Open a new Incognito window.

Open the PMP portal and click Register.

Enter valid test details.

Example:

```text
Username: mosip-ftm-test01
Organization Name: Test FTM Organization
Partner Type: FTM Provider
Language: eng
```

Complete registration and applicable onboarding.

Navigate to:

```text
Keycloak Admin Console
  → mosip
  → Users
  → mosip-ftm-test01
  → Role mapping
```

Expected role:

```text
FTM_PROVIDER
```

The role must be assigned automatically.

### 16.6 Verify Remaining Partner Types

Repeat the registration process using a different test user for each approved partner type.

| Partner Type | Expected Role |
|---|---|
| Authentication Partner | AUTH_PARTNER |
| Credential Partner | CREDENTIAL_PARTNER |
| Device Provider | DEVICE_PROVIDER |
| FTM Provider | FTM_PROVIDER |
| ABIS Partner | ABIS_PARTNER |
| SDK Partner | SDK_PARTNER |

Do not test partner types that are not approved for self-registration.

The available onboarding functionality may differ depending on the partner type and deployed PMS version.

---

## 17. Verify PMS Database Registration

Execution location: pgAdmin.

Database:

```text
mosip_pms
```

### 17.1 Verify Partner Table Structure

Open pgAdmin and select the mosip_pms database.

Open Query Tool.

Execute:

```sql
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'pms'
AND table_name = 'partner'
ORDER BY ordinal_position;
```

### 17.2 Verify Registered Partner

If the id column stores the actual partner identifier, execute:

```sql
SELECT *
FROM pms.partner
WHERE id = 'replace-with-test-partner-id';
```

Replace the example value with the actual partner identifier.

The partner identifier is not necessarily the Keycloak username.

Expected result:

A partner record exists after the applicable PMS onboarding process is completed.

Do not insert or update partner records manually.

### 17.3 Verify PMS Logs

Execution location: Ubuntu WSL terminal.

```bash
kubectl logs -n pms deployment/pms-partner \
--since=15m
```

Check for registration or authorization errors:

```bash
kubectl logs -n pms deployment/pms-partner \
--since=15m \
| grep -Ei \
'partners|user-consent|403|Access is denied|exception'
```

Investigate any errors before continuing.

---

## 18. Verify PMP Login

### 18.1 Logout

Logout from the PMP portal after completing registration.

### 18.2 Login

Login using the newly registered partner credentials.

### 18.3 Verify Dashboard

For an Authentication Partner, the dashboard may display:

- Partner Certificate
- Policies
- Authentication Services

The dashboard functionality depends on the assigned role and PMS version.

### 18.4 Expected Final Result

```text
Partner registration           : PASSED
Automatic Keycloak role        : PASSED
PMS partner record             : PASSED
PMP login                      : PASSED
PMP dashboard access           : PASSED
Manual role assignment         : NOT REQUIRED
Manual database insertion      : NOT REQUIRED
```

Mark each item as passed only after actual verification.

Dashboard access does not replace partner approval, policy or certificate requirements.

---

## 19. Troubleshooting

### 19.1 Maven Build Failure

Possible causes:

- Incorrect Java version.
- Maven dependency unavailable.
- Keycloak version incompatibility.
- Java compilation errors.

Verify:

```bash
java -version

mvn -version
```

Review the Maven build error.

Do not proceed with deployment until compilation succeeds.

### 19.2 Keycloak API Returns 401

Possible causes:

- Incorrect client secret.
- Incorrect client ID.
- Incorrect Keycloak URL.
- Service account authentication disabled.

Verify the automation client configuration created in Step 9.

### 19.3 Keycloak API Returns 403

Possible cause:

Insufficient service account permissions.

Verify the approved realm-management permissions.

Do not grant unrestricted administrator access simply to bypass the error.

### 19.4 Keycloak Pod Fails to Start

Verify:

```bash
kubectl get pods -n keycloak26
```

```bash
kubectl describe pod keycloak-0 -n keycloak26
```

```bash
kubectl logs -n keycloak26 keycloak-0
```

For a restarting container:

```bash
kubectl logs -n keycloak26 keycloak-0 --previous
```

Check for provider loading errors, permission issues and resource constraints.

Perform rollback if the issue cannot be resolved safely.

### 19.5 Registration Fields Are Missing

Verify:

```text
Keycloak Admin Console
  → mosip
  → Realm settings
  → User profile
```

Confirm that the five MOSIP attributes exist.

Verify that PMP uses the expected Keycloak realm and client.

### 19.6 Partner Role Is Not Assigned

Verify:

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
printenv MOSIP_PMP_CLIENT_ID
```

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
printenv MOSIP_ALLOWED_PARTNER_ROLES
```

Verify:

- The actual PMP client matches the configured client.
- The selected partner role is included in the allowlist.
- The role exists in the MOSIP realm.
- MOSIP Partner Role Assignment is Required.
- The new registration flow is active.
- Native user creation and profile validation are preserved.

### 19.7 PMP Returns 403 Forbidden

Verify:

- Keycloak user role mapping.
- PMP client scopes and protocol mappers.
- PMS authorization configuration.
- PMS backend logs.
- Partner onboarding requirements.

Do not manually assign roles to hide an SPI failure.

### 19.8 Installer Reports Existing Configuration Conflict

The installer is designed for a fresh SPI installation.

It stops when:

- The target registration flow already exists.
- An existing User Profile attribute conflicts.
- The generated ConfigMap already exists.
- The Kubernetes context is incorrect.
- A configured partner role is missing.
- The native registration form cannot be identified.

Investigate the existing configuration.

Do not delete existing resources without understanding their purpose.

---

## 20. Rollback Procedure

Perform rollback if the SPI deployment or registration configuration causes unexpected issues.

### 20.1 Identify Backup Directory

Execution location: Ubuntu WSL terminal.

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

```bash
ls -ld backup/install.*
```

Identify the backup directory created by the failed installation.

Example:

```bash
B=backup/install.REPLACE_WITH_ACTUAL_DIRECTORY
```

Verify:

```bash
ls -lh "$B"
```

The backup directory contains files such as:

```text
sts.json
realm.json
profile.json
flows.json
profile-new.json
configmap-name
executions.json
executions-after.json
```

The available files depend on the installation stage reached.

### 20.2 Restore Original Registration Flow

Identify the original registration flow:

```bash
jq -r '.registrationFlow' "$B/realm.json"
```

Open the Keycloak Admin Console.

Navigate to:

```text
mosip
  → Authentication
  → Flows
```

Restore the original registration flow binding.

If Keycloak is unavailable, restore the StatefulSet first to recover access.

### 20.3 Restore Original User Profile

Display the original User Profile configuration:

```bash
cat "$B/profile.json"
```

Copy the complete JSON.

Navigate to:

```text
mosip
  → Realm settings
  → User profile
  → JSON editor
```

Restore the original JSON after checking that no unrelated configuration changes have occurred.

Click Save.

### 20.4 Restore Original StatefulSet

Load the environment configuration:

```bash
source config/environment.env
```

Generate the original pod template patch:

```bash
jq '[
    {
        op: "replace",
        path: "/spec/template",
        value: .spec.template
    }
]' "$B/sts.json" > "$B/restore.json"
```

Review the restore patch:

```bash
cat "$B/restore.json"
```

Ensure no unrelated StatefulSet changes have occurred since the backup.

Restore the original pod template:

```bash
kubectl --context "$KUBE_CONTEXT" \
-n "$NS" \
patch sts "$STS" \
--type=json \
--patch-file "$B/restore.json"
```

Wait for Keycloak rollout:

```bash
kubectl --context "$KUBE_CONTEXT" \
-n "$NS" \
rollout status sts/"$STS" \
--timeout=600s
```

Verify:

```bash
kubectl get pods -n "$NS"
```

If the rollout stalls on a failed pod, inspect Kubernetes events and follow the approved StatefulSet recovery procedure.

### 20.5 Remove Unused SPI Resources

After successful rollback, verify that the StatefulSet no longer references the newly created SPI ConfigMap.

Identify the ConfigMap:

```bash
cat "$B/configmap-name"
```

Remove the copied registration flow and generated ConfigMap only after confirming that neither is referenced.

Do not remove existing MOSIP roles or registered partner records.

### 20.6 Verify Existing Applications

Verify that existing MOSIP applications can authenticate successfully.

Revoke the temporary deployment client credentials after installation or rollback activities are completed.

---

## 21. Create GitHub Repository Files

Execution location: Ubuntu WSL terminal.

Working directory:

```bash
cd ~/mosip-keycloak26/mosip-keycloak-registration-spi
```

### 21.1 Create .gitignore

```bash
cat > .gitignore <<'IGNORE'
backup/
target/
release/
config/environment.env
*.kubeconfig
.env
*.log
IGNORE
```

The .gitignore file prevents generated files, backups and local environment configuration from being committed to GitHub.

### 21.2 Final Repository Structure

```text
mosip-keycloak-registration-spi/
│
├── README.md
├── pom.xml
├── install.sh
├── .gitignore
│
├── config/
│   └── environment.env.example
│
└── src/
    └── main/
        ├── java/
        │   └── info/
        │       └── mosip/
        │           └── keycloak/
        │               └── provider/
        │                   └── CustomRegistrationProfile.java
        │
        └── resources/
            └── META-INF/
                └── services/
                    └── org.keycloak.authentication.FormActionFactory
```

The following directories are generated locally and should not be committed:

```text
backup/
target/
release/
```

### 21.3 Create GitHub Repository

Recommended repository name:

```text
mosip-keycloak26-registration-spi
```

Repository description:

```text
A step-by-step guide to automate MOSIP Partner Management
Portal registration with Keycloak 26.7.4, enabling
automatic partner role assignment and PMP login without
manual role assignment, Docker image rebuild or Helm
chart modifications.
```

Create an empty GitHub repository.

Copy this documentation into the project root as README.md.

### 21.4 Push Project to GitHub

Initialize Git:

```bash
git init
```

Add the required files:

```bash
git add \
README.md \
pom.xml \
src \
install.sh \
config/environment.env.example \
.gitignore
```

Verify:

```bash
git status
```

Ensure no secrets, backups or Kubernetes configuration files are included.

Commit:

```bash
git commit -m "Add MOSIP Keycloak 26 registration SPI and automated installer"
```

Set the branch:

```bash
git branch -M main
```

Configure the GitHub repository:

```bash
git remote add origin \
https://github.com/YOUR-ORG/mosip-keycloak26-registration-spi.git
```

Replace YOUR-ORG with the actual GitHub organization or username.

Push:

```bash
git push -u origin main
```

---

## 22. Installation for Future Environments

After publishing the complete project to GitHub, other engineers do not need to recreate the Java source, Maven configuration or installation script.

They can reuse the published project.

### 22.1 Clone Published Repository

```bash
cd ~

git clone \
https://github.com/YOUR-ORG/mosip-keycloak26-registration-spi.git
```

### 22.2 Navigate to Project Directory

```bash
cd mosip-keycloak26-registration-spi
```

### 22.3 Prepare Environment Configuration

```bash
mkdir -p backup release

cp config/environment.env.example \
config/environment.env
```

Edit the configuration:

```bash
nano config/environment.env
```

Update the environment-specific values.

### 22.4 Prepare Prerequisites

Complete the software, Kubernetes access and Keycloak API access prerequisites described in this document.

### 22.5 Execute Installation

```bash
chmod +x install.sh

./install.sh
```

Provide the temporary deployment client secret and approve the installation checkpoints.

### 22.6 Verify Partner Registration

Complete the end-to-end verification steps described in this document.

There is no requirement to clone the original legacy MOSIP repository again when using the published SPI project.

---

## 23. Final Validation Checklist

### Environment Validation

- [ ] Java 21 installed.
- [ ] Maven installed.
- [ ] Kubernetes access configured.
- [ ] Correct Kubernetes context selected.
- [ ] Keycloak 26.7.4 running.
- [ ] MOSIP realm available.
- [ ] Approved partner roles available.
- [ ] PMP and PMS services running.
- [ ] Required backups available.

### Installation Validation

- [ ] Maven build successful.
- [ ] SPI JAR generated.
- [ ] JAR checksum verified.
- [ ] ConfigMap created.
- [ ] SPI JAR mounted.
- [ ] Keycloak rollout successful.
- [ ] Provider available.
- [ ] User Profile configured.
- [ ] Registration flow created.
- [ ] MOSIP SPI execution configured.
- [ ] Registration flow binding verified.

### Functional Validation

- [ ] Authentication Partner registration.
- [ ] Credential Partner registration, if approved.
- [ ] Device Provider registration, if approved.
- [ ] FTM Provider registration, if approved.
- [ ] ABIS Partner registration, if approved.
- [ ] SDK Partner registration, if approved.
- [ ] Automatic role assignment.
- [ ] PMS database registration.
- [ ] PMP logout and login.
- [ ] Existing user login.
- [ ] Existing MOSIP application authentication.

### Security Validation

- [ ] Unsupported partner roles rejected.
- [ ] Administrator role injection rejected.
- [ ] Missing mandatory fields rejected.
- [ ] Duplicate username and email handled.
- [ ] Password policy preserved.
- [ ] CAPTCHA and email verification preserved.
- [ ] Unrelated client registration unaffected.
- [ ] Post-registration attribute editing cannot escalate privileges.
- [ ] Partner role permissions reviewed.
- [ ] PMS authorization verified.
- [ ] Rollback tested.
- [ ] Temporary API credentials revoked.

---

## 24. Implementation Summary

| Operation | Implementation |
|---|---|
| Legacy source reference | Original MOSIP Keycloak repository |
| SPI implementation | Java |
| Compilation | Maven |
| JAR deployment | Kubernetes ConfigMap |
| Keycloak deployment update | StatefulSet patch |
| User Profile configuration | Keycloak Admin REST API |
| Partner dropdown generation | Automated |
| Registration flow creation | Automated |
| Registration flow binding | Automated |
| Partner role assignment | Automated |
| PMS database registration | Existing PMS onboarding |
| Docker image rebuild | Not required |
| Helm chart modification | Not required |
| Manual partner role assignment | Not required |
| Manual PMS database insertion | Not required |

The complete SPI installation is performed using:

```bash
./install.sh
```

---

## 25. References

### MOSIP

- https://github.com/mosip/keycloak
- https://github.com/mosip/keycloak/tree/v1.2.0.1
- https://github.com/mosip/partner-management-services
- https://github.com/mosip/mosip-config
- https://github.com/mosip/mosip-infra
- https://docs.mosip.io/

### Keycloak

- https://www.keycloak.org/docs/latest/server_development/
- https://www.keycloak.org/docs/latest/server_admin/
- https://www.keycloak.org/docs-api/latest/rest-api/index.html
- https://www.keycloak.org/server/configuration-provider

### Kubernetes

- https://kubernetes.io/docs/concepts/configuration/configmap/
- https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/

---

## 26. Conclusion

This implementation provides a reusable approach for supporting
MOSIP PMP self-registration with Keycloak 26.7.4.

The solution automates SPI compilation, Kubernetes deployment,
User Profile configuration, registration flow configuration
and partner role assignment.

It integrates with the existing MOSIP PMS onboarding process
without requiring manual role assignment or direct database
modification.

The implementation simplifies future deployments by providing
a single installation script and environment configuration file.

Before production adoption, complete compatibility testing,
functional testing, security review, vulnerability scanning
and rollback validation.

This installer supports fresh SPI installation and is not
an unattended upgrade installer.

Track Kubernetes deployment changes in the approved deployment
source of truth to prevent reconciliation from removing them.
