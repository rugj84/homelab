#!/usr/bin/env bash
set -e

ADMIN_USER="infra"
SSH_DIR="/home/$ADMIN_USER/.ssh"

echo "[*] Updating system..."
apt update -y && apt upgrade -y

echo "[*] Installing essential packages..."
apt install -y \
    sudo vim tmux curl wget git htop lsof net-tools \
    bash-completion gnupg software-properties-common \
    python3 python3-venv python3-pip python3-apt \
    openssh-server ufw pciutils usbutils smartmontools lshw

echo "[*] Creating admin user..."
if ! id -u "$ADMIN_USER" >/dev/null 2>&1; then
    adduser --disabled-password --gecos "" "$ADMIN_USER"
    usermod -aG sudo "$ADMIN_USER"
fi

echo "[*] Setting up SSH directory..."
mkdir -p "$SSH_DIR"
chmod 700 "$SSH_DIR"

echo "[*] Add your public key for user '$ADMIN_USER' below:"
echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIVPGmIdoO2jeG7IOQm+gIXhDl+XXC1dBbc4WAI3v68w homelab@infra"
cat >> "$SSH_DIR/authorized_keys"

chmod 600 "$SSH_DIR/authorized_keys"
chown -R "$ADMIN_USER:$ADMIN_USER" "$SSH_DIR"

echo "[*] Enabling firewall..."
ufw allow OpenSSH
ufw --force enable

echo "[*] Applying Netplan baseline..."
cat <<EOF >/etc/netplan/01-homelab.yaml
network:
  version: 2
  ethernets:
    eno1:
      dhcp4: true
EOF
netplan apply

echo "[*] Bootstrap for Ubuntu 24.04 complete!"
