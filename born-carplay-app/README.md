# Born : le tableau de bord sur l'écran CarPlay

L'appli iPhone affiche **le tableau de bord du départ** (`../cupra-born-dash/`) : voiture 3D, onglets Véhicule / Énergie / Charge / Trajet, jauges, heure et météo. Il s'affiche en plein écran sur l'iPhone **et sur l'écran du véhicule via CarPlay**.

## Comment ça marche

| Écran | Ce qui s'affiche | Commande |
|---|---|---|
| iPhone | Le tableau de bord complet (paysage) | Toucher, comme la version web |
| CarPlay (écran de la Born) | Le tableau de bord sans le dock, avec la colonne de droite | Boutons CarPlay : **Véhicule · Énergie** (en haut à gauche), **Charge · Trajet** (en haut à droite), **‹ ›** pour tourner la caméra, **◐** pour le thème |

Comment c'est construit :

- L'appli est déclarée comme appli CarPlay de catégorie **navigation**. C'est la seule catégorie où Apple laisse une appli dessiner librement sur l'écran du véhicule. Toutes les autres catégories n'ont droit qu'à des listes et des grilles imposées.
- Dans cette catégorie, CarPlay ne transmet pas le toucher à la zone dessinée. On pilote donc l'affichage avec les boutons CarPlay.
- Le tableau de bord web est embarqué dans l'appli, et donc disponible hors ligne. Il est servi par `borndash://app/…` (voir `BundleSchemeHandler.swift`), parce que WebKit refuse les modules JavaScript ouverts en `file://`.
- Les réglages (batterie, liens, thème) sont partagés entre l'iPhone et l'écran CarPlay.

## ⚠️ Ce qui dépend d'Apple

Le compte développeur payant **ne suffit pas** pour que l'appli apparaisse dans la voiture. Il faut aussi un **droit CarPlay** (*entitlement*) qu'Apple accorde sur demande, au cas par cas :

1. Va sur **developer.apple.com/carplay**, puis remplis le formulaire de demande en choisissant la catégorie **Navigation**.
2. Si Apple accepte, le droit est ajouté à ton compte. Ouvre alors `project.yml` et remplace
   `CODE_SIGN_ENTITLEMENTS: Config/NoCarPlay.entitlements`
   par
   `CODE_SIGN_ENTITLEMENTS: Config/CarPlay.entitlements`
3. Relance `bash setup-mac.sh` puis ▶︎ vers l'iPhone. L'icône « Born » apparaît sur l'écran CarPlay.

Apple réserve en principe ce droit aux vraies applis de navigation. **Rien ne garantit qu'une demande pour un tableau de bord personnel soit acceptée.**

**En attendant**, tout fonctionne déjà dans le **simulateur CarPlay de Xcode**, sans autorisation d'Apple. Ouvre le simulateur iPhone, puis le menu **I/O › External Displays › CarPlay**.

## Installation

Sur le Mac, depuis ce dossier :

```bash
bash setup-mac.sh
```

Le script installe XcodeGen si besoin, personnalise l'identifiant de l'appli, génère `BornDash.xcodeproj` et l'ouvre. Il affiche ensuite les 3 gestes à faire toi-même : compte, Team, ▶︎.

## Limites connues

- **Aucune donnée réelle de la voiture.** Apple et Cupra ne donnent pas accès à la batterie de la Born aux applis tierces. Les valeurs viennent du mode démo, du GPS de l'iPhone (vitesse, trajet), de la météo Open-Meteo et du modèle de calcul de batterie.
- **Code non compilé.** Il a été écrit sans Mac et n'a jamais été compilé. Si Xcode affiche une erreur, envoie-la.
- **Vue web en CarPlay pas garantie.** L'affichage d'une vue web (WebKit/WebGL) dans la fenêtre CarPlay est censé fonctionner, puisque c'est une fenêtre iOS classique, mais je n'ai pas pu le vérifier. Le simulateur le confirmera.

## Fichiers

```
project.yml                     configuration XcodeGen
setup-mac.sh                    installation sur Mac
App/AppDelegate.swift           point d'entrée
App/PhoneSceneDelegate.swift    écran iPhone
App/CarPlaySceneDelegate.swift  écran CarPlay (boutons, modèle carte)
App/DashboardViewController.swift  vue web du tableau de bord
App/BundleSchemeHandler.swift   sert les fichiers embarqués (borndash://)
Config/Info.plist               scènes iPhone + CarPlay, autorisation GPS
Config/*.entitlements           droit CarPlay (simulateur / iPhone)
Config/Assets.xcassets          icône
```
