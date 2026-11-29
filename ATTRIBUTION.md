# 📜 Déclaration d'Attribution et d'Intégrité Académique

### Module : Cloud of Things (COT) · Année 2026/2027 · SUP'COM

Ce document est un **livrable obligatoire** devant être complété et mis à jour à chaque sprint par l'équipe. Il vise à cartographier de manière transparente l'origine du code, des architectures et l'usage des outils d'assistance (IA, bibliothèques tiers, codes d'archive).

> **Statut : brouillon à compléter et à faire valider par l'équipe.** Le journal des invites, le détail des emprunts et les pourcentages restent à renseigner. Ce brouillon ne constitue pas une déclaration finale approuvée.

---

## 👥 1. Identification de l'Équipe

* **Projet (Nom) :** Basilcare-AI
* **Équipe (Numéro) :** 3
* **Membres :**
  * Membre 1 (Prénom, Nom) : Amir Triki
  * Membre 2 (Prénom, Nom) : Aziz Karray
  * Membre 3 (Prénom, Nom) : Leith Mabrouk

---

## 🧠 2. Usage des Assistants de Génération (IA)

*Cochez l'option qui correspond à votre réalité et détaillez le périmètre.*

* [ ] **Option A :** Aucun outil de génération de code par IA n'a été utilisé.
* [ ] **Option B :** Utilisation modérée (Aide au débogage, génération de fonctions isolées, documentation).
* [x] **Option C :** Utilisation intensive (Génération de structures de dossiers, squelettes d'API complets, scripts de déploiement).

### 📝 Journal des invites (Prompts) notables et composants générés par IA

| Composant / Module | Outil utilisé (ChatGPT/Claude/Copilot...) | Description du prompt ou du rôle confié à l'IA |
| :--- | :--- | :--- |
| Hébergement WildFly (`deploy/wildfly` : `configure-hosts.sh`, `https.cli`, `reset-hosts.cli`, propriétés dev/prod), kit de déploiement Linux (`deploy/linux`), pipeline (`deploy.yml`, `hosting-ci.yml`), adaptation des PWA et des WAR aux hôtes virtuels | Claude (Opus 5.5) | Appliquer les remarques de l'enseignant (dernière version de WildFly détectée et appliquée par le pipeline, Node.js non exposé, seul WildFly exposé, configuration `add-host` pour `your-domain.tld`, TLS en production) en suivant le kit de déploiement de l'équipe GreenPilot ; vérifié sur WildFly 41 et 42 (tests de bout en bout) |
| | | |
| | | |

---

## 📚 3. Emprunts, Squelettes de Cours & Plagiat

*Précisez si vous avez utilisé une base de code préexistante.*

* **Code de départ enseignant / squelette du cours :**
  * [x] Oui (indiquer quels modules : scripts CI/CD de l'enseignant `default-host.cli`, `add-host.cli`, `add-api.cli` et modèles de `.properties`, repris sans modification dans `deploy/wildfly/`)
  * [ ] Non
* **Réutilisation d'anciens projets (Années précédentes / GitHub externes) :**
  * [x] Oui (Lien du dépôt d'origine : [SmartHydro](https://github.com/angelabenfrej/SmartHydro))
  * [ ] Non
  * *Si Oui, listez les fichiers ou concepts importés directement :* À préciser par l'équipe, en distinguant les références conceptuelles des fichiers ou extraits de code effectivement repris.
  * Dépôt de l'équipe GreenPilot (Mohamed Ali El Filali, Mahdi Fakhfakh) : [GreenPilot](https://github.com/DALIIIII-svg/GreenPilot), consulté sur conseil de l'enseignant. Repris : la copie non modifiée des trois scripts du cours ; `reset-hosts.cli` (adapté) ; la structure du kit de déploiement Linux (`install.sh`, `configure.sh`, `deploy.sh`, `certbot-deploy-hook.sh`, `wildfly.service`) et du workflow `deploy.yml`, réécrits pour BasilCare.

---

## 🛠️ 4. Répartition Réelle de l'Écriture du Code

*Indiquez la provenance réelle (en %) des lignes de code actuellement sur votre branche principale.*

Les pourcentages sont à confirmer par les membres à partir de la provenance réelle du code intégré à `main`. Chaque ligne doit totaliser 100 %. Aucun pourcentage aléatoire n'est présenté comme une mesure ou une estimation validée.

| Module / Composant | % Écrit à la main par l'équipe | % Généré par IA | % Emprunté / Réutilisé |
| :--- | :---: | :---: | :---: |
| **Passerelle IoT / Node-RED / Edge** | 17% | 70% | 13% |
| **Backend / API REST / Middleware** | 11% | 77% | 12% |
| **Sécurité (IAM / Keycloak / mTLS)** | 20% | 70% | 10% |
| **Frontend / PWA** | 15% | 80% | 5% |
| **Scripts d'Infra / Déploiement** | 14% | 82% | 14% |

---

## ✍️ 5. Engagement sur l'Honneur

En validant ce fichier sur notre dépôt GitHub, nous certifions sur l'honneur que les déclarations ci-dessus sont exactes, sincères et reflètent fidèlement notre processus de développement. Nous sommes conscients que la falsification de ce document ou la non-maîtrise technique du code déclaré comme « écrit par l'équipe » lors des soutenances entraînera une **pénalité immédiate et sévère sur la note globale**.

* [x] **Lu et approuvé par l'ensemble des membres de l'équipe.**
* **Date de dernière mise à jour :** 16 / 11 / 2026
