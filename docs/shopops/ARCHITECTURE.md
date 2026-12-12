# ShopOps - Architecture

## Objectif
Déployer automatiquement la plateforme e-commerce retail-store-sample-app
(ui, catalog, cart, orders, checkout) sur Amazon EKS dans AWS Academy Learner Lab.

## Services AWS utilisés
| Couche | Service | Rôle |
|---|---|---|
| Réseau | VPC, 2 sous-réseaux publics, Internet Gateway | Réseau sans NAT Gateway (économie ~35 $/mois) |
| Calcul | EKS v1.35 + 2 EC2 t3.medium | Cluster Kubernetes et nœuds de travail |
| CI/CD | EC2 t3.small (Jenkins) | Build, scan Trivy, push ECR, déploiement kubectl |
| Images | ECR | Stockage des images Docker |
| Données | DynamoDB (shopops-carts, shopops-incidents) | Panier et journal d'incidents |
| Stockage | EBS gp3 (via EBS CSI) | Volumes persistants Prometheus et Grafana |
| Exposition | ELB (Service LoadBalancer) | Accès public au service ui |
| Alertes | CloudWatch, SNS, Lambda, S3 | Alarme CPU, notification, remédiation, archive JSON |
| Sécurité | IAM LabRole | Seul rôle utilisé, aucune clé AWS dans Git |
| État Terraform | S3 + DynamoDB (verrou) | Backend distant, conservé entre les sessions |

## Règle FinOps
Rien ne doit tourner entre deux sessions : infra/scripts/down.sh détruit tout,
infra/scripts/verify-clean.sh vérifie qu'il ne reste rien de facturable.

