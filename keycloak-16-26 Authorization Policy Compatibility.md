# Keycloak 16 to 26 Migration with Authorization Policy Compatibility

## Overview

This guide provides step-by-step instructions to migrate Keycloak 16
to Keycloak 26.7.4 in an existing MOSIP 1.2.x environment.

The migration script automatically converts legacy JavaScript
authorization policies into Keycloak 26-compatible providers
without removing existing policies or dependent permissions.

### Key Features

- Automated authorization policy conversion.
- Support for multiple clients and authorization policies.
- Automatic provider JAR and Kubernetes Secret creation.
- Preserve existing authorization policies and permissions.
- No Docker image rebuild.
- No Helm chart source code changes.
- No Python dependency.
- Use existing MOSIP installation scripts.
- Retain the existing IAM URL.
- Retain the existing Keycloak deployment and database for rollback.

---

## Step 1: Backup Existing Keycloak 16

### 1.1 Export Keycloak Realm and Users

Follow the existing MOSIP documentation to export the Keycloak 16
realm and users.

[MOSIP Keycloak Export Procedure](https://github.com/mosip/mosip-infra/tree/v1.2.1.1/deployment/v3/external/iam)

Before exporting, verify the existing user count in the `mosip`
realm through the Keycloak Admin Console.

> Perform the export during a maintenance window if it requires
> restarting the existing Keycloak pod.

### 1.2 Create a Backup Directory

Create a directory to store the exported realm and user JSON files.

```bash
umask 077
mkdir -p ~/keycloak16-bkp
cd ~/keycloak16-bkp
export BACKUP_DIR="$(pwd)"
```

Copy the exported JSON files into the backup directory.

Provide the directory path where the exported files are available:

```bash
read -erp "Enter exported files directory path: " EXPORT_DIR

cp -n "$EXPORT_DIR/mosip-realm.json" \
  "$EXPORT_DIR"/mosip-users-*.json \
  "$BACKUP_DIR/"
```

If the exported files are already available in the backup directory,
skip the copy command.

Use a fresh backup directory to avoid mixing old and new exports.

Verify the files:

```bash
ls -lh "$BACKUP_DIR"
```

Expected files:

```text
mosip-realm.json
mosip-users-0.json
mosip-users-1.json
```

The number of user backup files may vary depending on the environment.
The migration script automatically identifies all consecutively
numbered user export files.

### 1.3 Download the Migration Script

Download the following migration script:

[migrate-keycloak16-to-26-authz.sh](./migrate-keycloak16-to-26-authz.sh)

Place the downloaded script in the backup directory.

If the script is downloaded to another location, provide its path:

```bash
read -erp "Enter downloaded migration script path: " SCRIPT_PATH

cp "$SCRIPT_PATH" "$BACKUP_DIR/"
```

Navigate to the backup directory:

```bash
cd "$BACKUP_DIR"
ls -lh
```

Expected directory structure:

```text
keycloak16-bkp/
├── mosip-realm.json
├── mosip-users-0.json
├── mosip-users-1.json
└── migrate-keycloak16-to-26-authz.sh
```

### 1.4 Install Required Dependencies

Ensure kubectl and Helm are available in your terminal.

Install the following dependencies if required:

```bash
sudo apt install -y jq curl zip unzip
```

Provide execution permission:

```bash
chmod +x migrate-keycloak16-to-26-authz.sh
```

### 1.5 Configure Environment Variables

Verify the Kubernetes context:

```bash
kubectl config current-context
```

Provide the existing Keycloak namespace:

```bash
read -rp "Enter existing Keycloak namespace [keycloak]: " OLD_NS
export OLD_NS="${OLD_NS:-keycloak}"
```

Provide the target Keycloak 26 namespace:

```bash
read -rp "Enter target Keycloak namespace [keycloak26]: " NS
export NS="${NS:-keycloak26}"
```

Provide the existing IAM URL based on your environment:

```bash
read -rp "Enter IAM URL: " IAM_URL
export IAM_URL="${IAM_URL%/}"
```

Example:

```text
Existing namespace: keycloak
Target namespace: keycloak26
IAM URL: https://iam.<environment-domain>/auth
```

Verify the selected configuration:

```bash
echo "Backup Directory: $BACKUP_DIR"
echo "Existing Namespace: $OLD_NS"
echo "Target Namespace: $NS"
echo "IAM URL: $IAM_URL"
```

> Ensure the target namespace is different from the existing
> Keycloak namespace and does not contain an existing Keycloak
> deployment.
>
> Use the same terminal and namespace throughout the migration.

---

## Step 2: Prepare Authorization Policies

Execute the migration script in prepare mode:

```bash
cd "$BACKUP_DIR"

./migrate-keycloak16-to-26-authz.sh prepare "$BACKUP_DIR" "$NS"
```

Review the generated files and enter `CREATE` when prompted.

The script automatically performs the following operations:

- Validates the realm and user backup files.
- Identifies legacy JavaScript policies across all clients.
- Converts policies into Keycloak 26-compatible providers.
- Preserves authorization policies and dependent permissions.
- Generates the authorization provider JAR.
- Creates the target namespace if required.
- Creates the authorization provider Secret.

### 2.1 Generated Files

| File | Description |
| --- | --- |
| mosip-authz-policies.jar | Contains the original JavaScript authorization policies |
| mosip-realm-kc26.json | Keycloak 26-compatible realm configuration |
| mosip-import-kc26.json | Combined realm and user import data |
| policy-mapping.json | Original and converted policy details |
| realm-changes.diff | Changes between original and converted realm |

All generated files are stored in the existing backup directory.

### 2.2 Verify the Authorization Provider Secret

```bash
kubectl get secret mosip-authz-provider -n "$NS"
```

Expected output when JavaScript policies are present:

```text
NAME                  TYPE     DATA
mosip-authz-provider  Opaque   1
```

### 2.3 Expected Completion Message

```text
AUTHORIZATION POLICY PREPARATION SUCCESSFUL

NEXT STEP:
Install Keycloak 26 using the existing MOSIP install.sh
and values.yaml.
```

> If no legacy JavaScript policies are identified, the provider
> JAR and Secret are not required. Skip the authorization-specific
> configurations in values.yaml.

---

## Step 3: Update Existing MOSIP IAM Configuration

Navigate to the IAM directory in your cloned mosip-infra repository.

Use the respective branch or tag for your environment.

```bash
cd mosip-infra/deployment/v3/external/iam/
export IAM_DIR="$(pwd)"
```

### 3.1 Update install.sh

```bash
vim install.sh
```

Update the namespace:

```bash
NS=keycloak26
SERVICE_NAME=keycloak
```

Ensure the namespace matches the target namespace selected in Step 1.

Replace:

```bash
kubectl create ns $NS
```

With:

```bash
kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
```

This allows the installation script to reuse the namespace created
during authorization policy preparation.

Update the Helm installation command:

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

> Temporarily comment out the Istio addons installation block
> to avoid routing conflicts with the existing IAM hostname.
> The Istio addons will be installed during Step 5.

### 3.2 Update values.yaml

```bash
vim values.yaml
```

Add or update the following Keycloak 26 startup configurations:

```yaml
command:
  - /opt/keycloak/bin/kc.sh

args:
  - start
  - --http-enabled=true
  - --http-relative-path=/auth
```

Update the existing `extraEnvVars` section:

```yaml
extraEnvVars:
  - name: KC_DB
    value: postgres

  - name: KC_DB_URL
    value: jdbc:postgresql://keycloak-postgresql:5432/bitnami_keycloak

  - name: KC_DB_USERNAME
    value: bn_keycloak

  - name: KC_DB_PASSWORD
    valueFrom:
      secretKeyRef:
        name: keycloak-postgresql
        key: password

  - name: KC_BOOTSTRAP_ADMIN_USERNAME
    value: admin

  - name: KC_BOOTSTRAP_ADMIN_PASSWORD
    valueFrom:
      secretKeyRef:
        name: keycloak
        key: admin-password

  - name: KC_HOSTNAME_STRICT
    value: "false"

  - name: KC_HTTP_ENABLED
    value: "true"

  - name: KC_HEALTH_ENABLED
    value: "true"

  - name: KC_PROXY_HEADERS
    value: "xforwarded"

  # Required when legacy JavaScript policies are converted
  - name: KC_FEATURES
    value: "scripts"
```

### 3.3 Add Authorization Provider Volume

If legacy JavaScript policies were converted, add the following
configuration at the root level of values.yaml:

```yaml
extraVolumes:
  - name: mosip-authz-provider
    secret:
      secretName: mosip-authz-provider
```

### 3.4 Add Authorization Provider Volume Mount

```yaml
extraVolumeMounts:
  - name: mosip-authz-provider
    mountPath: /opt/keycloak/providers/mosip-authz-policies.jar
    subPath: mosip-authz-policies.jar
    readOnly: true
```

The above configurations mount the authorization provider JAR
from the Kubernetes Secret into the Keycloak container.

> Retain existing resource and storage configurations.
>
> Verify the database configuration according to your environment.
> Keycloak 26 must use a fresh database in the new namespace.
>
> Do not connect Keycloak 26 to the existing Keycloak 16 database.
>
> Avoid duplicate YAML sections and do not use --optimized
> startup for this approach.

---

## Step 4: Install Keycloak 26

Execute the existing installation script:

```bash
cd "$IAM_DIR"
chmod +x install.sh
./install.sh
```

### 4.1 Verify the Pods

```bash
kubectl get pods -n "$NS"
```

Expected output:

```text
NAME                    READY   STATUS
keycloak-0              1/1     Running
keycloak-postgresql-0   1/1     Running
```

### 4.2 Verify the Keycloak Version

```bash
kubectl exec -n "$NS" keycloak-0 -- \
  /opt/keycloak/bin/kc.sh --version
```

Expected output:

```text
Keycloak 26.7.4
```

### 4.3 Verify the Authorization Provider JAR

If JavaScript policies were converted:

```bash
kubectl exec -n "$NS" keycloak-0 -- \
  ls -lh /opt/keycloak/providers/
```

Expected file:

```text
mosip-authz-policies.jar
```

### 4.4 Verify the Scripts Feature

```bash
kubectl exec -n "$NS" keycloak-0 -- printenv KC_FEATURES
```

Expected output:

```text
scripts
```

---

## Step 5: Configure the IAM Gateway

Once Keycloak 26 is running successfully, switch the existing
IAM URL to the new Keycloak deployment.

> Perform this step during a planned maintenance window.
> Authentication may be temporarily interrupted until the
> migration is completed.

### 5.1 Save the Existing Gateway Selector

Save the original Gateway selector for rollback:

```bash
kubectl get gateway keycloak -n "$OLD_NS" -o json \
  | jq '[{
      op: "replace",
      path: "/spec/selector",
      value: .spec.selector
    }]' > "$BACKUP_DIR/keycloak16-gateway-rollback.json"
```

### 5.2 Disable the Existing Keycloak Gateway

```bash
kubectl patch gateway keycloak -n "$OLD_NS" \
  --type=merge \
  -p '{"spec":{"selector":{"istio":"ingressgateway-disabled"}}}'
```

Ensure no ingress workload uses the disabled selector.

### 5.3 Install Keycloak 26 Istio Addons

Navigate to the IAM directory:

```bash
cd "$IAM_DIR"
```

Extract the IAM hostname from the configured URL:

```bash
IAM_HOST="${IAM_URL#https://}"
IAM_HOST="${IAM_HOST%%/*}"
```

Install the Istio addons:

```bash
helm -n "$NS" install istio-addons chart/istio-addons \
  --set keycloakExternalHost="$IAM_HOST" \
  --set keycloakInternalHost="keycloak.$NS" \
  --set service=keycloak
```

This assumes a standard HTTPS IAM hostname without a custom port.

Verify the Gateway and VirtualService:

```bash
kubectl get gateway,virtualservice -n "$NS"
```

### 5.4 Verify the IAM URL

```bash
curl -I "$IAM_URL/"
```

Access the Keycloak Admin Console using the existing IAM URL.

Confirm that the VirtualService routes exclusively to the new
Keycloak 26 instance before starting the migration.

> Do not delete or scale down the existing Keycloak deployment,
> PostgreSQL database, PVCs or Secrets.
>
> Only the Gateway routing is switched at this stage.

---

## Step 6: Migrate Realm, Users and Authorization Policies

Navigate to the backup directory:

```bash
cd "$BACKUP_DIR"
```

Execute the migration script in migrate mode:

```bash
./migrate-keycloak16-to-26-authz.sh migrate \
  "$BACKUP_DIR" \
  "$NS" \
  "$IAM_URL"
```

Enter `TARGET` when prompted to confirm the IAM routing.

Provide the newly deployed Keycloak 26 administrator credentials.

If required, retrieve the administrator password privately:

```bash
kubectl get secret keycloak -n "$NS" \
  -o jsonpath='{.data.admin-password}' | base64 -d

echo
```

Enter `MIGRATE` when prompted.

The migration script automatically performs the following operations:

- Verifies the target Keycloak version.
- Verifies the authorization provider JAR.
- Verifies registered authorization providers.
- Imports the MOSIP realm.
- Imports clients, users and service accounts.
- Verifies authorization policies and dependent permissions.

> If the MOSIP realm already exists, the script performs
> verification only. It does not overwrite the existing realm.

### Expected Successful Output

```text
============================================================
      KEYCLOAK 26 STRUCTURAL VERIFICATION SUCCESSFUL
============================================================

[PASS] Keycloak version verified
[PASS] Mounted JAR checksums and provider registration verified
[PASS] MOSIP realm and exported clients verified
[PASS] Normal user identities and count verified
[PASS] Service accounts verified
[PASS] Authorization policies, permissions and references verified

Removed authorization policies during conversion: 0

Structural verification is complete.
Functional testing is still required.
============================================================
```

If migration fails, review the failed stage and error message
displayed by the script before retrying.

---

## Step 7: Verify Authorization Policies

Log in to the Keycloak 26 Admin Console.

Navigate to the affected client.

Example:

```text
mosip
  → Clients
    → mosip-pms-client
      → Authorization
```

Verify the following:

- Resources.
- Authorization policies.
- Authorization permissions.
- Policy enforcement mode.
- Decision strategy.
- Associated policy references.

Use the Evaluate tab to verify actual authorization decisions.

Repeat the verification for other clients containing
authorization policies.

---

## Step 8: Configure OpenID Client Scope

If required for MOSIP compatibility, configure the OpenID client
scope to support AuthManager validation through the UserInfo endpoint.

Download the existing `configure-openid-all-clients.sh` script
and place it in the backup directory.

```bash
cd "$BACKUP_DIR"

chmod +x configure-openid-all-clients.sh
```

Execute:

```bash
./configure-openid-all-clients.sh "$IAM_URL" mosip
```

No Keycloak restart is required for this configuration.

---

## Step 9: Update MOSIP ConfigMaps and Secrets

Perform this step during the planned MOSIP application cutover.

### 9.1 Update Keycloak Host ConfigMaps

Identify all namespaces containing the Keycloak host configuration:

```bash
kubectl get cm -A | grep keycloak-host
```

Update the following configuration keys:

| Configuration | Existing Value | New Value |
| --- | --- | --- |
| keycloak-internal-host | keycloak.keycloak | keycloak.keycloak26 |
| keycloak-internal-service-url | http://keycloak.keycloak/auth/ | http://keycloak.keycloak26/auth/ |
| keycloak-internal-url | http://keycloak.keycloak | http://keycloak.keycloak26 |

Use the actual source and target namespaces if they are different.

The external IAM URL remains unchanged.

### 9.2 Update Keycloak Secrets

Identify the namespaces containing the Keycloak Secret:

```bash
kubectl get secrets -A | awk '$2 == "keycloak"'
```

Update the required administrator credentials in the applicable
MOSIP application namespaces using the new Keycloak 26 credentials.

### 9.3 Copy Keycloak Client Secrets

If required, copy the existing keycloak-client-secrets Secret
into the new namespace after verifying the migrated client credentials.

```bash
kubectl get secret keycloak-client-secrets -n "$OLD_NS" -o json \
  | jq --arg ns "$NS" '.metadata = {
      name: "keycloak-client-secrets",
      namespace: $ns
    }' \
  | kubectl create -f -
```

Verify:

```bash
kubectl get secret keycloak-client-secrets -n "$NS"
```

If the target Secret already exists, compare its contents
before making changes.

> Retain the original application configuration values for rollback.

---

## Step 10: Restart MOSIP Application Pods

After updating the required ConfigMaps and Secrets, perform
a rolling restart of the affected MOSIP application pods.

Example:

```bash
kubectl rollout restart deployment/<deployment-name> -n <namespace>
```

Restart only the applications affected by the Keycloak migration.

Restarting PostgreSQL, Kafka and SoftHSM is not required
solely for this migration.

---

## Step 11: Post-Migration Verification

- [ ] Keycloak 26 pods are running.
- [ ] Existing IAM URL is accessible.
- [ ] MOSIP realm is available.
- [ ] Clients are available.
- [ ] User count matches.
- [ ] Service accounts are retained.
- [ ] Client roles and service account roles are verified.
- [ ] Authorization policies are available.
- [ ] Dependent permissions are retained.
- [ ] Existing user login is working.
- [ ] Client credentials authentication is working.
- [ ] Authorization policy evaluation is working.
- [ ] AuthManager and UserInfo endpoint are working.
- [ ] Custom themes and SPI compatibility are verified.
- [ ] PMS/PMP login and registration are working.
- [ ] MOSIP application functionality is verified.

---

## Authorization Policy Compatibility

### Keycloak 16

In Keycloak 16, JavaScript authorization code is stored directly
inside the authorization policy configuration.

Example:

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

In Keycloak 26, JavaScript authorization policies are deployed
as registered script providers.

Example:

```json
{
  "name": "Default Policy",
  "type": "script-mosip-authz-3ca68ee14e78cb81d50513eb4401e6fb.js",
  "logic": "POSITIVE",
  "decisionStrategy": "AFFIRMATIVE",
  "config": {}
}
```

The original JavaScript code is moved into the provider JAR.

The empty config does not indicate missing authorization logic.
The JavaScript code is available inside the provider JAR.

The provider type is generated dynamically for each policy.

### Keycloak 16 vs Keycloak 26

| Parameter | Keycloak 16 | Keycloak 26 |
| --- | --- | --- |
| Policy type | js | Registered script provider |
| JavaScript location | Realm JSON | Provider JAR |
| Policy name | Original | Preserved |
| Policy logic | Original | Preserved |
| Decision strategy | Original | Preserved |
| Dependent permissions | Original | Preserved |

---

## Multiple Client Authorization Policy Support

The migration script automatically identifies legacy JavaScript
authorization policies across all exported clients.

All identified JavaScript policies are packaged into a single
provider JAR and stored in a single Kubernetes Secret.

There is no need to manually configure each client or create
separate provider JAR files.

### Verify the JAR Contents

```bash
cd "$BACKUP_DIR"

unzip -l mosip-authz-policies.jar
```

Verify the provider registration configuration:

```bash
unzip -p mosip-authz-policies.jar META-INF/keycloak-scripts.json
```

Verify the original JavaScript code:

```bash
unzip -p mosip-authz-policies.jar '*.js'
```

---

## Migration Script Execution Modes

| Mode | Description |
| --- | --- |
| prepare | Converts authorization policies and creates the provider JAR and Kubernetes Secret before installation |
| migrate | Imports realm, users, clients and authorization policies after installation and performs structural verification |

---

## Migration Workflow

```mermaid
flowchart TD
    A[Export Keycloak 16 Realm and Users]
    A --> B[Prepare Authorization Policies]
    B --> C[Generate Provider JAR and Secret]
    C --> D[Update install.sh and values.yaml]
    D --> E[Install Keycloak 26]
    E --> F[Verify Keycloak and Provider JAR]
    F --> G[Switch IAM Gateway]
    G --> H[Migrate Realm and Users]
    H --> I[Verify Authorization Policies]
    I --> J[Update MOSIP Application Configuration]
    J --> K[Functional Testing]
```

---

## Rollback

If any critical issues occur after migration, disable the
new Keycloak 26 Gateway:

```bash
kubectl patch gateway keycloak -n "$NS" \
  --type=merge \
  -p '{"spec":{"selector":{"istio":"ingressgateway-disabled"}}}'
```

Restore the original Keycloak 16 Gateway selector:

```bash
kubectl patch gateway keycloak -n "$OLD_NS" \
  --type=json \
  --patch-file "$BACKUP_DIR/keycloak16-gateway-rollback.json"
```

If MOSIP application ConfigMaps or Secrets were updated,
restore their original values and restart the affected applications.

Verify the existing IAM URL and application functionality.

Since the existing Keycloak 16 deployment and database are retained,
there is no need to reinstall Keycloak 16.

---

## Important Notes

- Do not modify the original realm and user backup files.
- Do not upload sensitive backup files to GitHub.
- Do not delete the authorization provider Secret.
- Retain the existing Keycloak deployment until migration is validated.
- The migration script currently supports the mosip realm.
- The scripts feature in Keycloak is a preview feature.
- Review the original JavaScript policy logic before production use.
- Structural verification does not guarantee functional compatibility.
- Complete live migration and functional testing before production use.

---

## References

- [MOSIP IAM Deployment and Export Documentation](https://github.com/mosip/mosip-infra/tree/v1.2.1.1/deployment/v3/external/iam)
- [Keycloak Server Developer Guide](https://www.keycloak.org/docs/latest/server_development/)
- [Keycloak Server Configuration](https://www.keycloak.org/server/configuration)
