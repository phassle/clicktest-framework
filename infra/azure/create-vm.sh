#!/usr/bin/env bash
# Creates a Windows machine in Azure to use as a Target for Click tests:
# Windows Server by default, Windows 11 with a confirmed licence (see below).
# Prints the Target's address, ssh://<ADMIN_USER>@<host>.
#
# ACCESS chooses how the machine is reached:
#   tailscale   (default) The machine joins your Tailscale network and no port
#               is opened to the internet. Needs TS_AUTHKEY, a key from your
#               Tailscale admin console (Settings > Keys).
#   public-ip   SSH is opened to the internet, but only from the address or
#               range in ALLOWED_SSH_SOURCE, for example the office IP.
#
# Examples:
#   az login
#   export SUBSCRIPTION="<name or id of the subscription>"
#   TS_AUTHKEY=tskey-auth-... ./create-vm.sh                          # vm-appqapoc-01
#   VM_NUMBER=02 TS_AUTHKEY=tskey-auth-... ./create-vm.sh             # vm-appqapoc-02
#   ACCESS=public-ip ALLOWED_SSH_SOURCE=203.0.113.7 ./create-vm.sh
#
# No secrets are stored in the repo. They come from environment variables,
# and the password is generated at random and shown once.
#
# Delete everything again:
#   az group delete --name rg-appqapoc --subscription "$SUBSCRIPTION"
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/reject-open-ssh-source.sh
source "$here/lib/reject-open-ssh-source.sh"

# No default, so the subscription stays out of the repo.
: "${SUBSCRIPTION:?Set SUBSCRIPTION to the name or id of the Azure subscription}"
RESOURCE_GROUP="${RESOURCE_GROUP:-rg-appqapoc}"
LOCATION="${LOCATION:-swedencentral}"
VM_NUMBER="${VM_NUMBER:-01}" # 01, 02, 03 ... one machine per number
# The same name in Azure, in Windows and in Tailscale. Windows allows at most 15 characters.
VM_NAME="${VM_NAME:-vm-appqapoc-$VM_NUMBER}"
VM_SIZE="${VM_SIZE:-Standard_D4s_v5}"
ADMIN_USER="${ADMIN_USER:-agent}"
ACCESS="${ACCESS:-tailscale}" # tailscale or public-ip
SSH_PUBLIC_KEY_FILE="${SSH_PUBLIC_KEY_FILE:-$HOME/.ssh/id_rsa.pub}"
SHUTDOWN_TIME_UTC="${SHUTDOWN_TIME_UTC:-2200}" # shuts down every evening, 23:00 Swedish winter time (ADR 0017)

# Windows 11 Enterprise in Azure needs a qualifying per-user licence (see
# docs/research/windows-licence.md and docs/tutorial.md, Part 3). Set
# WINDOWS11_LICENSE_CONFIRMED=true only when a person has confirmed that the
# licence is held. The default, Windows Server with Desktop Experience, needs
# none, so no --license-type is passed for it.
WINDOWS11_LICENSE_CONFIRMED="${WINDOWS11_LICENSE_CONFIRMED:-false}"
if [[ "$WINDOWS11_LICENSE_CONFIRMED" == "true" ]]; then
  IMAGE="${IMAGE:-MicrosoftWindowsDesktop:windows-11:win11-24h2-ent:latest}"
  LICENSE_TYPE="${LICENSE_TYPE:-Windows_Client}"
  license_args=(--license-type "$LICENSE_TYPE")
  image_list_skus_hint="az vm image list-skus -l \$LOCATION -p MicrosoftWindowsDesktop -f windows-11 -o table"
else
  # Desktop Experience, not a "-core-" SKU: Server Core has no desktop and
  # cannot run the app or UI Automation. Before relying on this image, use
  # the Readiness check and the Click tests to confirm that UI Automation
  # behaves as on Windows 11.
  IMAGE="${IMAGE:-MicrosoftWindowsServer:WindowsServer:2022-datacenter-azure-edition:latest}"
  license_args=()
  image_list_skus_hint="az vm image list-skus -l \$LOCATION -p MicrosoftWindowsServer -f WindowsServer -o table"
fi

case "$ACCESS" in
  tailscale)
    : "${TS_AUTHKEY:?Set TS_AUTHKEY to a key from your Tailscale admin console, or choose ACCESS=public-ip}"
    ssh_source="100.64.0.0/10" # the addresses Tailscale hands out
    ;;
  public-ip)
    : "${ALLOWED_SSH_SOURCE:?Set ALLOWED_SSH_SOURCE to the IP address or network that may reach SSH}"
    reject_open_ssh_source "$ALLOWED_SSH_SOURCE" || exit 1
    ssh_source="$ALLOWED_SSH_SOURCE"
    ;;
  *) echo "ACCESS must be tailscale or public-ip" >&2; exit 1 ;;
esac
[[ -f "$SSH_PUBLIC_KEY_FILE" ]] || { echo "Cannot find $SSH_PUBLIC_KEY_FILE" >&2; exit 1; }
[[ ${#VM_NAME} -le 15 ]] || { echo "VM_NAME must be at most 15 characters" >&2; exit 1; }

az account show --subscription "$SUBSCRIPTION" --query name -o tsv >/dev/null \
  || { echo "Run 'az login' first" >&2; exit 1; }

echo "Checking that the image exists: $IMAGE"
az vm image show --subscription "$SUBSCRIPTION" --location "$LOCATION" --urn "$IMAGE" --query name -o tsv >/dev/null \
  || { echo "The image does not exist in $LOCATION. List the alternatives with:
  $image_list_skus_hint" >&2; exit 1; }

# The password is needed for auto-logon and for Remote Desktop.
ADMIN_PASSWORD="${ADMIN_PASSWORD:-$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-20)Aa1!}"

echo "Creating resource group $RESOURCE_GROUP in $LOCATION"
az group create --subscription "$SUBSCRIPTION" --name "$RESOURCE_GROUP" --location "$LOCATION" \
  --tags project=appqapoc -o none

echo "Creating the machine $VM_NAME ($VM_SIZE). This takes a few minutes."
# The public IP address is needed for outbound traffic. --nsg-rule NONE means
# no port is opened for inbound traffic here.
az vm create --subscription "$SUBSCRIPTION" --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" --image "$IMAGE" --size "$VM_SIZE" \
  "${license_args[@]}" \
  --admin-username "$ADMIN_USER" --admin-password "$ADMIN_PASSWORD" \
  --public-ip-sku Standard --nsg-rule NONE \
  --security-type TrustedLaunch \
  --tags project=appqapoc -o none

echo "Setting automatic shutdown at $SHUTDOWN_TIME_UTC UTC"
az vm auto-shutdown --subscription "$SUBSCRIPTION" --resource-group "$RESOURCE_GROUP" \
  --name "$VM_NAME" --time "$SHUTDOWN_TIME_UTC" -o none

if [[ "$ACCESS" == "public-ip" ]]; then
  echo "Opening SSH from $ALLOWED_SSH_SOURCE"
  az network nsg rule create --subscription "$SUBSCRIPTION" --resource-group "$RESOURCE_GROUP" \
    --nsg-name "${VM_NAME}NSG" --name allow-ssh --priority 1000 \
    --direction Inbound --access Allow --protocol Tcp --destination-port-ranges 22 \
    --source-address-prefixes "$ALLOWED_SSH_SOURCE" -o none
fi

protected=("AdminPassword=$ADMIN_PASSWORD")
[[ "$ACCESS" == "tailscale" ]] && protected+=("TailscaleAuthKey=$TS_AUTHKEY")

echo "Installing OpenSSH and auto-logon on the machine"
# The secrets are sent as protected parameters, so they are not stored in clear text in Azure.
az vm run-command create --subscription "$SUBSCRIPTION" --resource-group "$RESOURCE_GROUP" \
  --vm-name "$VM_NAME" --name bootstrap \
  --script @"$here/bootstrap.ps1" \
  --parameters "AdminUser=$ADMIN_USER" "Hostname=$VM_NAME" "AllowedSource=$ssh_source" \
    "SshPublicKey=$(cat "$SSH_PUBLIC_KEY_FILE")" \
  --protected-parameters "${protected[@]}" \
  --timeout-in-seconds 2400 -o none

echo "Output from the installation:"
az vm run-command show --subscription "$SUBSCRIPTION" --resource-group "$RESOURCE_GROUP" \
  --vm-name "$VM_NAME" --name bootstrap --instance-view \
  --query '{status:instanceView.executionState, exitCode:instanceView.exitCode, output:instanceView.output, error:instanceView.error}' -o json

echo "Restarting so that auto-logon takes effect"
az vm restart --subscription "$SUBSCRIPTION" --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" -o none

if [[ "$ACCESS" == "tailscale" ]]; then
  host="$VM_NAME"
else
  host="$(az vm show --subscription "$SUBSCRIPTION" --resource-group "$RESOURCE_GROUP" \
    --name "$VM_NAME" --show-details --query publicIps -o tsv)"
fi

cat <<EOF

Done.

  Address:   ssh://$ADMIN_USER@$host
  Try it:    ssh $ADMIN_USER@$host whoami
  Password:  $ADMIN_PASSWORD

Save the password in a password manager. It is not shown again.

Start and stop (a stopped machine only costs disk):
  az vm start      --subscription $SUBSCRIPTION -g $RESOURCE_GROUP -n $VM_NAME
  az vm deallocate --subscription $SUBSCRIPTION -g $RESOURCE_GROUP -n $VM_NAME
EOF
