#!/usr/bin/env bash
# MOSIP Keycloak 16 -> 26.7.4 migration (Bash only).
# Run prepare BEFORE install.sh, then migrate AFTER install.sh.
# Original exports are read-only. Existing realms are never overwritten.

# ---------- Common settings ----------
set -euo pipefail
umask 077

# Show the current operation and always clean up temporary credentials.
CURRENT_STAGE="Checking command arguments"
WORK_DIR=""
MODE="${1:-unknown}"
IMPORT_STATUS="Not started"

stage() {
  CURRENT_STAGE="$1"
  printf '\n--- %s ---\n' "$CURRENT_STAGE"
}

on_exit() {
  local status=$?
  unset PASSWORD TOKEN
  if [[ -n "$WORK_DIR" ]]; then
    rm -rf -- "$WORK_DIR" || echo 'WARNING: Temporary files could not be cleaned up.' >&2
  fi
  if ((status != 0)); then
    printf '\n%s\n' '============================================================' >&2
    printf '%s\n' '             EXECUTION STOPPED' >&2
    printf 'Mode: %s\nStep: %s\nExit code: %s\n' "$MODE" "$CURRENT_STAGE" "$status" >&2
    if [[ "$MODE" == migrate ]]; then
      echo "Realm import status: $IMPORT_STATUS" >&2
      echo 'Check the error above and the target Keycloak logs.' >&2
      echo 'If the realm exists, retry performs verification only; it will not overwrite it.' >&2
    else
      echo 'Review the error above before retrying preparation.' >&2
      echo 'Existing backup and review files are retained.' >&2
    fi
    echo 'No automatic rollback has been performed.' >&2
    echo '============================================================' >&2
  fi
}
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

fail() {
  echo "ERROR: $*" >&2
  exit 1
}
usage() {
  echo "Usage: $0 prepare <backup-dir> <namespace>"
  echo "       $0 migrate <backup-dir> <namespace> <https://iam.example.org/auth>"
  exit 2
}
[[ $# -ge 3 ]] || usage
MODE=$1
BACKUP_DIR=$(cd "$2" && pwd)
NAMESPACE=$3
case "$MODE" in
  prepare) [[ $# == 3 ]] || usage ;;
  migrate) [[ $# == 4 ]] || usage ;;
  *) usage ;;
esac
[[ "$NAMESPACE" != keycloak && -n "$NAMESPACE" ]] || fail 'Use a separate target namespace, not keycloak.'
for cmd in jq curl zip unzip sha256sum kubectl mktemp diff cmp base64 install cut wc touch date; do
  command -v "$cmd" >/dev/null || fail "Missing dependency: $cmd"
done
KUBE_CONTEXT=${CONTEXT:-$(kubectl config current-context)}
K=(kubectl --context "$KUBE_CONTEXT" -n "$NAMESPACE")
WORK_DIR=$(mktemp -d)
REALM_FILE="$BACKUP_DIR/mosip-realm.json"
PROVIDER_SECRET=mosip-authz-provider
PROVIDER_JAR=mosip-authz-policies.jar

# ---------- Phase 1: Prepare authorization policies ----------

# Check realm identity, unique clients and policy names.
validate_backups() {
  jq -e '.realm == "mosip" and
    (.clients|type=="array") and
    ((.users // [])|length==0) and
    ([.clients[].clientId]|all(type=="string" and length>0)) and
    ([.clients[].clientId]|length== (unique|length))' "$REALM_FILE" >/dev/null || fail 'Invalid or ambiguous MOSIP realm export'
  jq -e 'all(.clients[]; ((.authorizationSettings.policies // [])|map(.name)|length==(unique|length)))' "$REALM_FILE" >/dev/null || fail 'Duplicate policy names'
}

# Read every numbered export, reject gaps/duplicates, and check service accounts.
merge_users() {
  local -a shards=()
  local f i=0
  shopt -s nullglob
  # Enforce contiguous export shard numbers; ignore generated review files.
  while [[ -f "$BACKUP_DIR/mosip-users-$i.json" ]]; do
    shards+=("$BACKUP_DIR/mosip-users-$i.json")
    i=$((i+1))
  done
  ((${#shards[@]})) || fail 'No numbered user files'
  for f in "$BACKUP_DIR"/mosip-users-*.json; do
    [[ ${f##*/} =~ ^mosip-users-[0-9]+\.json$ ]] || continue
    [[ " ${shards[*]} " == *" $f "* ]] || fail 'Missing or non-contiguous user export shards'
  done
  for f in "${shards[@]}"; do
    jq -e '.realm=="mosip" and (.users|type=="array")' "$f" >/dev/null
    echo "${f##*/}: $(jq '.users|length' "$f") records"
  done
  jq -s '{realm:"mosip",users:[.[].users[]]}' "${shards[@]}" > "$WORK_DIR/users.json"
  jq -e '(.users|all((.username|type=="string" and length>0) and (.id|type=="string" and length>0))) and ([.users[].username|ascii_downcase]|length==(unique|length)) and ([.users[].id]|length==(unique|length)) and ([.users[]|.serviceAccountClientId // empty|select(length>0)]|length==(unique|length))' "$WORK_DIR/users.json" >/dev/null || fail 'Invalid or duplicate user records'
  jq -e --slurpfile u "$WORK_DIR/users.json" '([.clients[]|select(.serviceAccountsEnabled==true)|.clientId]|sort)==([$u[0].users[]|.serviceAccountClientId // empty|select(length>0)]|sort)' "$REALM_FILE" >/dev/null || fail 'Service account export does not match enabled clients'
}

# Find all legacy JS policies and move their code into individual provider scripts.
convert_policies() {
  local row filename digest
  mkdir -p "$WORK_DIR/jar/META-INF"
  jq -c '.clients[] as $c | ($c.authorizationSettings.policies // [])[] |
    select(.type=="js") | {
      clientId:$c.clientId,
      policyName:.name,
      policyId:.id,
      code:.config.code,
      description:(.description // "Migrated MOSIP policy")
    }' "$REALM_FILE" > "$WORK_DIR/legacy.jsonl"
  : > "$WORK_DIR/mapping.jsonl"
  while IFS= read -r row; do
    jq -e '.code|type=="string" and test("[^[:space:]]")' <<< "$row" >/dev/null || fail 'JavaScript policy has missing code'
    # Same identity inputs as fresh.py. Client and policy identity are included.
    digest=$(jq -S '[.clientId,.policyName,.policyId,.code]' <<< "$row" | sha256sum | cut -c1-32)
    filename="mosip-authz-$digest.js"
    [[ ! -e "$WORK_DIR/jar/$filename" ]] || fail 'Provider filename collision'
    jq -j '.code' <<< "$row" > "$WORK_DIR/jar/$filename"
    jq -c --arg f "$filename" --arg h "$(sha256sum "$WORK_DIR/jar/$filename" | cut -d' ' -f1)" '{clientId,policyName,policyId,description,oldType:"js",newType:("script-"+$f),fileName:$f,codeSha256:$h}' <<< "$row" >> "$WORK_DIR/mapping.jsonl"
    echo "Converted $(jq -r '.clientId+" / "+.policyName' <<< "$row") -> script-$filename"
  done < "$WORK_DIR/legacy.jsonl"
  jq -s . "$WORK_DIR/mapping.jsonl" > "$WORK_DIR/policy-mapping.json"
  jq --slurpfile m "$WORK_DIR/policy-mapping.json" '
    .clients |= map(.clientId as $cid |
      if (.authorizationSettings.policies|type)=="array" then
        .authorizationSettings.policies |= map(.name as $name |
          if .type=="js" then
            ($m[0][]|select(.clientId==$cid and .policyName==$name)) as $p |
            .type=$p.newType | del(.config.code)
          else . end)
      else . end)' "$REALM_FILE" > "$WORK_DIR/mosip-realm-kc26.json"
}

# Reverse the conversion in a temporary copy to prove no other realm fields changed.
verify_conversion() {
  # Reverse just the conversion and compare all realm fields, including permissions.
  jq -s --slurpfile m "$WORK_DIR/policy-mapping.json" --slurpfile l "$WORK_DIR/legacy.jsonl" '
    .[1] | .clients |= map(.clientId as $cid |
      if (.authorizationSettings.policies|type)=="array" then
        .authorizationSettings.policies |= map(.name as $n |
          if any($m[0][]; .clientId==$cid and .policyName==$n) then
            .type="js" | .config.code=($l[]|select(.clientId==$cid and .policyName==$n)|.code)
          else . end)
      else . end)' "$REALM_FILE" "$WORK_DIR/mosip-realm-kc26.json" > "$WORK_DIR/restored.json"
  jq -S . "$REALM_FILE" > "$WORK_DIR/source-sorted.json"
  jq -S . "$WORK_DIR/restored.json" > "$WORK_DIR/restored-sorted.json"
  cmp -s "$WORK_DIR/source-sorted.json" "$WORK_DIR/restored-sorted.json" || fail 'Unexpected changes to original realm'
  jq -e '[.clients[].authorizationSettings.policies[]?|select(.type=="js")]|length==0' "$WORK_DIR/mosip-realm-kc26.json" >/dev/null
  jq --slurpfile u "$WORK_DIR/users.json" '.users=$u[0].users' "$WORK_DIR/mosip-realm-kc26.json" > "$WORK_DIR/mosip-import-kc26.json"
  jq -S . "$WORK_DIR/mosip-realm-kc26.json" > "$WORK_DIR/converted-sorted.json"
  diff -u --label mosip-realm.json --label mosip-realm-kc26.json "$WORK_DIR/source-sorted.json" "$WORK_DIR/converted-sorted.json" > "$WORK_DIR/realm-changes.diff" || [[ $? == 1 ]]
}

# Package script files and provider descriptor into one reproducible JAR.
create_provider_jar() {
  POLICY_COUNT=$(jq length "$WORK_DIR/policy-mapping.json")
  if ((POLICY_COUNT)); then
    jq '{policies:map({name:(.clientId+": "+.policyName),fileName,description})}' "$WORK_DIR/policy-mapping.json" > "$WORK_DIR/jar/META-INF/keycloak-scripts.json"
    printf 'Manifest-Version: 1.0\r\n\r\n' > "$WORK_DIR/jar/META-INF/MANIFEST.MF"
    # Reproducible archive for retries; no Java compiler or image build.
    (cd "$WORK_DIR/jar"; export TZ=UTC; touch -t 200001010000.00 META-INF/* *.js; zip -q -X "$WORK_DIR/$PROVIDER_JAR" META-INF/MANIFEST.MF META-INF/keycloak-scripts.json *.js)
    unzip -tq "$WORK_DIR/$PROVIDER_JAR" >/dev/null
    [[ $(wc -c < "$WORK_DIR/$PROVIDER_JAR") -lt 1000000 ]] || fail 'Provider JAR exceeds conservative Secret size limit'
  fi
}

# Report user, client and policy counts.
show_summary() {
  jq --slurpfile u "$WORK_DIR/users.json" --argjson n "$POLICY_COUNT" '{clients:(.clients|length),totalUsers:($u[0].users|length),normalUsers:([$u[0].users[]|select((.serviceAccountClientId//"")=="")]|length),serviceAccounts:([$u[0].users[]|select((.serviceAccountClientId//"")!="")]|length),convertedPolicies:$n,removedPolicies:0}' "$REALM_FILE"
}

# Keep generated files in the backup directory; never overwrite different artifacts.
save_review_files() {
  local f
  local -a artifacts=(mosip-realm-kc26.json mosip-import-kc26.json policy-mapping.json realm-changes.diff)
  if ((POLICY_COUNT)); then
    artifacts+=("$PROVIDER_JAR")
  fi
  for f in "${artifacts[@]}"; do
    if [[ -e "$BACKUP_DIR/$f" ]]; then
      cmp -s "$WORK_DIR/$f" "$BACKUP_DIR/$f" || \
        fail "Existing artifact differs: $BACKUP_DIR/$f (archive it first)"
    fi
  done
  for f in "${artifacts[@]}"; do
    [[ -e "$BACKUP_DIR/$f" ]] || install -m 600 "$WORK_DIR/$f" "$BACKUP_DIR/$f"
  done
  echo "Review files: $BACKUP_DIR"
}

# Confirm, create/reuse namespace, and create/reuse the immutable Secret.
create_provider_secret() {
  if ((!POLICY_COUNT)); then
    echo 'No legacy JS policies; no provider Secret required.'
    return
  fi
  echo "Context: $KUBE_CONTEXT | Namespace: $NAMESPACE | Secret: $PROVIDER_SECRET"
  echo "Review $BACKUP_DIR/realm-changes.diff and $BACKUP_DIR/$PROVIDER_JAR"

  read -rp 'Type CREATE to create namespace and authorization provider Secret: ' answer
  [[ "$answer" == CREATE ]] || fail 'Cancelled; review files retained'

  # Create namespace if it does not exist
  EXISTING_NS=$(kubectl --context "$KUBE_CONTEXT" get namespace "$NAMESPACE" \
    --ignore-not-found -o name)

  if [[ -z "$EXISTING_NS" ]]; then
    kubectl --context "$KUBE_CONTEXT" create namespace "$NAMESPACE"
  else
    echo "Namespace $NAMESPACE already exists"
  fi

  # Ensure this is a fresh deployment
  EXISTING_STS=$("${K[@]}" get sts keycloak \
    --ignore-not-found -o name)

  [[ -z "$EXISTING_STS" ]] || \
    fail 'Target StatefulSet already exists; use a fresh namespace'
  if [[ -n $("${K[@]}" get secret "$PROVIDER_SECRET" --ignore-not-found -o name) ]]; then
    "${K[@]}" get secret "$PROVIDER_SECRET" -o json | jq -er 'select(.immutable==true)|.data["mosip-authz-policies.jar"]' | base64 -d > "$WORK_DIR/existing.jar"
    cmp -s "$WORK_DIR/$PROVIDER_JAR" "$WORK_DIR/existing.jar" || fail 'Existing Secret differs; use a new namespace or review explicitly'
  else
    "${K[@]}" create secret generic "$PROVIDER_SECRET" --from-file="$PROVIDER_JAR=$WORK_DIR/$PROVIDER_JAR" --dry-run=client -o json | jq '.immutable=true' | "${K[@]}" create -f -
  fi
  echo "Provider Secret ready: $PROVIDER_SECRET. Install Keycloak with existing values.yaml."
}


# ---------- Phase 2: Import via the real HTTPS IAM URL ----------

# Check prepared files, StatefulSet readiness and mounted JAR checksums.
verify_target() {
  local f expected actual replicas i
  # Migration uses the existing HTTPS IAM endpoint, never a localhost port-forward.
  [[ "$IAM_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?(/auth)?$ ]] || fail 'Use a trusted HTTPS IAM URL ending in /auth (or no path if configured)'
  # Check the exact prepared artifacts; do not import unreviewed changes.
  for f in mosip-realm-kc26.json mosip-import-kc26.json policy-mapping.json; do
    cmp -s "$WORK_DIR/$f" "$BACKUP_DIR/$f" || fail "Prepared file differs/missing: $f; run prepare first"
  done
  "${K[@]}" get sts keycloak -o json > "$WORK_DIR/sts.json"
  jq -e '(.spec.replicas // 1)>0 and .status.readyReplicas==(.spec.replicas // 1) and .status.currentRevision==.status.updateRevision' "$WORK_DIR/sts.json" >/dev/null || fail 'Target StatefulSet not fully ready'
  if ((POLICY_COUNT)); then
    cmp -s "$WORK_DIR/$PROVIDER_JAR" "$BACKUP_DIR/$PROVIDER_JAR" || fail 'Prepared JAR differs'
    expected=$(sha256sum "$WORK_DIR/$PROVIDER_JAR" | cut -d' ' -f1)
    replicas=$(jq '.spec.replicas // 1' "$WORK_DIR/sts.json")
    for ((i=0;i<replicas;i++)); do
      actual=$("${K[@]}" exec "keycloak-$i" -c keycloak -- sha256sum "/opt/keycloak/providers/$PROVIDER_JAR" | cut -d' ' -f1)
      [[ "$actual" == "$expected" ]] || fail "Provider JAR differs on keycloak-$i"
    done
  fi
}

# Confirm the hostname routes to the intended target and read admin credentials.
read_admin_credentials() {
  printf 'Context: %s | Namespace: %s | URL: %s\n' "$KUBE_CONTEXT" "$NAMESPACE" "$IAM_URL"
  echo 'Verify the HTTPS URL routes ONLY to this target Keycloak 26 installation.'
  read -rp 'Type TARGET to confirm the routing: ' answer
  [[ "$answer" == TARGET ]] || fail 'Cancelled'
  read -rp 'Keycloak 26 master admin username [admin]: ' ADMIN
  ADMIN=${ADMIN:-admin}
  read -rsp 'Keycloak 26 admin password: ' PASSWORD; echo
  printf %s "$PASSWORD" > "$WORK_DIR/password"; unset PASSWORD
  TOKEN_EXPIRY=0
  CURL=(curl -q -sS --connect-timeout 15 --max-time 120 --proto '=https')
}

get_admin_token() {
  local issued expires
  issued=$(date +%s)
  "${CURL[@]}" --fail -X POST "$IAM_URL/realms/master/protocol/openid-connect/token" --data-urlencode grant_type=password --data-urlencode client_id=admin-cli --data-urlencode "username=$ADMIN" --data-urlencode "password@$WORK_DIR/password" > "$WORK_DIR/token.json" || fail 'Admin login failed'
  TOKEN=$(jq -er '.access_token|select(type=="string" and length>0)' "$WORK_DIR/token.json")
  expires=$(jq -er '.expires_in|numbers' "$WORK_DIR/token.json")
  printf 'Authorization: Bearer %s\n' "$TOKEN" > "$WORK_DIR/headers"
  TOKEN_EXPIRY=$((issued+expires))
}
ensure_token() { if (( $(date +%s)+15 >= TOKEN_EXPIRY )); then get_admin_token; fi; }
get_status() {
  local path=$1 out=$2
  ensure_token
  STATUS=$("${CURL[@]}" -H "@$WORK_DIR/headers" -o "$out" -w '%{http_code}' "$IAM_URL$path")
  if [[ "$STATUS" == 401 ]]; then get_admin_token; STATUS=$("${CURL[@]}" -H "@$WORK_DIR/headers" -o "$out" -w '%{http_code}' "$IAM_URL$path"); fi
}
api_get() { get_status "$1" "$2"; [[ "$STATUS" == 200 ]] || fail "GET $1 returned HTTP $STATUS"; }

# Verify remote Keycloak version and registered authorization providers.
verify_server() {
  api_get /admin/serverinfo "$WORK_DIR/info.json"
  jq -e --slurpfile m "$WORK_DIR/policy-mapping.json" '.systemInfo.version=="26.7.4" and ([.providers[]?.providers|keys[]] as $registered | all($m[0][]; .newType as $p|$registered|index($p)!=null))' "$WORK_DIR/info.json" >/dev/null || fail 'Target version or provider registry mismatch'
}

# Create mosip only when missing; otherwise verify without overwriting.
import_realm() {
  REALM_API=/admin/realms/mosip
  get_status "$REALM_API" "$WORK_DIR/target-realm.json"
  case "$STATUS" in
    200) IMPORT_STATUS="Existing realm; verification only"; echo 'Realm exists: verification only.';;
    404)
      read -rp "Type MIGRATE to create mosip on $IAM_URL: " answer
      [[ "$answer" == MIGRATE ]] || fail 'Cancelled'
      get_status "$REALM_API" "$WORK_DIR/target-realm.json"
      [[ "$STATUS" == 404 ]] || fail 'Realm state changed; refusing import'
      get_admin_token
      IMPORT_STATUS="Import requested; outcome not yet confirmed"
      STATUS=$("${CURL[@]}" --max-time 600 -H "@$WORK_DIR/headers" -H 'Content-Type: application/json' -X POST --data-binary "@$WORK_DIR/mosip-import-kc26.json" -o "$WORK_DIR/import-response" -w '%{http_code}' "$IAM_URL/admin/realms") || fail 'Import interrupted; check realm existence before retry'
      [[ "$STATUS" == 201 || "$STATUS" == 204 ]] || fail "Import HTTP $STATUS; check Keycloak logs before retry"
      IMPORT_STATUS="Realm created"
      echo 'Realm created.';;
    *) fail "Realm check HTTP $STATUS";;
  esac
}

page_all() {
  local path=$1 out=$2 first=0 n
  echo '[]' > "$out"
  while :; do
    api_get "$path?first=$first&max=100" "$WORK_DIR/page.json"
    n=$(jq -er 'select(type=="array")|length' "$WORK_DIR/page.json")
    jq -s '.[0]+.[1]' "$out" "$WORK_DIR/page.json" > "$WORK_DIR/next.json"; mv "$WORK_DIR/next.json" "$out"
    ((n<100)) && break
    first=$((first+n)); ((first<1000000)) || fail 'Pagination limit reached'
  done
}

# Check exported client IDs and normal user identities/count.
verify_clients_and_users() {
  api_get "$REALM_API" "$WORK_DIR/target-realm.json"
  jq -e '.realm=="mosip"' "$WORK_DIR/target-realm.json" >/dev/null
  page_all "$REALM_API/clients" "$WORK_DIR/clients.json"
  page_all "$REALM_API/users" "$WORK_DIR/target-users.json"
  api_get "$REALM_API/users/count" "$WORK_DIR/count.json"
  jq -e --slurpfile c "$WORK_DIR/clients.json" '([.clients[].clientId]-[$c[0][].clientId]|length)==0' "$REALM_FILE" >/dev/null || fail 'Missing exported clients'
  echo 'PASS Exported clients present'
  jq -e --slurpfile a "$WORK_DIR/target-users.json" --slurpfile n "$WORK_DIR/count.json" '([.users[]|select((.serviceAccountClientId//"")=="")|.username]|sort) as $normal | ([.users[]|select((.serviceAccountClientId//"")!="")|.username]) as $sa | ($normal==([$a[0][].username]-$sa|sort)) and ($n[0]==($normal|length))' "$WORK_DIR/users.json" >/dev/null || fail 'Normal user identities/count mismatch'
  echo 'PASS Normal user identities and count'
}

# Check each service-account client and username.
verify_service_accounts() {
  local row cid uuid
  jq -e --slurpfile c "$WORK_DIR/clients.json" '([.users[]|.serviceAccountClientId // empty|select(length>0)]|sort)==([$c[0][]|select(.serviceAccountsEnabled==true)|.clientId]|sort)' "$WORK_DIR/users.json" >/dev/null || fail 'Service-account clients mismatch'
  while IFS= read -r row; do
    cid=$(jq -r '.serviceAccountClientId' <<< "$row")
    uuid=$(jq -er --arg c "$cid" '.[]|select(.clientId==$c)|.id|@uri' "$WORK_DIR/clients.json")
    api_get "$REALM_API/clients/$uuid/service-account-user" "$WORK_DIR/sa.json"
    jq -e --arg u "$(jq -r .username <<< "$row")" '.username==$u' "$WORK_DIR/sa.json" >/dev/null || fail "Service-account user mismatch: $cid"
  done < <(jq -c '.users[]|select((.serviceAccountClientId//"")!="")' "$WORK_DIR/users.json")
  echo 'PASS Service accounts'
}

# Check all clients with authorization settings and normalize policy references.
verify_authorization() {
  local row cid uuid
  # Compare authorization settings and references, ignoring target-generated IDs.
  while IFS= read -r row; do
    cid=$(jq -r .clientId <<< "$row")
    uuid=$(jq -er --arg c "$cid" '.[]|select(.clientId==$c)|.id|@uri' "$WORK_DIR/clients.json")
    api_get "$REALM_API/clients/$uuid/authz/resource-server/settings" "$WORK_DIR/authz.json"
    jq -e --slurpfile t "$WORK_DIR/authz.json" '
      def refs: if type=="string" then fromjson else . end;
      def norm($ids): (. // []) | map(. as $p | {name,type,logic,decisionStrategy,config:((.config//{}) | if has("applyPolicies") then .applyPolicies |= (refs|map(. as $x|$ids[$x]//$x)|sort) else . end)}) | sort_by(.name);
      .authorizationSettings as $s | $t[0] as $a |
      (reduce ($s.policies//[])[] as $p ({}; if $p.id then .[$p.id]=$p.name else . end)) as $si |
      (reduce ($a.policies//[])[] as $p ({}; if $p.id then .[$p.id]=$p.name else . end)) as $ai |
      (($s.policies|norm($si))==($a.policies|norm($ai))) and
      (all(["policyEnforcementMode","decisionStrategy","allowRemoteResourceManagement"][]; . as $k | ($s|has($k)|not) or $s[$k]==$a[$k])) and
      (([$s.resources[]?.name]|sort)==([$a.resources[]?.name]|sort)) and
      (([$s.scopes[]?.name]|sort)==([$a.scopes[]?.name]|sort))' <<< "$row" >/dev/null || fail "Authorization settings differ: $cid (review target; no automatic repair)"
    echo "PASS $cid: authorization policies, permissions and references"
  done < <(jq -c '.clients[]|select(.authorizationSettings!=null)' "$WORK_DIR/mosip-realm-kc26.json")
}

# ---------- User-friendly completion messages ----------

show_prepare_success() {
  echo
  echo '============================================================'
  echo '      AUTHORIZATION POLICY PREPARATION SUCCESSFUL'
  echo '============================================================'
  echo '[PASS] Realm and user backup validation'
  echo '[PASS] Authorization policy identification and conversion'
  echo '[PASS] Original realm fields and dependent permissions preserved'
  if ((POLICY_COUNT)); then
    echo '[PASS] Authorization provider JAR generated and checked'
    echo '[PASS] Target namespace and provider Secret ready'
    echo "Provider Secret: $PROVIDER_SECRET"
  else
    echo '[SKIP] No legacy JavaScript policies; no JAR or Secret required'
    echo '[SKIP] Namespace creation left to install.sh'
  fi
  echo "Target namespace: $NAMESPACE"
  echo "Generated files: $BACKUP_DIR"
  echo "Converted JavaScript policies: $POLICY_COUNT"
  echo 'Removed authorization policies: 0'
  echo
  echo 'NEXT STEP:'
  if ((POLICY_COUNT)); then
    echo 'Install Keycloak 26 using the existing MOSIP install.sh and values.yaml.'
    echo 'Ensure values.yaml enables scripts and mounts the provider Secret.'
  else
    echo 'Install Keycloak 26 without the authorization provider volume and mount.'
  fi
  echo 'Use the same target namespace and verify that the new pods are ready.'
  echo 'Confirm the actual IAM URL routes to the new Keycloak before migration.'
  echo 'Then execute this script in migrate mode.'
  echo '============================================================'
}

show_migration_success() {
  echo
  echo '============================================================'
  echo '      KEYCLOAK 26 STRUCTURAL VERIFICATION SUCCESSFUL'
  echo '============================================================'
  echo "Target namespace: $NAMESPACE"
  echo "IAM URL: $IAM_URL"
  echo "Realm status: $IMPORT_STATUS"
  echo '[PASS] Keycloak version verified'
  if ((POLICY_COUNT)); then
    echo '[PASS] Mounted JAR checksums and provider registration verified'
  else
    echo '[SKIP] No legacy JavaScript providers required'
  fi
  echo '[PASS] MOSIP realm and exported clients verified'
  echo '[PASS] Normal user identities and count verified'
  echo '[PASS] Service accounts verified'
  echo '[PASS] Authorization policies, permissions and references verified'
  echo "Converted JavaScript policies: $POLICY_COUNT"
  echo 'Removed authorization policies during conversion: 0'
  echo
  echo 'NEXT STEP:'
  echo 'Log in to the Keycloak 26 Admin Console.'
  echo 'Test application login, client authentication and authorization decisions.'
  if ((POLICY_COUNT)); then
    echo "Retain the $PROVIDER_SECRET Secret for future pod restarts."
  fi
  echo 'Structural verification is complete. Functional testing is still required.'
  echo '============================================================'
}

# ---------- Main workflow ----------

stage 'Validate backup files'
validate_backups
merge_users

stage 'Prepare authorization policies and verify conversion'
convert_policies
verify_conversion
create_provider_jar
show_summary

if [[ "$MODE" == prepare ]]; then
  stage 'Save generated review files'
  save_review_files
  stage 'Prepare target namespace and authorization provider Secret'
  create_provider_secret
  show_prepare_success
  exit 0
fi

IAM_URL=${4%/}
stage 'Verify target deployment and mounted provider JAR'
verify_target
stage 'Confirm IAM routing and authenticate administrator'
read_admin_credentials
stage 'Verify Keycloak version and authorization providers'
verify_server
stage 'Import MOSIP realm if missing'
import_realm
stage 'Verify migrated clients and users'
verify_clients_and_users
stage 'Verify service accounts'
verify_service_accounts
stage 'Verify authorization policies and permissions'
verify_authorization
show_migration_success
