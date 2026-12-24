#!/bin/bash

set -euo pipefail

export NEEDRESTART_MODE=l
export DEBIAN_FRONTEND=noninteractive

##############################################################################
# Tofu-templated variables (rendered by templatefile())
##############################################################################
ROLE="bastion"
DEPLOYMENT_TYPE='${DEPLOYMENT_TYPE}'
KASM_VERSION='${KASM_VERSION}'
CUSTOMER_NAME='${CUSTOMER_NAME}'
CUSTOMER_ENV='${CUSTOMER_ENV}'
IMAGE_TYPE='${IMAGE_TYPE}'
MGMT_SSH_KEY_NAME='${MGMT_SSH_KEY_NAME}'
SM_REGION='${SM_REGION}'
SM_SSH_KEYS_ID='${SM_SSH_KEYS_ID}'

##############################################################################
# Static constants
##############################################################################
DEPLOYMENT_DATE=$(date +"Date: %Y-%m-%d / Time: %T")
KASM_DEPLOYMENT_DIR="/opt/kasm/.kasm_deployment"

ERR='\e[0;31m'
OK='\e[0;32m'
NC='\e[0m'

##############################################################################
# Setup
##############################################################################
if [[ "$${EUID}" -ne 0 ]]; then
    echo "This script must be run as root"
    exit 1
fi

# Resolve user / group / .ssh directory based on AMI flavor.
# (Bastion is a jumphost — it does not run Kasm services or join the Kasm cluster.)
case "$${IMAGE_TYPE}" in
    ubuntu)
        SSH_FOLDER="/home/ubuntu/.ssh"
        SSH_USER="ubuntu"
        SSH_GROUP="ubuntu"
        apt-get -o DPkg::Lock::Timeout=-1 update
        apt-get -o DPkg::Lock::Timeout=-1 \
            -o Dpkg::Options::="--force-confdef" \
            -o Dpkg::Options::="--force-confold" \
            install -y iputils-ping dnsutils netcat-openbsd htop iftop nmap nano cron vim unzip jq
        apt-get -o DPkg::Lock::Timeout=-1 \
            -o Dpkg::Options::="--force-confdef" \
            -o Dpkg::Options::="--force-confold" \
            upgrade -y
        ;;
    al2 | kasm_al2)
        SSH_FOLDER="/home/ec2-user/.ssh"
        SSH_USER="ec2-user"
        SSH_GROUP="ec2-user"
        dnf update -y
        dnf install -y --skip-broken iputils-ping bind-utils nmap-ncat htop iftop nmap unzip jq
        ;;
    oracle | kasm_oracle)
        SSH_FOLDER="/home/opc/.ssh"
        SSH_USER="opc"
        SSH_GROUP="opc"
        dnf update -y
        dnf install -y --skip-broken iputils-ping bind-utils nmap-ncat htop iftop nmap unzip jq
        ;;
    *)
        echo -e "$${ERR}Unknown IMAGE_TYPE: $${IMAGE_TYPE}$${NC}"
        exit 1
        ;;
esac

# Login banner / role marker files
mkdir -p "$${KASM_DEPLOYMENT_DIR}"
mkdir -p "/opt/kasm/$${KASM_VERSION}"
ln -sf "/opt/kasm/$${KASM_VERSION}" /opt/kasm/current
echo "$${ROLE}"            > "$${KASM_DEPLOYMENT_DIR}/kasm_role"
echo "$${CUSTOMER_NAME}"   > "$${KASM_DEPLOYMENT_DIR}/customer"
echo "$${KASM_VERSION}"    > "$${KASM_DEPLOYMENT_DIR}/kasm_version"
echo "$${CUSTOMER_ENV}"    > "$${KASM_DEPLOYMENT_DIR}/deployment_domain"
echo "$${DEPLOYMENT_DATE}" > "$${KASM_DEPLOYMENT_DIR}/deployment_date"
echo "$${DEPLOYMENT_TYPE}" > "$${KASM_DEPLOYMENT_DIR}/deployment_type"

# The AWS CLI reads the SSH keys from Secrets Manager; images without it get v2
if ! command -v aws > /dev/null 2>&1; then
    AWSCLI_TMP=$(mktemp -d)
    curl -so "$${AWSCLI_TMP}/awscliv2.zip" "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip"
    unzip -q "$${AWSCLI_TMP}/awscliv2.zip" -d "$${AWSCLI_TMP}"
    bash "$${AWSCLI_TMP}/aws/install" --update
    rm -rf "$${AWSCLI_TMP}"
fi

# Read the SSH keys from Secrets Manager with the instance role. Retries cover IAM propagation
# on first boot.
sm_get() {
    local attempt
    for attempt in 1 2 3 4 5; do
        if aws secretsmanager get-secret-value --region "$${SM_REGION}" --secret-id "$1" --query SecretString --output text; then
            return 0
        fi
        echo "Attempt $${attempt}/5 to read $${1} failed; retrying in $((attempt * 10)) seconds..." >&2
        sleep $((attempt * 10))
    done
    echo "ERROR: could not read $${1} from Secrets Manager" >&2
    return 1
}

# The management and agent private keys go from Secrets Manager straight to disk, so they are
# never in user data or on a command line
SSH_KEYS="$(sm_get "$${SM_SSH_KEYS_ID}")"
install -d -m 700 -o "$${SSH_USER}" -g "$${SSH_GROUP}" "$${SSH_FOLDER}"
(
    umask 077
    jq -er --arg key "$${MGMT_SSH_KEY_NAME}" '.[$key].private_key' <<< "$${SSH_KEYS}" > "$${SSH_FOLDER}/id_rsa"
    jq -er '.agent.private_key' <<< "$${SSH_KEYS}" > "$${SSH_FOLDER}/agent.key"
)
unset SSH_KEYS
chown "$${SSH_USER}:$${SSH_GROUP}" "$${SSH_FOLDER}/id_rsa" "$${SSH_FOLDER}/agent.key"

echo -e "$${OK}Bastion node bootstrap complete$${NC}"
