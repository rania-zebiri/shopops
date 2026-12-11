# ShopOps : deploiement automatise d'une boutique en ligne sur Amazon EKS

Projet DevOps (AWS Academy Learner Lab). L'application est la boutique d'exemple
`aws-containers/retail-store-sample-app` (5 microservices : ui, catalog, cart, orders, checkout).
Tout est automatise : infrastructure (Terraform), CI/CD (Jenkins), supervision
(Prometheus/Grafana), alertes (CloudWatch, SNS, Lambda), mise a l'echelle (HPA) et nettoyage.

## Architecture

Voir `docs/shopops/ARCHITECTURE.md`.

![Architecture ShopOps](docs/shopops/architecture.jpg)

| Couche | Service |
|---|---|
| Reseau | VPC, 2 sous-reseaux publics, Internet Gateway (pas de NAT Gateway : economie) |
| Calcul | Amazon EKS 1.35, 2 noeuds t3.medium |
| Registre | Amazon ECR (`retail-ui`, scan a la publication) |
| Donnees | DynamoDB (`shopops-carts`, `shopops-incidents`) ; bases dans le cluster pour les autres services |
| CI/CD | Jenkins sur EC2 t3.small (Build, Trivy, ECR, Deploy) |
| Supervision | Prometheus + Grafana (Helm), volumes EBS gp3 |
| Alertes | CloudWatch -> SNS -> Lambda (Python) -> DynamoDB + S3 |
| Etat Terraform | S3 (versionne) + table de verrou DynamoDB |
| Droits | Role `LabRole` impose par le Learner Lab |

## Prerequis (poste local)

AWS CLI v2, Terraform >= 1.5, kubectl, Helm, Docker, Git.
Identifiants temporaires du Learner Lab copies dans `~/.aws/credentials`
(a renouveler a chaque "Start Lab"). **Aucune cle AWS n'est dans ce depot.**

## Utilisation

```bash
# 1. Une seule fois : bucket d'etat Terraform + table de verrou
./infra/scripts/bootstrap.sh

# 2. Tout creer (infrastructure, application, supervision) : environ 20 min
./infra/scripts/up.sh

# 3. Tout detruire puis verifier qu'il ne reste rien de facturable
./infra/scripts/down.sh          # appelle verify-clean.sh a la fin
./infra/scripts/verify-clean.sh  # controle seul (lecture seule)
```

`up.sh` affiche a la fin l'adresse du site et celle de Jenkins. Le mot de passe Grafana
est genere au hasard (ou pris dans la variable `GRAFANA_PASSWORD`) et n'est jamais ecrit dans un fichier.
Acces a Grafana : `kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80`.

## Structure du depot

- `infra/terraform/` : VPC, EKS, ECR, DynamoDB, Jenkins, Lambda, SNS, alarme CloudWatch
- `infra/k8s/` : manifestes Kubernetes (kustomize), HPA, RBAC Jenkins, regle d'alerte, valeurs Helm
- `infra/scripts/` : `bootstrap.sh`, `up.sh`, `down.sh`, `verify-clean.sh`
- `infra/jenkins/user-data.sh` : installation de Jenkins, Docker, Trivy, kubectl
- `infra/lambda/handler.py` : traitement des alertes
- `Jenkinsfile` : pipeline CI/CD
- `docs/shopops/` : architecture, export du tableau de bord Grafana
- `src/`, `terraform/` : code d'origine de l'application (non modifie)

## Pipeline CI/CD (Jenkinsfile)

1. **Build** de l'image Docker du service `ui`
2. **Trivy** : scan des vulnerabilites (HIGH/CRITICAL). Choix assume : le scan **informe sans bloquer**
   (`--exit-code 0`), car les failles detectees sont dans le code amont de l'application.
3. **Push** vers Amazon ECR
4. **Deploy** sur EKS avec un ServiceAccount Kubernetes aux droits minimaux (modifier les Deployments
   du namespace `retail` uniquement). Retour arriere automatique (`rollout undo`) en cas d'echec.

Jenkins s'authentifie aupres d'AWS avec le profil d'instance (aucune cle) ; son jeton Kubernetes est
stocke dans les Credentials de Jenkins (ID `k8s-deployer-token`), jamais dans Git.

## Tests realises

- Application complete en local (Docker Compose) avant tout deploiement AWS
- Commande complete sur EKS ; paniers verifies dans DynamoDB
- Pipeline Jenkins vert, image `retail-ui` deployee depuis ECR
- Alerte Prometheus (pod en boucle de redemarrage) : Normal -> Pending -> Firing
- Chaine CloudWatch -> SNS -> Lambda -> DynamoDB + fichier JSON dans S3
- HPA : 2 -> 5 replicas sous charge, retour a 2 apres arret de la charge
- Mise a jour echouee (image inexistante) : site reste disponible, puis `rollout undo`
- Destruction complete et verification automatique (`verify-clean.sh`)

## Gestion des couts (FinOps)

Pas de NAT Gateway, 2 petits noeuds, bases hors EKS gerees quand c'est possible, volumes gp3,
retention Prometheus de 2 jours, et surtout destruction systematique en fin de session
(`down.sh`). Cout total mesure du projet : quelques dollars sur les 50 $ du Learner Lab.

## Limites connues

- Learner Lab : `LabRole` impose ; le role de Jenkins vers Kubernetes passe par un ServiceAccount.
- Le bucket des incidents est gere par les scripts (et non par Terraform) car une politique du Lab
  interdit certaines lectures de configuration de bucket.
- Le site est en HTTP (pas de domaine ni de certificat dans le cadre du Lab).
- Capacite : 2 noeuds t3.medium atteignent leurs limites (memoire, nombre de pods) a 5 replicas de `ui`
  (voir le post-mortem).

## Configuration de Jenkins après `up.sh`

Jenkins tourne sur une instance EC2 recréée à chaque `up.sh` (nouvelle IP publique, affichée en fin de script). Sa configuration est manuelle :

1. Récupérer le mot de passe initial (`/var/lib/jenkins/secrets/initialAdminPassword`) via SSM `send-command` et le copier dans le presse-papiers sans l'afficher. Ouvrir `http://<jenkins_ip>:8080`, le coller, installer les plugins suggérés et créer un compte administrateur.
2. Ajouter le jeton du compte de service Kubernetes `jenkins-deployer` : Manage Jenkins → Credentials → Global → Add Credentials, type *Secret text*, ID `k8s-deployer-token`. Valeur copiée sans l'afficher :
   `kubectl get secret jenkins-deployer-token -n retail -o jsonpath='{.data.token}' | base64 -d | pbcopy`
3. Créer le job *Pipeline* `shopops-ui` : *Pipeline script from SCM*, Git, URL du dépôt GitHub, branche `*/main`, Script Path `Jenkinsfile`, et cocher *GitHub hook trigger for GITScm polling*.
4. Premier build manuel (Build Now) pour valider : Build, Trivy, Push ECR, Deploy EKS.

### Déclenchement automatique (webhook GitHub)

Dans GitHub : Settings → Webhooks → Add webhook.
- Payload URL : `http://<jenkins_ip>:8080/github-webhook/`
- Content type : `application/json`
- Événement : `push` uniquement

Chaque `git push` sur `main` lance alors le pipeline sans intervention. L'IP de Jenkins change à chaque `up.sh` : l'URL du webhook doit être mise à jour après chaque relance (compromis : pas d'Elastic IP, pour ne pas payer une IP réservée).

### Alerte budget (étape 1 du sujet)

Un budget mensuel de 10 USD (`shopops-10usd`) envoie un e-mail à 80 % de dépense réelle, créé avec `aws budgets create-budget` (adresse e-mail saisie dans une variable du terminal, jamais écrite dans le dépôt).

### URL du site

Le service `ui` est de type LoadBalancer : AWS fournit un nom DNS d'ELB (et non une adresse IP fixe), ce qui est conforme au sujet.
