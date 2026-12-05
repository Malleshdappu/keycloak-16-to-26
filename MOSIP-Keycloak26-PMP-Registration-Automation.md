# MOSIP PMP Registration Automation with Keycloak 26.7.4

Automate partner registration fields, partner role assignment and Keycloak configuration using Maven, Kubernetes and the Keycloak Admin REST API.

This is a proposed MOSIP-compatible extension, not an official MOSIP release. It assumes Keycloak 26.7.4, the migrated MOSIP realm and PMS 1.2.2.2 are already running. The previous SPI was tested for Authentication Partner only. Test this revised implementation in staging before production. No image rebuild or Helm chart changes are required for the supported non-optimized StatefulSet deployment.

## 1. Prepare WSL and inspect the original MOSIP implementation

Run all terminal commands in Ubuntu/WSL with authorized Kubernetes access.

```bash
sudo apt update
sudo apt install -y git curl jq python3 maven openjdk-21-jdk
java -version
mvn -version
kubectl config current-context
kubectl get nodes
mkdir -p ~/mosip-keycloak26
cd ~/mosip-keycloak26
git clone --branch v1.2.0.1 --single-branch https://github.com/mosip/keycloak.git
cd keycloak
git rev-parse HEAD
git grep -n 'user.attributes' -- keycloak-artemis/theme/base/login/register.ftl
javap -p -c -classpath keycloak-artemis/standalone/deployments/spi-keycloak.jar info.mosip.keycloak.provider.CustomRegistrationProfile
```

The legacy SPI looks up the selected partner type as a realm role and grants it to the new user. The new implementation uses Jakarta APIs, native Keycloak profile validation and an explicit role allowlist. Do not deploy the legacy JAR on Keycloak 26.

## 2. Create the project

```bash
cd ~/mosip-keycloak26
mkdir -p mosip-keycloak-registration-spi
cd mosip-keycloak-registration-spi
mkdir -p src/main/java/info/mosip/keycloak/provider src/main/resources/META-INF/services config backup release
```

## 3. Create the SPI source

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

public class CustomRegistrationProfile implements FormAction, FormActionFactory {
    private static final Set<String> SUPPORTED = Set.of("AUTH_PARTNER", "CREDENTIAL_PARTNER", "DEVICE_PROVIDER", "FTM_PROVIDER", "ABIS_PARTNER", "SDK_PARTNER");
    private boolean applies(FormContext c) {
        return Objects.equals(System.getenv("MOSIP_REALM"), c.getRealm().getName()) &&
            Objects.equals(System.getenv("MOSIP_PMP_CLIENT_ID"), c.getAuthenticationSession().getClient().getClientId());
    }
    private boolean allowed(FormContext c, String role) {
        return role != null && SUPPORTED.contains(role) &&
            Arrays.asList(System.getenv().getOrDefault("MOSIP_ALLOWED_PARTNER_ROLES", "").split(",")).contains(role) &&
            c.getRealm().getRole(role) != null && !c.getRealm().getRole(role).isComposite();
    }
    public void validate(ValidationContext c) {
        if (!applies(c)) { c.success(); return; }
        MultivaluedMap<String,String> f = c.getHttpRequest().getDecodedFormParameters();
        List<FormMessage> errors = new ArrayList<>();
        for (String field : List.of("organizationName", "partnerType", "address", "phoneNumber", "langCode")) {
            if (f.getFirst(field) == null || f.getFirst(field).isBlank()) errors.add(new FormMessage(field, "Required field"));
        }
        if (!allowed(c, f.getFirst("partnerType"))) errors.add(new FormMessage("partnerType", "Invalid partner type"));
        if (!errors.isEmpty()) { c.error("invalid_registration"); c.validationError(f, errors); return; }
        c.success();
    }
    public void success(FormContext c) {
        if (!applies(c)) return;
        UserModel u = c.getUser();
        String role = u == null ? null : u.getFirstAttribute("partnerType");
        if (!allowed(c, role) || !Objects.equals(role, c.getHttpRequest().getDecodedFormParameters().getFirst("partnerType"))) throw new IllegalStateException("Invalid MOSIP registration role");
        u.grantRole(c.getRealm().getRole(role));
    }
    public String getId() { return "mosip-partner-role-assignment"; }
    public String getDisplayType() { return "MOSIP Partner Role Assignment"; }
    public String getHelpText() { return "Assigns approved MOSIP partner roles"; }
    public String getReferenceCategory() { return null; }
    public boolean isConfigurable() { return false; }
    public boolean isUserSetupAllowed() { return false; }
    public AuthenticationExecutionModel.Requirement[] getRequirementChoices() { return new AuthenticationExecutionModel.Requirement[]{AuthenticationExecutionModel.Requirement.REQUIRED, AuthenticationExecutionModel.Requirement.DISABLED}; }
    public List<ProviderConfigProperty> getConfigProperties() { return List.of(); }
    public FormAction create(KeycloakSession s) { return new CustomRegistrationProfile(); }
    public void buildPage(FormContext c, LoginFormsProvider f) {}
    public boolean requiresUser() { return false; }
    public boolean configuredFor(KeycloakSession s, RealmModel r, UserModel u) { return true; }
    public void setRequiredActions(KeycloakSession s, RealmModel r, UserModel u) {}
    public void init(Config.Scope c) {}
    public void postInit(KeycloakSessionFactory f) {}
    public void close() {}
}
JAVA
printf '%s\n' info.mosip.keycloak.provider.CustomRegistrationProfile > src/main/resources/META-INF/services/org.keycloak.authentication.FormActionFactory
```

## 4. Create Maven configuration

```bash
cat > pom.xml <<'XML'
<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>io.mosip.keycloak</groupId>
  <artifactId>mosip-keycloak-registration-spi</artifactId>
  <version>1.0.0-SNAPSHOT</version>
  <properties><keycloak.version>26.7.4</keycloak.version><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies>
    <dependency><groupId>org.keycloak</groupId><artifactId>keycloak-core</artifactId><version>${keycloak.version}</version><scope>provided</scope></dependency>
    <dependency><groupId>org.keycloak</groupId><artifactId>keycloak-server-spi</artifactId><version>${keycloak.version}</version><scope>provided</scope></dependency>
    <dependency><groupId>org.keycloak</groupId><artifactId>keycloak-server-spi-private</artifactId><version>${keycloak.version}</version><scope>provided</scope></dependency>
    <dependency><groupId>org.keycloak</groupId><artifactId>keycloak-services</artifactId><version>${keycloak.version}</version><scope>provided</scope></dependency>
    <dependency><groupId>jakarta.ws.rs</groupId><artifactId>jakarta.ws.rs-api</artifactId><version>3.1.0</version><scope>provided</scope></dependency>
  </dependencies>
  <build><plugins><plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.13.0</version></plugin></plugins></build>
</project>
XML
```

The installer builds the JAR once. No separate manual Maven build is required.

## 5. Configure the target environment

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
cp config/environment.env.example config/environment.env
nano config/environment.env
```

The six roles match the legacy dropdown. Remove any role not approved for self-registration in the deployed PMS release, especially ABIS and SDK if administrator-managed. The installer generates the dropdown from this same list. FTM registration requires FTM_PROVIDER in the list and in the realm. Review actual role permissions, including PMS API access; a non-composite role alone does not establish safety. LANG_CODES and validation lengths are proposed settings; match the deployed MOSIP configuration.

## 6. Prepare API access (one-time prerequisite)

In the mosip realm, create a confidential client named `mosip-registration-deployer`. Enable client authentication and service accounts; disable standard flow and direct access grants. Grant the service account approved administrative permissions for realm configuration, authentication flows, profile configuration and reading clients and roles (typically realm-management manage-realm and view-clients; verify against your release). Use temporary credentials, restrict access and revoke them after installation. The installer prompts for the secret; do not commit it.

Before installation, verify database backups, maintenance window, existing self-registration policy, PMP redirect URIs, provider directory and non-optimized startup. Do not enable public registration merely to run this installer. A single replica will experience downtime. Run against staging first.

## 7. Create the single automated installer

This script builds the SPI, checks the environment, backs up configuration, deploys the JAR, merges profile attributes, copies the registration flow, finds the native registration form automatically and binds the new flow. It deliberately stops on conflicts rather than overwriting existing settings. It supports a fresh SPI installation only.

```bash
cat > install.sh <<'BASH'
#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
source config/environment.env
K=(kubectl --context "$KUBE_CONTEXT" -n "$NS")
[[ $(kubectl config current-context) == "$KUBE_CONTEXT" ]]
B=$(mktemp -d "$PWD/backup/install.XXXXXX")
echo "Backup: $B"
read -rsp 'Deployment client secret: ' SECRET; echo
trap 'unset SECRET TOKEN' EXIT
API="$KC_URL/admin/realms/$REALM"
enc(){ jq -rn --arg x "$1" '$x|@uri'; }
api(){
  local method=$1 path=$2; shift 2
  TOKEN=$(printf '%s' "$SECRET" | curl -fsS --max-time 30 "$KC_URL/realms/$REALM/protocol/openid-connect/token" --data-urlencode grant_type=client_credentials --data-urlencode "client_id=$ADMIN_CLIENT" --data-urlencode client_secret@- | jq -er .access_token)
  printf 'Authorization: Bearer %s\n' "$TOKEN" | curl -fsS --max-time 60 -X "$method" -H @- -H 'Content-Type: application/json' "$@" "$API$path"
}
"${K[@]}" get sts "$STS" -o json > "$B/sts.json"
jq -e --arg c "$CONTAINER" '.spec.replicas > 0 and (.spec.updateStrategy.type // "RollingUpdate") == "RollingUpdate" and (.spec.updateStrategy.rollingUpdate.partition // 0) == 0 and any(.spec.template.spec.containers[]; .name==$c and (.image|endswith(":26.7.4")) and (((.args//[])+(.command//[]))|all(contains("--optimized")|not)))' "$B/sts.json" >/dev/null
"${K[@]}" rollout status sts/"$STS" --timeout=120s
curl -fsS "$KC_URL/realms/$REALM/.well-known/openid-configuration" | jq -e --arg i "$KC_URL/realms/$REALM" '.issuer==$i' >/dev/null
api GET '' > "$B/realm.json"
api GET /users/profile > "$B/profile.json"
api GET /authentication/flows > "$B/flows.json"
OLD=$(jq -er .registrationFlow "$B/realm.json")
FLOW=mosip-registration
jq -e --arg f "$FLOW" 'all(.[]; .alias!=$f)' "$B/flows.json" >/dev/null
api GET "/clients?clientId=$(enc "$PMP_CLIENT")" | jq -e --arg c "$PMP_CLIENT" '[.[]|select(.clientId==$c and .enabled)]|length==1' >/dev/null
IFS=, read -ra roles <<< "$ALLOWED_PARTNER_ROLES"
for role in "${roles[@]}"; do
  case "$role" in AUTH_PARTNER|CREDENTIAL_PARTNER|DEVICE_PROVIDER|FTM_PROVIDER|ABIS_PARTNER|SDK_PARTNER) ;; *) exit 1;; esac
  api GET "/roles/$(enc "$role")" | jq -e '.composite==false' >/dev/null
done
# Generate dropdown and merge only missing attributes.
python3 - "$B/profile.json" "$B/profile-new.json" "$ALLOWED_PARTNER_ROLES" "$LANG_CODES" <<'PY'
import json,sys
p=json.load(open(sys.argv[1])); roles=sys.argv[3].split(','); langs=sys.argv[4].split(',')
assert roles and all(roles) and len(set(roles))==len(roles) and all(langs)
labels=dict(AUTH_PARTNER='Authentication Partner',CREDENTIAL_PARTNER='Credential Partner',DEVICE_PROVIDER='Device Provider',FTM_PROVIDER='FTM Provider',ABIS_PARTNER='ABIS Partner',SDK_PARTNER='SDK Partner')
attrs=p['attributes']; names=[a['name'] for a in attrs]; assert len(names)==len(set(names))
for name,label,maxlen,options in [('organizationName','Organization Name',255,None),('partnerType','Partner Type',None,roles),('address','Address',500,None),('phoneNumber','Phone Number',20,None),('langCode','Language',None,langs)]:
    a=dict(name=name,displayName=label,validations={'options':{'options':options}} if options else {'length':{'min':1,'max':maxlen}},annotations={'inputType':'select','inputOptionLabels':{v:labels.get(v,v) for v in options}} if options else {},permissions={'view':['admin','user'],'edit':['admin','user']},multivalued=False)
    if name in names:
        if next(x for x in attrs if x['name']==name)!=a: raise SystemExit('Existing attribute conflict: '+name)
    else: attrs.append(a)
json.dump(p,open(sys.argv[2],'w'),indent=2)
PY
# Build once.
mvn --batch-mode clean verify
cp target/mosip-keycloak-registration-spi-1.0.0-SNAPSHOT.jar release/mosip-keycloak26-spi.jar
(cd release; sha256sum mosip-keycloak26-spi.jar > SHA256SUMS; sha256sum -c SHA256SUMS)
HASH=$(sha256sum release/mosip-keycloak26-spi.jar | cut -d' ' -f1)
CM="mosip-spi-${HASH:0:16}"
# Versioned ConfigMap avoids changing a JAR under existing pods.
[[ -z $("${K[@]}" get cm "$CM" --ignore-not-found -o name) ]]
"${K[@]}" get pods
printf 'Target: %s / %s; roles: %s\n' "$KUBE_CONTEXT" "$NS" "$ALLOWED_PARTNER_ROLES"
diff -u "$B/profile.json" "$B/profile-new.json" || [[ $? == 1 ]]
read -rp 'Confirm approved roles, backups and maintenance window. Type DEPLOY: ' OK
[[ $OK == DEPLOY ]]
"${K[@]}" create cm "$CM" --from-file=mosip-keycloak26-spi.jar=release/mosip-keycloak26-spi.jar
printf '%s\n' "$CM" > "$B/configmap-name"
PATCH=$(jq -n --arg cm "$CM" --arg c "$CONTAINER" --arg realm "$REALM" --arg client "$PMP_CLIENT" --arg roles "$ALLOWED_PARTNER_ROLES" '{spec:{template:{spec:{volumes:[{name:"mosip-keycloak26-spi",configMap:{name:$cm}}],containers:[{name:$c,env:[{name:"MOSIP_REALM",value:$realm},{name:"MOSIP_PMP_CLIENT_ID",value:$client},{name:"MOSIP_ALLOWED_PARTNER_ROLES",value:$roles}],volumeMounts:[{name:"mosip-keycloak26-spi",mountPath:"/opt/keycloak/providers/mosip-keycloak26-spi.jar",subPath:"mosip-keycloak26-spi.jar",readOnly:true}]}]}}}}')
"${K[@]}" patch sts "$STS" --type=strategic -p "$PATCH" --dry-run=server
"${K[@]}" patch sts "$STS" --type=strategic -p "$PATCH"
"${K[@]}" rollout status sts/"$STS" --timeout=600s
START=$(jq -r '.spec.ordinals.start//0' "$B/sts.json"); N=$(jq -r .spec.replicas "$B/sts.json")
for ((i=START;i<START+N;i++)); do
  [[ $("${K[@]}" exec "$STS-$i" -c "$CONTAINER" -- cat /opt/keycloak/providers/mosip-keycloak26-spi.jar | sha256sum | cut -d' ' -f1) == "$HASH" ]]
done
api GET /authentication/form-action-providers | jq -e 'any(.[];.id=="mosip-partner-role-assignment")' >/dev/null
# Copy the original flow, automatically locate the form containing native user creation.
api POST "/authentication/flows/$(enc "$OLD")/copy" --data "$(jq -n --arg f "$FLOW" '{newName:$f}')"
F="/authentication/flows/$(enc "$FLOW")/executions"
api GET "$F" > "$B/executions.json"
FORM=$(python3 - "$B/executions.json" <<'PY'
import json,sys
x=json.load(open(sys.argv[1])); candidates=[]
for i,e in enumerate(x):
    if not e.get('authenticationFlow'): continue
    level=e['level']; children=[]
    for a in x[i+1:]:
        if a['level']<=level: break
        if a['level']==level+1: children.append(a)
    required={a.get('providerId') for a in children if a.get('requirement')=='REQUIRED'}
    if {'registration-user-creation','registration-profile-action','registration-password-action'}<=required: candidates.append(e['alias'])
assert len(candidates)==1, 'Cannot uniquely identify native registration form'
print(candidates[0])
PY
)
P="/authentication/flows/$(enc "$FORM")/executions"
api POST "$P/execution" --data '{"provider":"mosip-partner-role-assignment"}'
api GET "$P" | jq -e '[.[]|select(.providerId=="mosip-partner-role-assignment")]|if length==1 then .[0]|.requirement="REQUIRED" else error("Unexpected SPI count") end' > "$B/execution.json"
api PUT "$P" --data-binary @"$B/execution.json"
api GET "$F" > "$B/executions-after.json"
jq -e 'any(.[];.providerId=="mosip-partner-role-assignment" and .requirement=="REQUIRED")' "$B/executions-after.json" >/dev/null
jq '.[]|{displayName,providerId,requirement,level,index}' "$B/executions-after.json"
read -rp 'Verify native validation, SPI order and security executions are preserved. Type BIND: ' OK
[[ $OK == BIND ]]
# Abort if another administrator changed the profile or registration binding.
api GET /users/profile > "$B/profile-current.json"
diff -q <(jq -S . "$B/profile.json") <(jq -S . "$B/profile-current.json")
[[ $(api GET '' | jq -r .registrationFlow) == "$OLD" ]]
api PUT /users/profile --data-binary @"$B/profile-new.json"
api GET /users/profile > "$B/profile-after.json"
jq -e --slurpfile p "$B/profile-new.json" '.attributes as $a | all($p[0].attributes[]; . as $v | any($a[]; .==$v))' "$B/profile-after.json" >/dev/null
api PUT '' --data "$(jq -n --arg f "$FLOW" '{registrationFlow:$f}')"
api GET '' | jq -e --arg f "$FLOW" '.registrationFlow==$f' >/dev/null
echo 'TECHNICAL INSTALLATION PASSED — functional testing required'
echo "Backup: $B"
BASH
chmod +x install.sh
bash -n install.sh
```

## 8. Run the installation

```bash
./install.sh
```

Enter the temporary API client secret and approve the two checkpoints. No manual User Profile editing or authentication flow creation is required. The original flow is retained. If realm self-registration is disabled, stop and obtain approval before enabling it through normal realm administration; the installer does not change that security policy.

Expected final output (illustrative):

```text
[INFO] BUILD SUCCESS
mosip-keycloak26-spi.jar: OK
statefulset rolling update complete
TECHNICAL INSTALLATION PASSED — functional testing required
```

## 9. Verify PMP registration

Open PMP in an incognito window. Register a new test user for each approved partner type. For FTM Provider, select FTM Provider in the dropdown and verify FTM_PROVIDER appears in Keycloak user role mapping without manual intervention. Complete PMS onboarding, policy group and consent where applicable. Verify the partner record in mosip_pms.pms.partner using the actual partner identifier and confirm logout/login works. No manual database insert is required.

```bash
kubectl get pods,svc,endpoints -n pms
kubectl logs -n pms deployment/pms-partner --since=15m
```

Test invalid/admin role submissions, missing fields, duplicate users, existing migrated users, unrelated clients, password and CAPTCHA policy, and post-registration partnerType edits. Ensure editing attributes cannot change authorization or create inconsistent PMS records. The profile fields are realm-wide and user-editable in this proposed baseline; review that behavior before production. Dashboard access is not partner approval.

## 10. Rollback

If any stage fails, stop. Do not rerun blindly. Use the backup directory printed by the installer. Restore the original registration flow binding and full profile JSON through authorized Keycloak administration before removing the provider. The previous flow alias is in realm.json and original profile in profile.json. If Keycloak is unavailable, restore the StatefulSet first to recover access. Review concurrent changes before restoring the pod template.

```bash
source config/environment.env
B=backup/install.REPLACE_WITH_ACTUAL_DIRECTORY
jq -r .registrationFlow "$B/realm.json"
jq '[{op:"replace",path:"/spec/template",value:.spec.template}]' "$B/sts.json" > "$B/restore.json"
kubectl --context "$KUBE_CONTEXT" -n "$NS" patch sts "$STS" --type=json --patch-file "$B/restore.json"
kubectl --context "$KUBE_CONTEXT" -n "$NS" rollout status sts/"$STS" --timeout=600s
```

If rollout stalls on a failed pod, inspect events and follow StatefulSet recovery procedures. Delete the copied flow and versioned ConfigMap only after confirming neither is referenced. Do not delete partner records automatically. Verify existing application login. Revoke the temporary deployment client credentials.

## 11. Publish the project

```bash
cat > .gitignore <<'IGNORE'
backup/
target/
release/
config/environment.env
*.kubeconfig
.env
IGNORE
```

Commit README.md, pom.xml, src/, install.sh, config/environment.env.example and .gitignore. Never commit backups or credentials. Future engineers clone the published project, install prerequisites, configure environment.env, prepare authorized API access and run ./install.sh once. They do not recreate the source files or clone the legacy repository again.

## 12. References and release requirements

- https://github.com/mosip/keycloak/tree/v1.2.0.1
- https://github.com/mosip/partner-management-services
- https://docs.mosip.io/
- https://www.keycloak.org/docs/latest/server_development/
- https://www.keycloak.org/docs-api/latest/rest-api/index.html

Before production, verify complete legacy validation compatibility, Maven dependencies, REST response shapes, profile annotations, role eligibility and permissions, integration tests, rollback, signed versioned artifacts and vulnerability scanning. The proposed installer is not an unattended or upgrade installer; it stops if the target flow already exists. Kubernetes changes must be tracked in the deployment source of truth to prevent reconciliation from removing them.
