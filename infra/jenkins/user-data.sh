#!/bin/bash
set -euxo pipefail

# Swap de 2 Go (la t3.small n'a que 2 Go de RAM)
fallocate -l 2G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
echo '/swapfile none swap sw 0 0' >> /etc/fstab

# Docker, Git, Java (pour Jenkins)
dnf install -y docker git java-21-amazon-corretto-headless fontconfig
systemctl enable --now docker

# kubectl
KVER=$(curl -sL https://dl.k8s.io/release/stable.txt)
curl -sLo /usr/local/bin/kubectl "https://dl.k8s.io/release/$KVER/bin/linux/amd64/kubectl"
chmod +x /usr/local/bin/kubectl

# Trivy
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin

# Jenkins
curl -fsSL https://pkg.jenkins.io/redhat-stable/jenkins.repo -o /etc/yum.repos.d/jenkins.repo
rpm --import https://pkg.jenkins.io/redhat-stable/jenkins.io-2023.key
dnf install -y jenkins
usermod -aG docker jenkins
# Java temp dir on disk (tmpfs /tmp is too small -> Jenkins node goes offline)
mkdir -p /var/lib/jenkins/tmp /etc/systemd/system/jenkins.service.d
chown jenkins:jenkins /var/lib/jenkins/tmp
cat > /etc/systemd/system/jenkins.service.d/override.conf <<'CONF'
[Service]
Environment="JAVA_OPTS=-Djava.awt.headless=true -Djava.io.tmpdir=/var/lib/jenkins/tmp"
CONF
systemctl daemon-reload
systemctl enable --now jenkins || { journalctl -xeu jenkins --no-pager | tail -40; exit 1; }
