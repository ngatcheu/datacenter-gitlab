# Déploiement GitLab avec Docker Compose et Ansible

Ce dépôt contient des playbooks Ansible et une configuration Docker Compose pour déployer GitLab CE dans votre environnement homelab.

## Prérequis

- VM Proxmox avec au minimum :
  - 4 cœurs CPU
  - 8 Go de RAM (16 Go recommandés)
  - 50 Go d'espace disque (100 Go+ recommandés pour les dépôts)
  - Ubuntu 22.04 ou Debian 11/12

- Machine de contrôle Ansible avec :
  - Ansible 2.10+
  - Python 3.8+

## Démarrage Rapide

### 1. Installer les Collections Ansible

```bash
ansible-galaxy collection install -r requirements.yml
```

### 2. Configurer l'Inventaire

Modifiez `inventory-production.yml` et mettez à jour avec les détails de votre VM GitLab :

```yaml
all:
  children:
    gitlab_servers:
      vars:
        ansible_user: root
      hosts:
        gitlab-1:
          ansible_host: VOTRE_IP_VM
```

### 3. Personnaliser les Variables

Modifiez `gitlab-playbook.yml` et mettez à jour ces variables :

```yaml
gitlab_hostname: "gitlab.homelab.local"
gitlab_external_url: "http://gitlab.homelab.local"
gitlab_root_password: "VOTRE_MOT_DE_PASSE_SECURISE"  # Changez ceci !
```

### 4. Déployer GitLab

```bash
# Tester la connectivité
ansible -i inventory-production.yml gitlab_servers -m ping

# Déployer GitLab
ansible-playbook -i inventory-production.yml gitlab-playbook.yml
```

## Options de Configuration

### Optimisation des Ressources

Ajustez ces variables en fonction des spécifications de votre VM :

```yaml
# Pour une VM avec 8 Go de RAM
puma_workers: 2
sidekiq_concurrency: 10
postgresql_shared_buffers: "256MB"

# Pour une VM avec 16 Go de RAM
puma_workers: 4
sidekiq_concurrency: 20
postgresql_shared_buffers: "512MB"
```

### Configuration Réseau

Le playbook expose ces ports :
- **80** : Accès HTTP
- **443** : Accès HTTPS (configurer SSL dans GitLab)
- **22** : SSH pour les opérations Git

Si le port 22 entre en conflit avec votre SSH hôte :
```yaml
# Dans docker-compose.yml.j2, modifiez :
- '2222:22'  # Accédez à Git via ssh://git@gitlab:2222/repo.git
```

### Configuration SSL/TLS

Pour activer HTTPS :

1. Mettez à jour `gitlab_external_url` dans le playbook :
   ```yaml
   gitlab_external_url: "https://gitlab.homelab.local"
   ```

2. Placez les certificats SSL dans `/opt/gitlab/gitlab/config/ssl/` :
   ```bash
   # Sur le serveur GitLab
   mkdir -p /opt/gitlab/gitlab/config/ssl
   # Copiez vos certificats ici
   ```

3. Mettez à jour la configuration GitLab pour les utiliser

## Post-Déploiement

### Première Connexion

1. Accédez à GitLab sur : `http://gitlab.homelab.local`
2. Connectez-vous avec :
   - Nom d'utilisateur : `root`
   - Mot de passe : Celui que vous avez défini dans `gitlab_root_password`

### Changer le Mot de Passe Root

**Important** : Changez le mot de passe root immédiatement après la première connexion !

### Configurer GitLab Runner

Pour enregistrer le GitLab Runner pour le CI/CD :

```bash
docker exec -it gitlab-runner gitlab-runner register \
  --url http://gitlab.homelab.local \
  --registration-token VOTRE_TOKEN_ENREGISTREMENT \
  --executor docker \
  --docker-image alpine:latest \
  --description "docker-runner"
```

Obtenez le token d'enregistrement depuis : Zone d'administration → CI/CD → Runners

### Configuration des Sauvegardes

Le playbook configure automatiquement des sauvegardes quotidiennes à 2h du matin. Sauvegarde manuelle :

```bash
# Sur le serveur GitLab
/usr/local/bin/gitlab-backup.sh
```

Les sauvegardes sont stockées dans : `/opt/gitlab/gitlab/data/backups/`

### Restaurer depuis une Sauvegarde

```bash
# Arrêter les processus
docker exec gitlab gitlab-ctl stop puma
docker exec gitlab gitlab-ctl stop sidekiq

# Restaurer (remplacez TIMESTAMP par votre sauvegarde)
docker exec gitlab gitlab-backup restore BACKUP=TIMESTAMP

# Redémarrer
docker exec gitlab gitlab-ctl restart
docker exec gitlab gitlab-rake gitlab:check SANITIZE=true
```

## Maintenance

### Voir les Logs

```bash
# Logs GitLab
docker logs -f gitlab

# Logs Runner
docker logs -f gitlab-runner

# Ou via les fichiers
tail -f /opt/gitlab/gitlab/logs/gitlab-rails/production.log
```

### Mettre à Jour GitLab

```bash
cd /opt/gitlab
docker-compose pull
docker-compose up -d
```

### Reconfigurer GitLab

```bash
docker exec gitlab gitlab-ctl reconfigure
```

### Vérifier la Santé de GitLab

```bash
docker exec gitlab gitlab-rake gitlab:check
```

## Configuration DNS

Ajoutez à votre serveur Pi-hole ou DNS :

```
192.168.x.x  gitlab.homelab.local
```

Ou ajoutez dans `/etc/hosts` sur les machines clientes :

```
192.168.x.x  gitlab.homelab.local
```

## Dépannage

### GitLab ne Démarre pas

Vérifiez la mémoire disponible :
```bash
free -h
docker stats
```

GitLab nécessite au moins 4 Go de RAM libre pour démarrer correctement.

### Conflits de Ports

Si les ports 80/443/22 sont utilisés, modifiez `docker-compose.yml.j2` :

```yaml
ports:
  - '8080:80'   # HTTP sur le port 8080
  - '8443:443'  # HTTPS sur le port 8443
  - '2222:22'   # SSH sur le port 2222
```

### Performances Lentes

Augmentez les ressources de la VM ou ajustez :

```yaml
puma_workers: 1  # Réduire les workers
sidekiq_concurrency: 5  # Réduire la concurrence
```

### Problèmes de Container Registry

Activez le registre de conteneurs :

```yaml
# Dans gitlab_omnibus_config
registry_external_url 'http://registry.gitlab.homelab.local:5050'
```

Ajoutez dans `docker-compose.yml.j2` :
```yaml
ports:
  - '5050:5050'
```

## Structure des Répertoires

```
.
├── ansible.cfg                    # Configuration Ansible
├── inventory-production.yml       # Inventaire des hôtes
├── requirements.yml               # Collections Ansible
├── gitlab-playbook.yml           # Playbook principal
├── docker-compose.yml            # Docker Compose standalone
├── deploy-gitlab.sh              # Script de déploiement manuel
└── README.md                     # Ce fichier

Après déploiement sur le serveur :
/opt/gitlab/
├── docker-compose.yml
├── gitlab/
│   ├── config/                   # Configuration GitLab
│   ├── logs/                     # Fichiers de logs
│   └── data/                     # Dépôts Git et données
└── gitlab-runner/
    └── config/                   # Configuration du Runner
```

## Recommandations de Sécurité

1. **Changez le mot de passe par défaut** immédiatement
2. **Activez la 2FA** pour tous les utilisateurs (surtout root)
3. **Configurez SSL/TLS** pour un usage en production
4. **Sauvegardes régulières** - vérifiez le processus de restauration
5. **Mettez à jour régulièrement** - gardez GitLab et Docker à jour
6. **Règles de pare-feu** - limitez l'accès aux ports nécessaires uniquement
7. **Utilisez des clés SSH fortes** pour les opérations Git
8. **Vérifiez les paramètres de sécurité** dans Zone d'administration → Paramètres → Général

## Intégration avec Votre Homelab

### Règles de Pare-feu OPNsense

Si vous utilisez OPNsense, créez des règles pour autoriser :
- Source : Votre réseau de gestion
- Destination : IP de la VM GitLab
- Ports : 80, 443, 22 (ou ports personnalisés)

### Intégration Terraform

Vous pouvez intégrer ceci dans votre workflow Terraform :

```hcl
resource "null_resource" "deploy_gitlab" {
  provisioner "local-exec" {
    command = "ansible-playbook -i inventory-production.yml gitlab-playbook.yml"
  }

  depends_on = [proxmox_vm_qemu.gitlab_vm]
}
```

## Fonctionnalités Supplémentaires

### Notifications Email

Configurez SMTP dans les variables du playbook :

```yaml
gitlab_smtp_enabled: true
gitlab_smtp_address: "smtp.gmail.com"
gitlab_smtp_port: 587
gitlab_smtp_user: "votre-email@gmail.com"
gitlab_smtp_password: "votre-mot-de-passe-application"
gitlab_smtp_domain: "gmail.com"
```

### LDAP/Active Directory

Ajoutez à la configuration GitLab pour l'intégration de l'authentification des utilisateurs.

### Monitoring

Envisagez d'ajouter Prometheus et Grafana pour la surveillance (actuellement désactivé pour économiser les ressources).

## Ressources

- Documentation GitLab : https://docs.gitlab.com/
- Docker Compose : https://docs.docker.com/compose/
- GitLab Runner : https://docs.gitlab.com/runner/

## Support

Pour les problèmes avec :
- **Playbook Ansible** : Vérifiez la syntaxe du playbook et la connectivité
- **Docker/GitLab** : Vérifiez les logs GitLab et la documentation
- **VM Proxmox** : Vérifiez les ressources et la configuration réseau
