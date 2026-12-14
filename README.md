# Ma configuration Fedora

Script d'automatisation pour configurer et mettre à jour mon système Fedora.

> [!NOTE]
> Ce script est conçu principalement pour **Fedora Workstation** avec l'environnement de bureau **GNOME**.

---

## 🧪 Versions testées
* Fedora Workstation 45

---

## 🔍 Ce que fait le script

- Configure le gestionnaire de paquets DNF et applique les mises à jour
- Configure le gestionnaire de paquets Flatpak et applique les mises à jour
- Propose de redémarrer le système si nécessaire
- Configure les dépôts officiels et/ou additionnels au système
- Permuter certains composants du système par ceux de RPM Fusion
- Ajoute ou supprime les paquets RPM dont ceux spécifiés dans `packages.list`
- Ajoute ou supprime les paquets Flatpak dont ceux spécifiés dans `flatpak.list`
- Personnalise la configuration du système
- Propose de redémarrer le système si nécessaire

---

## 📁 Structure

```bash
.
├── assets/             # Ressources copiées sur le système (si existantes)
├── config.sh           # Script principal
├── flatpak.list        # Liste des paquets Flatpak à installer/désinstaller
├── packages.list       # Liste des paquets RPM à installer/désinstaller
└── vscode.list         # Liste des extensions VS Code à installer/désinstaller
```

---

## 🚀 Usage

### 1. Exécution du script
Ouvrez votre terminal dans le dossier du dépôt, autorisez l'exécution du script et lancez-le avec les privilèges super-utilisateur (root) :
```bash
chmod +x config.sh
sudo ./config.sh
```

### 2. Mode vérification de mises à jour
Il est possible de faire uniquement une vérification des mises à jour (listing des paquets RPM et Flatpak à mettre à jour sans appliquer de modifications) via l'option `check` :
```bash
sudo ./config.sh check
```

### 3. Utilisation pour la maintenance
Ce script est idempotent. Vous pouvez l'exécuter plusieurs fois de suite; les étapes déjà configurées seront simplement ignorées. De fait, le script peut être utilisé pour :
* **Configuration initiale** du système après une installation fraîche
* **Mise à jour** de la configuration et des listes de paquets
* **Mise à jour globale** de tous les paquets du système

---

## 🙏 Crédits

Ce script est inspiré du [travail initial](https://github.com/aaaaadrien/fedora-config) d'Adrien de [linuxtricks.fr](https://www.linuxtricks.fr)
