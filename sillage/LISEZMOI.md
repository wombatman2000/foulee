# Sillage : suivi de parcours GPX pour Garmin Venu 2S

## Ce que fait l'appli
- Affiche ta trace GPX sur la montre : la partie déjà faite en gris, le reste en bleu, le départ en vert et l'arrivée en rouge.
- Fait tourner la carte dans ton sens de marche (ou nord en haut, au choix).
- Affiche la distance restante, ta vitesse et le chrono.
- **Hors parcours** : la montre vibre si tu t'écartes de plus de 40 m, et une ligne orange te montre le point du parcours le plus proche.
- **Avant de rejoindre le parcours** : la montre indique la distance qui t'en sépare, sans alerte. Elle vibre et affiche « C'est parti ! » dès que tu es dessus, où que ce soit.
- **Mauvais sens** : elle t'alerte si tu suis la trace à l'envers. À l'**arrivée**, elle vibre aussi. Sur une boucle, l'arrivée ne compte qu'après avoir couru une bonne partie du parcours.
- Enregistre ta sortie et l'envoie dans Garmin Connect (en randonnée par défaut).
- Garde le dernier parcours en mémoire : tu peux partir sans réseau.

## 1. Envoyer un parcours (depuis l'iPhone)
Utilise la page **Sillage → montre** : https://wombatman2000.github.io/foulee/montre/
Ajoute-la à l'écran d'accueil (Safari → Partager → Sur l'écran d'accueil).

1. **Une seule fois** : ouvre « Réglages GitHub » en bas de la page, crée la clé d'accès comme indiqué, colle-la, puis appuie sur « Tester la connexion ».
2. Touche **Choisir un fichier GPX** et prends ta trace dans Fichiers (export Piste, Komoot, etc.).
3. Vérifie l'aperçu et le nom, puis touche **Envoyer à la montre**. La trace est allégée automatiquement.
4. Sur la montre, ouvre Sillage ou fais un appui long → **Recharger le parcours**. Garmin Connect doit être ouvert sur l'iPhone.

Les 12 derniers parcours envoyés restent dans la page : « Renvoyer » les remet sur la montre en un geste.
La montre lit le fichier `montre/parcours.gpx` du dépôt **foulee**, que la page remplace à chaque envoi.

## 2. Installer l'appli (sur ton PC Windows, une seule fois)
1. Installe **Visual Studio Code** : https://code.visualstudio.com
2. Installe le **SDK Manager Garmin** : https://developer.garmin.com/connect-iq/sdk/
   - Connecte-toi avec ton compte Garmin, puis télécharge le dernier SDK.
   - Dans l'onglet **Devices**, télécharge **Venu 2S**.
3. Dans VS Code, onglet Extensions, installe **Monkey C** (éditeur : Garmin).
4. Tape `Ctrl+Maj+P`, puis lance **Monkey C: Verify Installation**, puis **Monkey C: Generate a Developer Key** (accepte l'emplacement proposé).
5. Dézippe ce dossier, puis **Fichier → Ouvrir le dossier → Sillage**.
6. *(Facultatif, pour tester)* Tape `Ctrl+Maj+P` → **Monkey C: Run** → choisis **venu2s**. Le simulateur s'ouvre. Dans son menu **Simulation → Activity Data**, tu peux rejouer un fichier GPX ou FIT pour simuler une marche.
7. Tape `Ctrl+Maj+P` → **Monkey C: Build for Device** → **venu2s** → choisis un dossier. Tu obtiens **Sillage.prg**.
8. Branche la montre en USB. Dans l'Explorateur : **Venu 2S → Internal Storage → GARMIN → APPS**, copie **Sillage.prg** dedans, puis débranche la montre.
9. Sur la montre, Sillage apparaît dans la liste des activités (bouton du haut) ou dans les applications.

Si la compilation affiche une erreur, copie-la et envoie-la à Claude.

## 3. Utilisation
| Action | Effet |
|---|---|
| Bouton du haut | Démarre l'enregistrement, ou le met en pause (menu Reprendre / Enregistrer / Supprimer) |
| Bouton du bas | Retour ; quitte l'appli seulement si rien n'est en cours |
| Toucher la moitié haute de la carte | Zoomer |
| Toucher la moitié basse de la carte | Dézoomer |
| Glisser vers le haut ou le bas | Passer de la carte à la page de données |
| Appui long sur l'écran | Menu : recharger le parcours, allure visée, orientation, me relocaliser |

**Allure visée** : 7:45 au km par défaut, à changer dans le menu (ou « Aucune »). Sur la page des grands chiffres, l'allure visée est écrite au-dessus de la tienne (« VISE 8:15 »). La tienne passe en vert quand tu es dedans, à 20 secondes près, en orange avec « RALENTIS » quand tu vas trop vite, et reste blanche quand tu vas plus doucement. L'allure visée suit la pente du parcours : elle ralentit dans les montées (environ 21 s par km pour 1 % de pente) et reste la même en descente, pour ménager les genoux et les tibias. Dans une côte très raide, la montre conseille de marcher. À chaque kilomètre, elle te dit aussi où tu en es, en tenant compte du relief. Pas de vibration supplémentaire. Il faut une trace avec les altitudes : celles de Foulée en ont.

En haut de l'écran, « GPS » change de couleur selon le signal : rouge = pas de signal, orange = faible, jaune = correct, vert = bon. Un point rouge signifie que l'enregistrement est en cours, un point jaune qu'il est en pause.
Laisse la montre capter le GPS une minute à l'extérieur avant de partir.

## 4. Réglages
Une appli installée par câble n'a pas de réglages dans Garmin Connect. Pour les modifier, change les valeurs dans `resources/settings/properties.xml`, puis refais l'étape 7 :
- `urlParcours` : adresse du GPX
- `sport` : 0 randonnée, 1 marche, 2 course, 3 vélo
- `seuilEcart` : distance en mètres avant l'alerte « hors parcours »
- `orientation` : 1 sens de marche, 0 nord en haut (se change aussi depuis le menu de la montre)
- `alertes` : true ou false

## 5. Messages d'erreur
- **Fichier introuvable (404)** : l'adresse ou le nom du fichier est faux. Vérifie aussi que le dépôt foulee est bien public.
- **Téléphone non connecté** : ouvre Garmin Connect sur l'iPhone et vérifie le Bluetooth.
- **Le serveur n'envoie pas un fichier texte** : utilise le lien « raw.githubusercontent.com » (un lien github.com/…/blob/… est converti automatiquement).
- **Fichier trop gros** : passe par la page d'envoi, qui allège la trace.

## Compilation automatique (sans PC)
Chaque modification du dossier `sillage` est compilée par GitHub (onglet Actions du dépôt foulee).
Le fichier à envoyer sur la boutique Garmin est publié ici : https://github.com/wombatman2000/foulee/releases/latest (Sillage.iq).
Secrets nécessaires dans le dépôt : GARMIN_USERNAME, GARMIN_PASSWORD, DEVELOPER_KEY et DEVELOPER_KEY_2 (clé de développeur en base64, en deux morceaux).


