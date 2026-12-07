# MOSIP PMP Self-Registration with Keycloak 26.7.4

## 1. Overview

This document describes the end-to-end steps to restore MOSIP Partner
Management Portal (PMP) self-registration after migrating from
Keycloak 16 to Keycloak 26.7.4.

The implementation includes:

- Configuring MOSIP-specific registration fields.
- Developing a Keycloak 26-compatible Custom Registration SPI.
- Automatically assigning partner roles during registration.
- Automatically registering partners in the PMS database.
- Enabling successful PMP login.

### Implementation Highlights

- No Docker image rebuild.
- No Helm chart modification.
- No manual role assignment.
- No manual database insertion.

## 2. Environment Details

| Component | Configuration |
|---|---|
| Source Keycloak | Keycloak 16 |
| Target Keycloak | Keycloak 26.7.4 |
| Namespace | keycloak26 |
| StatefulSet | keycloak |
| Image | quay.io/keycloak/keycloak:26.7.4 |
| Realm | mosip |
| PMP Client ID | mosip-pms-client |
| PMS Namespace | pms |
| PMS Database | mosip_pms |

## 3. Prerequisites

- Keycloak 26.7.4 deployed successfully.
- MOSIP realm, clients, users and roles migrated.
- PMS and AuthManager services running.
- Kubernetes cluster access.
- Java 21 JDK.
- Git, kubectl and jq installed.

## 4. Root Cause

The original MOSIP Keycloak implementation contains a custom
Service Provider Interface (SPI) that automatically assigns
partner roles during self-registration.

The standard Keycloak 26 image does not contain this custom SPI.

Additionally, the original SPI is incompatible with Keycloak 26
because of changes in Java APIs and registration attributes.

| Keycloak 16 | Keycloak 26 |
|---|---|
| WildFly | Quarkus |
| javax.ws.rs | jakarta.ws.rs |
| user.attributes.partnerType | partnerType |
| user.attributes.organizationName | organizationName |
| user.attributes.address | address |
| user.attributes.phoneNumber | phoneNumber |
| standalone/deployments | /opt/keycloak/providers |

To restore the functionality, a compatible custom registration
SPI must be developed and deployed.

## 5. Configure Keycloak User Profile

### 5.1. Login to Keycloak Admin Console

Open the Keycloak Admin Console and select the `mosip` realm.

Navigate to:

**Realm settings → User profile → JSON editor**

Back up the existing User Profile JSON before making changes.

### 5.2. Configure MOSIP Registration Attributes

The following additional attributes are required.

| Attribute | Display Name | Input Type |
|---|---|---|
| organizationName | Organization Name | Text |
| partnerType | Partner Type | Dropdown |
| address | Address | Text |
| phoneNumber | Phone Number | Text |
| langCode | Language | Dropdown |

### 5.3. Update User Profile JSON

Add the following attribute objects inside the existing
`attributes` array.

> **Note:** Preserve the existing username, email, firstName,
> lastName and other User Profile configurations.
> The following is a reference configuration. Use the validated
> User Profile JSON from your environment where available.

```json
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
    "required": {
      "roles": ["user"]
    },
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
          "DEVICE_PROVIDER",
          "FTM_PROVIDER",
          "AUTH_PARTNER",
          "CREDENTIAL_PARTNER",
          "ABIS_PARTNER",
          "SDK_PARTNER"
        ]
      }
    },
    "annotations": {
      "inputType": "select",
      "inputOptionLabels": {
        "DEVICE_PROVIDER": "Device Provider",
        "FTM_PROVIDER": "FTM Provider",
        "AUTH_PARTNER": "Authentication Partner",
        "CREDENTIAL_PARTNER": "Credential Partner or ISP",
        "ABIS_PARTNER": "ABIS Partner",
        "SDK_PARTNER": "SDK Partner"
      }
    },
    "required": {
      "roles": ["user"]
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
    "required": {
      "roles": ["user"]
    },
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
    "required": {
      "roles": ["user"]
    },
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
          "eng",
          "ara",
          "fra"
        ]
      }
    },
    "annotations": {
      "inputType": "select",
      "inputOptionLabels": {
        "eng": "English",
        "ara": "Arabic",
        "fra": "French"
      }
    },
    "required": {
      "roles": ["user"]
    },
    "permissions": {
      "view": ["admin", "user"],
      "edit": ["admin", "user"]
    },
    "multivalued": false
  }
]
```

Click **Save**.

> **Important:** Verify the language codes against the MOSIP
> environment configuration. User Profile settings apply at
> the realm level. Review the impact of mandatory attributes
> on other MOSIP clients and existing users.
>
> Review post-registration editing of `partnerType` to prevent
> inconsistencies between user attributes and assigned roles.

### User Attribute Management

In Keycloak 26, managed user attributes are normally displayed under the
**Details** tab rather than the separate **Attributes** tab used in older
Keycloak versions.

Keycloak 26 uses Declarative User Profile configuration to manage custom
registration fields, validations, permissions and display settings.

The separate Attributes tab may still be available when unmanaged
attributes are enabled.

#### Keycloak 16 vs Keycloak 26

| Component | Keycloak 16 | Keycloak 26 |
|-----------|-------------|-------------|
| Runtime | WildFly | Quarkus |
| Java REST API | `javax.ws.rs` | `jakarta.ws.rs` |
| Registration form | Custom `register.ftl` | Declarative User Profile |
| User attribute display | Attributes tab | Details tab for managed attributes |
| Attribute configuration | Custom registration theme | User Profile JSON |
| Role assignment | Legacy MOSIP SPI | Keycloak 26-compatible MOSIP SPI |

#### MOSIP Custom User Attributes

The following attributes are configured in the Keycloak 26 User Profile
JSON to support PMP partner registration.

| Attribute | Display Name |
|-----------|--------------|
| `organizationName` | Organization Name |
| `partnerType` | Partner Type |
| `address` | Address |
| `phoneNumber` | Phone Number |
| `langCode` | Language |

#### User Profile Configuration

Navigate to:

`Keycloak Admin Console → mosip → Realm Settings → User Profile → JSON Editor`

#### Verify Registered User Attributes

Navigate to:

`Keycloak Admin Console → mosip → Users → Select User → Details`

The configured MOSIP attributes are displayed under the Details tab,
subject to the configured permissions.

---

## 6. Enable User Registration

Navigate to:

**Realm settings → Login**

Enable the following setting:

```text
User registration: ON
```

Retain the existing approved email verification, password,
CAPTCHA and other authentication security settings.

Click **Save**.

## 7. Verify Registration Fields

Open the PMP application in an InPrivate browser window.

Click **Register**.

Verify that the following fields are displayed:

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

### 7.1. Verify HTML Field Names

Open browser Developer Tools using `F12`.

Navigate to the Console tab and execute:

```javascript
console.table(
    Array.from(
        document.querySelectorAll(
            'input[name], select[name]'
        )
    ).map(e => ({
        name: e.name,
        type: e.type
    }))
);
```

Expected field names:

```text
username
password
password-confirm
email
firstName
lastName
organizationName
partnerType
address
phoneNumber
langCode
```

### 7.2. Verify Partner Type Dropdown

```javascript
console.table(
    Array.from(
        document.querySelector(
            'select[name="partnerType"]'
        ).options
    ).map(o => ({
        value: o.value,
        label: o.text
    }))
);
```

Expected partner types:

| Value | Label |
|---|---|
| DEVICE_PROVIDER | Device Provider |
| FTM_PROVIDER | FTM Provider |
| AUTH_PARTNER | Authentication Partner |
| CREDENTIAL_PARTNER | Credential Partner or ISP |
| ABIS_PARTNER | ABIS Partner |
| SDK_PARTNER | SDK Partner |

## 8. Verify Realm Roles

Navigate to:

**Keycloak Admin Console → mosip → Realm roles**

Ensure that the following roles exist:

```text
AUTH_PARTNER
CREDENTIAL_PARTNER
DEVICE_PROVIDER
FTM_PROVIDER
ABIS_PARTNER
SDK_PARTNER
```

### 8.1. Verify Roles from the Original Realm Export

```bash
jq -r '.roles.realm[].name' mosip-realm.json \
  | grep -Ex \
  'AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER' \
  | sort
```

### 8.2. Verify Composite Roles

```bash
jq '
.roles.realm[] |
select(.name | test("^(AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER)$")) |
{
  name,
  composite,
  composites
}' mosip-realm.json
```

In the validated source environment, all six roles were
non-composite roles.

Verify that the migrated roles retain their original
permissions and are approved for self-registration.

> **Note:** Do not add partner roles to `default-roles-mosip`.

## 9. Analyze the Original MOSIP SPI

MOSIP Custom Registration SPI

SPI stands for **Service Provider Interface**.

The MOSIP custom registration SPI extends the default Keycloak
registration functionality to support automatic partner role assignment
during PMP user registration.

The original MOSIP SPI was developed for the older WildFly-based
Keycloak distribution using legacy Java EE APIs.

Due to the migration from WildFly to Quarkus and from Java EE to
Jakarta EE, the existing SPI JAR cannot be directly reused in
Keycloak 26.

The SPI is adapted and recompiled using Keycloak 26-compatible
dependencies.

#### SPI Compatibility Changes

| Component | Legacy SPI | Keycloak 26 SPI |
|-----------|------------|-----------------|
| Runtime | WildFly | Quarkus |
| REST API | `javax.ws.rs` | `jakarta.ws.rs` |
| Partner type form field | `user.attributes.partnerType` | `partnerType` |
| SPI JAR | `spi-keycloak.jar` | `mosip-keycloak26-spi.jar` |
| Deployment directory | `standalone/deployments/` | `/opt/keycloak/providers/` |

---

### How the Custom SPI Works

The custom SPI is integrated into the Keycloak registration flow as
a FormAction provider.

**Provider details:**

- Provider Name: MOSIP Partner Role Assignment
- Provider ID: `mosip-partner-role-assignment`
- Realm: `mosip`
- Client: `mosip-pms-client`
- Execution Requirement: `REQUIRED`

During PMP partner registration, the following operations are performed:

1. The user opens the PMP portal and selects Register.
2. Keycloak displays the registration form based on the User Profile
   configuration.
3. The user enters the required registration details and selects
   the partner type.
4. Keycloak and the custom SPI validate the registration information.
5. Keycloak creates the user.
6. The custom SPI reads the partnerType attribute from the user.
7. The SPI identifies the corresponding realm role and assigns it
   automatically.
8. Keycloak continues the authentication flow.
9. The existing PMS application handles partner onboarding and
   database registration.
10. The user can access the PMP dashboard after successful
    authentication and onboarding.

#### Registration Workflow

```mermaid
flowchart TD
    A[PMP Portal Registration] --> B[Keycloak 26 Registration Form]
    B --> C[Declarative User Profile]
    C --> D[Registration Validation]
    D --> E[Keycloak User Creation]
    E --> F[MOSIP Custom SPI]
    F --> G[Read Partner Type]
    G --> H[Automatic Realm Role Assignment]
    H --> I[Keycloak Authentication]
    I --> J[PMS Partner Onboarding]
    J --> K[PMS Database Registration]
    K --> L[PMP Dashboard]
```

---

### Automatic Partner Role Assignment

The custom SPI supports the following configured MOSIP partner types.

| Partner Type | Assigned Realm Role |
|--------------|---------------------|
| Authentication Partner | `AUTH_PARTNER` |
| Credential Partner | `CREDENTIAL_PARTNER` |
| Device Provider | `DEVICE_PROVIDER` |
| FTM Provider | `FTM_PROVIDER` |
| ABIS Partner | `ABIS_PARTNER` |
| SDK Partner | `SDK_PARTNER` |

For example, when a user selects Authentication Partner during
registration, the SPI reads the partnerType attribute and automatically
assigns the `AUTH_PARTNER` realm role.

The following Java snippet illustrates the core role assignment logic:

```java
String partnerType = user.getFirstAttribute("partnerType");

RoleModel role = context.getRealm().getRole(partnerType);

if (role != null) {
    user.grantRole(role);
}
```
This logic is implemented on the Keycloak side, inside the MOSIP custom registration SPI, not in the PMS application.

The original implementation is available as a compiled JAR in the
MOSIP Keycloak repository.

- Repository: https://github.com/mosip/keycloak/tree/v1.2.0.1
- JAR: keycloak-artemis/standalone/deployments/spi-keycloak.jar
- Class: info.mosip.keycloak.provider.CustomRegistrationProfile

The original SPI retrieves the selected partner type from the
registration form and assigns the corresponding realm role using
the Keycloak getRole() and grantRole() methods.

For Keycloak 26, this functionality is adapted to use Jakarta EE
APIs and the declarative User Profile configuration.

The updated SPI retrieves the stored partnerType attribute and
assigns the corresponding realm role automatically.

The core MOSIP business functionality remains unchanged.
The changes are primarily related to Keycloak version compatibility.

The PMS backend continues to handle partner onboarding and
database registration without requiring modifications for the
tested Authentication Partner registration flow.

This is a simplified example. The actual implementation must validate
the partner type against an allowed role list and restrict execution
to the intended realm and PMP client.

Manual role assignment through the Keycloak Admin Console is not
required for the successfully tested registration flow.

> **Note:** The custom SPI does not directly insert records into the
> PMS database or create authentication sessions. These operations
> are handled by the existing PMS application and Keycloak
> authentication mechanisms respectively.

### 9.1. Clone the MOSIP Keycloak Repository

```bash
git clone https://github.com/mosip/keycloak.git

cd keycloak

git checkout v1.2.0.1
```

### 9.2. Verify Original Registration Options

```bash
git grep -n -E \
'AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER' \
v1.2.0.1 -- keycloak-artemis/theme/base/login/register.ftl
```

The original MOSIP registration form supports all six
partner types.

### 9.3. Locate the Original SPI

```bash
ls -lh \
keycloak-artemis/standalone/deployments/spi-keycloak.jar
```

### 9.4. Verify Original Role Assignment Logic

```bash
javap \
  -classpath keycloak-artemis/standalone/deployments/spi-keycloak.jar \
  -p -c info.mosip.keycloak.provider.CustomRegistrationProfile \
  | sed -n '/public void success(/,/public void /p'
```

The original SPI performs the equivalent of:

```java
String partnerType =
    form.getFirst("user.attributes.partnerType");

RoleModel role =
    context.getRealm().getRole(partnerType);

user.grantRole(role);
```

The new SPI restores the same functionality using
Keycloak 26-compatible APIs and an explicit role allowlist.

## 10. Prepare the Custom SPI Build Environment

Execute the following commands from the workstation.

### 10.1. Install Java 21

```bash
sudo apt update

sudo apt install -y openjdk-21-jdk
```

Verify Java:

```bash
java -version

javac -version
```

### 10.2. Create Project Directories

```bash
mkdir -p ~/keycloak26-mosip-spi

cd ~/keycloak26-mosip-spi

mkdir -p src/main/java/info/mosip/keycloak/provider

mkdir -p src/main/resources/META-INF/services

mkdir -p libs target backup
```

### 10.3. Verify Keycloak Image

```bash
kubectl get statefulset keycloak \
  -n keycloak26 \
  -o jsonpath='{.spec.template.spec.containers[?(@.name=="keycloak")].image}'

echo
```

Expected output:

```text
quay.io/keycloak/keycloak:26.7.4
```

## 11. Copy Keycloak Dependencies

Copy the required dependency JARs from the running
Keycloak 26.7.4 pod.

### 11.1. List Required Libraries

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  ls /opt/keycloak/lib/lib/main/ \
  | grep '\.jar$' \
  | grep -Ei 'keycloak|jakarta|resteasy|jboss-logging' \
  > keycloak-libraries.txt
```

### 11.2. Copy Libraries

```bash
while IFS= read -r JAR; do

  echo "Copying $JAR"

  kubectl exec -n keycloak26 keycloak-0 -- \
    cat "/opt/keycloak/lib/lib/main/$JAR" \
    > "libs/$JAR" || {
      rm -f "libs/$JAR"
      exit 1
    }

done < keycloak-libraries.txt
```

### 11.3. Verify Libraries

```bash
find libs -name '*.jar' | wc -l

du -sh libs
```

Validate the JAR files:

```bash
for JAR in libs/*.jar; do
  jar tf "$JAR" >/dev/null 2>&1 || \
    echo "Invalid JAR: $JAR"
done
```

If additional dependencies are required during compilation,
copy them from the same Keycloak installation.

## 12. Develop the Custom Registration SPI

### 12.1. Create Java Source File

```bash
vi src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
```

Add the following Java implementation.

> **Note:** This is a consolidated reference implementation
> of the working V2 SPI. Preserve the exact tested source
> from the validated environment when publishing.

```java
package info.mosip.keycloak.provider;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;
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

    private static final Set<String> ALLOWED_ROLES =
            Set.of(
                "AUTH_PARTNER",
                "CREDENTIAL_PARTNER",
                "DEVICE_PROVIDER",
                "FTM_PROVIDER",
                "ABIS_PARTNER",
                "SDK_PARTNER"
            );

    private boolean isPmpClient(FormContext context) {

        String clientId =
                System.getenv("MOSIP_PMP_CLIENT_ID");

        return clientId != null
                && !clientId.isBlank()
                && "mosip".equals(
                    context.getRealm().getName()
                )
                && clientId.equals(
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

            errors.add(new FormMessage(field, message));

            LOG.warning(
                "MOSIP registration validation: missing field "
                + field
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

        List<FormMessage> errors = new ArrayList<>();

        validateRequired(
                form,
                errors,
                PARTNER_TYPE,
                "Please specify partner type"
        );

        validateRequired(
                form,
                errors,
                "organizationName",
                "Please specify organization name"
        );

        validateRequired(
                form,
                errors,
                "phoneNumber",
                "Please specify phone number"
        );

        validateRequired(
                form,
                errors,
                "address",
                "Please specify address"
        );

        String partnerType = form.getFirst(PARTNER_TYPE);

        if (partnerType == null
                || !ALLOWED_ROLES.contains(partnerType)
                || context.getRealm()
                          .getRole(partnerType) == null) {

            errors.add(
                new FormMessage(
                    PARTNER_TYPE,
                    "Invalid or unsupported partner type"
                )
            );

            LOG.warning(
                "MOSIP registration validation: "
                + "invalid or unsupported partner type"
            );
        }

        if (!errors.isEmpty()) {

            LOG.warning(
                "MOSIP registration validation failed. "
                + "Error count: " + errors.size()
            );

            context.error("invalid_registration");

            context.validationError(form, errors);

            return;
        }

        LOG.info(
            "MOSIP partner registration validation passed"
        );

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
                "MOSIP registration: user not created"
            );
        }

        String partnerType =
                user.getFirstAttribute(PARTNER_TYPE);

        String submittedPartnerType =
                context.getHttpRequest()
                       .getDecodedFormParameters()
                       .getFirst(PARTNER_TYPE);

        if (partnerType == null
                || !ALLOWED_ROLES.contains(partnerType)
                || !partnerType.equals(submittedPartnerType)) {

            throw new IllegalStateException(
                "Invalid MOSIP partner registration attribute"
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
            "MOSIP partner role assigned: userId="
            + user.getId()
            + " role="
            + partnerType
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
                + "and assigns permitted roles.";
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
    public void postInit(KeycloakSessionFactory factory) {
    }

    @Override
    public void close() {
    }
}
```

### 12.2. Custom SPI Functionality

The custom SPI performs the following operations:

- Validates mandatory MOSIP registration attributes.
- Restricts execution to the `mosip` realm.
- Restricts execution to the configured PMP client.
- Validates the selected partner type against an allowlist.
- Retrieves the corresponding realm role.
- Automatically assigns the role to the newly registered user.

> **Security Note:** Client ID and role allowlist restrictions
> do not replace partner eligibility or approval controls.
> Only roles authorized for public self-registration should
> be included in the allowlist.

## 13. Register the Custom SPI Provider

Create the service provider configuration file.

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

## 14. Compile and Generate the SPI JAR

### 14.1. Prepare Java Classpath

```bash
KC_CP=$(find "$PWD/libs" -name '*.jar' | paste -sd ':' -)
```

### 14.2. Compile Java Source

```bash
SRC=src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java

BUILD_DIR=$(mktemp -d "$PWD/classes-v2.XXXXXX")

javac --release 21 \
  -classpath "$KC_CP" \
  -d "$BUILD_DIR" \
  "$SRC" \
  && cp -r src/main/resources/* "$BUILD_DIR/" \
  && jar --create \
     --file target/mosip-keycloak26-spi-v2.jar \
     -C "$BUILD_DIR" . \
  && echo "SPI V2 BUILD SUCCESSFUL"
```

Expected output:

```text
SPI V2 BUILD SUCCESSFUL
```

### 14.3. Verify Generated JAR

```bash
ls -lh target/mosip-keycloak26-spi-v2.jar

jar tf target/mosip-keycloak26-spi-v2.jar
```

Expected structure:

```text
META-INF/
META-INF/MANIFEST.MF
META-INF/services/
META-INF/services/org.keycloak.authentication.FormActionFactory
info/
info/mosip/
info/mosip/keycloak/
info/mosip/keycloak/provider/
info/mosip/keycloak/provider/CustomRegistrationProfile.class
```

### 14.4. Verify Role Assignment Implementation

```bash
javap \
  -classpath target/mosip-keycloak26-spi-v2.jar \
  -p -c info.mosip.keycloak.provider.CustomRegistrationProfile \
  | grep -E \
'AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER|getFirstAttribute|grantRole'
```

Verify that all six roles, `getFirstAttribute()` and
`grantRole()` are present.

## 15. Create SPI ConfigMap

### 15.1. Back Up Keycloak StatefulSet

```bash
kubectl get statefulset keycloak \
  -n keycloak26 \
  -o yaml > backup/keycloak26-before-spi.yaml
```

```bash
kubectl rollout history statefulset/keycloak \
  -n keycloak26 \
  > backup/rollout-history.txt
```

If the SPI ConfigMap already exists, back it up before updating.

```bash
if kubectl get configmap mosip-keycloak26-spi \
  -n keycloak26 >/dev/null 2>&1; then

  kubectl get configmap mosip-keycloak26-spi \
    -n keycloak26 \
    -o yaml > backup/mosip-keycloak26-spi-before-update.yaml

fi
```

### 15.2. Generate ConfigMap

```bash
kubectl create configmap mosip-keycloak26-spi \
  -n keycloak26 \
  --from-file=mosip-keycloak26-spi.jar=target/mosip-keycloak26-spi-v2.jar \
  --dry-run=client \
  -o yaml > mosip-keycloak26-spi-configmap-v2.yaml
```

### 15.3. Apply ConfigMap

```bash
kubectl apply -f mosip-keycloak26-spi-configmap-v2.yaml
```

### 15.4. Verify ConfigMap

```bash
kubectl get configmap mosip-keycloak26-spi \
  -n keycloak26
```

### 15.5. Verify JAR Checksum

Local JAR:

```bash
sha256sum target/mosip-keycloak26-spi-v2.jar
```

ConfigMap JAR:

```bash
kubectl get configmap mosip-keycloak26-spi \
  -n keycloak26 -o json \
  | jq -r '.binaryData["mosip-keycloak26-spi.jar"]' \
  | base64 -d \
  | sha256sum
```

Both checksums must match.

## 16. Mount Custom SPI into Keycloak

### 16.1. Create StatefulSet Patch

Create the `spi-patch.yaml` file.

```bash
cat > spi-patch.yaml <<'EOF'
spec:
  template:
    spec:
      volumes:
        - name: mosip-keycloak26-spi
          configMap:
            name: mosip-keycloak26-spi

      containers:
        - name: keycloak
          env:
            - name: MOSIP_PMP_CLIENT_ID
              value: mosip-pms-client

          volumeMounts:
            - name: mosip-keycloak26-spi
              mountPath: /opt/keycloak/providers/mosip-keycloak26-spi.jar
              subPath: mosip-keycloak26-spi.jar
              readOnly: true
EOF
```

### 16.2. Apply StatefulSet Patch

```bash
kubectl patch statefulset keycloak \
  -n keycloak26 \
  --type=strategic \
  --patch-file spi-patch.yaml
```

The StatefulSet automatically triggers a rollout when
configured with the RollingUpdate strategy.

If the StatefulSet patch is already present and only the
ConfigMap JAR is updated, restart the StatefulSet.

```bash
kubectl rollout restart statefulset/keycloak \
  -n keycloak26
```

> **Note:** A restart is required for ConfigMap updates
> because the JAR is mounted using `subPath`.
> A single-replica deployment will experience temporary downtime.

### 16.3. Monitor Rollout

```bash
kubectl rollout status statefulset/keycloak \
  -n keycloak26 \
  --timeout=600s
```

```bash
kubectl get pods -n keycloak26
```

Expected output:

```text
NAME                    READY   STATUS    RESTARTS
keycloak-0              1/1     Running   0
keycloak-postgresql-0   1/1     Running   0
```

## 17. Verify Custom SPI Deployment

### 17.1. Verify Mounted JAR

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  ls -lh /opt/keycloak/providers/
```

Expected output:

```text
mosip-keycloak26-spi.jar
README.md
```

### 17.2. Verify Mounted JAR Checksum

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  cat /opt/keycloak/providers/mosip-keycloak26-spi.jar \
  | sha256sum
```

Verify that the following checksums match:

- Local JAR checksum.
- ConfigMap JAR checksum.
- Mounted JAR checksum.

### 17.3. Verify PMP Client ID

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  printenv MOSIP_PMP_CLIENT_ID
```

Expected output:

```text
mosip-pms-client
```

### 17.4. Verify Keycloak Logs

```bash
kubectl logs -n keycloak26 keycloak-0 \
  | grep -Ei 'mosip|provider|augmentation|error|exception'
```

Expected messages:

```text
Updating the configuration and installing your custom providers

mosip-partner-role-assignment

Quarkus augmentation completed
```

> **Note:** The `KC-SERVICES0047` warning is expected because
> the custom provider implements an internal Keycloak SPI.

### 17.5. Verify Keycloak Connectivity

Replace the Keycloak URL with the environment-specific URL.

```bash
KEYCLOAK_URL=https://<keycloak-host>/auth
```

```bash
curl -fsS \
  "$KEYCLOAK_URL/realms/mosip/.well-known/openid-configuration" \
  | jq -r '.issuer'
```

Expected output:

```text
https://<keycloak-host>/auth/realms/mosip
```

## 18. Configure Custom Registration Authentication Flow

### 18.1. Duplicate Existing Registration Flow

Login to the Keycloak Admin Console.

Navigate to:

**mosip → Authentication → Flows**

Select the existing `registration` flow and click **Duplicate**.

Provide the following name:

```text
mosip-registration
```

### 18.2. Add Custom Execution

Open the `mosip-registration` flow.

Inside the **Registration Form** subflow:

1. Click **Add execution**.
2. Search for **MOSIP Partner Role Assignment**.
3. Select the provider.
4. Click **Add**.
5. Set the execution to **Required** after reviewing
   the approved self-registration roles.

### 18.3. Configure Execution Order

The registration flow should contain the following executions:

| Execution | Requirement |
|---|---|
| Registration User Creation | Required |
| Profile Validation | Required |
| Password Validation | Required |
| reCAPTCHA | Retain existing setting |
| MOSIP Partner Role Assignment | Required |

Keep the custom execution after native user creation and
profile validation.

Preserve all existing security and validation executions.

### 18.4. Bind Registration Flow

Select the `mosip-registration` flow.

Click **Bind flow** and select **Registration flow**.

The active registration flow should be:

```text
Registration flow: mosip-registration
```

No additional Keycloak restart is required.

## 19. Verify MOSIP Backend Configuration

Ensure the MOSIP services communicate with the new
Keycloak instance.

### 19.1. Verify Keycloak Service

```bash
kubectl get svc,endpoints -n keycloak26
```

### 19.2. Verify Keycloak Host ConfigMap

```bash
kubectl get configmap keycloak-host \
  -n config-server \
  -o yaml
```

Expected internal configuration:

```yaml
data:
  keycloak-external-host: <keycloak-host>
  keycloak-internal-host: keycloak.keycloak26
  keycloak-internal-service-url: http://keycloak.keycloak26/auth/
  keycloak-internal-url: http://keycloak.keycloak26
```

If the configuration still points to the old Keycloak service,
update it with the new service details.

### 19.3. Verify ConfigMaps in Active Namespaces

```bash
kubectl get configmap -A | grep keycloak-host
```

Ensure that all active MOSIP services use the new Keycloak
configuration.

### 19.4. Verify PMS Properties

Verify the following existing properties in
`partner-management-default.properties`.

```properties
mosip.iam.admin-url=${keycloak.internal.url}/auth/admin/
```

```properties
mosip.role.pms.userconsent=AUTH_PARTNER,ABIS_PARTNER,SDK_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,CREDENTIAL_PARTNER,PARTNER_ADMIN,ONLINE_VERIFICATION_PARTNER,POLICYMANAGER
```

No changes to the PMS role authorization properties were
required in the validated environment.

### 19.5. Restart Dependent Services if Required

If the AuthManager configuration has changed or needs refreshing:

```bash
kubectl rollout restart deployment/authmanager \
  -n authmanager
```

```bash
kubectl rollout status deployment/authmanager \
  -n authmanager \
  --timeout=600s
```

Restart other affected services only if required.

The custom SPI deployment itself does not require
PMS or AuthManager restarts.

## 20. Test Partner Self-Registration

### 20.1. Monitor Keycloak Logs

```bash
kubectl logs -f -n keycloak26 keycloak-0 \
  | grep --line-buffered -Ei \
'MOSIP|REGISTER_ERROR|invalid_registration|exception|error'
```

### 20.2. Register a New Partner

Open the PMP application in an InPrivate browser window.

Click **Register**.

Enter the following details:

| Field | Example |
|---|---|
| Username | mosipkc26test01 |
| First Name | Test |
| Last Name | User |
| Organization Name | Test Organization |
| Partner Type | Authentication Partner |
| Email | Unique valid test email |
| Address | Valid test address |
| Phone Number | Valid test phone number |
| Language | English |
| Password | Valid password |

Click **Register**.

Complete the normal PMS onboarding steps, including
policy group selection and consent wherever applicable.

### 20.3. Verify Automatic Role Assignment Logs

Expected log format:

```text
MOSIP partner registration validation passed

MOSIP partner role assigned: userId=<UUID> role=AUTH_PARTNER
```

The exact log messages depend on the compiled source version.

## 21. Verify Automatic Role Assignment

Navigate to:

**Keycloak Admin Console → mosip → Users → Registered User → Role mapping**

Verify that the following role is automatically assigned:

```text
AUTH_PARTNER
```

Verify the registered user attributes under the Details tab.

> **Note:** No manual role assignment is required.

## 22. Verify PMS Database Registration

Connect to the PostgreSQL database using pgAdmin or psql.

```text
Database: mosip_pms
Schema: pms
Table: partner
```

Execute the following SQL query:

```sql
SELECT *
FROM pms.partner
WHERE id = 'mosipkc26test01';
```

Replace the username with the newly registered partner ID.

Verify that the partner record is automatically created
in the PMS database.

> **Note:** No manual database insertion is required.

### 22.1. Verify PMS Logs

```bash
kubectl logs -n pms deployment/pms-partner \
  --since=15m \
  | grep -Ei \
'partners|user-consent|policy.group|403|Access is denied|exception'
```

Verify that partner registration and consent requests
complete successfully.

If a mandatory policy group error occurs, verify the
required PMS policy group configuration and onboarding
process. Do not bypass the validation.

## 23. Verify PMP Login

Login to the PMP application using the newly registered
partner credentials.

Verify successful dashboard access.

For an Authentication Partner, verify the applicable
dashboard sections:

- Partner Certificate
- Policies
- Authentication Services

Logout and login again to verify that the role mapping
and partner registration persist.

## 24. End-to-End Workflow

```mermaid
flowchart TD
    A[PMP Self-Registration] --> B[Keycloak 26 User Profile]
    B --> C[Native Registration Validation]
    C --> D[MOSIP Custom Registration SPI]
    D --> E[Automatic Partner Role Assignment]
    E --> F[Authentication and Token Generation]
    F --> G[PMS Partner Registration]
    G --> H[(MOSIP PMS Database)]
    H --> I[Successful PMP Login]
    I --> J[PMP Dashboard]
```

## 25. SPI Deployment Architecture

```mermaid
flowchart TD
    A[Custom Java Source] --> B[Compile Using Keycloak 26 Libraries]
    B --> C[SPI JAR]
    C --> D[Kubernetes ConfigMap]
    D --> E[Keycloak StatefulSet Volume Mount]
    E --> F[Keycloak Providers Directory]
    F --> G[Custom Registration Flow]
    G --> H[Automatic Partner Role Assignment]
```

## 26. Project Directory Structure

```text
keycloak26-mosip-spi/
├── src/
│   └── main/
│       ├── java/
│       │   └── info/mosip/keycloak/provider/
│       │       └── CustomRegistrationProfile.java
│       └── resources/
│           └── META-INF/services/
│               └── org.keycloak.authentication.FormActionFactory
├── libs/
├── target/
│   └── mosip-keycloak26-spi-v2.jar
├── backup/
├── user-profile.json
├── keycloak-libraries.txt
├── spi-patch.yaml
├── mosip-keycloak26-spi-configmap-v2.yaml
└── README.md
```

## 27. Troubleshooting

| Issue | Resolution |
|---|---|
| Registration fields missing | Verify User Profile JSON |
| Partner dropdown missing | Verify options validator and select annotation |
| Registration page reloads | Verify SPI validation and HTML field names |
| Password fields cleared | Check invalid_registration errors |
| SPI not visible | Verify JAR mount and service provider file |
| Compilation failure | Verify Java version and dependencies |
| Role not assigned | Verify custom execution is Required |
| Role not assigned | Verify PMP client ID |
| Role not assigned | Verify registration flow binding |
| PMP returns 403 | Verify assigned role and token authorization |
| Partner record missing | Verify PMS registration logs |
| Policy group mandatory | Verify PMS policy group configuration |
| Updated JAR not loaded | Restart Keycloak StatefulSet |
| KC-SERVICES0047 warning | Expected internal SPI warning |

## 28. Rollback Procedure

### 28.1. Disable Custom SPI Execution

Navigate to:

**Authentication → Flows → mosip-registration**

Set:

```text
MOSIP Partner Role Assignment: Disabled
```

### 28.2. Restore Original Registration Flow

Bind the original `registration` flow.

### 28.3. Restore Previous StatefulSet Revision

```bash
kubectl rollout history statefulset/keycloak \
  -n keycloak26
```

Identify the revision before the custom SPI patch.

```bash
kubectl rollout undo statefulset/keycloak \
  -n keycloak26 \
  --to-revision=<PREVIOUS_REVISION>
```

```bash
kubectl rollout status statefulset/keycloak \
  -n keycloak26 \
  --timeout=600s
```

### 28.4. Remove SPI ConfigMap

Remove the ConfigMap only after confirming that the
StatefulSet no longer references it.

```bash
kubectl delete configmap mosip-keycloak26-spi \
  -n keycloak26
```

Restore the original User Profile JSON if required.

> **Note:** Removing the custom SPI restores native
> Keycloak registration behavior but removes automatic
> MOSIP partner role assignment.

## 29. Validation Checklist

- [x] Keycloak 26.7.4 deployed.
- [x] MOSIP registration attributes configured.
- [x] Six partner types available.
- [x] Custom SPI compiled.
- [x] SPI ConfigMap created.
- [x] Custom SPI mounted into Keycloak.
- [x] JAR checksums verified.
- [x] Custom registration flow configured.
- [x] Authentication Partner registration successful.
- [x] Automatic role assignment successful.
- [x] Automatic PMS database registration successful.
- [x] PMP login successful.
- [x] PMP dashboard accessible.
- [ ] Credential Partner registration testing.
- [ ] Device Provider registration testing.
- [ ] FTM Provider registration testing.
- [ ] ABIS Partner registration testing.
- [ ] SDK Partner registration testing.
- [ ] Unauthorized role assignment rejection testing.
- [ ] Other MOSIP client regression testing.
- [ ] Post-registration partnerType modification testing.

## 30. Final Result

| Validation | Status |
|---|---|
| MOSIP registration fields | Passed |
| Custom SPI deployment | Passed |
| Authentication Partner registration | Passed |
| Automatic role assignment | Passed |
| PMS database registration | Passed |
| PMP login | Passed |
| PMP dashboard access | Passed |
| Remaining partner types | Pending UAT |
| Docker image rebuild | Not required |
| Helm chart modification | Not required |
| Manual role assignment | Not required |
| Manual database insertion | Not required |

## 31. Important Notes

- Preserve the tested Java source and User Profile JSON.
- Verify all partner roles are authorized for self-registration.
- Complete all remaining functional and security tests before
  production deployment.
- Preserve the StatefulSet patch during future Helm upgrades.
- Retest the custom SPI during future Keycloak upgrades.
- Do not publish passwords, client secrets, authentication
  tokens or unredacted realm exports.
- Exclude local dependency libraries and sensitive backups
  from the Git repository.

## 32. Conclusion

MOSIP PMP self-registration has been successfully restored
in Keycloak 26.7.4 using User Profile JSON configuration
and a custom Service Provider Interface (SPI).

The Authentication Partner end-to-end test confirmed that:

- The user is automatically registered in Keycloak.
- The corresponding partner role is automatically assigned.
- The partner record is automatically created in the PMS database.
- The user can successfully login to PMP and access the dashboard.

The implementation was completed without rebuilding the
Docker image, modifying Helm charts, manually assigning
roles or manually inserting database records.

## References

- [MOSIP Keycloak Repository](https://github.com/mosip/keycloak)
- [MOSIP Keycloak v1.2.0.1](https://github.com/mosip/keycloak/tree/v1.2.0.1)
- [Keycloak Server Administration Guide](https://www.keycloak.org/docs/latest/server_admin/)
- [Keycloak Server Developer Guide](https://www.keycloak.org/docs/latest/server_development/)
- [MOSIP Partner Management Services](https://github.com/mosip/partner-management-services)
- [Keycloak 26.7.4 Upgrading Guide](https://www.keycloak.org/docs/26.7.4/upgrading/)
