#!/usr/bin/env bash
set -e

### ─────────────────────────────────────
### Configurable variables
### ─────────────────────────────────────
ADMIN_USER="infra"
GITHUB_USER="your-github-username"   # Change this to your real GitHub username
USE_GITHUB_KEYS="true"               # "true" to fetch keys from GitHub, "false" for manual paste
HOMELAB_ROLE="${HOMELAB_ROLE:-compute}"  # e.g. compute, storage, network, k8s-control, etc.

SSH_DIR="/home/$ADMIN_USER/.ssh"
TAG_OS_FILE="/etc/homelab-os"giut 
TAG_ROLE_FILE="/etc/homelab-role"

### ─────────────────────────────────────
### Helper functions
### ─────────────────────────────────────

detect_primary_interface() {
    # Try to detect interface used for default route
    local iface
    iface=$(ip route get 1.1.1.1 2>/dev/null | awk '/dev/ {for (i=1; i<=NF; i++) if ($i=="dev") {print $(i+1); exit}}')

    if [ -z "$iface" ]; then
        # Fallback: first non-loopback interface
        iface=$(ip -o link show | awk -F': ' '$2 !~ /lo/ {print $2; exit}')
    fi

    if [ -z "$iface" ]; then
        echo "[-] Could not detect primary network interface." >&2
        exit 1
    fi

    echo "$iface"
}

ensure_line_in_sshd_config() {
    local key="$1"
    local value="$2"
    local file="/etc/ssh/sshd_config"

    if grep -Eq "^[#\s]*${key}\b" "$file"; then
        # Replace existing line (commented or not)
        sed -i "s/^[#\s]*${key}.*/${key} ${value}/" "$file"
    else
        # Append line at end
        echo "${key} ${value}" >> "$file"
    fi
}

### ─────────────────────────────────────
### 1. System update
### ─────────────────────────────────────
echo "[*] Updating system..."
apt update -y && apt upgrade -y

### ─────────────────────────────────────
### 2. Install essential packages
### ─────────────────────────────────────
echo "[*] Installing essential packages..."
apt install -y \
    sudo vim tmux curl wget git htop lsof net-tools \
    bash-completion gnupg software-properties-common \
    python3 python3-venv python3-pip python3-apt \
    openssh-server ufw pciutils usbutils smartmontools lshw

### ─────────────────────────────────────
### 3. Create admin user if missing
### ─────────────────────────────────────
echo "[*] Creating admin user '$ADMIN_USER' (if needed)..."
if ! id -u "$ADMIN_USER" >/dev/null 2>&1; then
    adduser --disabled-password --gecos "" "$ADMIN_USER"
    usermod -aG sudo "$ADMIN_USER"
fi

### ─────────────────────────────────────
### 4. Setup SSH directory & keys
### ─────────────────────────────────────
echo "[*] Setting up SSH directory for $ADMIN_USER..."
mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

AUTHORIZED_KEYS_FILE="$SSH_DIR/authorized_keys"

if [ "$USE_GITHUB_KEYS" = "true" ] && [ -n "$GITHUB_USER" ]; then
    echo "[*] Fetching SSH keys from GitHub user: $GITHUB_USER"
    if curl -fsSL "https://github.com/${GITHUB_USER}.keys" -o "$AUTHORIZED_KEYS_FILE"; then
        echo "[+] Successfully fetched keys from GitHub."
    else
        echo "[!] Failed to fetch GitHub keys. Falling back to manual paste."
        USE_GITHUB_KEYS="false"
    fi
fi

if [ "$USE_GITHUB_KEYS" != "true" ]; then
    echo "[*] Add your public key below (manual)."
    echo "    Paste your PUB key and press CTRL+D when done:"
    cat >> "$AUTHORIZED_KEYS_FILE"
fi

chmod 600 "$AUTHORIZED_KEYS_FILE"
chown -R "$ADMIN_USER:$ADMIN_USER" "$SSH_DIR"

### ─────────────────────────────────────
### 5. Enable & configure firewall
### ─────────────────────────────────────
echo "[*] Enabling firewall (UFW) and allowing SSH..."
ufw allow OpenSSH
ufw --force enable

### ─────────────────────────────────────
### 6. Auto-detect primary interface & configure Netplan
### ─────────────────────────────────────
echo "[*] Detecting primary network interface..."
PRIMARY_IFACE=$(detect_primary_interface)
echo "[+] Primary interface detected: $PRIMARY_IFACE"

NETPLAN_FILE="/etc/netplan/01-homelab.yaml"

echo "[*] Writing Netplan config to $NETPLAN_FILE..."
cat <<EOF > "$NETPLAN_FILE"
network:
  version: 2
  ethernets:
    ${PRIMARY_IFACE}:
      dhcp4: true
EOF

echo "[*] Applying Netplan configuration..."
netplan apply

### ─────────────────────────────────────
### 7. Tag node for Ansible discovery
### ─────────────────────────────────────
echo "[*] Tagging node for homelab discovery..."
echo "ubuntu-24.04" > "$TAG_OS_FILE"
echo "$HOMELAB_ROLE" > "$TAG_ROLE_FILE"
chmod 644 "$TAG_OS_FILE" "$TAG_ROLE_FILE"

### ─────────────────────────────────────
### 8. Harden SSH configuration
### ─────────────────────────────────────
echo "[*] Hardening SSH configuration..."

ensure_line_in_sshd_config "PermitRootLogin" "no"
ensure_line_in_sshd_config "PasswordAuthentication" "no"

echo "[*] Reloading SSH service..."
if systemctl reload ssh 2>/dev/null; then
    echo "[+] SSH reloaded via 'ssh' service."
elif systemctl reload sshd 2>/dev/null; then
    echo "[+] SSH reloaded via 'sshd' service."
else
    echo "[!] Could not reload SSH service. Please check manually."
fi

### ─────────────────────────────────────
### 9. Done
### ─────────────────────────────────────
echo "[*] Bootstrap for Ubuntu 24.04 complete!"
echo "    Admin user    : $ADMIN_USER"
echo "    GitHub user   : ${GITHUB_USER:-<none>}"
echo "    Homelab role  : $HOMELAB_ROLE"
echo "    Primary iface : $PRIMARY_IFACE"
