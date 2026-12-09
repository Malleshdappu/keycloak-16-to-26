# Keycloak 16 to Keycloak 26 Migration Guide for MOSIP 1.2.x

## Overview

This guide provides the steps to migrate Keycloak 16 to Keycloak 26.7.4 in an existing MOSIP 1.2.x environment while retaining the existing Keycloak URL, realm, users and client configurations.

Keycloak 26 will be deployed in a separate namespace with a separate database to support rollback if required.

## Prerequisites

- Existing MOSIP environment with Keycloak 16.
- Kubernetes cluster access.
- Helm, kubectl, curl, jq and Python 3 in your local terminal.
- Keycloak administrator credentials.
- Access to the MOSIP infrastructure repository.


## Step 1: Backup existing Keycloak

Take a backup of the existing Keycloak secrets, realms, users and PostgreSQL database before proceeding with the migration.

### 1.1 Verify the Total User Count in Keycloak 16

Before exporting the Keycloak realm and users, identify the total number of users available in the `mosip` realm. This count is used as a reference when configuring the `usersPerFile` parameter during the export process and for post-migration verification.

Access the existing Keycloak pod:

```bash
kubectl exec -it -n keycloak statefulset/keycloak -- bash
```

> **Note:** All the following commands in this subsection must be executed inside the Keycloak pod.

Set the Keycloak Admin CLI path:

```bash
export KCADM=/opt/bitnami/keycloak/bin/kcadm.sh
ls -l "$KCADM"
```

Authenticate with Keycloak 16 using a temporary configuration file under `/tmp` to avoid home-directory permission issues.

```bash
$KCADM config credentials \
  --server http://localhost:8080/auth \
  --realm master \
  --user admin \
  --config /tmp/kcadm.config
```

Enter the Keycloak administrator password when prompted.

Retrieve the total user count in the `mosip` realm:

```bash
$KCADM get users/count -r mosip \
  --config /tmp/kcadm.config
```

**Example output:**

```text
384
```

Record this count for the export process and post-migration validation.

Remove the temporary authentication configuration file:

```bash
rm -f /tmp/kcadm.config
```

Exit from the Keycloak pod:

```bash
exit
```

### 1.2 Export Keycloak Realms and Users

Follow the existing [MOSIP IAM Export documentation](https://github.com/mosip/mosip-infra/tree/v1.2.1.1/deployment/v3/external/iam#export) for exporting Keycloak realms, users and secrets.

While configuring the `KEYCLOAK_EXTRA_ARGS` environment variable, specify the required number of users per export file using the following parameter:

```text
-Dkeycloak.migration.usersPerFile=<NUMBER-OF-USERS-PER-FILE>
```

For example, based on the user count identified in the previous step:

```text
-Dkeycloak.migration.usersPerFile=384
```

> **Note:** The `usersPerFile` parameter specifies the number of user records per exported JSON file, not the maximum number of users to export. Exported records may also include service accounts.

Create a backup directory:

```bash
mkdir -p ~/keycloak16-bkp
```

Ensure the following exported files are available:

```text
keycloak16-bkp/
├── mosip-realm.json
├── mosip-users-0.json
└── mosip-users-1.json
```

> **Important:** The current migration script expects exactly two user export files. Verify the generated file count before proceeding with the migration.

### 1.3 Backup Gateway and VirtualService Configurations

Back up the existing Gateway and VirtualService configurations for rollback purposes.

```bash
kubectl get gateway keycloak -n keycloak -o yaml > keycloak16-gateway.yaml
kubectl get virtualservice keycloak -n keycloak -o yaml > keycloak16-virtualservice.yaml
```

## Step 2: Install Keycloak 26

Refer to the [MOSIP IAM deployment documentation](https://github.com/mosip/mosip-infra/tree/v1.2.1.1/deployment/v3/external/iam).

Navigate to the IAM deployment directory with the respective branch or tag.

```bash
cd mosip-infra/deployment/v3/external/iam
```

### 2.1 Update `install.sh`

```bash
vim install.sh
```

Update the namespace:

```bash
NS=keycloak26
```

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

### 2.2 Update `values.yaml`

```bash
vim values.yaml
```

Add or update the following configurations:

```yaml
command:
  - /opt/keycloak/bin/kc.sh

args:
  - start
  - --http-enabled=true
  - --http-relative-path=/auth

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

  - name: KC_PROXY_HEADERS
    value: "xforwarded"
```

### 2.3 Execute the installation script

```bash
./install.sh
```

Verify the pods:

```bash
kubectl get pods -n keycloak26
```

Verify the Keycloak version:

```bash
kubectl exec -n keycloak26 keycloak-0 -- /opt/keycloak/bin/kc.sh --version
```

**Expected output:**

```text
Keycloak 26.7.4
```

## Step 3: Disable existing Keycloak 16

Once Keycloak 26 is successfully installed, verify its Gateway and VirtualService before switching traffic.

```bash
kubectl get gateway,virtualservice -n keycloak26
kubectl scale statefulset keycloak keycloak-postgresql -n keycloak --replicas=0
```

> **Note:** If Keycloak is running as a Deployment, use `deployment` instead of `statefulset`.

To avoid routing conflicts between Keycloak 16 and Keycloak 26, disable the existing Keycloak Gateway.

```bash
kubectl patch gateway keycloak -n keycloak \
  --type=merge \
  -p '{"spec":{"selector":{"istio":"ingressgateway-disabled"}}}'
```

Access the Keycloak landing page using the existing URL:

```text
https://iam.<environment-domain>/auth/
```

Verify the Keycloak Admin Console is accessible.

> **Note:** Do not delete the existing Keycloak 16 deployment, database, secrets or PVCs.

## Step 4: Import Keycloak realm and users

Place the `migrate-keycloak16-to-26.sh` script in the directory containing the exported realm and user files.

```bash
cd ~/keycloak16-bkp
```

Ensure the following files are available:

```text
mosip-realm.json
mosip-users-0.json
mosip-users-1.json
migrate-keycloak16-to-26.sh
```

Execute the migration script:

```bash
chmod +x migrate-keycloak16-to-26.sh
./migrate-keycloak16-to-26.sh "https://iam.<environment-domain>/auth"
```

Example:

```bash
./migrate-keycloak16-to-26.sh https://iam.dst-stage.mosip.net/auth
```

Enter the Keycloak administrator username and password when prompted.

## Generated Migration Review Files

During the Keycloak 16 to Keycloak 26 migration, the script generates temporary migration files and persistent review files to ensure transparency, compatibility verification, and troubleshooting.

### Temporary Migration Files

The script creates a temporary working directory using `mktemp -d`.

| File | Description |
| --- | --- |
| `$TMP/realm.json` | Modified realm configuration prepared for Keycloak 26 compatibility. |
| `$TMP/users.json` | Combined user records from the Keycloak 16 user export files. |
| `$TMP/import.json` | Final migration payload containing the prepared realm, clients, normal users and service accounts. |

The `$TMP/import.json` file is the actual file used to import the MOSIP realm into Keycloak 26 through the Admin REST API.

The temporary directory location is displayed during script execution. All temporary files are automatically removed when the script exits.

### Generated Review Files

The following files are retained in the export directory for manual review, auditing and troubleshooting.

| File | Description |
| --- | --- |
| `mosip-realm-kc26.json` | Copy of the modified realm configuration prepared for Keycloak 26. |
| `mosip-users-kc26.json` | Copy of the merged user records, including normal users and service accounts. |
| `mosip-import-kc26.json` | Copy of the final JSON payload used for realm migration. |
| `realm-changes.diff` | Displays the differences between the original Keycloak 16 realm and the prepared Keycloak 26 realm. |

**Expected output:**

```text
MIGRATION COUNT AND CLIENT VERIFICATION: SUCCESS

Migration verification completed.
```

> **Note:** The script verifies normal users and service accounts separately. It currently supports the `mosip` realm and two user export files.

## Step 5: Configure OpenID client scope

Configure the `openid` client scope for MOSIP 1.2.x compatibility with Keycloak 26 to support AuthManager validation through the OpenID Connect UserInfo endpoint.

Execute the script:

```bash
chmod +x configure-openid-all-clients.sh
./configure-openid-all-clients.sh "https://iam.<environment-domain>/auth" mosip
```

The script creates the `openid` client scope if it does not exist, assigns it as Default to eligible existing clients and configures automatic assignment for newly created OIDC clients.

**Expected output:**

```text
[SUCCESS] OpenID client scope configuration completed.
[SUCCESS] Realm-level Default scope verified.
[INFO] Newly created OIDC clients will inherit openid.
[INFO] No Keycloak restart is required.
```

The script can be executed multiple times without duplicating existing client scope assignments.

## Step 6: Update Keycloak ConfigMaps and Secrets

update the Keycloak Related ConfigMaps and Secrets across all applicable namespaces.

### 6.1 Update the keycloak-host ConfigMaps

Identify all namespaces containing the `keycloak-host` ConfigMap.

```bash
kubectl get cm -A | grep keycloak-host
```

Update the following keys to point to the newly deployed Keycloak 26 service:

- `keycloak-internal-host`
- `keycloak-internal-service-url`
- `keycloak-internal-url`

Replace `keycloak.keycloak` with `keycloak.keycloak26`
in all applicable ConfigMaps.

The external Keycloak URL remains unchanged.

### 6.2 Update the Keycloak Secrets

Identify all namespaces containing the `keycloak` Secret.

```bash
kubectl get secrets -A | awk '$2 == "keycloak"'
```

Update the existing `keycloak` Secret in all applicable MOSIP
application namespaces with the corresponding credentials from
the newly deployed Keycloak 26 (`keycloak26` namespace).

### 6.3 Copy the keycloak-client-secrets Secret

Copy the existing `keycloak-client-secrets` Secret from the
`keycloak` namespace to the newly deployed `keycloak26` namespace.

```bash
kubectl get secret keycloak-client-secrets -n keycloak -o json \
  | jq 'del(.metadata) |
    .metadata = {
      "name": "keycloak-client-secrets",
      "namespace": "keycloak26"
    }' \
  | kubectl apply -f -
```

Verify the copied Secret.

```bash
kubectl get secret keycloak-client-secrets -n keycloak26
```

> **Note:** Back up the existing ConfigMaps and Secrets before making any changes. Retain the original Keycloak namespace, ConfigMaps and Secrets for rollback.

## Step 7: Restart MOSIP application pods

After completing the Keycloak migration, perform a rolling restart of the MOSIP application pods as a precautionary measure to refresh cached tokens and authentication configurations.

> **Note:** Restarting infrastructure components such as PostgreSQL, Kafka and SoftHSM is not required.

## Step 8: Post-Migration Validation

After completing the migration, log in to the Keycloak 26 Admin Console
and cross-check the Roles and Service Account Roles for each client
against Keycloak 16 to ensure they have been migrated successfully.

**Verification checklist**

- [ ] Keycloak 26 pods are running.
- [ ] Existing Keycloak URL is accessible.
- [ ] All migrated realms and users are available.
- [ ] Clients and client secrets are retained.
- [ ] Roles and Service Account Roles for each client are retained.
- [ ] OpenID client scope is configured as Default for applicable clients.
- [ ] Existing user login is working.
- [ ] MOSIP AuthManager and UserInfo endpoint are working.
- [ ] MOSIP services are communicating successfully.

## Step 9: Rollback from Keycloak 26 to Keycloak 16 (if required)

If any critical issues occur after the migration, follow the below steps to restore the existing Keycloak 16 environment.

### 9.1 Disable the Keycloak 26 Gateway

```bash
kubectl patch gateway keycloak -n keycloak26 \
  --type=merge \
  -p '{"spec":{"selector":{"istio":"ingressgateway-disabled"}}}'
```

### 9.2 Scale up Keycloak 16

```bash
kubectl scale statefulset keycloak -n keycloak --replicas=1
```

Verify that the Keycloak 16 pods are ready.

```bash
kubectl rollout status statefulset/keycloak -n keycloak
```

### 9.3 Restore the Keycloak 16 Gateway

```bash
kubectl patch gateway keycloak -n keycloak \
  --type=merge \
  -p '{"spec":{"selector":{"istio":"ingressgateway-internal"}}}'
```

### 9.4 Restore Keycloak ConfigMaps and Secrets

- Restore the backed-up `keycloak-host` ConfigMaps across all
  applicable namespaces.
- Ensure the internal Keycloak hostname points back to
  `keycloak.keycloak` instead of `keycloak.keycloak26`.
- Restore the backed-up `keycloak` Secrets across all
  applicable namespaces.
- Ensure the existing `keycloak-client-secrets` Secret matches
  the Keycloak 16 client credentials.

### 9.5 Restart MOSIP application pods

Perform a rolling restart of the affected MOSIP application pods
to load the restored Keycloak configurations and credentials.

### 9.6 Verify the rollback

- Verify that the Keycloak 16 pods are running.
- Verify that the existing Keycloak URL is accessible.
- Verify user login and client authentication.
- Verify MOSIP application pods and service functionality.
