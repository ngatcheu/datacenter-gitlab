#!/bin/bash
# Script de déploiement rapide de GitLab
# Utilisez ceci pour un déploiement manuel sans Ansible

set -e

GITLAB_DIR="/opt/gitlab"
GITLAB_HOSTNAME="gitlab.homelab.local"
GITLAB_URL="http://gitlab.homelab.local"

echo "==================================="
echo "Déploiement GitLab Docker Compose"
echo "==================================="

# Vérifier si le script s'exécute en tant que root
if [ "$EUID" -ne 0 ]; then
    echo "Veuillez exécuter en tant que root (utilisez sudo)"
    exit 1
fi

# Installer Docker s'il n'est pas présent
if ! command -v docker &> /dev/null; then
    echo "Installation de Docker..."
    apt-get update
    apt-get install -y apt-transport-https ca-certificates curl gnupg lsb-release
    
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
    
    echo "deb [arch=amd64 signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
    
    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
    systemctl enable --now docker
fi

# Installer Docker Compose standalone
if ! command -v docker-compose &> /dev/null; then
    echo "Installation de Docker Compose..."
    curl -L "https://github.com/docker/compose/releases/download/v2.24.0/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
    chmod +x /usr/local/bin/docker-compose
fi

# Créer la structure de répertoires
echo "Création de la structure de répertoires..."
mkdir -p ${GITLAB_DIR}/{gitlab/{config,logs,data},gitlab-runner/config}

# Créer docker-compose.yml
echo "Création de docker-compose.yml..."
cat > ${GITLAB_DIR}/docker-compose.yml <<'EOF'
version: '3.8'

services:
  gitlab:
    image: 'gitlab/gitlab-ce:latest'
    container_name: gitlab
    restart: always
    hostname: 'gitlab.homelab.local'
    environment:
      GITLAB_OMNIBUS_CONFIG: |
        external_url 'http://gitlab.homelab.local'
        gitlab_rails['time_zone'] = 'Europe/Paris'
        gitlab_rails['backup_keep_time'] = 604800

        # Optimisation des performances
        prometheus_monitoring['enable'] = false
        puma['worker_processes'] = 2
        sidekiq['max_concurrency'] = 10
        postgresql['shared_buffers'] = "256MB"
        postgresql['max_worker_processes'] = 8

        nginx['worker_processes'] = 2
        nginx['worker_connections'] = 1024
        
    ports:
      - '80:80'
      - '443:443'
      - '22:22'
    volumes:
      - './gitlab/config:/etc/gitlab'
      - './gitlab/logs:/var/log/gitlab'
      - './gitlab/data:/var/opt/gitlab'
    shm_size: '256m'
    networks:
      - gitlab_network

  gitlab-runner:
    image: 'gitlab/gitlab-runner:latest'
    container_name: gitlab-runner
    restart: always
    volumes:
      - './gitlab-runner/config:/etc/gitlab-runner'
      - '/var/run/docker.sock:/var/run/docker.sock'
    networks:
      - gitlab_network
    depends_on:
      - gitlab

networks:
  gitlab_network:
    driver: bridge
EOF

# Créer le script de sauvegarde
echo "Création du script de sauvegarde..."
cat > /usr/local/bin/gitlab-backup.sh <<EOF
#!/bin/bash
cd ${GITLAB_DIR}
docker exec -t gitlab gitlab-backup create
EOF
chmod +x /usr/local/bin/gitlab-backup.sh

# Créer une tâche cron pour les sauvegardes
echo "Configuration de la tâche cron de sauvegarde quotidienne..."
(crontab -l 2>/dev/null; echo "0 2 * * * /usr/local/bin/gitlab-backup.sh >> /var/log/gitlab-backup.log 2>&1") | crontab -

# Démarrer GitLab
echo "Démarrage des conteneurs GitLab..."
cd ${GITLAB_DIR}
docker-compose up -d

echo ""
echo "==================================="
echo "Déploiement GitLab terminé !"
echo "==================================="
echo ""
echo "GitLab démarre. Cela peut prendre 5-10 minutes."
echo ""
echo "Accédez à GitLab à : ${GITLAB_URL}"
echo ""
echo "Pour obtenir le mot de passe root initial :"
echo "  docker exec -it gitlab grep 'Password:' /etc/gitlab/initial_root_password"
echo ""
echo "Connectez-vous avec :"
echo "  Nom d'utilisateur : root"
echo "  Mot de passe : (voir commande ci-dessus)"
echo ""
echo "Commandes utiles :"
echo "  Voir les logs :        docker logs -f gitlab"
echo "  Shell GitLab :         docker exec -it gitlab bash"
echo "  Reconfigurer :         docker exec gitlab gitlab-ctl reconfigure"
echo "  Vérifier la santé :    docker exec gitlab gitlab-rake gitlab:check"
echo "  Sauvegarde :           /usr/local/bin/gitlab-backup.sh"
echo ""
echo "N'oubliez pas de :"
echo "  1. Changer le mot de passe root après la première connexion"
echo "  2. Configurer votre DNS ou fichier /etc/hosts"
echo "  3. Configurer SSL/TLS pour une utilisation en production"
echo ""
