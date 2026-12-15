## Non publié

### Plusieurs environnements

La CLI garde plusieurs backends, chacun avec ses identifiants, et un
environnement par défaut :

```sh
krom env add preprod https://krom-preprod.example.com
krom env add prod https://krom.example.com
krom login --with-token --env prod
krom env use preprod
krom publish --env prod
```

Chaque commande qui parle au backend vise l'environnement de `--env <nom>`,
sinon celui de `KROM_ENV`, sinon le défaut. Elle affiche son nom et son URL
avant d'agir. `krom env list` liste les environnements et marque le défaut
d'une `*`. `rename` garde les identifiants, `remove` refuse le défaut tant
qu'il en reste d'autres.

Un `~/.krom/config.json` d'avant devient l'environnement `default`, sans
perdre le jeton. La CLI le réécrit au nouveau format à la première commande
qui modifie la config. Une CLI plus ancienne ne lit plus ce format : il
faudrait y refaire `krom --set-remote` puis `krom login`.

Changer l'URL d'un environnement efface ses identifiants : la CLI enverrait
sinon le jeton d'un backend à un autre. `krom --set-remote=URL` reste
disponible et vise l'environnement actif.

## 0.9.1

### Le même `appId` sur tous les backends

Quand `krom publish`, `krom dev` ou `krom link --create` crée l'app sur un
backend qui ne la connaît pas encore, la CLI demande l'`appId` du manifeste au
lieu d'en recevoir un nouveau. Le `manifest.json` ne change donc plus entre
préprod et prod.

Il faut un backend qui accepte `id` à la création d'une app. Un backend plus
ancien ignore ce champ et génère un id : la CLI écrit alors ce nouvel `appId`
dans le manifeste, comme avant.

Si l'`appId` est déjà pris sur le backend, la CLI le signale, crée l'app sous un
nouvel id et l'écrit dans le manifeste. Une app qui existe déjà sous ce slug
garde son id : la CLI s'y relie et réécrit `appId`, comme avant.

## 0.9.0

### Les workers

Un worker exécute une fonction lourde d'une mini-app dans un isolate, hors du
thread de l'interface. Le manifeste les déclare comme ses pages :

```json
{
  "workers": { "transactions": { "source": "workers/transactions.ks" } }
}
```

La clé est un identifiant (`[A-Za-z_][A-Za-z0-9_]*`), la valeur un objet
`{ "source": "<fichier>.ks" }` et rien d'autre. Le fichier doit exister, comme
pour une page.

Chaque worker est bundlé comme une page — `@use`, dépendances scellées, source
map en `krom dev` — et sort sous `workers.<nom>.script` dans
`dist/manifest.json`, dans le paquet de `deploy` et `publish`, et dans ce que
`krom dev` pousse à l'appareil. Modifier un worker, ou un fichier qu'il importe,
relance le build comme pour une page. L'optimiseur n'élague pas le code d'un
worker : ses fonctions ne sont appelées que depuis les pages.

Le build refuse, en nommant `fichier:ligne:colonne` :

- dans tout ce qui finit dans le bundle d'un worker, dépendances comprises, un
  nom que seule une page reçoit : `storage`, `request`, `nav`, `ui`, `timer`,
  `device`, `args`, `clipboard`, `theme`, les composants et modules des libs,
  les `customWidgets` du manifeste ;
- dans un worker, `worker.run` et `worker.cancel` : seul `worker.progress` y
  existe ;
- dans une page ou un composant, `worker.run("<worker>.<fonction>", …)` dont la
  cible littérale n'a pas de point, vise un worker non déclaré ou une fonction
  que ce worker ne pose pas au premier niveau. Une cible calculée n'est pas
  vérifiée ;
- dans une page ou un composant, `worker.progress`.

Un nom que le fichier lie lui-même (`let storage = …`, un paramètre `worker`)
n'est jamais signalé.

`worker` rejoint les namespaces de l'hôte : il ne peut plus servir d'alias
d'import ni de nom de dépendance.

Rien à changer dans un projet sans workers : son bundle est identique.

Les workers tournent à partir de kmini_program 1.21.0 : un hôte plus ancien
ignore `workers`. Une mini-app qui en déclare doit demander
`"minSdk": "1.21.0"`.

### La préview de `krom dev` passe sur kmini_program 1.21.0

La préview embarquée tournait encore sur le SDK 1.7.0. Elle est reconstruite
sur 1.21.0 avec les libs à leurs dernières versions : les workers y tournent
(sur le thread de la page, comme toute app web), avec leurs erreurs ramenées au
fichier du worker.

### Catalogue des libs à jour

`krom build` et `krom dev` connaissent les libs à leurs dernières versions :
arcade 0.2.1, charts 1.1.1, forms 1.3.1, media 1.3.1, nenga_form 0.12.1 et
sensors 0.2.1. `nenga.catalog`, `nenga.eligibility` et `nenga.envelope` ne sont
plus inconnus à la validation.

### Une publication ne part plus sous le slug d'une autre app

`krom publish` faisait d'abord confiance à l'`appId` du manifeste. Si l'`id`
avait été renommé, ou si l'`appId` venait d'un autre projet, la version partait
sous le slug de l'app trouvée par `appId`, avec un `app.json` qui déclarait un
autre `id`. Le SDK 1.15.0 refuse d'ouvrir un tel paquet : l'erreur n'arrivait
qu'à l'ouverture, chez les utilisateurs.

La CLI s'arrête maintenant dès la publication, en nommant les deux valeurs :

- `krom publish`, `krom link`, `krom bind`, `krom bindings` et `krom dev`
  refusent un `appId` dont l'app porte un autre slug que l'`id` du manifeste.
  Remettez l'`id` d'origine, ou retirez `appId` pour publier l'app comme une
  nouvelle.
- `krom publish` et `krom deploy` vérifient aussi le paquet envoyé (celui de
  `--no-build` ou de `-f`) : son `app.json` doit déclarer le slug de l'app
  visée.

### L'`id` du manifeste est validé au build

L'`id` devient le slug publié et un dossier du cache des paquets sur
l'appareil. Le build refuse donc un `id` qui ne commence pas par une lettre ou
un chiffre, ou qui contient autre chose que des lettres, des chiffres, `.`,
`-` et `_` : `..`, `a/b` ou `mon app` font échouer le build. Un id en notation
inversée (`com.example.app`) reste valide.

## 0.8.0

### `window.backgroundColor`

Le SDK 1.13.0 lit le fond de la mini-app au manifeste : c'est la couleur
visible là où elle ne peint rien, à la place du fond transparent qui laissait
passer le noir du conteneur sur les téléphones lents.

```json
{
  "window": { "backgroundColor": "#0B0C0E" }
}
```

Le validateur accepte la clé et n'admet qu'une couleur opaque `#RRGGBB` :
`white`, `#fff` ou `#800B0C0E` font échouer le build en nommant la valeur
reçue. Un fond semi-transparent ramènerait exactement le noir qu'il doit
couvrir.

Rien à changer dans vos projets : sans la clé, le SDK prend le fond du thème
de l'hôte.

## 0.7.2

### `clipboard` est un namespace de l'hôte

Le SDK 1.10.0 ajoute `clipboard.write` et `clipboard.read`. Le build ne
réservait pas ce nom : `@use "presse.ks" as clipboard` passait la compilation
et faisait disparaître le namespace pour tout le bundle, à l'exécution et sans
un mot. L'extension VSCode, elle, le refusait déjà — l'éditeur soulignait donc
une erreur que le build acceptait.

Rien à changer dans vos projets : si l'un d'eux utilise `clipboard` comme
alias, le build vous le dira maintenant, en nommant le fichier.

## 0.7.1

### `authorizeUrl` quitte le manifeste compilé

Le champ venait du vocabulaire TCMPP et était recopié dans `app.json` depuis le
premier commit du bundler. Rien ne l'a jamais lu : ni le SDK, ni Krom Go, ni
l'extension, ni le backend, et aucun validateur ne le connaissait. Un champ
déclarable que rien n'applique finit par être écrit par quelqu'un qui croit
qu'il sert.

Le manifeste source n'est pas concerné : un projet qui déclare `authorizeUrl`
reste valide, c'est le bundle qui cesse de le transporter. Rien à changer dans
vos mini-apps.

## 0.7.0

### Une dépendance est étanche

La 0.6.1 refusait les collisions de noms entre paquets. La 0.7.0 fait qu'il
n'y en a plus : chaque fichier d'une dépendance est compilé **dans sa propre
portée**, et ce qu'il importe lui est relié nommément, chez lui. Ses
déclarations et le nom qu'il donne à ses propres modules n'existent que pour
lui — le projet ne peut ni les lire, ni les écraser, et deux dépendances ne se
voient pas davantage. Vous ne voyez d'une dépendance que ce que vous importez.

Deux conséquences directes :

- Le nom d'alias qu'une lib choisit pour son usage interne n'occupe plus rien
  chez vous : `as c` chez elle et `let c = …` chez vous cohabitent.
- Un fichier de dépendance peut être importé **à plat dedans et avec un alias
  dehors**. Cette combinaison échouait sur « imported both ways », et le `@use`
  à corriger était dans le dépôt de la lib — vous n'aviez aucune prise.

Les fichiers du projet gardent l'émission historique : à plat, ou en fermeture
quand ils sont importés `as`. Un projet sans dépendances produit exactement le
même bundle qu'avant. Un module partagé n'est instancié qu'une fois, donc
l'état qu'il porte reste partagé.

Le garde-fou de la 0.6.1 disparaît avec la classe de bug qu'il signalait.

## 0.6.1

### Une dépendance ne peut plus être détournée en silence

Le bundle est plat : ce qu'une dépendance importe **sans alias** dépose ses
déclarations au premier niveau, à côté de celles du projet — et le nom d'un
module scopé y atterrit aussi. Un homonyme côté projet gagnait donc à
l'exécution : la lib se mettait à lire *votre* valeur, sans erreur, sans
avertissement, et c'est elle qui avait l'air cassée.

Le build refuse maintenant, en nommant les deux fichiers et leur paquet, avec
la sortie (renommer, ou importer avec `as`). Entre fichiers d'un même paquet,
rien ne change : la règle historique reste « le dernier écrit gagne », leur
auteur voit les deux et arbitre. Et aliaser le même module sous le même nom
des deux côtés reste légal — il ne désigne qu'une seule chose.

Côté auteur de lib, la parade tient en une ligne : aliasez vos imports
internes avec un nom préfixé (`@use "./couleurs.ks" as kitCouleurs`), jamais
`as c`.

## 0.6.0

### Les dépendances .ks

Entre le copier-coller de fichiers et la librairie native, il manquait un
étage : des sources KromScript partagées, tirées de git. Le manifeste gagne un
bloc `dependencies` (git + ref, `path` pour un monorepo), `krom.lock` fige le
commit résolu, et l'installation vit sous `.krom/deps` — auto-gitignoré,
vérifié au build sans réseau. Un `@use` dont le premier segment nomme une
dépendance déclarée se résout dans ses fichiers (`money` nu → `main.ks`) ; un
homonyme local est un refus net, jamais un ombrage, et `./` reste toujours
local. Rien ne change au runtime : les sources sont inlinées au bundle comme
n'importe quel `@use`.

Quatre gestes : `krom deps status` (sans réseau, sort en erreur si quelque
chose n'est pas prêt — pour la CI), `get` (installe au commit verrouillé, et
refuse une ref qui a bougé en renvoyant vers `upgrade`), `add` (déclare,
installe et verrouille — le manifeste n'est écrit qu'après une installation
réussie), `upgrade` (accepte les nouveaux commits). L'authentification est
celle du git de la machine : krom ne voit jamais de jeton.

### `krom init --lib`

Le scaffold d'un paquet partageable : `lib/` — ce que les consommateurs
installent via `krom deps add … --path lib` — et une mini-app vitrine dont la
page de démo importe `lib/` en relatif. `krom dev` recharge à chaque
sauvegarde sous `lib/`, sans commit ni `deps get` ; on tague quand c'est prêt.

### Un `@use` commenté n'est plus un import

Les directives étaient cherchées dans la source brute : `// @use "x"` créait
un import fantôme et cassait le bundle. Les commentaires sont masqués avant le
parse — chaînes intactes mais suivies, un `//` d'URL n'ouvre rien — dans le
bundler comme dans l'extension.

## 0.5.0

### La préview connaît QrCode

La préview web embarquée dans le binaire est reconstruite contre kmini_program
1.7.0. Sans ça, un `QrCode(...)` compilait, partait sur l'appareil, et ne
s'affichait pas dans `krom dev` — l'écart entre les deux ne se voyait qu'au
moment de tester.

## 0.4.0

### `krom init` demande ce qu'on ne lui a pas dit

La commande exigeait le nom du projet en argument et prenait le gabarit par
défaut sans jamais montrer les six autres. Elle pose désormais les questions —
nom, gabarit, et rattachement au backend quand la CLI est connectée. Flèches ou
`j`/`k`, chiffres `1`-`9` en raccourci, les extrémités bouclent.

Rien n'est demandé de ce qui a été écrit : `-t dashboard` ne rouvre pas la
liste. Et rien n'est demandé hors d'un terminal — une CLI qui bloque sur une
question dans un job CI ne se voit qu'au timeout, vingt minutes plus tard, sans
une ligne pour l'expliquer. Sans terminal, l'absence de nom reste l'erreur
qu'elle a toujours été, et tous les appels scriptés existants passent inchangés.

Le mode brut est rétabli dans un `finally` : sortir en laissant l'écho coupé
rend le shell inutilisable, et l'utilisateur n'a aucun moyen de deviner que
c'est nous. Ctrl+C rétablit puis sort en 130.

### La CLI dit son nom

Un outil qu'on installe par `curl | sh` n'a qu'un endroit pour se présenter :
la première commande qu'on tape. `krom init` et `krom` nu affichent le mot KROM
en blocs, dans le vert-sarcelle de l'accent du guide, avec la version.

Rien n'en sort quand la sortie n'est pas un terminal, et `krom --version` reste
la ligne unique que le script d'installation lit.

### Des encadrés qui se ferment

Le serveur de dev et le résumé de build passent d'un titre souligné à un
encadré, l'URL du serveur seule en gras — c'est ce qu'on vient chercher des
yeux pour la copier. La largeur se calcule sur du texte non coloré : une
séquence ANSI déjà posée fausserait le compte et décalerait la bordure d'autant
de caractères qu'il y a de codes.

### Le logger connaît enfin NO_COLOR

Il décidait de colorer sur `stdout.hasTerminal` seul, et écrivait donc des
séquences ANSI aux CI qui demandent `NO_COLOR`, et aux terminaux qui annoncent
`TERM=dumb` n'interpréter aucune séquence. Elles y ressortaient en caractères
parasites.

## 0.3.20

### Un tag qui ne correspond pas à la source ne publie plus

La version est écrite à trois endroits : `pubspec.yaml`, la constante
`kromVersion`, et le tag git. La 0.3.18 a ajouté un test qui garde les deux
fichiers d'accord — mais rien ne les reliait au tag, et 0.3.19 est partie avec
un binaire qui annonçait `0.3.18`.

Le workflow de release compare désormais les trois avant de construire quoi que
ce soit. Un tag mal aligné échoue avec les trois valeurs affichées, au lieu de
publier un binaire qui ment sur son propre nom — ce qui donne à qui réinstalle
l'impression que rien ne s'est passé.

Publier est irréversible ; échouer avant ne coûte qu'un tag à refaire.

## 0.3.18

### `krom --version` dit la vérité

La version vit à deux endroits : `pubspec.yaml` et la constante `kromVersion`
de `bin/krom_bundler.dart`, celle que la commande affiche. Rien ne les liait.

Les binaires 0.3.16 et 0.3.17 étaient les bons — code, assets, tout — mais
annonçaient `krom 0.3.15`, ce qui donne exactement l'impression que
l'installation a échoué. Constante remise d'aplomb, et un test la compare
désormais au pubspec : la dérive ne peut plus repartir en release.

Aucun changement de comportement. Si vous aviez installé 0.3.16 ou 0.3.17, le
binaire faisait déjà ce qu'il fallait.

## 0.3.17

### `krom dev --remote` envoie les assets

Le canal ne transportait que le script. Sur l'appareil, une image du projet
s'affichait en carré gris — alors qu'elle marchait dans la préview web, où le
serveur de dev sert déjà les fichiers du projet. L'écart ne se voyait qu'au
moment de tester pour de vrai.

Le push joint maintenant la carte d'intégrité des assets, le backend répond ce
qui lui manque, et le CLI n'envoie que ça. Le premier push porte le média ;
les suivants ne portent rien tant qu'aucun fichier n'a changé, donc le
rechargement à chaud reste à la vitesse du bundle.

Le watcher suit aussi `assets/` : retoucher un logo pousse la nouvelle image
comme une sauvegarde de `.ks` pousse le nouveau code.

Demande **kmini_program 1.6.7** côté hôte, et le backend qui sert la route.

## 0.3.16

### `@use "…" as ns` — les imports ont enfin une portée

`@use` recopiait le fichier importé dans la portée de l'importeur. Deux
fichiers déclarant `let T` se marchaient dessus en silence, et la valeur que
lisait une fonction dépendait de l'ordre des imports : le dernier fichier
écrasait le premier, sans erreur ni avertissement.

La nouvelle forme donne un nom au module :

```
@use "utils/ui.ks" as styles

fn build() { return Box({ color: styles.T.bg }) }
```

Le bundler compile le module en fermeture et en expose les déclarations de
premier niveau. Deux modules peuvent désormais déclarer le même nom. Le module
n'est émis qu'une fois, quel que soit le nombre d'importeurs, chacun gardant
son propre alias.

La forme sans `as` ne bouge pas d'un octet — vérifié en rebuildant un projet
existant et en comparant les scripts produits.

### Ce que le bundler refuse maintenant

- un module importé à la fois avec et sans `as` ;
- un alias qui désigne deux modules différents ;
- un alias qui recouvre un widget, un `customWidget` ou un namespace de l'hôte
  (`ui`, `nav`, `theme`, `storage`, `device`, `timer`, `request`, `args`) ;
- **un fichier qui utilise l'alias d'un autre fichier.** Le bundle est plat, le
  nom s'y résoudrait ; mais le jour où les modules deviendront une notion du
  langage, cette portée-là disparaîtra. Autant l'interdire tout de suite que
  laisser du code s'installer dessus.

### Migrer

Un appel par nom doit être qualifié, y compris quand la fonction vit dans le
fichier qui la nomme :

```
{ builder: "homeTab" }             → { builder: "homeView.homeTab" }
```

Demande **krom_script 1.0.4** : c'est lui qui résout les noms pointés à
l'invocation, et qui garde un alias vivant à l'optimisation quand la seule
référence est dans une chaîne.

### `krom build --stats`

Chaque page est une unité autonome — le runtime lui donne son propre moteur,
sans rien partager — donc un module importé par trois pages part trois fois.
Le drapeau dit ce que ça coûte vraiment :

```
  Duplication des modules
  ───────────────────────
    utils/ui.ks      3.6 KB  × 3  →   7.1 KB en trop
    utils/data.ks    2.4 KB  × 2  →   2.4 KB en trop

    Sortie         22.7 KB brut, 5.2 KB gzip
    Transporté     6.8 KB gzip
    Dédupliqué     6.7 KB gzip — 0.1 KB de gain, 2.2 %
```

Sur `spi`, le projet le plus partageur du corpus, dédupliquer économiserait
**2,2 %**. Dans un flux compressé unique, les copies d'un module sont des
références arrière : elles ne coûtent presque rien. Le rapport le dit, plutôt
que de laisser croire à un gain.

À quoi ça sert : décider d'un système de chunks partagés — qui coûterait un
changement de format `dist` — sur des chiffres et non sur une intuition. Le
rapport rappelle aussi que le gain ne porterait que sur le transport : un
module partagé sera de toute façon réévalué à chaque ouverture de page.

## 0.3.15

- Préview embarquée reconstruite sur **kmini_program 1.6.5** : `ListView` passe
  de 1 à 11 props (séparateurs, pagination, `shrinkWrap`/`physics`),
  `ui.scrollTo` existe, et `disabled` veut enfin dire quelque chose sur
  `Switch`, `Checkbox`, `Slider`, `RadioGroup` et `Segmented`.

## 0.3.14

- Préview embarquée reconstruite sur **kmini_program 1.6.4**. Ce que la préview
  ignorait jusque-là : `Positioned` et les neuf alignements d'un `Stack`, les
  dix props de `Image` (opacité, teinte, coins arrondis, décodage à la taille
  affichée), le champ de saisie et les surfaces modales qui suivent le thème de
  l'hôte, et la capsule à deux zones — « ••• » ouvre le menu, « ✕ » ferme.

  Sans cette reconstruction, `krom dev` affichait ces props comme si elles
  n'existaient pas, sans erreur, et `Positioned` y était une variable
  indéfinie.

## 0.3.13

- Préview embarquée reconstruite sur **kmini_program 1.6.0**. Ce qui a été
  ajouté au champ texte s'y rend enfin : le masque (`mask: "## ## ## ##"`), le
  groupage des milliers (`thousands`), un widget libre en préfixe ou suffixe,
  le style du champ et du bouton. Sans cette reconstruction, `krom dev`
  affichait ces props comme si elles n'existaient pas — sans erreur.

## 0.3.12

- Préview embarquée reconstruite sur **kmini_program 1.5.4** / **krom_script
  1.0.3**. Une erreur d'exécution y affiche désormais `at pages/home.ks:2` au
  lieu d'un message sans position — dernier maillon de la chaîne ouverte en
  0.3.9 côté build.

- La CLI elle-même passe à **krom_script 1.0.3**. Bénéfice direct : une erreur
  de **validation** (le code de premier niveau, exécuté au build) porte enfin
  sa position, et la table la situe — `undefined variable: paletteInexistante
  at pages/home.ks:3` au lieu d'un message muet.

## 0.3.11

### La table voyage jusqu'au device

- `krom dev` écrit dans chaque page du manifeste la table
  `ligne du bundle → fichier:ligne` (clés `f`/`d`/`n`). Le SDK la relit et
  situe ses erreurs **d'exécution** : `at pages/home.ks:180:31` dans la
  préview web comme sur un device via le canal de dev. Jusqu'ici seules les
  erreurs de build étaient situées.

- Réservé au développement. `krom build` et `krom publish` n'en émettent pas :
  leur sortie est optimisée — le texte est réécrit, la table n'y
  correspondrait plus.

- Préview embarquée reconstruite sur **kmini_program 1.5.3**.

## 0.3.10

- Préview embarquée reconstruite sur **kmini_program 1.5.2**, qui décompte
  aussi le prélude injecté par l'hôte : les erreurs d'exécution affichées dans
  la préview tombent sur les lignes du script de la mini-app.

## 0.3.9

### Les erreurs pointent la ligne du fichier, pas celle du bundle

- Le bundle est une concaténation : les `@use` (résolus transitivement) puis la
  page, chacun précédé d'une ligne d'en-tête. Le moteur numérotait donc **le
  bundle**, et une virgule oubliée à la ligne 180 de `pages/home.ks` était
  annoncée « at line 207 » — 27 lignes plus bas, sans rien pour faire le
  rapprochement. Une seule faute pouvant partir en trente messages en cascade,
  il fallait deviner lequel comptait *et* où il pointait vraiment.

  Le bundler tient maintenant une table `ligne du bundle → fichier:ligne`, et
  les erreurs sortent en `at pages/home.ks:180:31` — cliquable depuis le
  terminal comme depuis VSCode. Vaut pour `krom build`, `krom dev`, et les
  erreurs de rebuild poussées à la préview et aux devices connectés.

- Les directives `@use` sont **blanchies plutôt que supprimées**. Elles
  laissaient un trou : tout ce qui suivait un import était déjà décalé avant
  même la concaténation.

- Une position qu'aucune table ne situe garde son numéro brut. C'est le cas
  après optimisation ou minification (`krom build`), où le texte est réécrit :
  mieux vaut un numéro de bundle honnête qu'un numéro de fichier faux.

## 0.3.8

### Préview embarquée — les enfants dans les props

- La préview web embarquée est reconstruite sur **kmini_program 1.5.0**, où les
  enfants d'un composant passent par `child:` / `children:` dans les props.
  L'ancienne préview datait d'avant : elle exécutait le prélude précédent, qui
  ignore ces clés — un `Column({ children: [...] })` s'y affichait **vide, sans
  message d'erreur**. C'est le seul changement fonctionnel de cette version ; le
  CLI lui-même est inchangé.

- La forme héritée (les enfants en 2ᵉ argument positionnel) rend toujours à
  l'identique : le prélude 1.5.0 l'accepte sans date de fin.

## 0.3.7

### Descripteurs embarqués — `nenga_form` 0.6.1

- Le bundler connaît désormais les opérations de **reprise de brouillon** du pack
  `nenga_form` : `nenga.newDraft(formKey)`, `nenga.latestDraft`,
  `nenga.discardDraft` et `nenga.submit` sont validées au build au lieu de
  produire un « méthode inconnue ». Régénéré depuis `krom_lib_nenga_form` 0.6.1
  via `dart run tool/embed_lib_descriptors.dart`.

## 0.3.5

### `krom dev --remote` — tester en direct sur appareil ou émulateur

- **Nouveau flag `krom dev --remote`** : ouvre un *canal de dev* éphémère sur le
  backend, affiche un code court à saisir dans l'app hôte (pas de scan → marche
  sur émulateur), puis pousse le manifeste rebundlé à chaque sauvegarde. La
  mini-app se recharge à chaud dans la vraie super-app, sans publication ni
  nouvelle version. Erreur de build poussée en overlay sur l'appareil ; canal
  expiré → message clair.
- **`BackendClient`** gagne `openDevChannel` / `pushDevBundle` / `pushDevError`
  et le modèle `DevChannel`.

## 0.3.4

### Les packs `arcade` et `nenga_form` connus de l'outillage, préview à jour

- **Descripteurs `arcade` et `nenga_form` embarqués** : `krom build` et
  `krom dev` connaissent désormais deux packs de plus — `arcade` (gamification :
  `SpinWheel`, `ScratchCard`, `MysteryBox` + module `play`) et `nenga_form`
  (`NengaForm`, formulaire dynamique rendu depuis une définition à spec
  distante). Utiliser l'un de leurs composants sans déclarer le `requires`
  correspondant produit une erreur **nommée** au build, au lieu d'un « undefined
  variable » à l'exécution. Le catalogue outillé passe à **6 packs** (charts,
  media, forms, sensors, arcade, nenga_form).
- **Préview réembarquée** : `krom dev` rend maintenant réellement les composants
  `arcade` et `nenga_form`, et embarque le SDK 1.2.0 — donc le décorateur
  universel `mod` sur tout widget.

## 0.3.3

### Le pack `sensors` connu de l'outillage, preview à jour

- **Descripteur `sensors` embarqué** : `krom build` et `krom dev` connaissent
  désormais le 4ᵉ pack de domaine — les modules `deviceState` (batterie, réseau),
  `biometric` (empreinte/visage) et `location` (position, distance, géo-agents).
  Appeler `location.current(...)` ou `deviceState.battery(...)` sans déclarer
  `"requires": ["sensors"]` produit une erreur **nommée** au build, au lieu d'un
  « undefined variable » à l'exécution. Les sous-permissions `sensors.location`
  et `sensors.biometric` restent à déclarer dans `permissions`.
- **Preview réembarquée** : le rendu de `krom dev` branche maintenant les
  **quatre** libs (charts, media, forms, **sensors**) sur le core à jour
  (kmini_program 1.1.4). Une mini-app qui déclare `sensors` s'ouvre donc dans la
  préview web ; faute de matériel branché côté navigateur, les capteurs y
  répondent « indisponible » — mais le gating et l'UI restent fidèles à ce que
  rendra Krom Go ou une super-app qui a câblé les adapters natifs.

## 0.3.2

### Le preview ne vole plus le focus de l'éditeur

- **Garde-focus injecté dans la page servie par `krom dev`** : le moteur
  Flutter web appelle `focus()` au démarrage et à chaque hot reload — dans le
  webview Device Preview de VSCode (ou un onglet en arrière-plan), chaque
  sauvegarde arrachait donc le focus clavier à l'éditeur. Les `focus()`
  programmatiques ne sont désormais honorés que si la page de preview est
  réellement utilisée (page déjà focalisée, ou interaction pointeur/clavier
  dans les 3 dernières secondes). Le focus natif — cliquer dans le preview —
  n'est pas affecté, et un tap dans un champ du preview continue d'ouvrir le
  clavier normalement.

## 0.3.1

### Descripteurs et preview à jour

- **Descripteurs embarqués régénérés** : le pack `forms` passe à **1.2.0** —
  `pickContact` et `PhoneField({ pickContact })` sont désormais connus de
  `krom build` et `krom dev` (validation, autocomplétion via l'outillage).
- **Preview réembarquée sur kmini_program 1.1.2** : le rendu de `krom dev`
  reflète les derniers widgets du core — `Padding`, prefix/suffix cliquables du
  `TextField` (`onPrefixTap`/`onSuffixTap`), et `Obx({ builder, args })`.

## 0.3.0

### Les libs de domaine deviennent natives pour l'outillage

- **Descripteurs embarqués** : les `krom_lib.json` de `charts`, `media` et `forms`
  sont compilés dans le binaire (`tool/embed_lib_descriptors.dart`). `krom build`
  et `krom dev` connaissent leurs composants et leurs modules sans que le
  développeur n'installe ni ne récupère quoi que ce soit.
- **Plus besoin de déclarer `customWidgets`** pour un composant de lib :
  déclarer le pack dans `requires` suffit désormais à ce que `LineChart` ou
  `MediaGrid` soit connu à la compilation, exactement comme un widget du core.
- **Un appel de module au niveau racine d'un `.ks` est enfin valide**
  (`let couleurs = charts.palette(5)`). Ce n'avait jamais été une vraie limite :
  à l'exécution, les bindings sont injectés **avant** le chargement du script.
  C'était un angle mort du bundler, qui validait le premier niveau sans les
  modules de l'hôte.
- **Erreur nommée sur un pack oublié** : utiliser `LineChart` sans avoir déclaré
  `"charts"` produit un message qui donne le composant, son pack et la clé à
  corriger — au lieu d'un « undefined variable ». La détection lit le source, et
  couvre donc l'usage réel, à l'intérieur des fonctions, que la validation du
  moteur ne voit pas (elle n'exécute que le premier niveau).

### Préview : le thème de la mini-app se choisit

- **La mini-app était rendue en sombre, sans alternative.** La préview appliquait
  son propre `ThemeData.dark` à tout, y compris à l'app rendue : impossible de
  vérifier l'aspect clair, alors que les composants se thématisent sur ce
  `colorScheme` et que la variable `theme` de KromScript en dérive. La mini-app a
  désormais son thème propre, **clair par défaut**, indépendant du chrome de
  l'outil — qui reste sombre, c'est un outil de dev.
- **Bascule clair/sombre** dans le panneau device, et paramètre d'URL
  `?theme=dark` pour le mode `view=device`, où il n'y a pas de chrome (extension
  VSCode, captures automatisées).

### Corrections

- **`requires` et `minSdk` étaient supprimés du manifeste compilé.** Toute la
  garde de compatibilité du SDK reposait dessus : sans eux dans la sortie, le
  runtime ne pouvait ni refuser proprement une mini-app dont l'hôte n'avait pas
  branché la lib, ni lui accorder le pack déclaré. Les composants restaient
  simplement introuvables à l'exécution.
- **`krom dev` prévient quand un `web_build/` sur disque masque la préview
  embarquée** et en diffère. La comparaison porte sur le **contenu** de
  `main.dart.js`, pas sur `.last_build_id` : ce marqueur est un hash de
  configuration, identique entre deux builds du même projet à des semaines
  d'écart — s'y fier laissait passer précisément le cas à détecter. Cette précédence est voulue pour qui développe la
  préview, mais un dossier oublié sert silencieusement une version périmée — et
  le symptôme est déroutant : un composant pourtant embarqué s'affiche en
  placeholder, ou une syntaxe pourtant supportée est refusée.

## 0.2.0

### Templates `krom init`

- **3 nouveaux templates** : `form` (champs + Select + Switch + résumé réactif + envoi), `dashboard` (cartes de stats + BarChart + Gauge) et `onboarding` (carrousel PageView + points + bouton).
- **Templates existants améliorés** : `default` entièrement **thématisé** (suit le thème clair/sombre de l'hôte) et débarrassé du champ `utils` déprécié du manifeste ; `tabbed` gagne des libellés d'onglets + une carte solde ; `list-detail` gagne une AppBar.
- Tous les templates sont vérifiés au rendu sur le preview Galaxy S24 et bundlés par la CI (`init_templates_test.dart`).

### Preview

- **Preview embarqué régénéré** (`preview_assets.g.dart`) contre `krom_script 1.0.1` : le runtime du preview supporte désormais l'**opérateur ternaire `? :`** (et le reste de la syntaxe 1.0).

## 0.1.1

- Dépendance `krom_script` résolue depuis **pub.dev** (au lieu du dépôt git krom-lang) — la CI n'a plus besoin d'accéder au repo pour construire les binaires.

## 0.1.0

- Distribution binaire multi-OS + installeur `curl | sh`.
- Initial version.
