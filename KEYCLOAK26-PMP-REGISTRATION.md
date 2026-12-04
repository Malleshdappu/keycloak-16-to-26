# MOSIP PMP Self-Registration with Keycloak 26.7.4

## 1. Overview

This document provides the end-to-end implementation steps to restore
MOSIP Partner Management Portal (PMP) self-registration after migrating
from Keycloak 16 to Keycloak 26.7.4.

The implementation includes:

- Configuring MOSIP-specific registration fields.
- Developing a Keycloak 26-compatible Custom Registration SPI.
- Automatically assigning partner roles during self-registration.
- Automatically registering partners in the PMS database.
- Enabling successful PMP login.

### Implementation Highlights

- No Docker image rebuild.
- No Helm chart modification.
- No manual partner role assignment.
- No manual database insertion.

## 2. Environment Details

| Component | Configuration |
|---|---|
| Source Keycloak | Keycloak 16 |
| Target Keycloak | Keycloak 26.7.4 |
| Keycloak Namespace | keycloak26 |
| Keycloak StatefulSet | keycloak |
| Keycloak Pod | keycloak-0 |
| Keycloak Image | quay.io/keycloak/keycloak:26.7.4 |
| Realm | mosip |
| PMP Client ID | mosip-pms-client |
| PMS Namespace | pms |
| PMS Database | mosip_pms |
| Working Directory | ~/keycloak26-pmp-registration |

> **Note:** Replace the namespace, pod name, URLs and other
> environment-specific values wherever applicable.

## 3. Prerequisites

- Keycloak 26.7.4 deployed successfully.
- MOSIP realm, users, clients and roles migrated.
- PMS and AuthManager services running.
- Kubernetes cluster access.
- Keycloak Admin Console access.
- PostgreSQL read access for validation.
- Ubuntu, WSL or Linux workstation.
- Java 21 JDK.
- Git, kubectl, curl, jq and Python 3.

## 4. Command Execution Locations

Follow the execution location mentioned in each section.

| Execution Location | Description |
|---|---|
| Workstation | Local Ubuntu, WSL or Linux jumpbox |
| Keycloak Admin Console | Keycloak configuration through browser |
| Browser Console | Browser Developer Tools |
| Keycloak Pod | Accessed using kubectl exec from workstation |
| PostgreSQL | SQL Query Tool in pgAdmin or psql |

All shell commands in this guide are executed from the workstation
unless explicitly mentioned otherwise.

There is no requirement to manually enter the Keycloak container
to compile the SPI.

## 5. Prepare the Working Environment

**Execution location:** Workstation

**Working directory:** Home directory

### 5.1. Install Required Packages

```bash
cd ~

sudo apt update

sudo apt install -y \
  openjdk-21-jdk \
  git \
  jq \
  curl \
  python3
```

Verify the installed tools:

```bash
java -version

javac -version

git --version

jq --version

python3 --version

kubectl version --client
```

Ensure that Java and javac use version 21.

### 5.2. Verify Kubernetes Cluster Access

```bash
cd ~

kubectl config current-context

kubectl get nodes

kubectl get pods -n keycloak26
```

Expected output:

```text
NAME                    READY   STATUS    RESTARTS
keycloak-0              1/1     Running   0
keycloak-postgresql-0   1/1     Running   0
```

> **Important:** Verify that kubectl is connected to the correct
> Kubernetes cluster before executing any modification commands.

### 5.3. Create the Project Directory

```bash
cd ~

mkdir -p keycloak26-pmp-registration

cd ~/keycloak26-pmp-registration
```

Create the required directories:

```bash
mkdir -p config

mkdir -p backup

mkdir -p libs

mkdir -p target

mkdir -p manifests

mkdir -p reference

mkdir -p src/main/java/info/mosip/keycloak/provider

mkdir -p src/main/resources/META-INF/services
```

Verify the current directory:

```bash
pwd

ls -l
```

Expected directory structure:

```text
keycloak26-pmp-registration/
├── backup/
├── config/
├── libs/
├── manifests/
├── reference/
├── src/
└── target/
```

All files generated in the following sections will be maintained
inside this project directory.

## 6. Configure Keycloak User Profile

By default, Keycloak 26 provides standard registration attributes
such as username, email, first name and last name.

MOSIP PMP requires additional registration attributes.

| Attribute | Display Name | Input Type |
|---|---|---|
| organizationName | Organization Name | Text |
| partnerType | Partner Type | Dropdown |
| address | Address | Text |
| phoneNumber | Phone Number | Text |
| langCode | Language | Dropdown |

### 6.1. Back Up Existing User Profile JSON

**Execution location:** Keycloak Admin Console

Open:

```text
https://<keycloak-host>/auth/admin/
```

Select the `mosip` realm.

Navigate to:

```text
Realm settings → User profile → JSON editor
```

Copy the complete existing JSON configuration.

Do not modify the JSON at this stage.

### 6.2. Save the Existing JSON on the Workstation

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Create the backup file:

```bash
nano backup/user-profile-original.json
```

Paste the complete JSON copied from the Keycloak Admin Console.

Save the file using:

```text
Ctrl + O
Enter
Ctrl + X
```

Validate the JSON syntax:

```bash
python3 -m json.tool \
  backup/user-profile-original.json \
  > /dev/null \
  && echo "Original JSON is valid"
```

Expected output:

```text
Original JSON is valid
```

Verify the existing attributes:

```bash
jq -r '.attributes[].name' \
  backup/user-profile-original.json
```

Example output:

```text
username
email
firstName
lastName
```

Additional existing attributes may also be present.

Verify that the JSON contains an attributes array:

```bash
jq -e '
  type == "object" and
  (.attributes | type == "array")
' backup/user-profile-original.json
```

Expected output:

```text
true
```

> **Important:** Do not continue if the JSON validation fails.
> Copy the complete original JSON again and validate it.

### 6.3. Create Additional MOSIP Attributes JSON

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Create a separate JSON file containing only the required
MOSIP-specific attributes.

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
EOF
```

> **Note:** This file contains only the five additional MOSIP
> attributes. It is not the complete Keycloak User Profile JSON.
>
> The language options, validation lengths and permissions are
> reference settings. Verify them against the actual working
> MOSIP environment before applying.
>
> Mandatory User Profile attributes can affect other clients
> and existing users in the same realm. Review whether the
> attributes should be mandatory at realm level or enforced
> specifically through the PMP registration SPI.
>
> Review user-editable partnerType permissions before production
> rollout to prevent inconsistencies between the stored partner
> type and assigned realm role.

### 6.4. Validate Additional Attributes JSON

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

```bash
python3 -m json.tool \
  config/mosip-registration-attributes.json \
  > /dev/null \
  && echo "MOSIP attributes JSON is valid"
```

Verify the attribute names:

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

### 6.5. Check for Existing MOSIP Attributes

Before merging, check whether any MOSIP attributes already
exist in the original User Profile.

```bash
cd ~/keycloak26-pmp-registration
```

```bash
jq --slurpfile extra config/mosip-registration-attributes.json '
  .attributes[]
  | select(
      .name as $name
      | any($extra[0][]; .name == $name)
    )
' backup/user-profile-original.json
```

If no output is returned, the additional attributes do not
already exist.

If any attributes are returned, review their existing
configuration before proceeding.

The merge command in the next section preserves existing
attributes instead of creating duplicate entries.

### 6.6. Merge Original JSON and Additional Attributes

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Execute:

```bash
jq --slurpfile extra config/mosip-registration-attributes.json '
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
' backup/user-profile-original.json \
  > config/user-profile-final.json
```

This command:

- Preserves the complete original JSON.
- Preserves existing attributes and their configurations.
- Preserves existing groups and other top-level settings.
- Adds only missing MOSIP attributes.
- Avoids duplicate attribute names.
- Automatically handles commas and brackets.

> **Note:** If an existing MOSIP attribute has an incorrect
> configuration, this command will preserve it. Review and
> correct that attribute separately rather than creating a
> duplicate.

### 6.7. Understand the JSON Merge

The original JSON structure may look like:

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
    }
  ],
  "groups": []
}
```

After merging, the structure will look like:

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

The above examples are simplified to explain the structure.

Do not copy these simplified examples into Keycloak.

The generated `config/user-profile-final.json` contains
the complete attribute definitions and original configuration.

### 6.8. Validate the Final JSON

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Validate JSON syntax:

```bash
python3 -m json.tool \
  config/user-profile-final.json \
  > /dev/null \
  && echo "Final User Profile JSON is valid"
```

Verify all attribute names:

```bash
jq -r '.attributes[].name' \
  config/user-profile-final.json
```

Expected output includes:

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

Other existing attributes will also be preserved.

Check for duplicate attribute names:

```bash
jq -r '.attributes[].name' \
  config/user-profile-final.json \
  | sort \
  | uniq -d
```

Expected output:

```text
No output
```

Verify that all five MOSIP attributes exist:

```bash
jq -e '
  [.attributes[].name] as $names
  |
  (
    [
      "organizationName",
      "partnerType",
      "address",
      "phoneNumber",
      "langCode"
    ] - $names
  ) | length == 0
' config/user-profile-final.json
```

Expected output:

```text
true
```

Verify that existing non-attribute settings are unchanged:

```bash
diff -u \
  <(jq -S 'del(.attributes)' backup/user-profile-original.json) \
  <(jq -S 'del(.attributes)' config/user-profile-final.json)
```

Expected output:

```text
No output
```

Review the complete changes:

```bash
diff -u \
  backup/user-profile-original.json \
  config/user-profile-final.json
```

The differences should contain the intended additional attributes
and may include JSON formatting changes.

### 6.9. Apply the Complete User Profile JSON

**Execution location:** Workstation and Keycloak Admin Console

Display the final JSON:

```bash
cd ~/keycloak26-pmp-registration

cat config/user-profile-final.json
```

Copy the complete output.

Alternatively, open the file in an editor:

```bash
nano config/user-profile-final.json
```

Navigate to the Keycloak Admin Console:

```text
mosip → Realm settings → User profile → JSON editor
```

Perform the following steps:

1. Click inside the existing JSON editor.
2. Press Ctrl + A to select the complete existing JSON.
3. Replace it with the complete content of
   `config/user-profile-final.json`.
4. Click Save.
5. Verify that Keycloak accepts the configuration.

> **Important:** At this stage, replace the entire editor
> content with the generated final JSON.
>
> Do not paste only `mosip-registration-attributes.json`
> into the editor.
>
> The final JSON already contains the original configuration
> and the additional MOSIP attributes.

Navigate to the Attributes tab and verify that the five
MOSIP attributes are available.

### 6.10. User Profile JSON Files Summary

| File | Purpose |
|---|---|
| backup/user-profile-original.json | Complete original configuration |
| config/mosip-registration-attributes.json | Only five MOSIP attributes |
| config/user-profile-final.json | Complete merged configuration |

Only `config/user-profile-final.json` should be pasted
into the Keycloak JSON editor.

## 7. Enable User Self-Registration

**Execution location:** Keycloak Admin Console

Navigate to:

```text
mosip → Realm settings → Login
```

Enable:

```text
User registration: ON
```

Retain existing approved settings for:

- Email verification.
- Password policy.
- Duplicate email handling.
- CAPTCHA.
- Other authentication security settings.

Click Save.

No Keycloak restart is required.

## 8. Verify PMP Registration Fields

**Execution location:** Browser

Open the PMP application:

```text
https://<pmp-host>
```

Use an InPrivate or Incognito browser window.

Click Register.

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

### 8.1. Verify Registration Field Names

**Execution location:** Browser Developer Tools

Open the registration page.

Press F12 and select the Console tab.

Execute:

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

### 8.2. Verify Partner Type Dropdown Values

Execute the following in the same Browser Console:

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

Expected values:

| Value | Label |
|---|---|
| DEVICE_PROVIDER | Device Provider |
| FTM_PROVIDER | FTM Provider |
| AUTH_PARTNER | Authentication Partner |
| CREDENTIAL_PARTNER | Credential Partner or ISP |
| ABIS_PARTNER | ABIS Partner |
| SDK_PARTNER | SDK Partner |

> **Important:** Do not complete partner registration until
> the custom SPI and registration flow are configured.

## 9. Verify Existing Partner Roles

**Execution location:** Keycloak Admin Console

Navigate to:

```text
mosip → Realm roles
```

Verify the following roles:

```text
AUTH_PARTNER
CREDENTIAL_PARTNER
DEVICE_PROVIDER
FTM_PROVIDER
ABIS_PARTNER
SDK_PARTNER
```

These roles should already exist after the MOSIP realm migration.

Verify that the migrated roles retain their original permissions
and are authorized for self-registration.

Do not add these roles to `default-roles-mosip`.

## 10. Analyze the Original MOSIP Custom SPI

The original MOSIP Keycloak implementation contains a custom
registration SPI that assigns the selected partner role
automatically.

The standard Keycloak 26 image does not contain this provider.

### 10.1. Clone the Original MOSIP Keycloak Repository

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration/reference

```bash
cd ~/keycloak26-pmp-registration/reference
```

```bash
git clone https://github.com/mosip/keycloak.git
```

If the repository already exists, skip the clone command.

```bash
cd ~/keycloak26-pmp-registration/reference/keycloak

git checkout v1.2.0.1
```

Verify:

```bash
git describe --tags --exact-match

pwd
```

Expected tag:

```text
v1.2.0.1
```

### 10.2. Verify Original Registration Options

**Working directory:** ~/keycloak26-pmp-registration/reference/keycloak

```bash
cd ~/keycloak26-pmp-registration/reference/keycloak
```

```bash
git grep -n -E \
'AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER' \
v1.2.0.1 -- keycloak-artemis/theme/base/login/register.ftl
```

This confirms that the original MOSIP registration form
supports the six partner types.

### 10.3. Locate the Original SPI JAR

```bash
cd ~/keycloak26-pmp-registration/reference/keycloak
```

```bash
ls -lh \
keycloak-artemis/standalone/deployments/spi-keycloak.jar
```

### 10.4. Verify Original Role Assignment Logic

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

### 10.5. Compatibility Changes Required

| Keycloak 16 | Keycloak 26 |
|---|---|
| WildFly | Quarkus |
| javax.ws.rs | jakarta.ws.rs |
| RESTEasy HttpRequest | Keycloak HttpRequest |
| user.attributes.partnerType | partnerType |
| user.attributes.organizationName | organizationName |
| user.attributes.phoneNumber | phoneNumber |
| user.attributes.address | address |
| standalone/deployments | /opt/keycloak/providers |

A new compatible SPI is required to restore the functionality.

## 11. Copy Keycloak 26 Dependencies

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

### 11.1. Verify the Running Keycloak Image

```bash
cd ~/keycloak26-pmp-registration
```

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

### 11.2. List Keycloak Libraries

```bash
cd ~/keycloak26-pmp-registration
```

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  ls /opt/keycloak/lib/lib/main/
```

### 11.3. Generate Required Libraries List

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  ls /opt/keycloak/lib/lib/main/ \
  | grep '\.jar$' \
  | grep -Ei 'keycloak|jakarta|resteasy|jboss-logging' \
  > config/keycloak-libraries.txt
```

Verify:

```bash
cat config/keycloak-libraries.txt

wc -l config/keycloak-libraries.txt
```

### 11.4. Copy Libraries to the Workstation

```bash
cd ~/keycloak26-pmp-registration
```

```bash
(
  set -e

  test -s config/keycloak-libraries.txt

  while IFS= read -r JAR; do

    echo "Copying $JAR"

    kubectl exec -n keycloak26 keycloak-0 -- \
      cat "/opt/keycloak/lib/lib/main/$JAR" \
      > "libs/$JAR" || {
        rm -f "libs/$JAR"
        exit 1
      }

  done < config/keycloak-libraries.txt

  echo "LIBRARY COPY COMPLETED"
)
```

The libraries are copied from the running Keycloak pod
to the local `libs` directory.

This approach does not require tar inside the container.

### 11.5. Verify Downloaded Libraries

```bash
cd ~/keycloak26-pmp-registration
```

```bash
find libs -name '*.jar' | wc -l

du -sh libs
```

Validate all JAR files:

```bash
(
  set -e

  for JAR in libs/*.jar; do

    jar tf "$JAR" >/dev/null || {
      echo "Invalid JAR: $JAR"
      exit 1
    }

  done

  echo "ALL JAR FILES ARE VALID"
)
```

If compilation reports missing dependencies, copy the
required additional JARs from the same Keycloak installation.

## 12. Develop the Custom Registration SPI

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

### 12.1. Create Java Source File

```bash
cd ~/keycloak26-pmp-registration
```

Execute the following complete command to create the
Java source file.

```bash
cat > src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java <<'EOF'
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

            errors.add(
                new FormMessage(field, message)
            );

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
EOF
```

> **Note:** The above source is a consolidated reference
> implementation of the working V2 SPI, including additional
> validation logging and a submitted-versus-stored partner
> type comparison. Use the exact validated Java source from
> the working environment when publishing a tested release.

### 12.2. Verify Java Source

```bash
cd ~/keycloak26-pmp-registration
```

```bash
ls -lh \
src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
```

Verify that the legacy registration attribute prefix
is not present:

```bash
grep -n 'user\.attributes\.' \
src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
```

Expected output:

```text
No output
```

Verify the role assignment implementation:

```bash
grep -nE \
'PARTNER_TYPE|getFirstAttribute|grantRole|ALLOWED_ROLES' \
src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
```

### 12.3. Custom SPI Functionality

The custom SPI performs the following operations:

- Restricts role assignment to the mosip realm.
- Restricts role assignment to the configured PMP client.
- Validates mandatory registration fields.
- Validates the selected partner type.
- Verifies that the corresponding realm role exists.
- Retrieves the stored partnerType attribute.
- Assigns the corresponding role automatically.

> **Security Note:** The client ID and role allowlist are not
> substitutes for partner eligibility and approval controls.
> Only roles authorized for self-registration should be
> included in the allowlist.

## 13. Register the Custom SPI Provider

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Create the service provider configuration file:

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

This file enables Keycloak to discover the custom provider
during startup.

## 14. Compile and Generate the Custom SPI JAR

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

Do not execute the following commands inside the Keycloak pod.

### 14.1. Verify Java and Dependencies

```bash
cd ~/keycloak26-pmp-registration
```

```bash
java -version

javac -version

find libs -name '*.jar' | wc -l
```

### 14.2. Compile and Package the SPI

Execute the following commands together:

```bash
cd ~/keycloak26-pmp-registration
```

```bash
(
  set -e

  KC_CP=$(find "$PWD/libs" -name '*.jar' | paste -sd ':' -)

  SRC=src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java

  BUILD_DIR=$(mktemp -d "$PWD/classes-v2.XXXXXX")

  test -n "$KC_CP"

  test -f "$SRC"

  javac --release 21 \
    -classpath "$KC_CP" \
    -d "$BUILD_DIR" \
    "$SRC"

  cp -r src/main/resources/* "$BUILD_DIR/"

  jar --create \
    --file target/mosip-keycloak26-spi-v2.jar \
    -C "$BUILD_DIR" .

  echo "SPI V2 BUILD SUCCESSFUL"
)
```

Expected output:

```text
SPI V2 BUILD SUCCESSFUL
```

The generated JAR will be available at:

```text
~/keycloak26-pmp-registration/target/mosip-keycloak26-spi-v2.jar
```

Do not continue if compilation fails.

### 14.3. Verify Generated JAR

```bash
cd ~/keycloak26-pmp-registration
```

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

### 14.4. Verify Role Assignment Logic

```bash
javap \
  -classpath target/mosip-keycloak26-spi-v2.jar \
  -p -c info.mosip.keycloak.provider.CustomRegistrationProfile \
  | grep -E \
'AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER|getFirstAttribute|grantRole'
```

Verify that all six partner roles, getFirstAttribute()
and grantRole() are present.

## 15. Back Up Existing Keycloak Configuration

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Create a timestamped backup directory:

```bash
BACKUP_DIR="backup/pre-spi-$(date +%Y%m%d-%H%M%S)"

mkdir -p "$BACKUP_DIR"

echo "$BACKUP_DIR" > backup/latest-backup-path.txt
```

Back up the StatefulSet:

```bash
kubectl get statefulset keycloak \
  -n keycloak26 \
  -o yaml > "$BACKUP_DIR/keycloak-statefulset.yaml"
```

Back up rollout history:

```bash
kubectl rollout history statefulset/keycloak \
  -n keycloak26 \
  > "$BACKUP_DIR/rollout-history.txt"
```

Back up the existing SPI ConfigMap, if available:

```bash
if kubectl get configmap mosip-keycloak26-spi \
    -n keycloak26 >/dev/null 2>&1; then

  kubectl get configmap mosip-keycloak26-spi \
    -n keycloak26 \
    -o yaml > "$BACKUP_DIR/spi-configmap.yaml"

  kubectl get configmap mosip-keycloak26-spi \
    -n keycloak26 \
    -o json \
    | jq -r '.binaryData["mosip-keycloak26-spi.jar"]' \
    | base64 -d \
    > "$BACKUP_DIR/previous-spi.jar"

fi
```

Verify the backup:

```bash
ls -lh "$BACKUP_DIR"
```

> **Note:** Keep the original User Profile JSON and
> Kubernetes backups for rollback. Do not publish
> environment-specific backups in a public repository.

## 16. Create SPI ConfigMap

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

### 16.1. Generate ConfigMap YAML

```bash
cd ~/keycloak26-pmp-registration
```

```bash
kubectl create configmap mosip-keycloak26-spi \
  -n keycloak26 \
  --from-file=mosip-keycloak26-spi.jar=target/mosip-keycloak26-spi-v2.jar \
  --dry-run=client \
  -o yaml > manifests/mosip-keycloak26-spi-configmap.yaml
```

Verify:

```bash
ls -lh manifests/mosip-keycloak26-spi-configmap.yaml
```

### 16.2. Apply ConfigMap

```bash
cd ~/keycloak26-pmp-registration
```

```bash
kubectl apply \
  -f manifests/mosip-keycloak26-spi-configmap.yaml
```

Verify:

```bash
kubectl get configmap mosip-keycloak26-spi \
  -n keycloak26
```

### 16.3. Verify JAR Checksums

Local JAR:

```bash
cd ~/keycloak26-pmp-registration
```

```bash
sha256sum target/mosip-keycloak26-spi-v2.jar
```

ConfigMap JAR:

```bash
kubectl get configmap mosip-keycloak26-spi \
  -n keycloak26 \
  -o json \
  | jq -r '.binaryData["mosip-keycloak26-spi.jar"]' \
  | base64 -d \
  | sha256sum
```

Both checksums must match.

Do not continue if the checksums are different.

## 17. Mount Custom SPI into Keycloak

### 17.1. Verify PMP Client ID

**Execution location:** Keycloak Admin Console

Navigate to:

```text
mosip → Clients
```

Verify that the PMP client ID is:

```text
mosip-pms-client
```

The client ID can also be verified from the client_id
parameter in the PMP authentication URL.

### 17.2. Create StatefulSet Patch

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

```bash
cat > manifests/spi-patch.yaml <<'EOF'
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

Verify the patch:

```bash
cat manifests/spi-patch.yaml
```

### 17.3. Verify Keycloak Startup Configuration

```bash
kubectl get statefulset keycloak \
  -n keycloak26 \
  -o json \
  | jq '
    .spec.template.spec.containers[]
    | select(.name == "keycloak")
    | {
        image,
        command,
        args,
        securityContext
      }
  '
```

The validated environment uses the standard Keycloak
start command, which discovers and installs custom
providers during startup.

If Keycloak uses `start --optimized` or a read-only
installation, review the provider build requirements
before applying this procedure.

### 17.4. Validate StatefulSet Patch

```bash
cd ~/keycloak26-pmp-registration
```

```bash
kubectl patch statefulset keycloak \
  -n keycloak26 \
  --type=strategic \
  --patch-file manifests/spi-patch.yaml \
  --dry-run=server \
  -o name
```

Expected output:

```text
statefulset.apps/keycloak
```

### 17.5. Apply StatefulSet Patch

```bash
cd ~/keycloak26-pmp-registration
```

```bash
kubectl patch statefulset keycloak \
  -n keycloak26 \
  --type=strategic \
  --patch-file manifests/spi-patch.yaml
```

Expected output:

```text
statefulset.apps/keycloak patched
```

Applying the patch changes the pod template and
automatically triggers a rollout when the StatefulSet
uses the RollingUpdate strategy.

### 17.6. Monitor Keycloak Rollout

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

> **Important:** If the StatefulSet patch is already present
> and only the ConfigMap JAR is updated, execute the
> following restart command instead of applying an
> unnecessary additional patch.

```bash
kubectl rollout restart statefulset/keycloak \
  -n keycloak26
```

```bash
kubectl rollout status statefulset/keycloak \
  -n keycloak26 \
  --timeout=600s
```

The restart is required because the ConfigMap JAR is
mounted using subPath.

A single-replica Keycloak deployment will experience
temporary authentication downtime.

## 18. Verify Custom SPI Deployment

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

### 18.1. Verify Mounted JAR

```bash
cd ~/keycloak26-pmp-registration
```

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  ls -lh /opt/keycloak/providers/
```

Expected output includes:

```text
mosip-keycloak26-spi.jar
```

### 18.2. Verify All Three Checksums

```bash
cd ~/keycloak26-pmp-registration
```

```bash
echo "Local JAR:"

sha256sum target/mosip-keycloak26-spi-v2.jar

echo "ConfigMap JAR:"

kubectl get configmap mosip-keycloak26-spi \
  -n keycloak26 \
  -o json \
  | jq -r '.binaryData["mosip-keycloak26-spi.jar"]' \
  | base64 -d \
  | sha256sum

echo "Mounted JAR:"

kubectl exec -n keycloak26 keycloak-0 -- \
  cat /opt/keycloak/providers/mosip-keycloak26-spi.jar \
  | sha256sum
```

All three checksums must match.

### 18.3. Verify Environment Variable

```bash
kubectl exec -n keycloak26 keycloak-0 -- \
  printenv MOSIP_PMP_CLIENT_ID
```

Expected output:

```text
mosip-pms-client
```

### 18.4. Verify Keycloak Startup Logs

```bash
kubectl logs -n keycloak26 keycloak-0 \
  | grep -Ei \
'mosip|provider|augmentation|error|exception'
```

Expected messages include:

```text
mosip-partner-role-assignment

Quarkus augmentation completed
```

The following warning may also appear:

```text
KC-SERVICES0047
```

This warning indicates that the provider implements an
internal Keycloak SPI.

It does not indicate a deployment failure, but the
provider must be retested during future Keycloak upgrades.

### 18.5. Verify Keycloak Connectivity

**Execution location:** Workstation

Set the actual Keycloak URL:

```bash
KEYCLOAK_URL='https://iam.example.org/auth'
```

Replace `iam.example.org` with the actual Keycloak hostname.

```bash
curl -fsS \
  "$KEYCLOAK_URL/realms/mosip/.well-known/openid-configuration" \
  | jq -r '.issuer'
```

Expected output:

```text
https://iam.example.org/auth/realms/mosip
```

## 19. Configure Custom Registration Authentication Flow

**Execution location:** Keycloak Admin Console

Deploying the SPI JAR alone is not sufficient.

The custom provider must be configured in the Keycloak
registration authentication flow.

### 19.1. Duplicate Existing Registration Flow

Navigate to:

```text
mosip → Authentication → Flows
```

Select the existing `registration` flow.

Click Duplicate.

Enter the new flow name:

```text
mosip-registration
```

Click Save.

### 19.2. Add Custom Registration Execution

Open the `mosip-registration` flow.

Inside the Registration Form subflow:

1. Click Add execution.
2. Search for MOSIP Partner Role Assignment.
3. Select the provider.
4. Click Add.

If the provider is not available, verify the mounted
JAR and Keycloak startup logs.

### 19.3. Configure Execution Order

The final registration flow should contain:

| Execution | Requirement |
|---|---|
| Registration Form | Required |
| Registration User Creation | Required |
| Profile Validation | Required |
| Password Validation | Required |
| reCAPTCHA | Retain existing setting |
| MOSIP Partner Role Assignment | Required |

Keep the custom execution after native user creation
and profile validation.

Preserve all existing validation and security executions.

### 19.4. Enable Custom SPI

Set the execution requirement to:

```text
MOSIP Partner Role Assignment: Required
```

Enable the execution only after verifying the approved
self-registration roles.

### 19.5. Bind Custom Registration Flow

Navigate to:

```text
Authentication → Flows → mosip-registration
```

Click Bind flow.

Select:

```text
Registration flow
```

Verify the active registration flow:

```text
mosip-registration
```

No additional Keycloak restart is required.

## 20. Verify MOSIP Backend Keycloak Configuration

MOSIP backend services must communicate with the
new Keycloak instance.

### 20.1. Verify Keycloak Service and Endpoints

**Execution location:** Workstation

**Working directory:** Any directory

```bash
kubectl get svc,endpoints -n keycloak26
```

Verify that the Keycloak service has active endpoints.

### 20.2. Verify Keycloak Host ConfigMap

```bash
kubectl get configmap keycloak-host \
  -n config-server \
  -o yaml
```

Expected configuration:

```yaml
data:
  keycloak-external-host: iam.example.org
  keycloak-internal-host: keycloak.keycloak26
  keycloak-internal-service-url: http://keycloak.keycloak26/auth/
  keycloak-internal-url: http://keycloak.keycloak26
```

Replace the external hostname with the actual hostname.

### 20.3. Update ConfigMap if Required

Execute this step only if the ConfigMap still points
to the old Keycloak instance.

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Back up the existing ConfigMap:

```bash
kubectl get configmap keycloak-host \
  -n config-server \
  -o yaml > backup/keycloak-host-config-server.yaml
```

Update only the internal Keycloak values:

```bash
kubectl patch configmap keycloak-host \
  -n config-server \
  --type=merge \
  -p '{
    "data": {
      "keycloak-internal-host": "keycloak.keycloak26",
      "keycloak-internal-service-url": "http://keycloak.keycloak26/auth/",
      "keycloak-internal-url": "http://keycloak.keycloak26"
    }
  }'
```

Verify:

```bash
kubectl get configmap keycloak-host \
  -n config-server \
  -o yaml
```

### 20.4. Verify Keycloak ConfigMaps in Active Namespaces

```bash
kubectl get configmap -A \
  | grep keycloak-host
```

Display the configured internal Keycloak URLs:

```bash
kubectl get configmap -A -o json \
  | jq -r '
    .items[]
    | select(.metadata.name == "keycloak-host")
    | [
        .metadata.namespace,
        .data["keycloak-internal-host"],
        .data["keycloak-internal-url"]
      ]
    | @tsv
  '
```

Verify that active MOSIP namespaces use the new
Keycloak service.

Update any stale ConfigMaps using the environment's
approved configuration synchronization process.

Do not modify the old Keycloak namespace if it is
retained for rollback.

### 20.5. Verify PMS Configuration

**Execution location:** MOSIP configuration repository

**Working directory:** Existing mosip-config repository

Navigate to the actual local mosip-config repository.

For example:

```bash
cd ~/mosip-config
```

Replace the path if the repository is maintained
in a different location.

Locate the property file:

```bash
find . -name 'partner-management-default.properties'
```

Verify the required properties:

```bash
find . -name 'partner-management-default.properties' \
  -exec grep -HnE \
  '^mosip\.iam\.admin-url|^mosip\.role\.pms\.userconsent' {} \;
```

Expected existing configuration:

```properties
mosip.iam.admin-url=${keycloak.internal.url}/auth/admin/
```

```properties
mosip.role.pms.userconsent=AUTH_PARTNER,ABIS_PARTNER,SDK_PARTNER,DEVICE_PROVIDER,FTM_PROVIDER,CREDENTIAL_PARTNER,PARTNER_ADMIN,ONLINE_VERIFICATION_PARTNER,POLICYMANAGER
```

No changes to PMS role authorization properties were
required in the validated environment.

Do not change PMS registration flags or manually insert
database records as a workaround.

### 20.6. Restart Dependent Services if Required

**Execution location:** Workstation

**Working directory:** Any directory

Restart dependent services only if their Keycloak
configuration has changed or needs refreshing.

For AuthManager:

```bash
kubectl get deployments -n authmanager
```

```bash
kubectl rollout restart deployment/authmanager \
  -n authmanager
```

```bash
kubectl rollout status deployment/authmanager \
  -n authmanager \
  --timeout=600s
```

The custom SPI deployment itself does not require
additional PMS or AuthManager restarts.

## 21. Test End-to-End Partner Registration

### 21.1. Monitor Keycloak Logs

**Execution location:** Workstation

**Working directory:** Any directory

Open a separate terminal:

```bash
kubectl logs -f -n keycloak26 keycloak-0 \
  | grep --line-buffered -Ei \
'MOSIP|REGISTER_ERROR|invalid_registration|exception|error'
```

### 21.2. Monitor PMS Logs

Open another terminal:

```bash
kubectl logs -f -n pms deployment/pms-partner \
  | grep --line-buffered -Ei \
'partners|user-consent|policy.group|403|exception'
```

### 21.3. Register a New Partner

**Execution location:** Browser

Open the PMP application in an InPrivate browser window.

```text
https://<pmp-host>
```

Click Register.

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

Click Register.

Complete the normal PMP onboarding steps, including
policy group selection and consent wherever applicable.

### 21.4. Verify Registration Logs

Expected log format for the reference SPI implementation:

```text
MOSIP partner registration validation passed

MOSIP partner role assigned: userId=<UUID> role=AUTH_PARTNER
```

The exact log messages depend on the compiled Java source.

## 22. Verify Automatic Partner Role Assignment

**Execution location:** Keycloak Admin Console

Navigate to:

```text
mosip → Users → mosipkc26test01 → Role mapping
```

Verify that the following role is automatically assigned:

```text
AUTH_PARTNER
```

Verify the user attributes under the Details tab.

| Attribute | Expected Value |
|---|---|
| organizationName | Test Organization |
| partnerType | AUTH_PARTNER |
| address | Registered address |
| phoneNumber | Registered phone number |
| langCode | eng |

No manual role assignment is required.

## 23. Verify PMS Database Registration

The custom SPI assigns the partner role in Keycloak.

The PMS application is responsible for creating the
partner record in PostgreSQL.

### 23.1. Connect to PostgreSQL

**Execution location:** pgAdmin

Connect to the MOSIP PostgreSQL server.

Navigate to:

```text
Databases → mosip_pms → Schemas → pms → Tables → partner
```

Open Query Tool for the `mosip_pms` database.

### 23.2. Verify Database Connection

Execute the following SQL query:

```sql
SELECT current_database();
```

Expected output:

```text
mosip_pms
```

### 23.3. Verify Registered Partner

Execute:

```sql
SELECT *
FROM pms.partner
WHERE id = 'mosipkc26test01';
```

Replace the partner ID with the newly registered partner ID.

Expected result:

```text
One partner record returned
```

Verify the organization, partner type and applicable
policy group details.

No manual INSERT or UPDATE statement is required.

### 23.4. Verify PMS Logs

**Execution location:** Workstation

**Working directory:** Any directory

```bash
kubectl logs -n pms deployment/pms-partner \
  --since=15m \
  | grep -Ei \
'partners|user-consent|policy.group|403|Access is denied|exception'
```

Verify that partner registration and consent requests
complete successfully.

If a mandatory policy group error occurs, verify the
normal PMS policy group configuration and onboarding process.

Do not bypass PMS validation.

## 24. Verify Successful PMP Login

**Execution location:** Browser

Open:

```text
https://<pmp-host>
```

Login using the newly registered partner credentials.

Verify successful access to the PMP dashboard.

For an Authentication Partner, the dashboard should
display the applicable services:

- Partner Certificate
- Policies
- Authentication Services

Logout and login again to verify that the assigned role
and partner registration persist.

## 25. End-to-End Registration Workflow

```mermaid
flowchart TD
    A[PMP Self-Registration] --> B[Keycloak User Profile]
    B --> C[Native Registration Validation]
    C --> D[MOSIP Custom Registration SPI]
    D --> E[Automatic Partner Role Assignment]
    E --> F[Authentication and Token Generation]
    F --> G[PMS Partner Registration]
    G --> H[(MOSIP PMS Database)]
    H --> I[Successful PMP Login]
    I --> J[PMP Dashboard]
```

## 26. SPI Deployment Architecture

```mermaid
flowchart TD
    A[Workstation Java Source] --> B[Keycloak 26 Dependencies]
    B --> C[Compile Custom SPI]
    C --> D[SPI JAR]
    D --> E[Kubernetes ConfigMap]
    E --> F[Keycloak StatefulSet Volume Mount]
    F --> G[Keycloak Providers Directory]
    G --> H[Custom Registration Flow]
    H --> I[Automatic Partner Role Assignment]
```

## 27. User Profile JSON Configuration Workflow

```mermaid
flowchart TD
    A[Existing Keycloak User Profile JSON] --> B[Back Up Original JSON]
    B --> C[Create Additional MOSIP Attributes JSON]
    C --> D[Merge JSON Using jq]
    D --> E[Validate Final JSON]
    E --> F[Apply Complete Merged JSON]
    F --> G[Verify Registration Fields]
```

## 28. Troubleshooting

| Issue | Possible Cause | Resolution |
|---|---|---|
| File not found | Incorrect working directory | Execute cd and pwd before commands |
| JSON syntax error | Invalid commas or brackets | Generate final JSON using jq |
| Duplicate attributes | Existing MOSIP attributes | Verify attribute names before merging |
| Default fields missing | Original JSON replaced incorrectly | Restore original JSON and merge again |
| Registration fields missing | User Profile configuration not saved | Verify Attributes tab |
| Partner dropdown missing | Incorrect options configuration | Verify options validator |
| Registration page reloads | SPI validation failure | Verify HTML field names |
| Password fields cleared | Registration rejected | Check invalid_registration logs |
| Compilation failure | Incorrect Java version or dependencies | Verify Java 21 and libraries |
| SPI not visible | Missing JAR or provider configuration | Verify mount and service provider file |
| Role not assigned | Incorrect client ID | Verify MOSIP_PMP_CLIENT_ID |
| Role not assigned | Custom execution disabled | Set execution to Required |
| Role not assigned | Incorrect registration flow binding | Bind mosip-registration |
| PMP returns 403 | Missing role or authorization issue | Verify role mapping and token |
| Partner record missing | PMS registration failure | Verify PMS logs |
| Policy group mandatory | Missing required policy group | Verify PMS onboarding configuration |
| Updated JAR not loaded | ConfigMap subPath mount | Restart StatefulSet |
| KC-SERVICES0047 | Internal SPI warning | Expected warning; retest on upgrades |

## 29. Rollback Procedure

### 29.1. Disable Custom Registration Execution

**Execution location:** Keycloak Admin Console

Navigate to:

```text
Authentication → Flows → mosip-registration
```

Set:

```text
MOSIP Partner Role Assignment: Disabled
```

### 29.2. Restore Original Registration Flow

**Execution location:** Keycloak Admin Console

Bind the original registration flow.

### 29.3. Restore Previous StatefulSet Revision

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

Check the rollout history:

```bash
kubectl rollout history statefulset/keycloak \
  -n keycloak26
```

Identify the revision before the custom SPI patch.

Enter the actual revision number:

```bash
read -rp "Enter previous StatefulSet revision: " PREVIOUS_REVISION
```

Restore the revision:

```bash
kubectl rollout undo statefulset/keycloak \
  -n keycloak26 \
  --to-revision="$PREVIOUS_REVISION"
```

Monitor the rollout:

```bash
kubectl rollout status statefulset/keycloak \
  -n keycloak26 \
  --timeout=600s
```

If restoring an earlier revision that still references
the SPI ConfigMap, restore the corresponding backed-up
JAR as well. StatefulSet rollback alone does not restore
ConfigMap contents.

### 29.4. Restore Previous SPI JAR if Required

```bash
cd ~/keycloak26-pmp-registration
```

```bash
BACKUP_DIR=$(cat backup/latest-backup-path.txt)
```

Verify the previous JAR exists:

```bash
ls -lh "$BACKUP_DIR/previous-spi.jar"
```

If the file exists and represents the required version:

```bash
kubectl create configmap mosip-keycloak26-spi \
  -n keycloak26 \
  --from-file=mosip-keycloak26-spi.jar="$BACKUP_DIR/previous-spi.jar" \
  --dry-run=client \
  -o yaml \
  | kubectl apply -f -
```

Restart Keycloak to load the restored JAR:

```bash
kubectl rollout restart statefulset/keycloak \
  -n keycloak26
```

```bash
kubectl rollout status statefulset/keycloak \
  -n keycloak26 \
  --timeout=600s
```

Do not enable a previous SPI version if it is known
to have registration validation issues.

### 29.5. Remove SPI ConfigMap for Complete Removal

Verify that the StatefulSet no longer references the
custom ConfigMap:

```bash
kubectl get statefulset keycloak \
  -n keycloak26 \
  -o json \
  | jq '
    .spec.template.spec.volumes[]?
    | select(
        .configMap.name == "mosip-keycloak26-spi"
      )
  '
```

Only if no references remain, delete the ConfigMap:

```bash
kubectl delete configmap mosip-keycloak26-spi \
  -n keycloak26
```

### 29.6. Restore Original User Profile JSON

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

```bash
cat backup/user-profile-original.json
```

Copy the complete original JSON.

**Execution location:** Keycloak Admin Console

Navigate to:

```text
mosip → Realm settings → User profile → JSON editor
```

Replace the complete JSON with the backed-up original JSON.

Click Save.

> **Note:** Removing the custom SPI restores native
> Keycloak registration behavior but removes automatic
> MOSIP partner role assignment.
>
> This rollback does not automatically remove users,
> assigned roles or PMS records created during testing.

## 30. Final Project Directory Structure

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration

find . -maxdepth 3 -type f \
  -not -path './libs/*' \
  -not -path './reference/*' \
  -not -path './.git/*' \
  | sort
```

Expected project structure:

```text
keycloak26-pmp-registration/
├── README.md
├── .gitignore
├── config/
│   ├── mosip-registration-attributes.json
│   ├── user-profile-final.json
│   └── keycloak-libraries.txt
├── backup/
│   ├── user-profile-original.json
│   ├── latest-backup-path.txt
│   └── pre-spi-<timestamp>/
├── libs/
│   └── Keycloak dependency JARs
├── manifests/
│   ├── spi-patch.yaml
│   └── mosip-keycloak26-spi-configmap.yaml
├── reference/
│   └── keycloak/
├── src/
│   └── main/
│       ├── java/
│       │   └── info/mosip/keycloak/provider/
│       │       └── CustomRegistrationProfile.java
│       └── resources/
│           └── META-INF/services/
│               └── org.keycloak.authentication.FormActionFactory
└── target/
    └── mosip-keycloak26-spi-v2.jar
```

## 31. GitHub Repository Configuration

Publish the following files:

```text
README.md
.gitignore
config/mosip-registration-attributes.json
manifests/spi-patch.yaml
src/main/java/info/mosip/keycloak/provider/CustomRegistrationProfile.java
src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory
```

Review environment-specific JSON files before publishing.

### 31.1. Create .gitignore

**Execution location:** Workstation

**Working directory:** ~/keycloak26-pmp-registration

```bash
cd ~/keycloak26-pmp-registration
```

If this is a new standalone project, create:

```bash
cat > .gitignore <<'EOF'
backup/
libs/
reference/
target/
classes/
classes-*/
config/user-profile-final.json
config/keycloak-libraries.txt
manifests/mosip-keycloak26-spi-configmap.yaml
*.log
*.kubeconfig
kubeconfig
.env
EOF
```

If the repository already contains a .gitignore file,
merge these entries instead of overwriting it.

Do not publish credentials, client secrets, authentication
tokens, sensitive backups or unredacted realm exports.

## 32. Validation Checklist

- [x] Keycloak 26.7.4 deployment.
- [x] MOSIP registration attributes configured.
- [x] Six partner types available.
- [x] Custom SPI compiled.
- [x] Custom SPI deployed.
- [x] JAR checksums verified.
- [x] Custom registration flow configured.
- [x] Authentication Partner registration successful.
- [x] Automatic AUTH_PARTNER role assignment.
- [x] Automatic PMS database registration.
- [x] Successful PMP login.
- [x] PMP dashboard access.
- [ ] Credential Partner registration testing.
- [ ] Device Provider registration testing.
- [ ] FTM Provider registration testing.
- [ ] ABIS Partner registration testing.
- [ ] SDK Partner registration testing.
- [ ] Existing migrated user regression testing.
- [ ] Unauthorized role assignment rejection testing.
- [ ] Other MOSIP client regression testing.
- [ ] Post-registration partnerType modification testing.

## 33. Final Result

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

## 34. Important Notes

- Execute commands from the working directory specified
  in each section.
- Verify the Kubernetes context before making changes.
- Always back up the complete original User Profile JSON.
- Merge only the additional MOSIP attributes.
- Apply the complete merged JSON to the Keycloak JSON editor.
- Preserve existing default attributes and groups.
- Use the exact validated Java source for tested releases.
- Verify the approved permissions of all self-registration roles.
- Complete all remaining functional and security tests.
- Preserve the StatefulSet patch during future Helm upgrades.
- Retest the custom SPI during Keycloak upgrades.
- Schedule Keycloak rollouts during an approved maintenance window.

## 35. Conclusion

MOSIP PMP self-registration has been successfully restored
in Keycloak 26.7.4 using User Profile JSON configuration
and a custom Service Provider Interface (SPI).

The Authentication Partner end-to-end test confirmed:

- Successful user registration in Keycloak.
- Automatic partner role assignment.
- Automatic partner registration in the PMS database.
- Successful PMP login and dashboard access.

The implementation was completed without rebuilding the
Docker image, modifying Helm charts, manually assigning
roles or manually inserting database records.

## References

- [MOSIP Keycloak Repository](https://github.com/mosip/keycloak)
- [MOSIP Keycloak v1.2.0.1](https://github.com/mosip/keycloak/tree/v1.2.0.1)
- [Keycloak Server Administration Guide](https://www.keycloak.org/docs/latest/server_admin/)
- [Keycloak Server Developer Guide](https://www.keycloak.org/docs/latest/server_development/)
- [MOSIP Partner Management Services](https://github.com/mosip/partner-management-services)
