# Keycloak 16 to Keycloak 26 Migration with Automated Authorization Policy Compatibility

## Overview

This guide provides step-by-step instructions to migrate Keycloak 16 to Keycloak 26.7.4 in a MOSIP environment.

The migration script automatically converts legacy JavaScript authorization policies into Keycloak 26-compatible script providers without removing existing policies or dependent permissions.

### Key Features

- Automated authorization policy identification across multiple clients.
- Automatic provider JAR and Kubernetes Secret creation.
- Preserve existing authorization policies and permissions.
- No Docker image rebuild.
- No Helm chart source code changes.
- Use existing MOSIP installation scripts.
- Support custom Kubernetes namespaces.
- Migration using the actual IAM URL.
- Retain the existing Keycloak deployment and database for rollback.

---

## Step 1: Prerequisites

Ensure the following Keycloak backup files are available:

```text
keycloak16-bkp/
├── mosip-realm.json
├── mosip-users-0.json
├── mosip-users-1.json
└── migrate-keycloak26-simple-updated.sh
```

The migration script automatically identifies all numbered user backup files.

Install the required dependencies:

```bash
sudo apt install -y jq curl zip unzip
```

Navigate to the backup directory:

```bash
cd keycloak16-bkp/
```

Set the required environment variables:

```bash
export BACKUP_DIR="$(pwd)"
export NS=keycloak26-new
export IAM_URL=https://iam.dstsandbox.mosip.net/auth
```

Verify the Kubernetes context:

```bash
kubectl config current-context
```

> Update the namespace and IAM URL according to your environment.
> Ensure the target namespace does not contain an existing Keycloak deployment.

---

## Step 2: Prepare Authorization Policies

Provide execution permission to the migration script:

```bash
chmod +x migrate-keycloak26-simple-updated.sh
```

Execute:

```bash
./migrate-keycloak26-simple-updated.sh prepare "$BACKUP_DIR" "$NS"
```

Review the generated files and enter `CREATE` when prompted.

The script automatically performs the following operations:

- Validates the realm and user backup files.
- Identifies legacy JavaScript authorization policies across all clients.
- Converts policies to Keycloak 26-compatible providers.
- Preserves existing policies and dependent permissions.
- Generates the authorization provider JAR.
- Creates the target namespace if required.
- Creates the authorization provider Secret.

### Generated Files

| File | Description |
| --- | --- |
| mosip-authz-policies.jar | Contains original JavaScript authorization policies |
| mosip-realm-kc26.json | Keycloak 26-compatible realm configuration |
| mosip-import-kc26.json | Combined realm and user import data |
| policy-mapping.json | Original and converted authorization policy mapping |
| realm-changes.diff | Differences between original and converted realm |

### Verify the Authorization Provider Secret

```bash
kubectl get secret mosip-authz-provider -n "$NS"
```

Expected output:

```text
NAME                  TYPE     DATA
mosip-authz-provider  Opaque   1
```

> The authorization provider Secret contains the JAR required by Keycloak 26.
> Do not delete this Secret after migration.

---

## Step 3: Update the Existing values.yaml

Navigate to the existing IAM deployment directory in your cloned mosip-infra repository:

```bash
cd mosip-infra/deployment/v3/external/iam/
```

Update the existing `values.yaml` file:

```bash
vim values.yaml
```

### 3.1 Enable JavaScript Authorization Providers

Add the following configuration under the existing `extraEnvVars` section:

```yaml
  - name: KC_FEATURES
    value: "scripts"
```

### 3.2 Add Authorization Provider Volume

Add the following configuration at the root level:

```yaml
extraVolumes:
  - name: mosip-authz-provider
    secret:
      secretName: mosip-authz-provider
```

### 3.3 Mount the Authorization Provider JAR

```yaml
extraVolumeMounts:
  - name: mosip-authz-provider
    mountPath: /opt/keycloak/providers/mosip-authz-policies.jar
    subPath: mosip-authz-policies.jar
    readOnly: true
```

These configurations mount the JAR from the Kubernetes Secret into the Keycloak container.

Retain the existing Keycloak 26 startup, database and resource configurations.

> If these YAML sections already exist, append the required entries instead of creating duplicate sections.
>
> If no legacy JavaScript policies are identified, omit the authorization provider volume and volume mount.

---

## Step 4: Update the Existing install.sh

Update the existing installation script:

```bash
vim install.sh
```

### 4.1 Update the Target Namespace

```bash
NS=keycloak26-new
SERVICE_NAME=keycloak
```

Use the same namespace provided during authorization policy preparation.

### 4.2 Update Namespace Creation

Replace:

```bash
kubectl create ns $NS
```

With:

```bash
kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
```

This allows the installation script to reuse the namespace created during authorization policy preparation.

### 4.3 Verify the Helm Installation Configuration

```bash
helm -n "$NS" install "$SERVICE_NAME" mosip/keycloak \
  --version "7.1.18" \
  --set image.registry=quay.io \
  --set image.repository=keycloak/keycloak \
  --set image.tag=26.7.4 \
  --set image.pullPolicy=Always \
  -f values.yaml \
  --wait
```

Retain the remaining existing installation configurations.

> If the existing Keycloak instance is using the same IAM hostname,
> temporarily skip the Istio addons installation block until the Gateway cutover.

---

## Step 5: Install Keycloak 26

Execute the existing installation script:

```bash
chmod +x install.sh
./install.sh
```

### 5.1 Verify the Pods

```bash
kubectl get pods -n "$NS"
```

Expected output:

```text
NAME                    READY   STATUS
keycloak-0              1/1     Running
keycloak-postgresql-0   1/1     Running
```

### 5.2 Verify the PVC

```bash
kubectl get pvc -n "$NS"
```

Ensure the PostgreSQL PVC is in the `Bound` state and belongs to the new deployment.

### 5.3 Verify the Keycloak Version

```bash
kubectl exec -n "$NS" keycloak-0 -- \
  /opt/keycloak/bin/kc.sh --version
```

Expected output:

```text
Keycloak 26.7.4
```

### 5.4 Verify the Authorization Provider JAR

```bash
kubectl exec -n "$NS" keycloak-0 -- \
  ls -lh /opt/keycloak/providers/
```

Expected file:

```text
mosip-authz-policies.jar
```

### 5.5 Verify the Scripts Feature

```bash
kubectl exec -n "$NS" keycloak-0 -- \
  printenv KC_FEATURES
```

Expected output:

```text
scripts
```

---

## Step 6: Configure the IAM Gateway

When using the existing IAM hostname, disable the existing Keycloak Gateway during the planned maintenance window.

Back up the original Gateway selector:

```bash
kubectl get gateway keycloak -n keycloak -o json \
  | jq '[{
      op: "replace",
      path: "/spec/selector",
      value: .spec.selector
    }]' > "$BACKUP_DIR/keycloak16-gateway-rollback.json"
```

Disable the existing Gateway:

```bash
kubectl patch gateway keycloak -n keycloak \
  --type=merge \
  -p '{"spec":{"selector":{"istio":"ingressgateway-disabled"}}}'
```

Install the new Istio addons if they were skipped during installation:

```bash
helm -n "$NS" install istio-addons chart/istio-addons \
  --set keycloakExternalHost=iam.dstsandbox.mosip.net \
  --set keycloakInternalHost="keycloak.$NS" \
  --set service=keycloak
```

Verify the Gateway and VirtualService:

```bash
kubectl get gateway,virtualservice -n "$NS"
```

Verify the IAM URL:

```bash
curl -I "$IAM_URL/"
```

Ensure the IAM URL routes exclusively to the new Keycloak 26 deployment.

> The existing Keycloak pods, database, PVCs and Secrets remain unchanged.
> However, switching the Gateway affects external authentication traffic
> until migration and application validation are completed.

---

## Step 7: Migrate Realm, Users and Authorization Policies

Navigate to the backup directory:

```bash
cd "$BACKUP_DIR"
```

Execute the migration script:

```bash
./migrate-keycloak26-simple-updated.sh migrate \
  "$BACKUP_DIR" \
  "$NS" \
  "$IAM_URL"
```

Enter `TARGET` to confirm the IAM routing.

Provide the new Keycloak 26 administrator credentials.

To retrieve the administrator password:

```bash
kubectl get secret keycloak -n "$NS" \
  -o jsonpath='{.data.admin-password}' | base64 -d
echo
```

Enter `MIGRATE` when prompted.

The script automatically performs the following operations:

- Verifies the target Keycloak version.
- Verifies the authorization provider JAR.
- Verifies registered authorization providers.
- Imports the MOSIP realm.
- Imports clients, users and service accounts.
- Verifies authorization policies and dependent permissions.

> The script does not overwrite an existing MOSIP realm.
> If the realm already exists, it performs verification only.

---

## Step 8: Verify the Migration Results

Expected successful output:

```text
============================================================
      KEYCLOAK 26 STRUCTURAL VERIFICATION SUCCESSFUL
============================================================

[PASS] Keycloak version verified
[PASS] Authorization provider verified
[PASS] MOSIP realm and exported clients verified
[PASS] Normal user identities and count verified
[PASS] Service accounts verified
[PASS] Authorization policies and permissions verified

Removed authorization policies during conversion: 0

Structural verification is complete.
Functional testing is still required.
============================================================
```

### Verify Authorization Policies in the Admin Console

Log in to the Keycloak Admin Console using the actual IAM URL.

Navigate to:

```text
mosip
  → Clients
    → mosip-pms-client
      → Authorization
```

Verify the following:

- Default Resource
- Default Policy
- Default Permission
- Policy enforcement mode
- Decision strategy
- Registered JavaScript provider
- Associated policy references

Repeat the verification for other clients containing authorization policies.

---

## Step 9: Configure OpenID Client Scope

If required for MOSIP compatibility, execute the existing OpenID configuration script:

```bash
chmod +x configure-openid-all-clients.sh

./configure-openid-all-clients.sh "$IAM_URL" mosip
```

---

## Step 10: Functional Verification

Before switching all MOSIP application connectivity to Keycloak 26,
verify the following:

- [ ] Keycloak Admin Console access
- [ ] Existing user login
- [ ] Client credentials authentication
- [ ] Authorization policy evaluation
- [ ] UserInfo endpoint
- [ ] MOSIP custom themes
- [ ] PMS/PMP login and registration
- [ ] Custom SPI compatibility
- [ ] MOSIP application authentication

Update the required MOSIP ConfigMaps and Secrets only during the
planned application cutover.

---

## Authorization Policy Compatibility

### Keycloak 16

Legacy JavaScript code is stored directly inside the authorization policy configuration.

```json
{
  "name": "Default Policy",
  "type": "js",
  "logic": "POSITIVE",
  "decisionStrategy": "AFFIRMATIVE",
  "config": {
    "code": "$evaluation.grant();"
  }
}
```

### Keycloak 26

The JavaScript code is moved into a registered provider JAR.

```json
{
  "name": "Default Policy",
  "type": "script-mosip-authz-3ca68ee14e78cb81d50513eb4401e6fb.js",
  "logic": "POSITIVE",
  "decisionStrategy": "AFFIRMATIVE",
  "config": {}
}
```

The provider type is changed because Keycloak 26 uses deployed
JavaScript providers instead of legacy inline JavaScript policies.

The empty `config` does not indicate missing authorization logic.
The original JavaScript code is available inside the provider JAR.

### Keycloak 16 vs Keycloak 26

| Parameter | Keycloak 16 | Keycloak 26 |
| --- | --- | --- |
| Policy type | js | Registered script provider |
| JavaScript location | Realm JSON | Provider JAR |
| Policy name | Original | Preserved |
| Policy logic | Original | Preserved |
| Decision strategy | Original | Preserved |
| Dependent permissions | Available | Preserved |
| Image rebuild | Not required | Not required |

---

## Multiple Client Authorization Policy Support

The migration script dynamically identifies legacy JavaScript
authorization policies across all exported clients.

Multiple authorization policies are packaged into a single provider JAR.

There is no need to create separate JAR files or Kubernetes Secrets
for each client.

The original policy logic and dependent permissions are preserved
during conversion.

---

## Migration Script Execution Modes

| Mode | Description |
| --- | --- |
| prepare | Converts authorization policies and creates the provider JAR and Kubernetes Secret |
| migrate | Imports realm, users, clients and authorization policies, followed by structural verification |

---

## Migration Workflow

```mermaid
flowchart TD
    A[Keycloak 16 Backup] --> B[Prepare Authorization Policies]
    B --> C[Generate Provider JAR]
    C --> D[Create Kubernetes Secret]
    D --> E[Update Existing values.yaml]
    E --> F[Install Keycloak 26]
    F --> G[Verify Provider Registration]
    G --> H[Configure IAM Gateway]
    H --> I[Migrate Realm and Users]
    I --> J[Structural Verification]
    J --> K[Functional Testing]
```

---

## Rollback

If migration or application validation fails, disable the new Gateway:

```bash
kubectl patch gateway keycloak -n "$NS" \
  --type=merge \
  -p '{"spec":{"selector":{"istio":"ingressgateway-disabled"}}}'
```

Restore the original Keycloak Gateway selector:

```bash
kubectl patch gateway keycloak -n keycloak \
  --type=json \
  --patch-file "$BACKUP_DIR/keycloak16-gateway-rollback.json"
```

Verify that the original IAM endpoint is accessible.

If application ConfigMaps or Secrets were changed during cutover,
restore their original configurations as well.

---

## Important Notes

- Do not modify the original realm and user backup files.
- Do not delete the authorization provider Secret.
- Do not delete the existing Keycloak deployment or database
  until migration and functional testing are completed.
- Keep sensitive backup files outside the GitHub repository.
- The Keycloak scripts feature is a preview feature.
- Review legacy JavaScript policy logic before production deployment.
- Structural verification does not guarantee functional compatibility.
- Complete live validation of the updated Bash workflow before production use.
