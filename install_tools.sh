#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a

# ===== Versions  =====
GO_VERSION="1.27.1"
NODE_MAJOR="24"
DOTNET_PKG="dotnet-sdk-10.0"

# ---------------- Docker ----------------
docker_keyring_setup(){
 sudo apt update -y
 sudo apt install -y apt-transport-https ca-certificates curl software-properties-common gnupg lsb-release
 curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor --yes -o /usr/share/keyrings/docker-archive-keyring.gpg
 echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
}
docker_installation(){
 sudo apt update -y
 sudo apt install -y docker-ce docker-ce-cli containerd.io
}
docker_enable(){
 sudo systemctl start docker
 sudo systemctl enable docker
}
docker_check_status(){
 sudo docker --version
 sudo usermod -aG docker "$USER"
}

echo "1. Installing Docker..."
docker_keyring_setup
docker_installation
docker_enable
docker_check_status

# ---------------- Java + Jenkins ----------------
echo "2. Installing Java 21 and Jenkins..."
sudo apt install -y fontconfig openjdk-21-jdk wget
java -version

sudo mkdir -p /etc/apt/keyrings
sudo wget -O /etc/apt/keyrings/jenkins-keyring.asc \
  https://pkg.jenkins.io/debian-stable/jenkins.io-2026.key
echo "deb [signed-by=/etc/apt/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/" | sudo tee /etc/apt/sources.list.d/jenkins.list > /dev/null

sudo apt update -y
sudo apt install -y jenkins
sudo usermod -aG docker jenkins
sudo systemctl enable jenkins
sudo systemctl start jenkins

# ---------------- kubectl ----------------
echo "3. Installing kubectl..."
KUBECTL_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt)
curl -LO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
rm kubectl

# ---------------- Minikube ----------------
echo "4. Installing Minikube..."
curl -LO https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
sudo install minikube-linux-amd64 /usr/local/bin/minikube
rm minikube-linux-amd64

# ---------------- Trivy ----------------
echo "5. Installing Trivy..."
wget -qO - https://aquasecurity.github.io/trivy-repo/deb/public.key | sudo gpg --dearmor --yes -o /usr/share/keyrings/trivy.gpg
echo "deb [signed-by=/usr/share/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main" | sudo tee /etc/apt/sources.list.d/trivy.list > /dev/null
sudo apt update -y
sudo apt install -y trivy

# ---------------- Go ----------------
echo "6. Installing Go ${GO_VERSION}..."
curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz" -o /tmp/go.tar.gz
sudo rm -rf /usr/local/go
sudo tar -C /usr/local -xzf /tmp/go.tar.gz
rm /tmp/go.tar.gz
sudo ln -sf /usr/local/go/bin/go /usr/local/bin/go
go version

# ---------------- Node.js ----------------
echo "7. Installing Node.js ${NODE_MAJOR}..."
curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | sudo -E bash -
sudo apt install -y nodejs
node -v

# ---------------- .NET SDK ----------------
echo "8. Installing ${DOTNET_PKG}..."
sudo apt install -y "$DOTNET_PKG"
dotnet --version

# ---------------- SonarQube ----------------
echo "9. Running SonarQube container..."
sudo sysctl -w vm.max_map_count=262144
echo "vm.max_map_count=262144" | sudo tee /etc/sysctl.d/99-sonarqube.conf > /dev/null
sudo docker run -d --name sonarqube --restart unless-stopped -p 9000:9000 \
  -v sonarqube_data:/opt/sonarqube/data \
  -v sonarqube_logs:/opt/sonarqube/logs \
  -v sonarqube_extensions:/opt/sonarqube/extensions \
  sonarqube:community

# ---------------- Start Minikube ----------------
echo "10. Starting Minikube..."
sg docker -c "minikube start --driver=docker --cni=calico --cpus=4 --memory=6144"
sg docker -c "minikube addons enable ingress"

# ---------------- kubeconfig for Jenkins ----------------
echo "11. Copying kubeconfig to Jenkins..."
sudo mkdir -p /var/lib/jenkins/.kube /var/lib/jenkins/.minikube
sudo cp "$HOME/.minikube/ca.crt" \
        "$HOME/.minikube/profiles/minikube/client.crt" \
        "$HOME/.minikube/profiles/minikube/client.key" \
        /var/lib/jenkins/.minikube/
sudo cp "$HOME/.kube/config" /var/lib/jenkins/.kube/config
sudo sed -i "s#$HOME/.minikube/profiles/minikube/#/var/lib/jenkins/.minikube/#g; s#$HOME/.minikube/#/var/lib/jenkins/.minikube/#g" /var/lib/jenkins/.kube/config
sudo chown -R jenkins:jenkins /var/lib/jenkins/.kube /var/lib/jenkins/.minikube

# ---------------- Restart Jenkins ----------------
sudo systemctl restart jenkins

# ---------------- Summary ----------------
echo "Waiting for Jenkins password file..."
until sudo test -f /var/lib/jenkins/secrets/initialAdminPassword; do sleep 3; done

echo "=========================================="
echo "Done."
echo "Jenkins:   http://13.61.19.7:8080"
echo "Password:  $(sudo cat /var/lib/jenkins/secrets/initialAdminPassword)"
echo "SonarQube: http://13.61.19.7:9000  (admin / admin)"
echo "Minikube:  $(minikube ip)"
echo "=========================================="