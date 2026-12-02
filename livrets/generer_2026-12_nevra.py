#!/usr/bin/env python3
"""Génère le livret du mois 2 (décembre 2026) de Nevra en HTML A4.

Usage : python3 generer_2026-12_nevra.py  -> écrit 2026-12_Nevra_mois2.html
Le PDF est ensuite produit par rendre_pdf.cjs (Chromium / Playwright).
Les transcriptions phonétiques reprennent exactement celles des livrets de novembre.
"""
import re
from pathlib import Path

ACCENT = "#A8502E"      # couleur d'accent de Nevra (terre cuite)
TINT = "#F6EAE4"        # même teinte, très claire
OUT = Path(__file__).with_name("2026-12_Nevra_mois2.html")


# ---------------------------------------------------------------- helpers
def tr(word, phon, fr=None):
    """Mot turc + phonétique (+ sens)."""
    s = f'<b class="tk">{word}</b> <span class="ph">« {phon} »</span>'
    return s + (f" = {fr}" if fr else "")


def bigletter(l, note=""):
    """Grande lettre creuse à suivre du doigt puis au crayon."""
    return (f'<div class="bigl"><span>{l}</span><p class="mini">Suis la lettre avec le doigt, '
            f'puis avec un crayon.{note}</p></div>')


def draw(label, h=18):
    return f'<div class="drawbox" style="height:{h}mm"><span>Dessine : <b>{label}</b></span></div>'


def row(*parts):
    return '<div class="wsrow">' + "".join(parts) + "</div>"


SHAPES = ('<div class="shapes"><div><svg viewBox="0 0 40 40"><circle cx="20" cy="20" r="17" fill="none" '
          'stroke="#999" stroke-width="1" stroke-dasharray="3 2"/></svg><span>daire</span></div>'
          '<div><svg viewBox="0 0 40 40"><rect x="4" y="4" width="32" height="32" fill="none" stroke="#999" '
          'stroke-width="1" stroke-dasharray="3 2"/></svg><span>kare</span></div></div>')

# Drapeau à colorier (même dessin que dans le livret de Neyla)
FLAG = (
    '<div class="wsrow"><svg class="flag" viewBox="0 0 120 80" xmlns="http://www.w3.org/2000/svg">'
    '<rect x="1" y="1" width="118" height="78" fill="none" stroke="#333" stroke-width="1"/>'
    '<path d="M56.9,29.3 A20,20 0 1,0 56.9,50.7 A16,16 0 1,1 56.9,29.3 Z" fill="none" stroke="#333" stroke-width="1"/>'
    '<polygon points="57.5,40.0 63.9,37.8 64.1,31.0 68.2,36.4 74.7,34.4 70.8,40.0 74.7,45.6 68.2,43.6 64.1,49.0 63.9,42.2" '
    'fill="none" stroke="#333" stroke-width="1"/></svg><div></div></div>'
)

HOURGLASS = ('<svg class="hg" viewBox="0 0 12 16"><path d="M1 1h10M1 15h10M2 1c0 5 8 5 8 7s-8 2-8 7M10 1c0 5-8 5-8 7s8 2 8 7" '
             f'fill="none" stroke="{ACCENT}" stroke-width="1.3"/></svg>')



# ---------------------------------------------------------------- séquences
# code, jour, titre, durée, matériel, accroche, consigne (1 phrase), étapes, espace, version 3 min, mouvement, à deux (★)
FETE = " <i>(jour de fête : à décaler si besoin)</i>"
W = {}

W[1] = dict(
    titre="Pamuk nerede ?", sous="Où est Pamuk ?", dates="lundi 7 → dimanche 13 décembre",
    lettre="B · T", nombres="1 à 15, le dé", mdp="Burada !",
    seq=[
        ("1·1", "Lun 7", "Pamuk se cache", "5 min", "une peluche chat (Pamuk)",
         "Pamuk le chat arrive : il ne parle que turc et adore se cacher !",
         "« Cherche Pamuk et crie Burada ! quand tu le trouves. »",
         ["Papa cache Pamuk et demande " + tr("Pamuk nerede ?", "pa-mouk nè-rè-dè", "où est Pamuk ?"),
          "Nevra cherche ; quand elle le trouve : " + tr("Burada !", "bou-ra-da", "ici !") + "."],
         "", "Une seule cachette, bien visible.", True, True),
        ("1·2", "Mar 8", "B comme balon", "10 min", "un ballon (option), crayon",
         "Pamuk gonfle un ballon… et il éclate : b !",
         "« Fais éclater le son [b] avec tes lèvres. »",
         ["B se dit [b] : " + tr("balon", "ba-lonn", "ballon") + ". Gonfler les joues, puis « b ! ».",
          "Syllabes « ba », « bo » en tapant dans les mains, puis suivre le B avec le doigt."],
         bigletter("B"), "Mimer le ballon qui éclate en disant « balon ».", False, False),
        ("1·3", "Mer 9", "Le dé des sauts", "5 min", "un dé",
         "Le dé magique décide combien de sauts !",
         "« Lance le dé, compte les points en turc, puis saute autant de fois. »",
         ["Nevra lance le dé et compte les points : bir… altı.",
          "Elle saute autant de fois. Puis c'est le tour de papa."],
         "", "Un seul lancer.", True, True),
        ("1·4", "Jeu 10", "T comme top", "5 min", "une balle, crayon",
         "Toc, toc ! Qui frappe à la porte ? C'est le T !",
         "« Frappe à la porte en disant t-t-t, puis dis top. »",
         ["T se dit [t] : " + tr("top", "top", "balle") + ". Syllabes « ta », « ti ».",
          "Suivre le T avec le doigt, puis faire rouler la balle vers papa."],
         bigletter("T"), "Frapper 3 fois en disant « t-t-t ».", False, False),
        ("1·5", "Ven 11", "Les chaussettes de Pamuk", "5 min", "chaussettes ou objets de 5 couleurs",
         "Pamuk a semé ses chaussettes de couleur partout !",
         "« Rapporte la chaussette de la couleur que je dis. »",
         ["Nouvelles couleurs : " + tr("turuncu", "tou-roun-djou", "orange") + " · "
          + tr("pembe", "pèmm-bè", "rose") + ". Et on revoit kırmızı, mavi, sarı.",
          "Papa dit une couleur, Nevra court rapporter la bonne chaussette."],
         "", "Une seule chaussette.", True, True),
        ("1·6", "Sam 12", "La bataille des nombres", "10 min", "20 petits cartons numérotés de 1 à 10 (2 fois)",
         "Un vrai jeu de cartes, comme les grands !",
         "« Retourne ta carte et dis ton nombre en turc. »",
         ["Chacun retourne une carte et dit son nombre en turc.",
          "Le plus grand nombre gagne les 2 cartes. Celui qui a le plus de cartes à la fin a gagné."],
         "", "3 tours seulement.", False, True),
        ("1·7", "Sam 12", "Le parcours du chat", "10 min", "un coussin, une chaise, 2 feuilles B et T",
         "Pamuk veut faire un parcours de chat très sportif !",
         "« Fais le parcours en disant le mot de chaque étape. »",
         ["Coussin : zıpla ! Chaise : otur ! Feuille B ou T : dire le son.",
          "Refaire le parcours un peu plus vite à chaque fois."],
         "", "Une seule étape : le coussin.", True, False),
        ("1·8", "Dim 13", "Pamuk diyor ki", "10 min", "Pamuk",
         "Le jeu de « Jacques a dit », version turque !",
         "« Obéis seulement si j'ai dit Pamuk diyor ki avant. »",
         [tr("Pamuk diyor ki", "pa-mouk di-yor ki", "Pamuk dit") + " : zıpla ! → on saute. Juste « zıpla ! » → on ne bouge pas.",
          "Ordres : zıpla, dur, otur, kalk. Papa commence lentement."],
         "", "Sans piège : on obéit à chaque ordre.", True, True),
        ("1·9", "Dim 13", "Mon seuil de décembre", "10 min", "jetons, bocal, page « Tableau de jetons »",
         "Nouveau mois, nouveau seuil !",
         "« Choisis ton seuil : combien de jetons pour une surprise ce mois-ci ? »",
         ["Recompter la réserve de novembre ensemble, en turc.",
          "Nevra garde ou change son seuil ; papa l'écrit dans « Mon seuil du mois »."],
         "", "Nevra dit son nombre ; papa l'écrit.", False, False),
    ])

W[2] = dict(
    titre="Kış", sous="L'hiver", dates="lundi 14 → dimanche 20 décembre",
    lettre="K · D", nombres="16 à 20", mdp="Soğuk !",
    seq=[
        ("2·1", "Lun 14", "Brrr, soğuk !", "5 min", "aucun",
         "Pamuk rentre du jardin : brrr, il a très froid !",
         "« Quand je dis soğuk, tremble ; quand je dis sıcak, souffle comme s'il faisait très chaud. »",
         [tr("soğuk", "so-ouk", "froid") + " (le ğ est muet) · " + tr("sıcak", "seu-djak", "chaud"),
          "Papa alterne de plus en plus vite. Puis Nevra devient la cheffe."],
         "", "soğuk une fois, sıcak une fois.", True, True),
        ("2·2", "Mar 15", "K comme kedi", "10 min", "Pamuk, crayon",
         "Pamuk est un " + "kedi" + " : il veut sa lettre à lui !",
         "« Fais le chat et dis [k], comme une petite toux. »",
         ["K se dit [k] : " + tr("kedi", "kè-di", "chat") + ". Syllabes « ka », « ke ».",
          "Suivre le K avec le doigt, puis Pamuk fait miaou s'il est content."],
         bigletter("K"), "Faire miaou en disant « kedi ».", False, False),
        ("2·3", "Mer 16", "J'habille Pamuk", "5 min", "un bonnet, une écharpe, des gants, un manteau",
         "Pamuk veut sortir dans la neige : il faut l'habiller !",
         "« Va chercher le vêtement que je dis. »",
         [tr("şapka", "chap-ka", "bonnet") + " · " + tr("atkı", "at-keu", "écharpe") + " · "
          + tr("eldiven", "èl-di-vènn", "gants") + " · " + tr("mont", "monnt", "manteau"),
          "Nevra court chercher le vêtement et le met à Pamuk (ou sur elle !)."],
         "", "Un seul vêtement : şapka.", True, False),
        ("2·4", "Jeu 17", "D comme dondurma", "10 min", "crayon",
         "Une glace en plein hiver ? Pamuk dit oui !",
         "« Dis [d] en tapant ta langue derrière tes dents. »",
         ["D se dit [d] : " + tr("dondurma", "donn-dour-ma", "glace") + ". Syllabes « da », « do ».",
          "Suivre le D avec le doigt, puis faire semblant de lécher une glace."],
         bigletter("D"), "Mimer la glace en disant « dondurma ».", False, False),
        ("2·5", "Ven 18", "Bataille de boules de neige", "5 min", "10 boules de papier, un panier",
         "Il neige dans le salon : " + "kar" + " !",
         "« Lance une boule de neige dans le panier en disant le nombre. »",
         [tr("kar", "kar", "neige") + ". Chaque boule lancée = un nombre : bir, iki, üç…",
          "À la fin, compter les boules tombées dans le panier : Kaç ?"],
         "", "3 boules seulement.", True, True),
        ("2·6", "Sam 19", "Le loto de l'hiver", "10 min", "4 jetons, crayons",
         "Un vrai loto, avec Pamuk qui tire les mots !",
         "« Quand j'appelle un mot, pose un jeton sur le bon dessin. »",
         ["Nevra dessine vite les 4 images dans les cases (ou papa les dessine).",
          "Papa appelle şapka, atkı, eldiven ou kar : Nevra pose un jeton. Loto quand tout est couvert !"],
         '<div class="loto">' + "".join(f'<div><span>{w}</span></div>' for w in ["şapka", "atkı", "eldiven", "kar"]) + "</div>",
         "2 cases seulement.", False, False),
        ("2·7", "Sam 19", "Les pas du pingouin", "10 min", "aucun",
         "Pamuk a un ami pingouin qui compte en turc !",
         "« Fais des pas de pingouin en comptant jusqu'à yirmi. »",
         ["Compter jusqu'à on beş en marchant comme un pingouin.",
          "Nouveau : on altı, on yedi, on sekiz, on dokuz, " + tr("yirmi", "yir-mi", "20") + ". Papa aide."],
         "", "10 pas de pingouin.", True, True),
        ("2·8", "Dim 20", "Le bonhomme de neige", "10 min", "crayons noir et orange",
         "Pamuk veut un bonhomme de neige avec un bonnet !",
         "« Colorie le bonnet en siyah et l'écharpe en turuncu. »",
         [tr("siyah", "si-yah", "noir") + " · turuncu = orange · beyaz = blanc (la neige).",
          "Compter les boutons du bonhomme : Kaç ?"],
         draw("un bonhomme de neige avec un şapka", 24), "Colorier seulement le bonnet.", False, False),
        ("2·9", "Dim 20", "Pamuk diyor ki : l'hiver", "10 min", "Pamuk",
         "Pamuk dit… de s'habiller très vite !",
         "« Mime le vêtement seulement si j'ai dit Pamuk diyor ki avant. »",
         ["« Pamuk diyor ki : şapka ! » → mimer le bonnet. Même jeu avec atkı, eldiven, mont.",
          "Ajouter soğuk (trembler) et zıpla. Puis Nevra est Pamuk et donne les ordres."],
         "", "Sans piège : mimer chaque vêtement.", True, True),
    ])

W[3] = dict(
    titre="Vücudum", sous="Mon corps", dates="lundi 21 → dimanche 27 décembre",
    lettre="S · Ş", nombres="artı (plus) avec les doigts", mdp="Ayak",
    seq=[
        ("3·1", "Lun 21", "La chanson du corps", "5 min", "aucun",
         "Pamuk a inventé une chanson qui fait bouger !",
         "« Touche la partie du corps en chantant avec moi. »",
         [tr("baş", "bach", "tête") + " · " + tr("omuz", "o-mouz", "épaule") + " · "
          + tr("diz", "diz", "genou") + " · " + tr("ayak", "a-yak", "pied"),
          "Chanter « baş, omuz, diz, ayak » sur l'air de « Tête, épaules, genoux, pieds », lentement puis vite."],
         "", "Seulement baş et ayak.", True, True),
        ("3·2", "Mar 22", "S comme su", "10 min", "un verre d'eau, crayon",
         "Un serpent a soif : sss… il boit de l'eau !",
         "« Fais le serpent avec un long sss, puis dis su. »",
         ["S se dit toujours [ss] : " + tr("su", "sou", "eau") + ". Syllabes « sa », « su » (su = « sou » !).",
          "Suivre le S avec le doigt, comme un serpent, puis boire une gorgée d'eau."],
         bigletter("S"), "Faire le serpent sss et boire.", False, False),
        ("3·3", "Mer 23", "Le visage de Pamuk", "5 min", "Pamuk",
         "Pamuk a mal partout… sauf au nez !",
         "« Touche vite la partie du visage que je dis. »",
         [tr("göz", "gueuz", "œil") + " · " + tr("burun", "bou-roun", "nez") + " · "
          + tr("ağız", "a-euz", "bouche") + " (ğ muet) · " + tr("kulak", "kou-lak", "oreille"),
          "Après chaque bonne réponse, un saut. Piège : papa touche son nez en disant kulak !"],
         "", "göz et burun seulement.", True, True),
        ("3·4", "Jeu 24", "Ş, la lettre à petite queue", "10 min", "un bonnet, crayon",
         "Le S met une petite queue en dessous : il devient Ş !" + FETE,
         "« Dis chhh comme pour demander le silence, puis şapka. »",
         ["Ş se dit [ch] : " + tr("şapka", "chap-ka", "bonnet") + ". C'est la première lettre qui n'existe pas en français !",
          "Syllabes « şa », « şi ». Suivre le Ş avec le doigt, sans oublier la petite queue."],
         bigletter("Ş"), "Mettre le bonnet en disant « şapka ».", False, False),
        ("3·5", "Ven 25", "Pamuk diyor ki : le corps", "5 min", "Pamuk",
         "Pamuk a mis sa tenue de fête et veut jouer !" + FETE,
         "« Touche la partie du corps seulement si j'ai dit Pamuk diyor ki avant. »",
         ["« Pamuk diyor ki : baş ! » → main sur la tête. Même jeu avec omuz, diz, ayak, burun.",
          "Puis Nevra est Pamuk et donne les ordres."],
         "", "Sans piège : toucher chaque partie.", True, True),
        ("3·6", "Sam 26", "Le portrait de Pamuk", "10 min", "crayons",
         "Pamuk veut son portrait… dessiné par Nevra !",
         "« Dessine ce que je dis : iki göz ! »",
         ["Papa dicte : iki göz, bir burun, bir ağız, iki kulak.",
          "Compter ensemble tout ce qu'elle a dessiné : Kaç ?"],
         draw("le visage de Pamuk", 26), "Dessiner iki göz et bir burun.", False, False),
        ("3·7", "Sam 26", "Le Twister de Pamuk", "10 min", "4 feuilles de couleur au sol",
         "Pamuk joue au Twister… et il tombe tout le temps !",
         "« Pose la partie du corps sur la couleur que je dis. »",
         [tr("el", "èl", "main") + " · ayak · et les couleurs (kırmızı, mavi, sarı, yeşil).",
          "Papa dit « el kırmızı » : la main sur le rouge. « ayak mavi » : le pied sur le bleu."],
         "", "2 feuilles seulement.", True, False),
        ("3·8", "Dim 27", "Les sauts magiques", "10 min", "aucun",
         "Pamuk fait de la magie avec les nombres !",
         "« Fais les sauts que je dis, puis dis combien tu en as fait en tout. »",
         [tr("artı", "ar-teu", "plus") + " : « iki artı bir » = 2 sauts, puis 1 saut… üç en tout !",
          "Commencer avec de petits nombres (jusqu'à beş). Montrer aussi avec les doigts."],
         "", "« bir artı bir » seulement.", True, False),
        ("3·9", "Dim 27", "L'hymne, vers 2", "10 min", "page de l'hymne",
         "Un nouveau morceau pour la plus grande des chansons !",
         "« Debout, répète deux mots après moi. »",
         ["Redire le vers 1 (ou seulement « Korkma ! »), debout, en silence.",
          "Papa dit le vers 2 en 4 petits morceaux (page de l'hymne) ; Nevra répète chaque morceau."],
         "", "Dire seulement « ocak » à la fin du vers.", False, False),
    ])

W[4] = dict(
    titre="Mutlu yıllar !", sous="Bonne année !", dates="lundi 28 décembre → dimanche 3 janvier",
    lettre="révision des 14 lettres", nombres="1 à 20", mdp="Mutlu yıllar",
    seq=[
        ("4·1", "Lun 28", "La chasse au trésor des lettres", "5 min", "6 feuilles B, T, K, D, S, Ş",
         "Pamuk a caché 6 lettres dans la maison !",
         "« Trouve une lettre et dis son son. »",
         ["Papa cache les 6 feuilles. Nevra en trouve une et dit le son, puis un mot (balon, top…).",
          "Toutes trouvées ? Elle crie « Burada ! » et Pamuk fait la fête."],
         "", "2 lettres seulement.", True, True),
        ("4·2", "Mar 29", "Le memory des lettres", "10 min", "12 petits cartons",
         "Un memory spécial, fabriqué par Nevra !",
         "« Retourne 2 cartes : si la lettre va avec le dessin, tu gagnes la paire. »",
         ["Préparer 6 cartes-lettres (B, T, K, D, S, Ş) et 6 cartes-dessins (balon, top, kedi, dondurma, su, şapka).",
          "Pour garder une paire, Nevra dit le son et le mot."],
         "", "3 paires seulement.", False, True),
        ("4·3", "Mer 30", "Le compte à rebours", "5 min", "aucun",
         "Pamuk prépare la fête du Nouvel An !",
         "« Compte à l'envers avec moi, puis saute comme un feu d'artifice ! »",
         ["Accroupis : on, dokuz, sekiz… bir !",
          "Grand saut en criant " + tr("Mutlu yıllar !", "mout-lou yeul-lar", "bonne année !") + "."],
         "", "beş, dört, üç, iki, bir, et saut.", True, True),
        ("4·4", "Jeu 31", "Le sac mystère géant", "10 min", "sac, şapka, eldiven, top, balon, Pamuk",
         "Le sac de Pamuk est plein de choses du mois !" + FETE,
         "« Touche sans regarder et réponds avec Bu… »",
         ["Papa demande « Bu ne ? ». Nevra répond « Bu şapka. », « Bu top. »…",
          "On sort l'objet pour vérifier. Puis Nevra remplit le sac pour papa."],
         "", "Un seul objet dans le sac.", False, False),
        ("4·5", "Ven 1er", "Le grand Pamuk diyor ki", "5 min", "Pamuk",
         "Premier jour de l'année : Pamuk mélange tout !" + FETE,
         "« Obéis seulement si j'ai dit Pamuk diyor ki avant. »",
         ["Tout mélangé : zıpla, otur, baş, ayak, şapka, soğuk…",
          "Puis Nevra est Pamuk et donne les ordres à papa."],
         "", "Sans piège, 3 ordres.", True, True),
        ("4·6", "Sam 2", "La boutique de Pamuk", "10 min", "4 petits jouets, étiquettes de prix (1 à 5), jetons",
         "Pamuk ouvre une boutique : tout se paie en jetons !",
         "« Choisis un des deux jouets et paie le bon nombre de jetons. »",
         ["Papa propose 2 jouets (par exemple 2 et 4 jetons). Nevra choisit et paie en comptant en turc.",
          "C'est un jeu : les jouets restent à la maison et les jetons retournent dans le bocal."],
         "", "Un seul achat.", False, False),
        ("4·7", "Sam 2", "Le parcours des 14 lettres", "10 min", "14 feuilles A E M O İ N U L B T K D S Ş",
         "Pamuk a mis toutes ses lettres par terre !",
         "« Saute sur la lettre du son que je dis. »",
         ["Poser 4 feuilles à la fois, puis les changer.",
          "Pièges : [ou] = U, [ch] = Ş, [ss] = S."],
         "", "2 lettres seulement : A et B.", True, False),
        ("4·8", "Dim 3", "La bataille jusqu'à yirmi", "10 min", "cartons numérotés de 1 à 20",
         "La revanche de la bataille de cartes !",
         "« Retourne ta carte et dis ton nombre en turc. »",
         ["Même jeu que la séquence 1·6, avec des cartes jusqu'à 20 (papa aide après on beş).",
          "Bonus : lancer 2 dés et dire « … artı … »."],
         "", "Cartes de 1 à 10, 3 tours.", False, True),
        ("4·9", "Dim 3", "Mon spectacle de l'hiver", "10 min", "Pamuk (téléphone en option)",
         "Pamuk est le présentateur du grand spectacle de Nevra !",
         "« Montre-nous ce que tu sais faire en turc ! »",
         ["Nevra chante la chanson du corps, habille Pamuk, compte et joue à Pamuk diyor ki.",
          "Tout le monde applaudit. Papa coche ce qu'elle a fait, sans note ni comparaison."],
         '<div class="bilan">' + "".join(f'<div><i class="cb"></i>{t}</div>' for t in [
             "Je dis « Pamuk nerede ? » / « Burada ! »", "Je nomme 4 vêtements",
             "Je chante la chanson du corps", "Je compte jusqu'à yirmi (avec aide)",
             "Je reconnais B, T, K, D, S, Ş", "Je dis « Mutlu yıllar ! »"]) + "</div>",
         "Seulement la chanson du corps.", True, True),
    ])

# ---------------------------------------------------------------- tours suivants
MORE = {
    "1·1": ("Nevra cache Pamuk, papa cherche (et se trompe exprès)", "cacher Pamuk et la balle : « Top nerede ? »"),
    "1·2": ("papa dit balon, araba ou baba : Nevra lève les bras quand elle entend [b]", "dessiner un ballon avec un B dedans"),
    "1·3": ("lancer 2 dés et compter tous les points", "papa lance, Nevra fait autant de pas de géant"),
    "1·4": ("papa dit top ou balon : Nevra montre T ou B", "chercher des T sur les boîtes de la cuisine"),
    "1·5": ("course contre le sablier : toutes les chaussettes avant la fin !", "Nevra dit la couleur, papa court"),
    "1·6": ("le plus petit nombre gagne", "avec 2 cartes chacun : on additionne avec les doigts"),
    "1·7": ("battre son record de vitesse", "Nevra invente une nouvelle étape"),
    "1·8": ("papa va plus vite", "Nevra est Pamuk et piège papa"),
    "1·9": ("ranger les jetons en tas de 5 et compter les tas", "dessiner la récompense dans le catalogue"),
    "2·1": ("statues : soğuk = statue de glace, on ne bouge plus", "Nevra dit le mot, papa fait le geste"),
    "2·2": ("papa dit kedi ou top : Nevra montre K ou T", "former un K avec 3 crayons"),
    "2·3": ("course contre le sablier : habiller Pamuk en entier", "papa met le bonnet aux pieds : Nevra corrige"),
    "2·4": ("papa dit dondurma ou kedi : Nevra montre D ou K", "dessiner une glace avec un D"),
    "2·5": ("se mettre plus loin du panier", "papa lance, Nevra compte"),
    "2·6": ("Nevra appelle les mots, papa pose les jetons", "papa appelle en chuchotant"),
    "2·7": ("pas de géant jusqu'à yirmi", "compter à l'envers de on à bir, à reculons"),
    "2·8": ("Nevra dit la couleur de chaque partie à papa", "dessiner un deuxième bonhomme pour Pamuk"),
    "2·9": ("papa va plus vite", "Nevra est Pamuk et piège papa"),
    "3·1": ("chanter sans dire un mot (on le dit dans sa tête)", "chanter très vite"),
    "3·2": ("papa dit su ou dondurma : Nevra montre S ou D", "tracer un S-serpent dans l'air"),
    "3·3": ("Nevra donne l'ordre, papa touche (et se trompe)", "toucher le visage de Pamuk"),
    "3·4": ("papa montre S ou Ş : Nevra dit [ss] ou [ch]", "chercher un Ş caché dans la pièce"),
    "3·5": ("papa va plus vite", "Nevra est Pamuk et piège papa"),
    "3·6": ("Nevra dicte, papa dessine (et se trompe)", "dessiner le visage de papa"),
    "3·7": ("2 ordres de suite", "Nevra donne les ordres à papa"),
    "3·8": ("Nevra donne le calcul, papa saute", "même jeu avec des tapes dans les mains"),
    "3·9": ("redire les morceaux en chuchotant, puis à voix normale", "papa dit un morceau, Nevra dit le suivant si elle s'en souvient"),
    "4·1": ("cacher les 8 lettres de novembre", "Nevra cache, papa cherche"),
    "4·2": ("ajouter les lettres de novembre", "jouer contre Pamuk (papa joue pour lui)"),
    "4·3": ("compte à rebours depuis on beş", "chuchoter, puis crier « Mutlu yıllar ! »"),
    "4·4": ("2 objets dans le sac", "Nevra remplit le sac pour papa"),
    "4·5": ("papa va plus vite", "Nevra est Pamuk et piège papa"),
    "4·6": ("Nevra est la marchande, papa paie (et se trompe en comptant)",
            "garder 2 jetons dans la kumbara : qu'est-ce qu'on pourra acheter plus tard ?"),
    "4·7": ("sauter à cloche-pied sur les voyelles", "Nevra dit le son, papa saute"),
    "4·8": ("le plus petit nombre gagne", "lancer 2 dés : qui fait le plus ?"),
    "4·9": ("refaire le spectacle pour maman ou une autre personne", "Nevra choisit son jeu préféré du mois"),
}


# ---------------------------------------------------------------- rendu des cartes
def dot(t):
    """Termine une phrase par un point, sauf si elle finit déjà par ? ou !."""
    return t if t.endswith(("?", "!")) else t + "."


def card(s):
    code, day, title, dur, mat, hook, cons, steps, ws, v3, mov, duo = s
    kind = '<span class="kind mov">Mouvement</span>' if mov else '<span class="kind calm">Calme</span>'
    duo_tag = '<span class="duo">★ possible avec Neyla</span>' if duo else ""
    side = ws.startswith('<div class="bigl"')
    side_html = f'<div class="side">{ws}</div>' if side else ""
    ws = "" if side else ws
    return f'''
<div class="card">
  <div class="chead"><span class="code">{code}</span><span class="ctitle">{title}</span>{kind}
    <span class="cmeta">{HOURGLASS} {day} · {dur}</span><span class="done"><i class="cb"></i>Réalisée <i class="cb"></i>Jeton</span></div>
  <div class="hook"><b>Accroche</b> {hook}</div>
  <div class="cline"><span class="lbl">Matériel</span> {mat} {duo_tag}</div>
  <div class="cons"><span class="lbl">Consigne</span> {cons}</div>
  {side_html}<ol class="steps">{"".join(f"<li>{x}</li>" for x in steps)}</ol>
  {f'<div class="ws">{ws}</div>' if ws else ""}
  <div class="more"><b>Tour 2</b> {dot(MORE[code][0])} &nbsp;<b>Tour 3</b> {dot(MORE[code][1])}</div>
  <div class="v3"><b>Version 3 min</b> (si elle sature) : {v3}</div>
</div>'''


PAGE_NO = [0]


def page(content, section, cls=""):
    PAGE_NO[0] += 1
    return f'''
<section class="page {cls}">
  <header class="ph-head"><span><b>Nevra</b> · Mois 2 · Aralık / Décembre 2026</span><span>{section}</span></header>
  <div class="body">{content}</div>
  <footer class="ph-foot">{PAGE_NO[0]}</footer>
</section>'''


pages = []

# 1. Couverture
pages.append(f'''
<section class="page cover">
  <div class="cv-top">Livret mensuel de turc · Mois 2</div>
  <div class="cv-month"><span>Aralık</span><small>Décembre 2026</small></div>
  <div class="cv-name">Nevra Sevim</div>
  <div class="cv-letters">{"".join(f"<span>{l}</span>" for l in "B T K D S Ş".split())}</div>
  <div class="cv-theme"><small>Thème du mois</small>Pamuk et l'hiver<br><span>Jouer, se cacher, s'habiller et bouger en turc</span></div>
  <div class="cv-goals"><h3>Mes 3 objectifs</h3><ol>
    <li>Nommer les vêtements d'hiver et les parties du corps en turc.</li>
    <li>Reconnaître 6 nouvelles lettres (B, T, K, D, S, Ş), dont ma première lettre turque : Ş.</li>
    <li>Compter jusqu'à 20 et faire mes premiers « artı » (plus) avec les doigts.</li></ol></div>
  <div class="cv-time"><b>Durée :</b> 5 soirs de 5 à 10 min + 4 séquences de 10 min le week-end (2 le samedi, 2 le dimanche),
  soit <b>environ 1 h 15 à 1 h 30 par semaine</b>.</div>
  <div class="cv-foot">Ce livret appartient à : <b>Nevra</b> &nbsp;·&nbsp; 4 semaines · 36 séquences · avec Pamuk le chat</div>
</section>''')
PAGE_NO[0] += 1


# 2–3. Programme
def week_table(n):
    w = W[n]
    rows = ""
    for s in w["seq"]:
        code, day, title, dur = s[0], s[1], s[2], s[3]
        mov, duo = s[-2], s[-1]
        rows += (f'<tr><td class="d">{day}</td><td class="c">{code}</td><td>{title}{" <span class=star>★</span>" if duo else ""}</td>'
                 f'<td class="m">{"Mouvement" if mov else "Calme"}</td><td class="t">{dur}</td><td class="k"><i class="cb"></i></td></tr>')
    return f'''
<div class="week">
  <div class="whead"><span class="wnum">Semaine {n}</span><span class="wtitle">{w["titre"]}</span><span class="wsub">{w["sous"]}</span></div>
  <div class="winfo"><span>{w["dates"]}</span><span>Lettres : <b>{w["lettre"]}</b></span><span>Nombres : <b>{w["nombres"]}</b></span>
    <span>Mot de passe : <b class="acc">{w["mdp"]}</b></span></div>
  <table class="prog"><thead><tr><th>Jour</th><th>N°</th><th>Séquence</th><th>Type</th><th>Durée</th><th>Fait</th></tr></thead>
  <tbody>{rows}</tbody></table>
</div>'''


intro = '''<div class="note">
<b>Rythme :</b> 1 séquence de 5 à 10 min les soirs de semaine ; 2 séquences de 10 min le samedi et 2 séquences de 10 min
le dimanche, avec 2 min de mouvement entre les deux. Un tour de jeu dure environ 2 min : on enchaîne les tours 2 et 3 de la carte.
<b>Du 1er au 6 décembre :</b> on rejoue les jeux préférés de novembre et on présente Pamuk.
<b>Fêtes :</b> les 24, 25, 31 décembre et 1er janvier, les séquences peuvent être décalées ; une séquence décalée n'enlève rien.
★ = possible avec Neyla.</div>'''
pages.append(page("<h1>Programme du mois</h1>" + intro + week_table(1) + week_table(2), "Programme hebdomadaire"))
pages.append(page(week_table(3) + week_table(4), "Programme hebdomadaire"))

# 4. Plateau du mois (1 case par séquence, cases surprises)
SURPRISES = {5: "Papa parle comme un robot", 11: "Séance sous une cabane", 17: "Nevra choisit le tour",
             23: "Pamuk fait une bêtise", 29: "Séance à la lampe de poche", 35: "Papa chante tout"}
order = []
for r in range(6):
    rowc = list(range(r * 6 + 1, r * 6 + 7))
    order += rowc if r % 2 == 0 else rowc[::-1]
cells = "".join(
    f'<div class="pc{" sur" if n in SURPRISES else ""}"><b>{n}</b>{"<span>★ " + SURPRISES[n] + "</span>" if n in SURPRISES else ""}</div>'
    for n in order)
pages.append(page(f'''<h1>Le chemin de Pamuk</h1>
<p class="lead">À chaque séquence faite, Nevra avance son pion (ou colorie) d'une case et dit le nombre en turc, avec l'aide de papa
après on beş. Sur une case ★, la séquence suivante se fait avec la surprise indiquée. Ce plateau s'ajoute aux jetons, il ne les remplace pas.</p>
<div class="plateau">{cells}</div>
<div class="plfoot"><span><b>Départ</b> : case 1</span><span><b>Arrivée</b> : case 36, « Mutlu yıllar ! » <span class="ph">« mout-lou yeul-lar »</span></span></div>''',
                  "Plateau du mois"))

# 5. Les jeux du mois (pour papa)
pages.append(page('''<h1>Les jeux du mois (pour papa)</h1>
<p class="lead">Nevra s'ennuie vite : ces jeux reviennent souvent, avec une petite nouveauté à chaque fois. Les règles tiennent en une phrase.</p>
<div class="games">
<div class="gbox"><h3>Pamuk, la mascotte</h3><p>Une peluche chat (ou n'importe quelle peluche) qui ne parle que turc. Pamuk se cache, a froid,
fait des bêtises et se trompe : c'est Nevra qui le corrige. Papa lui prête une voix drôle.</p></div>
<div class="gbox"><h3>Pamuk diyor ki</h3><p>« Jacques a dit » en turc : on obéit seulement si l'ordre commence par
« Pamuk diyor ki » <span class="ph">« pa-mouk di-yor ki »</span>. Excellent pour l'écoute et pour se retenir de bouger.</p></div>
<div class="gbox"><h3>Le dé magique</h3><p>Un dé décide : combien de sauts, combien de tours, quel jeu (1-2 : sauter, 3-4 : chanter,
5-6 : cache-cache). Le hasard relance l'intérêt.</p></div>
<div class="gbox"><h3>La carte Joker</h3><p>Une carte par séquence. Nevra peut la jouer pour sauter un tour ou choisir le tour suivant.
Elle garde du contrôle, ce qui réduit les refus.</p></div>
<div class="gbox"><h3>Le chrono</h3><p>« Avant la fin du sablier ! » ou « Bats ton record ! ». Battre papa ou son propre temps
motive plus qu'une consigne.</p></div>
<div class="gbox"><h3>Papa se trompe exprès</h3><p>Papa dit « Bu kedi » en montrant une balle : Nevra adore corriger. C'est aussi
une révision sans en avoir l'air.</p></div>
</div>
<h2>Contre l'ennui : 6 astuces</h2>
<ul class="anti">
<li><b>Changer de lieu :</b> sous la table, dans une cabane, dans le couloir.</li>
<li><b>Changer de voix :</b> chuchoter, robot, géant, souris.</li>
<li><b>Inverser les rôles :</b> Nevra devient la maîtresse, la cheffe ou Pamuk.</li>
<li><b>Une surprise :</b> une lampe de poche, un chapeau, une musique.</li>
<li><b>Une nouveauté toutes les 2 minutes :</b> c'est le rôle des tours 2 et 3.</li>
<li><b>S'arrêter avant l'ennui :</b> finir quand elle en redemande, pas quand elle n'en peut plus.</li>
</ul>''', "Les jeux du mois"))

# 6. Imagier
LET = [("B b", "balon", "ba-lonn", "ballon", "comme en français", "semaine 1"),
       ("T t", "top", "top", "balle", "comme en français", "semaine 1"),
       ("K k", "kedi", "kè-di", "chat", "[k] comme « kiwi »", "semaine 2"),
       ("D d", "dondurma", "donn-dour-ma", "glace", "comme en français", "semaine 2"),
       ("S s", "su", "sou", "eau", "toujours [ss]", "semaine 3"),
       ("Ş ş", "şapka", "chap-ka", "bonnet", "[ch] comme « chat »", "semaine 3")]
cells = "".join(f'''<div class="lcell"><div class="lbig">{l}</div><div class="lword"><small>{wk}</small><b>{w}</b>
<span class="ph">« {p} »</span><span>{f}</span><span class="lsound">{s}</span></div><div class="ldraw"></div></div>''' for l, w, p, f, s, wk in LET)
ALPHA = "A B C Ç D E F G Ğ H I İ J K L M N O Ö P R S Ş T U Ü V Y Z".split()
OLD = set("A E M O İ N U L".split())
NEW = set("B T K D S Ş".split())
SPEC = set("Ç Ğ I Ö Ş Ü".split())
strip = "".join(f'<span class="{"on" if a in NEW else ("old" if a in OLD else "")} {"sp" if a in SPEC else ""}">{a}</span>' for a in ALPHA)
pages.append(page(f'''<h1>Mon imagier : mes 6 lettres de décembre</h1>
<p class="lead">Deux lettres par semaine. Nevra dessine le mot-image dans la case. On dit le son avant d'écrire.</p>
<div class="lgrid g3">{cells}</div>
<div class="tipbox"><b>Nouveau :</b> <b>Ş</b> est la première lettre propre au turc. C'est un S avec une petite queue en dessous,
et il se dit [ch]. Rappel : le S turc se dit toujours [ss], et le <b>ğ</b> est muet (soğuk « so-ouk »).</div>
<h2>Mon alphabet turc (29 lettres)</h2>
<div class="alpha">{strip}</div>
<p class="mini"><span class="key on">B</span> lettres de décembre &nbsp; <span class="key old">A</span> lettres de novembre &nbsp;
<span class="key sp">Ç</span> lettres propres au turc : <b>Ç</b> « tch » · <b>Ğ</b> muet · <b>I ı</b> sans point, proche de « eu » ·
<b>Ö</b> « eu » · <b>Ş</b> « ch » · <b>Ü</b> « u » français. Bilan : 14 lettres sur 29.</p>''', "Imagier"))

# 7. Lexique
VOC = [
    ("Jouer avec Pamuk", [("Pamuk nerede ?", "pa-mouk nè-rè-dè", "où est Pamuk ?"), ("Burada !", "bou-ra-da", "ici !"),
                          ("Pamuk diyor ki", "pa-mouk di-yor ki", "Pamuk dit"), ("Mutlu yıllar !", "mout-lou yeul-lar", "bonne année !")]),
    ("L'hiver", [("kış", "keuch", "hiver"), ("kar", "kar", "neige"), ("soğuk", "so-ouk", "froid"), ("sıcak", "seu-djak", "chaud")]),
    ("Les vêtements", [("şapka", "chap-ka", "bonnet, chapeau"), ("atkı", "at-keu", "écharpe"), ("eldiven", "èl-di-vènn", "gants"),
                       ("mont", "monnt", "manteau")]),
    ("Mon corps", [("baş", "bach", "tête"), ("omuz", "o-mouz", "épaule"), ("diz", "diz", "genou"), ("ayak", "a-yak", "pied"),
                   ("el", "èl", "main"), ("göz", "gueuz", "œil"), ("burun", "bou-roun", "nez"), ("ağız", "a-euz", "bouche"),
                   ("kulak", "kou-lak", "oreille")]),
    ("Nouvelles couleurs", [("turuncu", "tou-roun-djou", "orange"), ("pembe", "pèmm-bè", "rose"), ("siyah", "si-yah", "noir")]),
    ("Mots-images", [("balon", "ba-lonn", "ballon"), ("dondurma", "donn-dour-ma", "glace"), ("su", "sou", "eau")]),
    ("Compter", [("artı", "ar-teu", "plus"), ("yirmi", "yir-mi", "vingt")]),
]
voc_html = "".join(f'<div class="vblock"><h3>{t}</h3><table class="voc">' +
                   "".join(f'<tr><td class="tk">{a}</td><td class="ph">« {b} »</td><td>{c}</td></tr>' for a, b, c in items) +
                   "</table></div>" for t, items in VOC)
nums = [("16", "on altı", "onn al-teu"), ("17", "on yedi", "onn yè-di"), ("18", "on sekiz", "onn sè-kiz"),
        ("19", "on dokuz", "onn do-kouz"), ("20", "yirmi", "yir-mi")]
num_html = '<div class="nums n5">' + "".join(f'<div><b>{a}</b><span class="tk">{b}</span><span class="ph">« {c} »</span></div>' for a, b, c in nums) + "</div>"
pages.append(page(f'''<h1>Mes mots de décembre</h1>
<p class="lead">Les mots de novembre restent dans le livret de novembre : on continue à les utiliser dans les jeux.
Pas besoin de tout retenir : un mot répété avec plaisir vaut mieux que dix mots appris de force.</p>
<div class="vcols">{voc_html}</div>
<h2>Les nombres de 16 à 20</h2>{num_html}
<p class="mini">Comme pour 11 à 15 : <b>on</b> + unité. Calcul : <b>iki artı bir</b> = deux plus un. Chanson du corps : paroles inventées pour
ce livret, sur l'air de « Tête, épaules, genoux, pieds ».</p>''', "Lexique"))

# 8–15. Séquences
for n in range(1, 5):
    seqs = W[n]["seq"]
    head = f'<div class="shead"><span class="wnum">Semaine {n}</span> <b>{W[n]["titre"]}</b> · {W[n]["sous"]}</div>'
    pages.append(page(head + '<div class="tag">Les soirs · 5 à 10 min</div>' + "".join(card(s) for s in seqs[:5]),
                      f"Séquences · semaine {n}", "seqpage"))
    pages.append(page(head + '<div class="tag">Le week-end · 2 séquences de 10 min le samedi et 2 séquences de 10 min le dimanche'
                      ' (2 min de mouvement entre les deux)</div>' + "".join(card(s) for s in seqs[5:]),
                      f"Séquences · semaine {n}", "seqpage"))

# 16. Hymne : vers 2 (transcriptions identiques au livret de Neyla)
CHUNKS = [("Sönmeden yurdumun", "seun-mè-dènn your-dou-moun"), ("üstünde tüten", "us-tun-dè tu-tènn"),
          ("en son", "ènn sonn"), ("ocak", "o-djak")]
chunks = "".join(f'<div class="chunk"><small>morceau {i}</small><b>{a}</b><i>« {b} »</i></div>'
                 for i, (a, b) in enumerate(CHUNKS, 1))
pages.append(page(f'''<h1>L'hymne du mois · <span class="tk">İstiklal Marşı</span></h1>
<p class="lead">« La Marche de l'Indépendance », hymne national de la Turquie, écrit par le poète Mehmet Akif Ersoy
et adopté par la Grande Assemblée nationale de Turquie le 12 mars 1921 (date généralement citée, à confirmer sur une source officielle).
Ce mois-ci, pour Nevra : <b>le vers 2</b>, en semaine 3 (séquence 3·9).</p>
<div class="vers old"><div class="vnum">Rappel · vers 1 (novembre)</div>
<div class="vtxt small">Korkma, sönmez bu şafaklarda yüzen al sancak;</div>
<div class="vph">« Kork-ma, seun-mèz bou cha-fak-lar-da yu-zènn al sann-djak »</div></div>
<div class="vers"><div class="vnum">Vers 2 · nouveau</div>
<div class="vtxt">Sönmeden yurdumun üstünde tüten en son ocak.</div>
<div class="vph">« Seun-mè-dènn your-dou-moun us-tun-dè tu-tènn ènn sonn o-djak »</div></div>
<h2>Par petits morceaux (2 mots à la fois)</h2>
<div class="chunks">{chunks}</div>
<div class="short"><b>Version très courte :</b> dire seulement le dernier mot, <span class="tk">ocak</span> <span class="ph">« o-djak »</span>,
quand papa dit le vers. C'est déjà très bien.</div>
<div class="sens"><h3>Ce que ça veut dire (version simplifiée pour Nevra)</h3>
<p>« N'aie pas peur ! Le drapeau rouge qui flotte dans le ciel du matin ne s'éteindra jamais, tant que le dernier foyer
de notre pays restera allumé. » <span class="mini">(traduction libre, non officielle)</span></p>
<p class="mini"><b>ocak</b> = le foyer, le feu de la maison.</p></div>
<div class="tip2"><b>Comment l'apprendre :</b> debout, en silence, papa dit un morceau, Nevra répète. Une seule fois par séance.
Aucune exigence de perfection : on félicite l'effort (« Aferin ! »).</div>
<div class="warn"><b>À vérifier par le papa :</b> texte et traduction à faire vérifier par un locuteur natif. Pour la mélodie,
cherchez vous-même un enregistrement issu d'une source officielle : aucun lien n'est fourni ici. La phonétique est une approximation.</div>
<p class="verif">Texte à vérifier avant apprentissage : comparer avec le texte officiel publié par la Grande Assemblée nationale de Turquie (TBMM).</p>''', "Hymne"))

# 17. Tableau de jetons (mêmes règles qu'en novembre)
DAYS = ["L", "M", "M", "J", "V", "S1", "S2", "D1", "D2"]
grid = "".join(
    f'<tr><th>Semaine {n}</th>' + "".join(f'<td><div class="tok"><small>{d}</small></div></td>' for d in DAYS)
    + '<td><div class="tok bonus"><small>+1</small></div></td></tr>' for n in range(1, 5))
counter = "".join(f'<div class="cnt"><small>{i}</small></div>' for i in range(1, 16))
pages.append(page(f'''<h1>Mon tableau de jetons · <span class="tk">jetonlarım</span></h1>
<p class="lead"><b>1 jeton</b> par séquence réalisée : 9 séquences par semaine (5 soirs + 2 le samedi + 2 le dimanche) · <b>+1 jeton bonus</b>
si les 9 séquences de la semaine sont faites. Maximum : 9 jetons + 1 bonus = 10 par semaine, soit 40 pour le mois.
Nevra colorie une case par jeton gagné.</p>
<table class="tokens"><thead><tr><th></th>{"".join(f"<th>{d}</th>" for d in DAYS)}<th>Bonus</th></tr></thead><tbody>{grid}</tbody></table>
<div class="tokrow">
  <div class="box"><h3>Mon seuil d'échange : comment ça marche</h3>
    <p class="mini">C'est moi qui choisis mon seuil (papa l'écrit dans la case « Mon seuil du mois »).
    Quand j'atteins mon seuil, je choisis une récompense et mon compteur repart à zéro.
    Ce mois-ci, je peux garder mon seuil de novembre ou le changer (séquence 1·9).</p></div>
  <div class="box"><h3>Récompense en cours</h3><p>Je vise :</p><div class="wl"></div>
    <h3 style="margin-top:4mm">Mon seuil du mois</h3>
    <div class="big-fill"><span class="fill short"></span> jetons</div></div>
</div>
<h2>Mon compteur vers le seuil</h2>
<p class="mini">Cocher un rond par jeton. Au seuil : on échange, on efface (ou on recommence sur la ligne suivante).</p>
<div class="counter">{counter}</div><div class="counter">{counter}</div>
<h2>Mon journal des échanges</h2>
<table class="journal"><thead><tr><th>Date</th><th>Jetons utilisés</th><th>Récompense choisie</th><th>Jetons gardés en réserve</th></tr></thead>
<tbody>{"<tr><td></td><td></td><td></td><td></td></tr>" * 4}</tbody></table>
<div class="reserve"><b>Ma réserve pour la fin d'année</b> (report de novembre + jetons que je décide de ne pas échanger) :
<span class="fill short"></span> jetons <span class="mini">— en juin, la réserve s'échange contre une grande récompense.</span></div>''', "Tableau de jetons"))

# 18. Catalogue
slot = '<div class="rslot"><div class="rdraw"></div><div class="rprice"><span class="fill short"></span> jetons</div></div>'
pages.append(page(f'''<h1>Mon catalogue de récompenses</h1>
<p class="lead">À remplir avec Nevra : elle dessine (ou papa dessine avec elle) chaque récompense, et le « prix » en jetons est décidé ensemble.
Idées de types : cartes à collectionner, petits cadeaux, sorties.</p>
<div class="rcat">
  <div><h3>Petites</h3><p class="mini">= mon seuil</p>{slot * 2}</div>
  <div><h3>Moyennes</h3><p class="mini">= 2 × mon seuil</p>{slot * 2}</div>
  <div><h3>Grande</h3><p class="mini">réserve de fin d'année</p>{slot * 2}</div>
</div>
<div class="tipbox"><b>Pour papa — éducation au choix :</b> une seule idée par mois. Ce mois-ci : « payer le bon prix » avec la
boutique de Pamuk (séquence 4·6), où l'on compte ses jetons pour acheter, et « garder pour plus tard » avec la
<b>kumbara</b> <span class="ph">« koum-ba-ra »</span> (tirelire). La boutique est un jeu : les jetons retournent dans le bocal.
Toujours <b>2 choix maximum</b>, jamais de reproche sur le choix fait.</div>''', "Récompenses"))

# 19. Page du papa
pages.append(page('''<h1>Pour le papa</h1>
<div class="pcols">
<div>
<h3>Durée conseillée</h3>
<p>Soir : 1 séquence de 5 à 10 min. Week-end : 2 séquences de 10 min le samedi et 2 séquences de 10 min le dimanche, avec 2 min de
mouvement entre les deux. Soit environ 1 h 15 à 1 h 30 par semaine. <b>Toujours un sablier ou un minuteur visible.</b></p>
<h3>Déroulé d'une séquence</h3>
<p>1. <b>Accroche</b> (30 s) : la petite histoire en haut de la carte, avec Pamuk. 2. Tour 1 : le jeu de la carte (environ 2 min).
3. Tours 2 et 3 : les variantes. 4. Clôture (30 s) : « Aferin ! », le jeton et une case sur le plateau.
Si elle sature avant la fin : on arrête, la séquence compte.</p>
<h3>Matériel du mois</h3>
<p>Une peluche chat (Pamuk), un sablier, un dé, 20 cartons, des chaussettes de couleur, bonnet, écharpe, gants, manteau,
10 boules de papier et un panier, 14 feuilles A4, 4 feuilles de couleur, crayons (noir, orange), un pion, un carton « Joker », des jetons et un bocal.</p>
<h3>Lire la phonétique « … »</h3>
<p class="mini"><b>e</b>→è · <b>u</b>→ou · <b>ü</b>→u · <b>ö</b>→eu · <b>ı</b>→eu · <b>c</b>→dj · <b>ç</b>→tch · <b>ş</b>→ch ·
<b>s</b>→ss toujours · <b>g</b>→gu toujours · <b>h</b> soufflé · <b>r</b> légèrement roulé · <b>ğ</b> muet ·
<b>an, en, on, in</b> jamais nasaux. Transcriptions approximatives, identiques à celles des livrets de novembre.</p>
</div>
<div>
<h3>Conseils</h3>
<ul>
<li><b>Une seule consigne à la fois</b>, en une phrase courte.</li>
<li><b>Deux choix maximum</b> : « Pamuk ou le dé d'abord ? ».</li>
<li>Au moins 5 séquences « Mouvement » sur 9 chaque semaine.</li>
<li>Retour positif immédiat, court et précis : « Aferin ! Tu as trouvé Pamuk en turc ! »</li>
<li>Ne pas corriger : redire le mot correctement, avec le sourire.</li>
<li>Son parcours est le sien : <b>ne jamais la comparer à sa sœur</b>.</li>
<li>Une séquence raccourcie mais faite compte. <b>Ne jamais retirer un jeton.</b></li>
</ul>
<h3>Pendant les fêtes</h3>
<p class="mini">Les 24, 25, 31 décembre et 1er janvier, décaler les séquences si besoin. Les séquences de fête
(compte à rebours, Mutlu yıllar) peuvent se jouer en famille.</p>
<h3>Lettres</h3>
<p class="mini">Deux lettres par semaine, toujours à l'oral d'abord. Pièges : S = [ss] (jamais [z]), Ş = [ch], U = [ou].</p>
<h3>À savoir</h3>
<p class="mini">Programme inspiré librement de la moyenne section française ; ce n'est pas un programme officiel turc.
Ce livret ne pose aucun diagnostic. La chanson du corps et le jeu « Pamuk diyor ki » sont des adaptations inventées pour ce livret.</p>
</div></div>''', "Pour le papa"))

# 20. Signaux à observer
pages.append(page('''<h1>Signaux à observer</h1>
<p class="lead">Ces repères aident à ajuster les séances. Ils ne servent pas à poser un diagnostic.</p>
<div class="sig">
<div class="sbox"><h3>Ennui (ce n'est pas encore la saturation)</h3>
<ul><li>Soupire, dit « encore ? », joue avec autre chose, répond mollement.</li></ul>
<p><b>Que faire :</b> passer tout de suite au tour suivant, changer de voix ou de lieu, sortir Pamuk, lancer le dé,
ou lui donner le rôle de cheffe. Une nouveauté suffit souvent.</p></div>
<div class="sbox"><h3>Ça marche</h3>
<ul><li>Elle répète un mot sans qu'on le lui demande, ou le réutilise plus tard.</li>
<li>Elle réclame un jeu (« encore Pamuk diyor ki ! ») ou veut être la cheffe.</li>
<li>Elle reste dans l'activité jusqu'à la fin du sablier.</li></ul></div>
<div class="sbox"><h3>Saturation : les signes</h3>
<ul><li>Se lève, se tortille, tombe de la chaise, touche à tout.</li>
<li>N'entend plus la consigne, répond au hasard.</li>
<li>Rit sans raison, fait le clown, devient brusque ou pleure.</li></ul>
<p><b>Que faire :</b> version 3 min ou mouvement, « Aferin ! » sur ce qui a été fait, s'arrêter, donner le jeton.</p></div>
<div class="sbox"><h3>Refus : les signes</h3>
<ul><li>« Non », « je veux pas », se cache, part jouer.</li></ul>
<p><b>Que faire :</b> 2 choix, la carte Joker, Pamuk qui demande à sa place, papa qui se trompe exprès, ou reporter.
Pas de punition, pas de chantage, pas de jeton retiré.</p></div>
</div>
<h2>Mon carnet d'observation (pour papa)</h2>
<table class="journal obs"><thead><tr><th>Semaine</th><th>Jeu préféré</th><th>Moment d'ennui ou de saturation</th><th>Ce qui l'a relancée</th></tr></thead>
<tbody>''' + "".join(f"<tr><td>{n}</td><td></td><td></td><td></td></tr>" for n in range(1, 5)) + '''</tbody></table>
<div class="warn"><b>Quand en parler à un professionnel :</b> si des difficultés d'attention ou d'agitation gênent fortement Nevra au
quotidien, <i>à la maison et à l'école</i>, en parler à son enseignante et au médecin traitant ou au pédiatre. Ce carnet peut les aider.
Ce livret ne remplace pas un avis médical.</div>''', "Signaux à observer"))


# ---------------------------------------------------------------- CSS
CSS = f'''
@page {{ size: A4; margin: 0; }}
* {{ box-sizing: border-box; }}
html, body {{ margin: 0; padding: 0; background: #fff; }}
body {{ font-family: Inter, "DejaVu Sans", sans-serif; color: #222; font-size: 9.6pt; line-height: 1.38;
  -webkit-print-color-adjust: exact; print-color-adjust: exact; }}
.page {{ width: 210mm; height: 297mm; padding: 11mm 15mm 12mm; position: relative; overflow: hidden;
  break-after: page; display: flex; flex-direction: column; }}
.ph-head {{ display: flex; justify-content: space-between; font-size: 8pt; color: #777;
  border-bottom: 0.5mm solid {ACCENT}; padding-bottom: 1.5mm; margin-bottom: 4mm; }}
.ph-head b {{ color: {ACCENT}; }}
.ph-foot {{ position: absolute; bottom: 6mm; left: 0; right: 0; text-align: center; font-size: 8pt; color: #888; }}
.body {{ flex: 1; }}
h1 {{ font-size: 17pt; margin: 0 0 2.5mm; color: {ACCENT}; font-weight: 800; letter-spacing: -0.2pt; }}
h2 {{ font-size: 12pt; margin: 5mm 0 2mm; color: #222; }}
h3 {{ font-size: 10pt; margin: 3mm 0 1mm; color: {ACCENT}; }}
p {{ margin: 0 0 2mm; }}
.lead {{ color: #444; margin-bottom: 4mm; }}
.mini {{ font-size: 8.2pt; color: #555; line-height: 1.35; }}
.tk {{ font-weight: 700; color: #111; }}
.ph {{ color: #666; font-style: italic; font-weight: 400; }}
.acc {{ color: {ACCENT}; }}
.nw {{ white-space: nowrap; }}
.cb {{ display: inline-block; width: 3.6mm; height: 3.6mm; border: 0.45mm solid {ACCENT}; border-radius: 0.8mm;
  vertical-align: -0.6mm; margin-right: 1mm; background: #fff; }}
.fill {{ display: inline-block; min-width: 45mm; border-bottom: 0.3mm solid #999; height: 5mm; vertical-align: bottom; }}
.fill.short {{ min-width: 14mm; }}
.wl {{ border-bottom: 0.3mm solid #bbb; height: 7mm; }}

/* couverture */
.cover {{ padding: 22mm 22mm 18mm; }}
.cv-top {{ font-size: 10pt; letter-spacing: 2pt; text-transform: uppercase; color: #777; }}
.cv-month {{ margin-top: 14mm; font-size: 58pt; font-weight: 800; color: #111; line-height: 1; }}
.cv-month small {{ display: block; font-size: 16pt; font-weight: 500; color: #666; margin-top: 3mm; }}
.cv-name {{ margin-top: 10mm; font-size: 26pt; font-weight: 700; color: {ACCENT}; }}
.cv-letters {{ margin-top: 10mm; display: flex; gap: 4mm; }}
.cv-letters span {{ width: 20mm; height: 20mm; border: 0.6mm solid {ACCENT}; border-radius: 3mm; display: flex;
  align-items: center; justify-content: center; font-size: 28pt; font-weight: 800; color: {ACCENT}; }}
.cv-letters span:nth-child(odd) {{ background: {ACCENT}; color: #fff; }}
.cv-theme {{ margin-top: 12mm; font-size: 24pt; font-weight: 800; line-height: 1.15; }}
.cv-theme small {{ display: block; font-size: 9pt; font-weight: 600; letter-spacing: 1.5pt; text-transform: uppercase; color: #888; margin-bottom: 1.5mm; }}
.cv-theme span {{ font-size: 14pt; font-weight: 500; color: #444; }}
.cv-goals {{ margin-top: 10mm; background: {TINT}; border-radius: 3mm; padding: 5mm 7mm; }}
.cv-goals h3 {{ margin: 0 0 2mm; font-size: 11pt; }}
.cv-goals ol {{ margin: 0; padding-left: 5mm; font-size: 11pt; line-height: 1.6; }}
.cv-time {{ margin-top: 6mm; font-size: 10.5pt; border-left: 1.2mm solid {ACCENT}; padding: 1mm 0 1mm 4mm; }}
.cv-foot {{ position: absolute; bottom: 16mm; left: 22mm; right: 22mm; font-size: 9pt; color: #666;
  border-top: 0.3mm solid #ccc; padding-top: 3mm; }}

/* programme */
.note {{ background: {TINT}; border-radius: 2mm; padding: 3mm 4mm; font-size: 8.8pt; margin-bottom: 4mm; }}
.week {{ margin-bottom: 6mm; }}
.whead {{ display: flex; align-items: baseline; gap: 3mm; }}
.wnum {{ background: {ACCENT}; color: #fff; font-weight: 700; font-size: 8.5pt; padding: 0.8mm 2.5mm; border-radius: 1mm; }}
.wtitle {{ font-size: 14pt; font-weight: 800; }}
.wsub {{ color: #666; }}
.winfo {{ display: flex; gap: 6mm; font-size: 8.6pt; color: #555; margin: 1.5mm 0 2mm; }}
table {{ border-collapse: collapse; width: 100%; }}
.prog th {{ text-align: left; font-size: 8pt; color: #777; font-weight: 600; border-bottom: 0.4mm solid #999; padding: 1mm 1.5mm; }}
.prog td {{ border-bottom: 0.2mm solid #ddd; padding: 1.25mm 1.5mm; }}
.prog td.d {{ width: 17mm; color: #555; }} .prog td.c {{ width: 10mm; color: {ACCENT}; font-weight: 700; }}
.prog td.m {{ width: 22mm; color: #555; font-size: 8.4pt; }}
.prog td.t {{ width: 14mm; color: #555; }} .prog td.k {{ width: 10mm; text-align: center; }}
.star {{ color: {ACCENT}; }}

/* imagier */
.lgrid {{ display: grid; grid-template-columns: repeat(4, 1fr); gap: 3mm; }}
.lcell {{ border: 0.3mm solid #bbb; border-radius: 2mm; padding: 2.5mm 3mm; display: flex; flex-direction: column; min-height: 66mm; }}
.lcell .ldraw {{ flex: 1; min-height: 16mm; }}
.lbig {{ font-size: 28pt; white-space: nowrap; font-weight: 800; color: {ACCENT}; line-height: 1; }}
.lword small {{ display: block; font-size: 7.5pt; color: #888; text-transform: uppercase; letter-spacing: 0.8pt; }}
.lword b {{ font-size: 15pt; display: block; }} .lword span {{ display: block; font-size: 9pt; }}
.lword .lsound {{ font-size: 8pt; color: #666; margin-top: 1mm; }}
.ldraw {{ grid-column: 1 / 3; border: 0.3mm dashed #ccc; border-radius: 1.5mm; margin-top: 2mm; min-height: 26mm; }}
.tipbox {{ background: {TINT}; border-radius: 2mm; padding: 3mm 4mm; margin-top: 4mm; font-size: 9pt; }}
.alpha {{ display: flex; flex-wrap: wrap; gap: 1.2mm; margin-bottom: 2mm; }}
.alpha span, .key {{ width: 8.6mm; height: 9mm; border: 0.3mm solid #bbb; border-radius: 1mm; display: inline-flex;
  align-items: center; justify-content: center; font-weight: 700; font-size: 11pt; color: #999; }}
.key {{ width: 5.5mm; height: 5.5mm; font-size: 8pt; vertical-align: middle; }}
.alpha span.on, .key.on {{ background: {ACCENT}; color: #fff; border-color: {ACCENT}; }}
.alpha span.sp, .key.sp {{ border: 0.5mm dashed #333; color: #333; }}

/* lexique */
.vcols {{ column-count: 2; column-gap: 7mm; }}
.vblock {{ break-inside: avoid; margin-bottom: 2mm; }}
.vblock h3 {{ margin-top: 0; }}
.voc td {{ padding: 0.6mm 1mm; border-bottom: 0.2mm solid #e2e2e2; vertical-align: top; font-size: 8.5pt; }}
.voc td.tk {{ white-space: nowrap; }} .voc td.ph {{ font-size: 8.2pt; }}
.nums {{ display: grid; grid-template-columns: repeat(8, 1fr); gap: 1.5mm; margin-bottom: 2mm; }}
.nums div {{ border: 0.3mm solid #ccc; border-radius: 1.5mm; padding: 1.5mm; text-align: center; }}
.nums b {{ display: block; font-size: 12pt; color: {ACCENT}; }} .nums span {{ display: block; font-size: 8.4pt; }}

/* séquences */
.shead {{ font-size: 11pt; margin-bottom: 1mm; }}
.tag {{ font-size: 8pt; color: #777; text-transform: uppercase; letter-spacing: 0.8pt; margin-bottom: 2.5mm; }}
.card {{ border: 0.3mm solid #bdbdbd; border-left: 1.2mm solid {ACCENT}; border-radius: 2mm; padding: 1.8mm 3.5mm 1.6mm;
  margin-bottom: 1.8mm; break-inside: avoid; }}
.chead {{ display: flex; align-items: center; gap: 2.2mm; margin-bottom: 0.8mm; }}
.code {{ font-weight: 800; color: {ACCENT}; font-size: 10pt; }}
.ctitle {{ font-weight: 800; font-size: 11pt; flex: 1; }}
.kind {{ font-size: 7.4pt; font-weight: 700; text-transform: uppercase; letter-spacing: 0.5pt; padding: 0.3mm 1.6mm; border-radius: 1mm; }}
.kind.mov {{ background: {ACCENT}; color: #fff; }}
.kind.calm {{ border: 0.3mm solid #aaa; color: #666; }}
.cmeta {{ font-size: 8.4pt; color: #555; white-space: nowrap; background: #f1f1f1; border-radius: 1mm; padding: 0.3mm 1.8mm;
  display: inline-flex; align-items: center; gap: 1mm; }}
.hg {{ width: 2.6mm; height: 3.4mm; }}
.lbl {{ font-size: 7.4pt; text-transform: uppercase; letter-spacing: 0.6pt; color: #888; font-weight: 700; margin-right: 1mm; }}
.cline {{ font-size: 8.8pt; color: #444; }}
.duo {{ float: right; font-size: 8pt; color: {ACCENT}; font-weight: 600; }}
.cons {{ font-weight: 600; margin: 0.4mm 0; font-size: 9.6pt; }}
.steps {{ margin: 0.5mm 0 0; padding-left: 4.5mm; font-size: 8.8pt; }}
.steps li {{ margin-bottom: 0.3mm; }}
.ws {{ margin-top: 1mm; }}
.wsrow {{ display: flex; gap: 3mm; align-items: stretch; }}
.wsrow > * {{ flex: 1; }}
.done {{ font-size: 8.2pt; color: #444; white-space: nowrap; margin-left: 1mm; }}
.more {{ margin-top: 1mm; font-size: 8.4pt; color: #333; border-left: 0.6mm solid #ccc; padding-left: 2mm; }}
.more b {{ color: #555; }}
.v3 {{ margin-top: 1mm; font-size: 8.4pt; color: #444; background: #f3f3f3; border-radius: 1mm; padding: 0.8mm 2mm; }}
.v3 b {{ color: {ACCENT}; }}
.side {{ float: right; margin: 0 0 1mm 4mm; }}
.side .wsrow > div:empty {{ display: none; }}
.side .bigl {{ display: flex; align-items: center; gap: 2mm; }}
.side .bigl p {{ width: 28mm; margin: 0; }}
.bigl {{ display: flex; align-items: center; gap: 4mm; }}
.more, .v3 {{ clear: both; }}
.bigl span {{ font-size: 34pt; line-height: 1; font-weight: 800; color: #fff; -webkit-text-stroke: 0.35mm #999;
  border: 0.3mm dashed #ccc; border-radius: 2mm; padding: 0 4mm; }}
.drawbox {{ border: 0.3mm dashed #aaa; border-radius: 1.5mm; position: relative; }}
.drawbox span {{ position: absolute; top: 1mm; left: 2mm; font-size: 7.8pt; color: #888; }}
.shapes {{ display: flex; gap: 10mm; }}
.shapes div {{ text-align: center; }} .shapes svg {{ width: 22mm; height: 22mm; display: block; }}
.shapes span {{ font-size: 9pt; font-weight: 700; }}
.flag {{ width: 30mm; height: 20mm; flex: 0 0 30mm !important; }}
.choice {{ display: flex; gap: 8mm; font-size: 10pt; }}
.bilan {{ display: grid; grid-template-columns: 1fr 1fr; gap: 0.8mm 5mm; font-size: 9pt; }}

/* hymne */
.vers {{ border: 0.3mm solid #bbb; border-radius: 2mm; padding: 4mm 5mm; margin-bottom: 2mm; }}
.vnum {{ font-weight: 800; color: {ACCENT}; font-size: 10pt; }}
.vtxt {{ font-size: 16pt; font-weight: 700; margin: 1.5mm 0; line-height: 1.3; }}
.vph {{ font-size: 11pt; font-style: italic; color: #555; }}
.chunks {{ display: grid; grid-template-columns: repeat(4, 1fr); gap: 3mm; }}
.chunk {{ border: 0.4mm solid {ACCENT}; border-radius: 2mm; padding: 3mm; text-align: center; }}
.chunk small {{ display: block; font-size: 7.5pt; color: #888; text-transform: uppercase; }}
.chunk b {{ display: block; font-size: 13pt; margin: 1mm 0; }} .chunk i {{ font-size: 9pt; color: #555; }}
.short {{ margin: 4mm 0; font-size: 10.5pt; }}
.sens {{ background: {TINT}; border-radius: 2mm; padding: 3mm 5mm; margin-bottom: 4mm; }}
.sens h3 {{ margin-top: 0; }} .sens p {{ font-size: 11pt; }}
.warn {{ border: 0.4mm solid #333; border-radius: 2mm; padding: 3mm 4mm; font-size: 8.8pt; margin: 3mm 0; }}
.tip2 {{ font-size: 9pt; color: #444; }}
.verif {{ margin-top: 3mm; font-size: 8.8pt; font-weight: 600; border-top: 0.3mm solid #ccc; padding-top: 2mm; }}

/* jetons */
.tokens th {{ font-size: 8.5pt; color: #666; padding: 1mm; }}
.tokens tbody th {{ text-align: left; color: #222; width: 20mm; font-size: 8.5pt; }}
.tokens td {{ padding: 1mm; text-align: center; }}
.tok {{ width: 11mm; height: 11mm; border: 0.5mm solid {ACCENT}; border-radius: 50%; margin: auto; position: relative; }}
.tok small {{ position: absolute; top: 0.6mm; left: 0; right: 0; font-size: 6.5pt; color: #aaa; }}
.tok.bonus {{ border-style: dashed; background: {TINT}; }}
.tokrow {{ display: flex; gap: 5mm; margin-top: 4mm; }}
.box {{ flex: 1; border: 0.3mm solid #bbb; border-radius: 2mm; padding: 3mm 4mm; }}
.box h3 {{ margin-top: 0; }}
.big-fill {{ font-size: 14pt; font-weight: 700; margin: 2mm 0 1mm; }}
.counter {{ display: flex; gap: 1.8mm; margin-bottom: 2mm; }}
.cnt {{ width: 9mm; height: 9mm; border: 0.4mm solid {ACCENT}; border-radius: 50%; position: relative; }}
.cnt small {{ position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; font-size: 7pt; color: #bbb; }}
.journal th {{ font-size: 8pt; color: #666; text-align: left; border-bottom: 0.4mm solid #999; padding: 1mm; }}
.journal td {{ border-bottom: 0.2mm solid #ccc; height: 7.5mm; }}
.journal.obs td {{ height: 12mm; }} .journal.obs td:first-child {{ width: 16mm; font-weight: 700; color: {ACCENT}; }}
.reserve {{ margin-top: 4mm; background: {TINT}; border-radius: 2mm; padding: 3mm 4mm; }}

/* catalogue */
.rcat {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 4mm; }}
.rcat > div {{ border: 0.3mm solid #bbb; border-radius: 2mm; padding: 3mm; }}
.rcat h3 {{ margin: 0; }}
.rslot {{ margin-top: 3mm; }}
.rdraw {{ height: 60mm; border: 0.3mm dashed #bbb; border-radius: 1.5mm; }}
.rprice {{ margin-top: 1.5mm; font-size: 9pt; }}

/* papa + signaux */
.pcols {{ display: grid; grid-template-columns: 1fr 1fr; gap: 7mm; font-size: 10pt; }}
.pcols .mini {{ font-size: 9pt; }}
.pcols h3:first-child {{ margin-top: 0; }}
.pcols ul, .sbox ul {{ margin: 0; padding-left: 4mm; }} .pcols li, .sbox li {{ margin-bottom: 0.8mm; }}
.sig {{ display: grid; grid-template-columns: 1fr 1fr; gap: 4mm; font-size: 10pt; }}
.sbox {{ border: 0.3mm solid #bbb; border-radius: 2mm; padding: 3mm 4mm; }}
.sbox h3 {{ margin-top: 0; }} .sbox p {{ margin: 2mm 0 0; }}

/* décembre : accroche, plateau, jeux */
.hook {{ font-size: 8.6pt; color: {ACCENT}; font-style: italic; margin-bottom: 0.4mm; }}
.hook b {{ font-style: normal; font-size: 7.2pt; text-transform: uppercase; letter-spacing: 0.6pt; margin-right: 1mm; }}
.plateau {{ display: grid; grid-template-columns: repeat(6, 1fr); gap: 2.5mm; margin: 4mm 0; }}
.pc {{ height: 30mm; border: 0.5mm solid {ACCENT}; border-radius: 3mm; position: relative; padding: 2mm; }}
.pc b {{ font-size: 16pt; color: {ACCENT}; }}
.pc.sur {{ background: {TINT}; border-style: dashed; }}
.pc span {{ display: block; font-size: 7.6pt; color: #333; margin-top: 1mm; line-height: 1.2; }}
.plfoot {{ display: flex; justify-content: space-between; font-size: 10pt; }}
.games {{ display: grid; grid-template-columns: 1fr 1fr; gap: 3.5mm; }}
.gbox {{ border: 0.3mm solid #bbb; border-left: 1.2mm solid {ACCENT}; border-radius: 2mm; padding: 2.5mm 4mm; font-size: 9.4pt; }}
.gbox h3 {{ margin: 0 0 1mm; }} .gbox p {{ margin: 0; }}
.anti {{ font-size: 10pt; padding-left: 5mm; }} .anti li {{ margin-bottom: 1.2mm; }}
.loto {{ display: grid; grid-template-columns: repeat(4, 1fr); gap: 2mm; }}
.loto div {{ height: 16mm; border: 0.3mm dashed #aaa; border-radius: 1.5mm; position: relative; }}
.loto span {{ position: absolute; bottom: 0.8mm; left: 0; right: 0; text-align: center; font-size: 8.4pt; font-weight: 700; }}
.lgrid.g3 {{ grid-template-columns: repeat(3, 1fr); }}
.alpha span.old, .key.old {{ background: #e6e6e6; color: #555; border-color: #ccc; }}
.nums.n5 {{ grid-template-columns: repeat(5, 1fr); }}
.vers.old {{ border-style: dashed; color: #555; }}
.vtxt.small {{ font-size: 12pt; }}
'''

HTML = f'''<!doctype html>
<html lang="fr"><head><meta charset="utf-8"><title>Nevra · Mois 2 · Décembre 2026</title>
<style>{CSS}</style></head><body>{"".join(pages)}</body></html>'''

# « week-end » ne doit jamais être coupé au trait d'union en fin de ligne
HTML = re.sub(r"([Ww]eek-end)", r'<span class="nw">\1</span>', HTML)
OUT.write_text(HTML, encoding="utf-8")
print(f"{OUT} · {PAGE_NO[0]} pages")
