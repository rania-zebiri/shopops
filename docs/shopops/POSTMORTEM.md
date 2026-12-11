# Post-mortem : mise a jour bloquee par manque de capacite des noeuds

**Date :** 11 decembre 2026 | **Service :** `ui` (namespace `retail`) | **Gravite :** faible (aucun impact utilisateur)
**Detection :** test planifie de mise a jour echouee et de retour arriere (rollback).

## Resume
Pendant un test de deploiement volontairement defectueux, des pods `ui` sont restes en `Pending`
au lieu d'echouer au telechargement de l'image. Le site est reste disponible (HTTP 200) et le retour
arriere a rétabli l'etat stable. Le test a revele une limite de capacite du cluster : 2 noeuds
t3.medium ne peuvent pas heberger 5 replicas de `ui` en plus du reste.

## Impact
Aucun pour les utilisateurs : les anciens pods ont continue de servir le trafic
(verification : `HTTP 200` pendant l'incident). Le deploiement a ete bloque pendant environ 2 minutes.

## Chronologie (heure d'Alger)
- **15:30** : test de charge, le HPA fait passer `ui` de 2 a 5 replicas.
- **15:34** : on deploie volontairement une image inexistante (`:does-not-exist`) pour tester le rollback.
- **15:35** : 3 nouveaux pods restent en `Pending` ; `rollout status` depasse son delai (40 s) ; le site reste a `HTTP 200`.
- **15:36** : `kubectl rollout undo` : l'image redevient `retail-ui:3`. Un 5e pod reste en `Pending`.
- **15:37** : le HPA redescend a 2 replicas, les pods `Pending` disparaissent. Les evenements Kubernetes
  donnent la cause : `0/2 nodes are available: 1 Insufficient memory, 1 Too many pods`.

## Cause racine
Le cluster (2 noeuds t3.medium, choisis pour limiter le cout) avait deja la memoire demandee presque
epuisee sur un noeud et la limite de pods atteinte sur l'autre. Le plafond du HPA (5 replicas) a ete fixe
sans tenir compte de cette capacite, et la mise a jour progressive demande temporairement des pods en plus.

## Ce qui a bien fonctionne
- La strategie de mise a jour progressive a garde les anciens pods en service.
- Le rollback a retabli la version stable en quelques secondes.
- Les evenements Kubernetes ont permis d'identifier la cause rapidement.
- Le compromis de cout (petits noeuds) a ete assume et mesure.

## Ce qui a manque
- Aucune alerte sur les pods non planifies (`FailedScheduling`).
- Les `requests` de memoire n'etaient pas dimensionnees par rapport a la capacite reelle des noeuds.

## Actions
| Action | Priorite |
|---|---|
| Ajouter une alerte Prometheus sur les pods `Pending` depuis plus de 2 minutes | Haute |
| Passer le groupe de noeuds a 3 (maximum deja prevu) pendant les tests de charge, ou reduire les `requests` memoire | Moyenne |
| Limiter `maxSurge` du Deployment `ui` pour ne pas demander de pods supplementaires lors des mises a jour | Moyenne |
| Aligner `maxReplicas` du HPA sur la capacite reelle des noeuds | Moyenne |

## Enseignements
Un plafond d'autoscaling n'a de sens que s'il est coherent avec la capacite du cluster. Le compromis
cout/capacite doit etre documente et teste, ce que ce test a permis de faire.
