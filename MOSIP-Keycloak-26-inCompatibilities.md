## User Attribute Management and Custom SPI in Keycloak 26

### 1. User Attribute Management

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

### 2. MOSIP Custom Registration SPI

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

### 3. How the Custom SPI Works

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

### 4. Automatic Partner Role Assignment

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

---

### 5. SPI Deployment in Kubernetes

The updated SPI JAR is deployed using a Kubernetes ConfigMap and
mounted into the Keycloak container.

**ConfigMap Name:**

`mosip-keycloak26-spi`

**SPI Mount Path:**

`/opt/keycloak/providers/mosip-keycloak26-spi.jar`

This approach allows the custom SPI to be deployed without rebuilding
the Keycloak Docker image or modifying the existing Helm chart.

Keycloak must be restarted after deploying or updating the SPI JAR
so that the provider is loaded.

---

### 6. Responsibilities of Each Component

| Component | Responsibility |
|-----------|----------------|
| User Profile JSON | Registration fields, permissions and validations |
| Keycloak | User creation, attribute storage and authentication |
| Custom SPI JAR | Partner validation and automatic realm role assignment |
| PMS Backend | Partner onboarding and business logic |
| PMS Database | Storage of partner registration records |
| PMP Portal | Partner registration, login and dashboard access |

> **Note:** The custom SPI does not directly insert records into the
> PMS database or create authentication sessions. These operations
> are handled by the existing PMS application and Keycloak
> authentication mechanisms respectively.

---

### 7. Validation Status

| Functionality | Status |
|---------------|--------|
| PMP Registration | Successful |
| Keycloak User Creation | Successful |
| Automatic AUTH_PARTNER Role Assignment | Successful |
| PMS Database Registration | Successful |
| PMP Login and Dashboard Access | Successful |
| Custom Attributes Display in Details Tab | Verified |
| Custom Attributes Through Admin API | Pending Verification |
| Active Keycloak Session | Pending Verification |
| Other Partner Types | Pending Testing |

---

### 8. Conclusion

The existing MOSIP PMS/PMP functionality is compatible with
Keycloak 26.7.4 for the tested Authentication Partner registration flow.

The major changes are implemented on the Keycloak side through
Declarative User Profile configuration and a Keycloak 26-compatible
custom registration SPI.

The User Profile JSON manages custom registration attributes,
while the SPI handles automatic partner role assignment.

The existing PMS application continues to handle partner onboarding
and database registration without requiring application source code
changes or database schema modifications.

No Docker image rebuild, Helm chart modification, manual role assignment
or manual database insertion is required for the tested implementation.

Further attribute, session, security and partner-type verification
is required before production deployment.

---

### References

- [MOSIP Legacy Keycloak Repository](https://github.com/mosip/keycloak/tree/v1.2.0.1)
- [MOSIP Partner Management Services](https://github.com/mosip/partner-management-services)
- [Keycloak Server Administration Guide](https://www.keycloak.org/docs/latest/server_admin/)
- [Keycloak Server Developer Guide](https://www.keycloak.org/docs/latest/server_development/)
- [Keycloak 26.7.4 Upgrading Guide](https://www.keycloak.org/docs/26.7.4/upgrading/)
