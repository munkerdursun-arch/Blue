# Résumo — notes de réunion privées (iPhone + Mac)

Résumo enregistre tes réunions, les transcrit, les résume et en extrait les tâches.
**Tout se fait sur tes appareils** : rien ne passe par le serveur d'une entreprise
tierce. Les données sont synchronisées par ton **iCloud privé**, et un **site web
privé en lecture seule** permet de les consulter depuis n'importe quel navigateur.

Résumo remplace « Voice Memo: Voicely ». Il garde ce que l'on apprécie dans ce type
d'appli (transcription, résumé, tâches) et corrige ses limites.

## Ce qui change par rapport à Voicely

| | Voicely (fiche App Store, avril 2026) | Résumo |
|---|---|---|
| Plateformes | iPhone seulement | iPhone **et Mac**, synchronisés par iCloud |
| Prix | 2,99 $/semaine ou 39,99 $/an | Aucun abonnement (seul ton compte développeur est payant) |
| Son des visios | — | Sur Mac, capture **Zoom, Teams, Meet, FaceTime** en plus du micro |
| Déclenchement | Bouton, widgets, Centre de contrôle | En plus : **détection auto des visios** sur Mac et **rappel au début des réunions du calendrier** (titre et participants repris) |
| Dictée | — | **Dicter partout** : ⌃⌥D sur Mac (collage direct), bouton Action sur iPhone |
| Intervenants | Étiquettes d'intervenants | Mac : « Moi » / « Participants » séparés par la source audio ; renommage |
| Langues | Anglais + 16 autres | Français, turc, anglais et **mélange de langues** (Whisper) |
| Traduction | — | Traduction sur l'appareil (Apple) |
| Après la réunion | Résumé, tâches, export | En plus : **e-mail de compte rendu**, tâches cochables |
| Consultation web | — | Site privé (Cloudflare Access + connexion iCloud) |

> **Limite de cette comparaison :** il y a trop peu d'avis publics sur les applis
> « Voicely » (un seul avis visible) pour une analyse fiable des critiques. Les
> améliorations ciblent les défauts courants des applis de ce type et les fonctions
> que tu as demandées.

## Fonctions

**Enregistrer**
- Gros bouton dans l'appli, ⇧⌘R sur Mac, icône dans la barre des menus du Mac.
- iPhone : Live Activity (chrono et bouton « Arrêter » sur l'écran verrouillé et dans la
  Dynamic Island), bouton du Centre de contrôle, widget d'écran verrouillé, Siri
  (« Enregistrer une réunion avec Résumo »), bouton Action (via Raccourcis).
- Calendrier : notification « Enregistrer » au début de chaque réunion ; un enregistrement
  lancé pendant une réunion du calendrier reprend son titre et ses participants.
- Mac : notification « Visio détectée » quand une appli de visio utilise le micro.
- L'enregistrement reprend tout seul après un appel ou une alarme sur iPhone.
- Import d'un fichier audio ou vidéo (mémo vocal, enregistrement Zoom…).

**Transcrire** (100 % sur l'appareil)
- **Moteur Apple** (SpeechAnalyzer, iOS/macOS 26) : en direct, pendant la réunion.
- **Whisper** (WhisperKit) : pour une langue que le moteur Apple ne gère pas sur ton
  appareil, et pour le mode « Auto / plusieurs langues ». La transcription se fait à la
  fin de l'enregistrement.
- Bouton « Retranscrire en… » si la mauvaise langue avait été choisie.
- Toucher une phrase lance la lecture de l'audio à cet endroit.

**Comprendre** (Apple Intelligence, sur l'appareil)
- Titre, résumé, points clés, tâches (avec responsable et échéance).
- Langue des résumés au choix : une réunion en turc peut être résumée en français.
- Les longues réunions sont découpées en morceaux, résumés un par un puis assemblés.
- E-mail de compte rendu prêt à envoyer.
- Traduction de la transcription (framework Translation d'Apple).

**Retrouver et partager**
- Recherche dans les titres, participants, résumés et transcriptions.
- Export PDF, Markdown ou texte, avec la feuille de partage.
- Site web privé en lecture seule (voir plus bas).

## Organisation du code

```
resumo/
├── project.yml           Projet XcodeGen : 3 cibles (iPhone, widgets, Mac)
├── setup-mac.sh          Installation automatique sur le Mac
├── SharedKit/            Code commun à l'appli et aux widgets (intents, Live Activity)
├── Shared/               Code commun iPhone + Mac
│   ├── Models/           Réunion (SwiftData + iCloud), réglages
│   ├── Audio/            Capture du micro, conversion audio
│   ├── Transcription/    Moteur Apple (en direct, fichier) et Whisper
│   ├── AI/               Résumés, e-mail, nettoyage de dictée (Foundation Models)
│   ├── Session/          Enregistrement, traitement, dictée
│   ├── Services/         Calendrier, notifications
│   ├── Export/           PDF, Markdown, texte
│   ├── Intents/          Phrases Siri
│   └── UI/               Écrans communs
├── iOS/                  Appli iPhone
├── Widgets/              Live Activity, Centre de contrôle, widget
├── Mac/                  Appli Mac : son système, détection des visios, raccourci, collage
└── web/                  Site privé en lecture seule (CloudKit JS)
```

## Installation

**Prérequis :** Mac à puce Apple sous macOS 26 ou plus récent, Xcode 26 ou plus récent,
iPhone 15 Pro ou plus récent sous iOS 26 ou plus récent, compte développeur Apple
payant (99 €/an).

```bash
cd Blue/resumo
bash setup-mac.sh
```

Le script installe ce qui manque, demande l'identifiant de l'appli, génère le projet et
l'ouvre dans Xcode. À la fin, il affiche les quelques gestes restants : choisir ton Team
pour les 3 cibles, puis lancer sur l'iPhone et sur le Mac.

**Autorisations demandées au premier usage**

| Autorisation | Pourquoi |
|---|---|
| Micro | Enregistrer |
| Calendrier | Rappels et titre automatique des réunions |
| Notifications | Rappels, « Visio détectée » |
| Mac : Enregistrement de l'écran et de l'audio système | Capturer la voix des participants d'une visio. **Seul l'audio est exploité.** |
| Mac : Accessibilité | Coller la dictée dans l'appli au premier plan (sinon elle est seulement copiée) |

**Bouton Action de l'iPhone :** Réglages › Bouton Action › Raccourci › « Enregistrer une
réunion » (ou « Dicter un texte »).

## Site web privé (lecture seule)

Le site affiche tes réunions **directement depuis ton iCloud privé**, après connexion
avec ton identifiant Apple. Il ne stocke aucune donnée. Deux verrous le protègent :
1. **Cloudflare Access** : seule ton adresse e-mail peut ouvrir la page (code reçu par
   e-mail) ;
2. **Connexion iCloud** : même avec la page ouverte, il faut ton compte Apple pour voir
   les données.

Le site est aussi exclu des moteurs de recherche (`noindex`, `robots.txt`).

### 1. Préparer iCloud (une fois)

1. Lance l'appli au moins une fois et enregistre une réunion : le schéma iCloud est alors
   créé automatiquement.
2. Ouvre [CloudKit Console](https://icloud.developer.apple.com) › ton conteneur
   `iCloud.<ton identifiant>`.
3. **Schema › Indexes › CD_Meeting** : ajoute un index `recordName` **Queryable** et un
   index `CD_createdAt` **Sortable**.
4. **Deploy Schema Changes…** vers Production. Cette étape est nécessaire pour les applis
   installées via TestFlight.
5. **Settings › Tokens & Keys › API Tokens › +** : crée un jeton, choisis « Sign in
   Callback : postMessage » et limite-le au domaine du site (étape 2).

### 2. Publier sur Cloudflare Pages

```bash
cd Blue/resumo/web
cp config.example.js config.js   # puis remplis conteneur + jeton
bash deploy.sh resumo-notes       # crée https://resumo-notes.pages.dev
```

`config.js` n'est jamais envoyé sur GitHub (fichier ignoré).

### 3. Verrouiller avec Cloudflare Access (obligatoire)

Dans le tableau de bord Cloudflare : **Zero Trust › Access › Applications › Add an
application › Self-hosted**.
- Domaines : `resumo-notes.pages.dev` **et** `*.resumo-notes.pages.dev` (les URL de
  prévisualisation sont publiques sinon).
- Politique : *Allow* › *Emails* › ton adresse e-mail.
- Méthode de connexion : *One-time PIN*.

Vérifie ensuite, dans une fenêtre de navigation privée, que la page demande bien un code.

**Installer comme appli :** dans Safari, Partager › « Sur l'écran d'accueil » (iPhone)
ou Fichier › « Ajouter au Dock » (Mac).

## Limites connues

- **Code non compilé ici.** Il a été écrit dans un environnement Linux, sans Xcode. Il
  vise les API d'iOS/macOS 26 (SpeechAnalyzer, Foundation Models) : attends-toi à
  quelques erreurs de compilation à corriger au premier lancement. Envoie-moi les
  messages rouges de Xcode. Le site web, lui, a été testé dans un navigateur avec des
  données simulées.
- **Turc :** le moteur Apple sur l'appareil n'est **pas confirmé** pour le turc. L'appli
  vérifie au démarrage (Réglages › Transcription) et passe à Whisper si besoin. Dans ce
  cas, il n'y a pas de texte en direct : la transcription arrive à la fin.
- **Intervenants :** sur iPhone, tout le monde est « Intervenant ». Sur Mac, la séparation
  se limite à « Moi » (micro) et « Participants » (son de la visio). La reconnaissance de
  chaque voix est prévue pour une version suivante.
- **Clavier de dictée iPhone :** Apple interdit l'accès au micro aux claviers tiers. La
  dictée passe donc par l'appli (bouton Action, Centre de contrôle) et le texte est copié.
- **Apple Intelligence :** les résumés demandent un appareil compatible, avec Apple
  Intelligence activé. Le modèle sur l'appareil est plus limité qu'un modèle en ligne :
  les résumés de très longues réunions sont moins détaillés.
- **Modèles Whisper :** les noms des modèles viennent du dépôt `argmaxinc/whisperkit-coreml`.
  S'ils changent, choisis un autre modèle dans les réglages.
- **Stockage iCloud :** l'audio est compressé (environ 21 Mo par heure) et synchronisé dans
  ton iCloud.
- **Mac App Store :** l'appli Mac n'utilise pas le bac à sable (nécessaire pour le collage
  et la détection des visios). Elle s'installe donc depuis Xcode ou en Developer ID, pas
  depuis le Mac App Store.

## Prochaines étapes possibles

- Reconnaissance des voix (diarisation) sur l'appareil.
- Questions sur une réunion (« Qu'a-t-on décidé pour le budget ? »).
- Modèles de résumé (entretien, cours, réunion client).
- Mot-clé personnalisé (vocabulaire métier, noms propres).
