#!/usr/bin/env python3
"""Génère le livret du mois 2 (décembre 2026) de Neyla, niveau renforcé (CE1-CE2) en HTML A4.

Usage : python3 generer_2026-12_neyla.py  -> écrit 2026-12_Neyla_mois2.html
Le PDF est ensuite produit par rendre_pdf.cjs (Chromium / Playwright).
"""
import re
from pathlib import Path

ACCENT = "#1B6E86"      # couleur d'accent de Neyla (bleu pétrole)
TINT = "#E6F1F4"        # même teinte, très claire
OUT = Path(__file__).with_name("2026-12_Neyla_mois2.html")

# ---------------------------------------------------------------- helpers
def tr(word, phon, fr=None):
    """Mot turc + phonétique (+ sens)."""
    s = f'<b class="tk">{word}</b> <span class="ph">« {phon} »</span>'
    return s + (f" = {fr}" if fr else "")


def trace(*groups):
    """Lignes d'écriture avec lettres grises à repasser."""
    rows = "".join(f'<div class="trace"><span>{g}</span></div>' for g in groups)
    return f'<div class="ws-trace">{rows}</div>'


def draw(label, h=19):
    return f'<div class="drawbox" style="height:{h}mm"><span>Dessine : <b>{label}</b></span></div>'


def readlist(items, big=True):
    cls = "readlist big" if big else "readlist"
    return f'<div class="{cls}">' + "".join(f"<span>{i}</span>" for i in items) + "</div>"


def lines(n=2):
    return '<div class="wlines">' + '<div class="wl"></div>' * n + "</div>"


def row(*parts):
    return '<div class="wsrow">' + "".join(parts) + "</div>"


def calc(items):
    return '<div class="calc">' + "".join(
        f'<div><span class="op">{a}</span><span class="tro">{b}</span></div>' for a, b in items
    ) + "</div>"




def story(title, text, gloss, questions):
    """Petit texte à lire, avec mots nouveaux et questions de compréhension."""
    g = " · ".join(f"<b>{w}</b> <span class=\"ph\">« {p} »</span> = {f}" for w, p, f in gloss)
    q = "".join(f'<div><span class="q">{a}</span><span class="ans"></span></div>' for a in questions)
    return (f'<div class="story"><div class="sttl">{title}</div><p class="sttxt">{text}</p>'
            f'<p class="mini">{g}</p><div class="qs">{q}</div></div>')


def clock(h, m):
    """Horloge à lire (aiguilles dessinées)."""
    import math
    ah = math.radians((h % 12 + m / 60) * 30 - 90)
    am = math.radians(m * 6 - 90)
    ticks = "".join(
        f'<line x1="{20 + 15 * math.cos(math.radians(i * 30)):.1f}" y1="{20 + 15 * math.sin(math.radians(i * 30)):.1f}" '
        f'x2="{20 + 17 * math.cos(math.radians(i * 30)):.1f}" y2="{20 + 17 * math.sin(math.radians(i * 30)):.1f}" stroke="#555" stroke-width="0.8"/>'
        for i in range(12))
    return (f'<div class="clk"><svg viewBox="0 0 40 40"><circle cx="20" cy="20" r="18" fill="none" stroke="#333" stroke-width="0.8"/>{ticks}'
            f'<line x1="20" y1="20" x2="{20 + 9 * math.cos(ah):.1f}" y2="{20 + 9 * math.sin(ah):.1f}" stroke="#222" stroke-width="1.6" stroke-linecap="round"/>'
            f'<line x1="20" y1="20" x2="{20 + 14 * math.cos(am):.1f}" y2="{20 + 14 * math.sin(am):.1f}" stroke="{ACCENT}" stroke-width="1" stroke-linecap="round"/>'
            f'</svg><span>Saat …………</span></div>')


def fill_table(items, head=("Mot", "À compléter")):
    rows = "".join(f'<tr><td class="tk">{a}</td><td>{b}</td></tr>' for a, b in items)
    return f'<table class="ftab"><tr><th>{head[0]}</th><th>{head[1]}</th></tr>{rows}</table>'


FETE = " <i>(jour de fête : à décaler si besoin)</i>"

# ---------------------------------------------------------------- séquences
# code, jour, titre, durée, matériel, consigne, étapes, espace de travail, à deux (★)
W = {}

W[1] = dict(
    titre="Kış geldi !", sous="L'hiver est arrivé", dates="lundi 7 → dimanche 13 décembre",
    lettres="C · Ç · S · Ş (+ D, R)", mdp="Çarşamba",
    seq=[
        ("1·1", "Lun 7", "Le piège du C", "10 min", "crayon",
         "« En turc, C se lit [dj] et Ç se lit [tch] : lis chaque mot et dis quel son tu entends. »",
         [tr("ceket", "djè-kèt", "veste") + " · " + tr("çizme", "tchiz-mè", "botte") + ". Le C turc n'est jamais [s] ni [k].",
          "Lire les 5 mots, puis écrire C ou Ç sous chacun."],
         readlist(["cep", "çay", "cami", "çok", "ceviz"]) +
         '<p class="mini">cep « djèp » = poche · çay « tchaï » = thé · cami « dja-mi » = mosquée · çok « tchok » = beaucoup · ceviz « djè-viz » = noix</p>',
         False),
        ("1·2", "Mar 8", "S ou Ş ?", "15 min", "crayon",
         "« S se lit toujours [ss], Ş se lit [ch] : range les mots dans la bonne colonne. »",
         [tr("kış", "keuch", "hiver") + " · " + tr("şeker", "chè-kèr", "sucre") + " · " + tr("şişe", "chi-chè", "bouteille")
          + " · " + tr("ses", "sès", "voix") + " · su · şapka.",
          "Écrire chaque mot dans la colonne S ou Ş (şişe va dans Ş !)."],
         '<div class="cols2"><div><b>S [ss]</b>' + lines(3) + '</div><div><b>Ş [ch]</b>' + lines(3) + '</div></div>', False),
        ("1·3", "Mer 9", "Les jours de la semaine", "10 min", "7 petits cartons",
         "« Remets les jours de la semaine dans l'ordre, puis récite-les. »",
         [tr("Pazartesi", "pa-zar-tè-si", "lundi") + " · " + tr("Salı", "sa-leu", "mardi") + " · "
          + tr("Çarşamba", "tchar-chamm-ba", "mercredi") + " · " + tr("Perşembe", "pèr-chèmm-bè", "jeudi") + " · "
          + tr("Cuma", "djou-ma", "vendredi") + " · " + tr("Cumartesi", "djou-mar-tè-si", "samedi") + " · "
          + tr("Pazar", "pa-zar", "dimanche"),
          "Écrire un jour par carton, mélanger, remettre dans l'ordre. Puis dire : "
          + tr("Bugün Çarşamba.", "bou-gunn tchar-chamm-ba", "aujourd'hui, c'est mercredi")],
         "", True),
        ("1·4", "Jeu 10", "Les dizaines jusqu'à 50", "15 min", "crayon",
         "« Écris le nombre en chiffres. »",
         ["on (10) · yirmi (20) · " + tr("otuz", "o-touz", "30") + " · " + tr("kırk", "keurk", "40") + " · "
          + tr("elli", "èl-li", "50") + ". Puis on ajoute l'unité : otuz iki = 32.",
          "Papa lit chaque nombre à voix haute, Neyla l'écrit en chiffres."],
         calc([("otuz iki = ___", "trente-deux"), ("kırk yedi = ___", "quarante-sept"),
               ("yirmi dokuz = ___", "vingt-neuf"), ("elli bir = ___", "cinquante et un")]), False),
        ("1·5", "Ven 11", "Un, deux, des… : -lar / -ler", "10 min", "crayon",
         "« Mets chaque mot au pluriel avec -lar ou -ler. »",
         ["Règle : dernière voyelle a, ı, o, u → <b>-lar</b> ; dernière voyelle e, i, ö, ü → <b>-ler</b>.",
          "Exemples : top → toplar ; kedi → kediler. Attention : après un nombre, pas de pluriel (iki kedi)."],
         fill_table([("elma", ""), ("çizme", ""), ("atkı", ""), ("eldiven", ""), ("balon", ""), ("göz", "")],
                    ("Un", "Plusieurs (-lar / -ler)")), True),
        ("1·6", "Sam 12", "Lecture : Kış geldi", "15 min", "crayon",
         "« Lis le texte à voix haute, puis réponds aux questions en turc. »",
         ["Lire une première fois avec papa, une deuxième fois seule.",
          "Répondre en turc (un mot ou une petite phrase suffit)."],
         story("Kış geldi",
               "Kış geldi. Hava çok soğuk. Bahçede kar var. Neyla şapkasını takıyor. Kardeşi Nevra çizmelerini giyiyor. "
               "İki kız bahçede kardan adam yapıyor.",
               [("hava", "ha-va", "le temps"), ("bahçe", "bah-tchè", "jardin"), ("takıyor", "ta-keu-yor", "met (un bonnet)"),
                ("giyiyor", "gui-yi-yor", "met (un vêtement)"), ("kardan adam", "kar-dann a-damm", "bonhomme de neige")],
               ["Hava sıcak mı ?", "Bahçede ne var ?", "Kim çizme giyiyor ?"]), False),
        ("1·7", "Sam 12", "La course des jours", "15 min", "7 feuilles (un jour par feuille)",
         "« Je dis un jour, tu cours sur le jour suivant et tu dis Yarın… »",
         ["Poser les 7 feuilles dans le désordre au sol.",
          "Papa : « Bugün Salı. » Neyla court sur Çarşamba : " + tr("Yarın Çarşamba !", "ya-reunn tchar-chamm-ba", "demain, c'est mercredi")],
         "", True),
        ("1·8", "Dim 13", "Problèmes d'hiver", "15 min", "crayon, petits objets",
         "« Écoute le problème en turc, puis calcule. »",
         ["Neyla lit (ou papa lit) chaque problème, puis le résout sur la ligne.",
          "Réponse à l'oral en turc : « Yedi eldiven. »"],
         '<div class="probs">'
         '<p>1. Neyla\'nın 12 eldiveni var. 5 eldiven kayboluyor. Kaç eldiven kaldı ? <span class="ans"></span></p>'
         '<p>2. Bahçede 3 kardan adam var. Her kardan adamın 2 gözü var. Kaç göz var ? <span class="ans"></span></p>'
         '<p>3. Nevra 15 kar topu yapıyor, Neyla 18 kar topu yapıyor. Kaç kar topu var ? <span class="ans"></span></p>'
         '<p class="mini">kayboluyor « kay-bo-lou-yor » = se perd · kaldı « kal-deu » = il reste · her « hèr » = chaque · '
         'kar topu « kar to-pou » = boule de neige</p></div>', False),
        ("1·9", "Dim 13", "Mon seuil et mon plan d'épargne", "15 min", "jetons, page « Tableau de jetons »",
         "« Choisis ton seuil de décembre, puis calcule combien de semaines il te faut. »",
         ["Recompter la réserve de novembre ; garder ou changer le seuil (papa l'écrit).",
          "Calcul : « Je gagne environ 8 jetons par semaine. Pour 24 jetons, il me faut … semaines. »"],
         '<div class="choice"><div>Mon seuil : <span class="fill short"></span> jetons</div>'
         '<div>Semaines nécessaires : <span class="fill short"></span></div></div>', False),
    ])

W[2] = dict(
    titre="Vücudum", sous="Mon corps", dates="lundi 14 → dimanche 20 décembre",
    lettres="I (ı) · Ö · Ü · Y · Z", mdp="Kırmızı balık",
    seq=[
        ("2·1", "Lun 14", "Le I sans point : ı", "10 min", "crayon",
         "« Lis chaque paire et explique ce qui change. »",
         ["ı (sans point) se lit à peu près « eu », lèvres non arrondies : " + tr("kız", "keuz", "fille") + " · "
          + tr("ışık", "eu-cheuk", "lumière") + " · " + tr("balık", "ba-leuk", "poisson") + ".",
          "Paire piège : " + tr("kır", "keur", "campagne") + " / " + tr("kir", "kir", "saleté") + ". Le point change le sens !"],
         readlist(["kız", "ışık", "balık", "kır", "kir"]), False),
        ("2·2", "Mar 15", "Ö et Ü", "15 min", "crayon",
         "« Dis chaque mot en arrondissant bien les lèvres, puis écris-le sous la dictée. »",
         ["ö = « eu » : " + tr("göz", "gueuz", "œil") + ", " + tr("ördek", "eur-dèk", "canard") + ". ü = « u » français : "
          + tr("gül", "gul", "rose (la fleur)") + ", " + tr("süt", "sut", "lait") + ".",
          "Paire piège : " + tr("kuş", "kouch", "oiseau") + " / " + tr("küs", "kus", "fâché") + ". Dictée : göz, ördek, gül, süt, kuş, küs."],
         '<div class="dictee">' + '<div></div>' * 6 + "</div>", False),
        ("2·3", "Mer 16", "Neyla, maîtresse du corps", "10 min", "aucun",
         "« Donne les ordres en turc : les autres touchent la bonne partie du corps. »",
         ["Revoir : baş, omuz, diz, ayak, el, göz, burun, ağız, kulak. Nouveau : "
          + tr("saç", "satch", "cheveux") + " · " + tr("diş", "dich", "dent") + " · " + tr("parmak", "par-mak", "doigt") + ".",
          "Neyla est la maîtresse : elle donne les ordres à papa (et à Nevra si elle veut jouer)."],
         "", True),
        ("2·4", "Jeu 17", "Les dizaines jusqu'à 100", "15 min", "crayon",
         "« Complète la suite des dizaines, puis écris les nombres en chiffres. »",
         [tr("altmış", "alt-meuch", "60") + " · " + tr("yetmiş", "yèt-mich", "70") + " · " + tr("seksen", "sèk-sènn", "80")
          + " · " + tr("doksan", "dok-sann", "90") + " · " + tr("yüz", "yuz", "100") + ".",
          "Plus simple qu'en français : 70 = yetmiş, pas « soixante-dix » ; 99 = doksan dokuz."],
         calc([("yetmiş beş = ___", "soixante-quinze"), ("seksen iki = ___", "quatre-vingt-deux"),
               ("doksan dokuz = ___", "quatre-vingt-dix-neuf"), ("altmış altı = ___", "soixante-six")]), False),
        ("2·5", "Ven 18", "Y et Z", "10 min", "crayon",
         "« Lis les mots, puis trouve le mot qui a deux sens. »",
         [tr("yumurta", "you-mour-ta", "œuf") + " · " + tr("zebra", "zèb-ra", "zèbre") + " · " + tr("zil", "zil", "sonnette") + " · yıldız.",
          "Devinette : " + tr("yüz", "yuz") + " veut dire « cent » et aussi « visage » !"],
         readlist(["yumurta", "zebra", "zil", "yıldız", "yüz"]), True),
        ("2·6", "Sam 19", "Var ou yok ?", "15 min", "une table, une boîte, un sac, petits objets",
         "« Regarde où sont les objets et fais une phrase avec var ou yok. »",
         [tr("var", "var", "il y a") + " · " + tr("yok", "yok", "il n'y a pas") + " · masada « ma-ssa-da » = sur la table · "
          + tr("kutuda", "kou-tou-da", "dans la boîte") + " · " + tr("çantada", "tchann-ta-da", "dans le sac"),
          "Exemples : « Masada bir elma var. » « Kutuda top yok. » Puis Neyla écrit 2 phrases."],
         lines(2), False),
        ("2·7", "Sam 19", "Twister : gauche ou droite ?", "15 min", "4 feuilles de couleur",
         "« Pose la bonne main ou le bon pied sur la couleur que je dis. »",
         [tr("sağ", "saa", "droite") + " (ğ muet) · " + tr("sol", "sol", "gauche") + " · el · ayak.",
          "Papa : « Sağ el kırmızı ! » « Sol ayak mavi ! » Puis Neyla donne les ordres."],
         "", True),
        ("2·8", "Dim 20", "Lecture : Pamuk", "15 min", "crayon",
         "« Lis l'histoire de Pamuk, puis réponds aux questions en turc. »",
         ["Lire deux fois, puis répondre.",
          "Bonus : lire l'histoire à Nevra (Pamuk est la mascotte de son livret)."],
         story("Pamuk",
               "Pamuk küçük, beyaz bir kedi. Pamuk'un iki kulağı, iki gözü ve uzun bir kuyruğu var. Pamuk süt içmeyi çok seviyor. "
               "Bugün Pamuk saklanıyor. Nevra onu masanın altında buluyor.",
               [("küçük", "ku-tchuk", "petit"), ("uzun", "ou-zoun", "long"), ("kuyruk", "kouy-rouk", "queue"),
                ("seviyor", "sè-vi-yor", "aime"), ("saklanıyor", "sak-la-neu-yor", "se cache"), ("altında", "al-teunn-da", "sous")],
               ["Pamuk ne renk ?", "Pamuk'un kaç kulağı var ?", "Pamuk nerede ?"]), True),
        ("2·9", "Dim 20", "Les premières multiplications", "15 min", "petits objets",
         "« Fais des paquets égaux, puis dis la multiplication en turc. »",
         ["« iki kere üç » = 3 paquets de 2 = 6. On peut aussi dire " + tr("çarpı", "tchar-peu", "fois") + " : iki çarpı üç eşittir altı.",
          "Manipuler d'abord, puis écrire les résultats."],
         calc([("2 × 3 = ___", "iki çarpı üç"), ("2 × 5 = ___", "iki çarpı beş"),
               ("3 × 3 = ___", "üç çarpı üç"), ("5 × 4 = ___", "beş çarpı dört")]), False),
    ])

W[3] = dict(
    titre="Saat kaç ?", sous="Quelle heure est-il ?", dates="lundi 21 → dimanche 27 décembre",
    lettres="G · Ğ · H · F · P", mdp="Saat kaç ?",
    seq=[
        ("3·1", "Lun 21", "G dur et ğ muet", "10 min", "crayon",
         "« Lis les mots et barre chaque ğ, parce qu'on ne le prononce pas. »",
         ["G se lit toujours [gu] : " + tr("gece", "guè-djè", "nuit") + ". Le ğ ne se prononce pas : il allonge la voyelle d'avant.",
          tr("dağ", "daa", "montagne") + " · " + tr("ağaç", "a-atch", "arbre") + " · " + tr("yağmur", "yaa-mour", "pluie") + " · soğuk."],
         readlist(["dağ", "ağaç", "yağmur", "soğuk", "gece"]), False),
        ("3·2", "Mar 22", "Quelle heure est-il ?", "15 min", "une horloge ou une montre (option)",
         "« Lis l'heure sur chaque horloge et écris-la en turc. »",
         [tr("Saat kaç ?", "sa-at katch", "quelle heure est-il ?") + " → « Saat üç. » ; et demie : "
          + tr("buçuk", "bou-tchouk", "et demie") + " → « Saat üç buçuk. »",
          "La petite aiguille noire montre l'heure, la grande (en couleur) les minutes."],
         '<div class="clocks">' + clock(3, 0) + clock(7, 0) + clock(10, 30) + clock(12, 0) + "</div>", False),
        ("3·3", "Mer 23", "H, F, P : la phrase rigolote", "10 min", "une bougie éteinte ou une plume",
         "« Lis la phrase rigolote, puis invente-en une avec les mêmes mots. »",
         ["H est toujours soufflé : " + tr("hava", "ha-va", "air, temps") + ". " + tr("fil", "fil", "éléphant") + " · "
          + tr("pasta", "pas-ta", "gâteau") + " · " + tr("portakal", "por-ta-kal", "orange (le fruit)") + ".",
          "Phrase : « Fil pasta yiyor. » (l'éléphant mange du gâteau). Souffler sur la plume à chaque H !"],
         "", True),
        ("3·4", "Jeu 24", "Ma journée en turc", "15 min", "crayon",
         "« Lis les phrases, puis écris l'heure de ta vraie journée. »" + FETE,
         ["« Saat yedide kalkıyorum. » (je me lève à 7 h) · « Saat sekizde okula gidiyorum. » · « Saat dokuzda yatıyorum. »",
          "Remarque : saat yedi → saat yedi<b>de</b> (à 7 h). La terminaison change un peu selon le nombre."],
         '<p class="mini">kalkıyorum « kal-keu-yo-roumm » = je me lève · okula gidiyorum « o-kou-la gui-di-yo-roumm » = je vais à l\'école · '
         'yatıyorum « ya-teu-yo-roumm » = je me couche</p>' + lines(2), False),
        ("3·5", "Ven 25", "Kurt, saat kaç ?", "10 min", "un grand espace",
         "« Demande l'heure au loup et avance d'autant de pas. »" + FETE,
         ["Papa est le loup (" + tr("kurt", "kourt", "loup") + "), dos tourné. Neyla : « Kurt, saat kaç ? » Papa : « Saat üç ! » → 3 pas.",
          "Quand le loup répond « Saat on iki ! », il se retourne et attrape Neyla. Jeu adapté pour ce livret."],
         "", True),
        ("3·6", "Sam 26", "Les mois de l'année", "15 min", "crayon",
         "« Lis les 12 mois, puis entoure ceux qui ont une lettre propre au turc. »",
         ["Ocak (même mot que dans l'hymne !) et Aralık, c'est le mois de décembre.",
          "Entourer les mois avec ş, ğ, ü, ı : Şubat, Ağustos, Eylül, Mayıs, Kasım, Aralık."],
         '<div class="months">' + "".join(f"<span><b>{m}</b><i>{p}</i></span>" for m, p in [
             ("Ocak", "o-djak"), ("Şubat", "chou-bat"), ("Mart", "mart"), ("Nisan", "ni-sann"), ("Mayıs", "ma-yeuss"),
             ("Haziran", "ha-zi-rann"), ("Temmuz", "tèm-mouz"), ("Ağustos", "a-ous-toss"), ("Eylül", "èy-lul"),
             ("Ekim", "è-kimm"), ("Kasım", "ka-seumm"), ("Aralık", "a-ra-leuk")]) + "</div>", False),
        ("3·7", "Sam 26", "La course aux calculs", "15 min", "4 feuilles avec un calcul, scotch",
         "« Cours jusqu'à un calcul, reviens avec la réponse en turc. »",
         ["Scotcher les 4 calculs au mur, loin les uns des autres.",
          "Neyla court, calcule, revient et dit le résultat en turc. Puis elle l'écrit."],
         calc([("23 + 14 = ___", "yirmi üç artı on dört"), ("45 − 12 = ___", "kırk beş eksi on iki"),
               ("30 + 40 = ___", "otuz artı kırk"), ("58 − 8 = ___", "elli sekiz eksi sekiz")]), True),
        ("3·8", "Dim 27", "L'hymne, vers 3", "15 min", "page de l'hymne",
         "« Lis le vers 3, puis répète-le par morceaux, debout. »",
         ["Redire les vers 1 et 2, debout, en silence.",
          "Lire le vers 3 sur la page de l'hymne, puis le répéter morceau par morceau."],
         "", False),
        ("3·9", "Dim 27", "Problèmes de temps", "15 min", "crayon",
         "« Lis chaque problème et trouve combien d'heures. »",
         ["Neyla lit seule ; papa aide seulement pour les mots nouveaux.",
          "Réponse en turc : « İki saat. »"],
         '<div class="probs">'
         '<p>1. Film saat üçte başlıyor ve saat beşte bitiyor. Film kaç saat sürüyor ? <span class="ans"></span></p>'
         '<p>2. Neyla saat yedide kalkıyor. Saat sekizde okula gidiyor. Kaç saat sonra ? <span class="ans"></span></p>'
         '<p class="mini">başlıyor « bach-leu-yor » = commence · bitiyor « bi-ti-yor » = finit · sürüyor « su-ru-yor » = dure · '
         'sonra « sonn-ra » = après</p></div>', False),
    ])

W[4] = dict(
    titre="Mutlu yıllar !", sous="Bonne année !", dates="lundi 28 décembre → dimanche 3 janvier",
    lettres="J · V · les 29 lettres", mdp="Mutlu yıllar",
    seq=[
        ("4·1", "Lun 28", "J, V et le nom des lettres", "10 min", "page « Mon alphabet complet »",
         "« Récite l'alphabet turc avec le nom des lettres, puis épelle ton prénom. »",
         [tr("jeton", "jè-tonn", "jeton") + " · " + tr("vazo", "va-zo", "vase") + ". J se lit comme en français.",
          "Noms des lettres : a, be, ce, çe, de… (page de l'alphabet). Neyla = ne, e, ye, le, a."],
         "", False),
        ("4·2", "Mar 29", "Le dictionnaire", "15 min", "crayon",
         "« Range les mots dans l'ordre de l'alphabet turc. »",
         ["Attention à l'ordre turc : c puis ç, o puis ö, s puis ş, ı avant i.",
          "Mots : şeker, ocak, çay, sarı, ördek, cep."],
         lines(2), False),
        ("4·3", "Mer 30", "Le compte à rebours de 100", "10 min", "aucun",
         "« Compte à l'envers de dix en dix depuis yüz, puis saute en criant Mutlu yıllar ! »",
         ["Yüz, doksan, seksen, yetmiş… on ! Puis dokuz, sekiz… bir.",
          "Grand saut : " + tr("Mutlu yıllar !", "mout-lou yeul-lar", "bonne année !")],
         "", True),
        ("4·4", "Jeu 31", "Lecture : Yılbaşı", "15 min", "crayon",
         "« Lis l'histoire du réveillon, puis réponds aux questions en turc. »" + FETE,
         ["Lire deux fois, la deuxième fois comme une présentatrice.",
          "Répondre en turc."],
         story("Yılbaşı",
               "Bugün yılın son günü. Akşam bütün aile evde. Babam pasta yapıyor. Nevra ve ben masayı hazırlıyoruz. "
               "Saat on ikide herkes « Mutlu yıllar ! » diyor.",
               [("yılbaşı", "yeul-ba-cheu", "Nouvel An"), ("son gün", "sonn gunn", "dernier jour"), ("bütün aile", "bu-tunn a-i-lè", "toute la famille"),
                ("hazırlıyoruz", "ha-zeur-leu-yo-rouz", "nous préparons"), ("herkes", "hèr-kès", "tout le monde")],
               ["Kim pasta yapıyor ?", "Saat kaçta « Mutlu yıllar » diyorlar ?"]), False),
        ("4·5", "Ven 1er", "Les devinettes", "10 min", "petits cartons",
         "« Lis la devinette et trouve la réponse en turc. »" + FETE,
         ["« Beyaz ve soğuk. Kışın yağar. Ne ? » · « Dört ayağı var, miyav der. Ne ? » · « Kırmızı ve yuvarlak. Ağaçta büyür. Ne ? »",
          "Puis Neyla invente une devinette pour papa ou Nevra."],
         '<p class="mini">kışın « keu-cheunn » = en hiver · yağar « yaa-ar » = tombe (pluie, neige) · der « dèr » = dit · '
         'yuvarlak « you-var-lak » = rond · büyür « bu-yur » = pousse</p>', True),
        ("4·6", "Sam 2", "Le budget du Nouvel An", "15 min", "jetons (pour compter)",
         "« Tu as 30 jetons pour jouer : choisis tes achats et calcule ce qui reste. »",
         ["Prix : kitap (livre) 12 jetons · oyuncak (jouet) 25 jetons · kart (carte) 7 jetons.",
          "Question : « Kaç jeton kalır ? » (combien de jetons reste-t-il ?). C'est un jeu : les vrais jetons ne sont pas dépensés."],
         '<div class="probs"><p>Mon choix : ______________________ Prix total : ______ jetons. Kaç jeton kalır ? <span class="ans"></span></p>'
         '<p class="mini">kitap « ki-tap » = livre · oyuncak « o-youn-djak » = jouet · kalır « ka-leur » = reste · '
         'kumbara « koum-ba-ra » = tirelire</p></div>', False),
        ("4·7", "Sam 2", "L'hymne, vers 4 : la strophe complète", "15 min", "page de l'hymne",
         "« Apprends le vers 4, puis dis les 4 vers d'affilée, debout. »",
         ["Lire le vers 4, le répéter par morceaux.",
          "Réciter la strophe complète (vers 1 à 4), debout, en silence. Pas d'exigence de perfection."],
         "", False),
        ("4·8", "Dim 3", "Le grand quiz du mois", "15 min", "8 cartons-questions cachés",
         "« Trouve une carte cachée, lis la question et réponds en turc. »",
         ["Exemples : « Saat kaç ? » (montrer une horloge) · « Yetmiş = ? » · « Çarşamba'dan sonra ? » · « kedi → pluriel ? »",
          "Chaque bonne réponse = une lettre du mot mystère : KIŞ, puis MUTLU."],
         "", True),
        ("4·9", "Dim 3", "Mon bilan et mon seuil de janvier", "15 min", "livret, page des jetons",
         "« Montre-moi tout ce que tu sais faire, puis choisis ton seuil de janvier. »",
         ["Neyla coche ce qu'elle réussit, puis compte les jetons du mois.",
          "Elle garde ou change son seuil pour janvier."],
         '<div class="bilan">' + "".join(f'<div><i class="cb"></i>{t}</div>' for t in [
             "Je lis les 29 lettres et je dis leur nom", "Je lis un texte de 5 phrases", "Je compte jusqu'à yüz",
             "Je lis l'heure (et demie)", "Je fais le pluriel -lar / -ler", "Je fais une phrase avec var / yok",
             "Je dis les jours et les mois", "Je récite la 1re strophe de l'hymne"]) + "</div>", False),
    ])

# ---------------------------------------------------------------- défis experts (★★)
DEFI = {
    "1·1": "lire « Cumartesi » et « Çarşamba » sans aide.",
    "1·2": "lire et traduire « Kış çok soğuk. »",
    "1·3": "dire les jours à l'envers, de Pazar à Pazartesi.",
    "1·4": "calculer « yirmi artı otuz » et répondre en turc.",
    "1·5": "kitap → ? ; göz → ? (réponses : kitaplar, gözler).",
    "1·6": "raconter l'histoire à Nevra sans regarder le texte.",
    "1·7": "jouer avec " + tr("dün", "dunn", "hier") + " : « Dün Salı. » → courir sur le jour d'avant.",
    "1·8": "inventer un problème en turc pour papa.",
    "1·9": "et pour 40 jetons ? Combien de semaines ?",
    "2·1": "lire et traduire « Kırmızı balık. »",
    "2·2": "trouver un autre mot avec ö ou ü dans la page de l'alphabet.",
    "2·3": "donner les ordres au pluriel : gözler, kulaklar, parmaklar.",
    "2·4": "« doksan dokuz artı bir eşittir … ? »",
    "2·5": "faire une phrase avec yüz « cent » et une avec yüz « visage » (en français, puis en turc avec l'aide de papa).",
    "2·6": "faire une phrase avec deux objets : « Masada bir elma ve bir top var. »",
    "2·7": "deux ordres d'un coup : « Sağ el sarı, sol ayak yeşil ! »",
    "2·8": "écrire une phrase en plus à l'histoire.",
    "2·9": "réciter la table de 2 jusqu'à « iki çarpı on ».",
    "3·1": "lire « Dağda kar var. » et la traduire.",
    "3·2": "« yarım » = midi et demi : « Saat yarım. »",
    "3·3": "inventer une phrase rigolote avec fil, pasta ou portakal.",
    "3·4": "dire sa journée entière à l'oral, sans lire.",
    "3·5": "le loup répond avec « buçuk » : « Saat iki buçuk ! » → 2 pas et demi.",
    "3·6": "lire « Aralık'tan sonra Ocak gelir. » (après décembre vient janvier).",
    "3·7": "inventer un calcul pour papa, à deux chiffres.",
    "3·8": "expliquer le sens du vers 3 avec ses mots.",
    "3·9": "même problème avec « buçuk » : de saat üç à saat dört buçuk ?",
    "4·1": "épeler « Nevra » et « Güler » avec le nom des lettres.",
    "4·2": "ajouter « ışık » et « inek » au bon endroit.",
    "4·3": "compter de 5 en 5 depuis yüz : doksan beş, doksan…",
    "4·4": "écrire une phrase sur son propre réveillon.",
    "4·5": "écrire sa devinette sur un carton.",
    "4·6": "trouver deux achats qui font exactement 30 jetons, ou dire pourquoi c'est impossible.",
    "4·7": "réciter la strophe devant la famille.",
    "4·8": "c'est Neyla qui écrit les questions du quiz pour papa.",
    "4·9": "écrire en turc ce qu'elle a préféré ce mois-ci.",
}


# ---------------------------------------------------------------- rendu des cartes
def card(s):
    code, day, title, dur, mat, cons, steps, ws, duo = s
    duo_tag = '<span class="duo">★ possible avec Nevra</span>' if duo else ""
    return f'''
<div class="card">
  <div class="chead"><span class="code">{code}</span><span class="ctitle">{title}</span>
    <span class="cmeta">{day} · {dur}</span><span class="done"><i class="cb"></i>Réalisée <i class="cb"></i>Jeton</span></div>
  <div class="cline"><span class="lbl">Matériel</span> {mat} {duo_tag}</div>
  <div class="cons"><span class="lbl">Consigne</span> {cons}</div>
  <ol class="steps">{"".join(f"<li>{x}</li>" for x in steps)}</ol>
  {f'<div class="ws">{ws}</div>' if ws else ""}
  <div class="defi"><b>Défi expert ★★</b> {DEFI[code]}</div>
</div>'''


PAGE_NO = [0]


def page(content, section, cls=""):
    PAGE_NO[0] += 1
    n = PAGE_NO[0]
    return f'''
<section class="page {cls}">
  <header class="ph-head"><span><b>Neyla</b> · Mois 2 · Aralık / Décembre 2026</span><span>{section}</span></header>
  <div class="body">{content}</div>
  <footer class="ph-foot">{n}</footer>
</section>'''


# ---------------------------------------------------------------- pages
pages = []

# 1. Couverture
pages.append(f'''
<section class="page cover">
  <div class="cv-top">Livret mensuel de turc · Mois 2 · niveau renforcé</div>
  <div class="cv-month"><span>Aralık</span><small>Décembre 2026</small></div>
  <div class="cv-name">Neyla Güler</div>
  <div class="cv-letters">{"".join(f"<span>{l}</span>" for l in "C Ç Ş I Ö Ü Ğ J".split())}</div>
  <div class="cv-theme"><small>Thème du mois</small>L'hiver, le temps qui passe<br><span>Les 29 lettres, les jours, les mois, l'heure et mes premières histoires</span></div>
  <div class="cv-goals"><h3>Mes 3 objectifs</h3><ol>
    <li>Connaître les 29 lettres turques, leur son et leur nom.</li>
    <li>Lire seule un petit texte de 5 phrases et répondre à des questions en turc.</li>
    <li>Compter jusqu'à 100, lire l'heure et résoudre des problèmes en turc.</li></ol></div>
  <div class="cv-foot">Ce livret appartient à : <b>Neyla</b> &nbsp;·&nbsp; 4 semaines · 36 séquences · un défi expert ★★ sur chaque carte</div>
</section>''')
PAGE_NO[0] += 1


# 2–3. Programme
def week_table(n):
    w = W[n]
    rows = ""
    for code, day, title, dur, *_ in w["seq"]:
        rows += f'<tr><td class="d">{day}</td><td class="c">{code}</td><td>{title}</td><td class="t">{dur}</td><td class="k"><i class="cb"></i></td></tr>'
    return f'''
<div class="week">
  <div class="whead"><span class="wnum">Semaine {n}</span><span class="wtitle">{w["titre"]}</span><span class="wsub">{w["sous"]}</span></div>
  <div class="winfo"><span>{w["dates"]}</span><span>Lettres : <b>{w["lettres"]}</b></span>
    <span>Mot de passe : <b class="acc">{w["mdp"]}</b></span></div>
  <table class="prog"><thead><tr><th>Jour</th><th>N°</th><th>Séquence</th><th>Durée</th><th>Fait</th></tr></thead>
  <tbody>{rows}</tbody></table>
</div>'''


intro = '''<div class="note">
<b>Rythme :</b> 1 séquence de 10 à 15 min les soirs de semaine ; 2 séquences de 15 min le samedi et 2 séquences de 15 min le dimanche
(30 min par jour, soit 1&nbsp;h pour le week-end). <b>Niveau :</b> ce mois-ci, on passe à un niveau proche du CE1-CE2 ; chaque carte a un
<b>défi expert ★★</b>, facultatif, pour quand c'est trop facile. <b>Du 1er au 6 décembre :</b> révision libre de novembre.
<b>Fêtes :</b> les 24, 25, 31 décembre et 1er janvier, les séquences peuvent être décalées. ★ = possible avec Nevra.</div>'''
pages.append(page("<h1>Programme du mois</h1>" + intro + week_table(1) + week_table(2), "Programme hebdomadaire"))
pages.append(page(week_table(3) + week_table(4), "Programme hebdomadaire"))

# 4. Alphabet complet
ALPH = [("A", "a", "[a]", "araba"), ("B", "be", "[b]", "balon"), ("C", "ce", "[dj]", "ceket"), ("Ç", "çe", "[tch]", "çizme"),
        ("D", "de", "[d]", "diş"), ("E", "e", "[è]", "elma"), ("F", "fe", "[f]", "fil"), ("G", "ge", "[gu]", "gül"),
        ("Ğ", "yumuşak ge", "muet", "dağ"), ("H", "he", "[h] soufflé", "hava"), ("I", "ı", "≈ [eu]", "ışık"), ("İ", "i", "[i]", "inek"),
        ("J", "je", "[j]", "jeton"), ("K", "ke", "[k]", "kedi"), ("L", "le", "[l]", "lale"), ("M", "me", "[m]", "masa"),
        ("N", "ne", "[n]", "nar"), ("O", "o", "[o]", "okul"), ("Ö", "ö", "[eu]", "ördek"), ("P", "pe", "[p]", "pasta"),
        ("R", "re", "[r] roulé", "renk"), ("S", "se", "[ss]", "su"), ("Ş", "şe", "[ch]", "şapka"), ("T", "te", "[t]", "top"),
        ("U", "u", "[ou]", "uçak"), ("Ü", "ü", "[u]", "üç"), ("V", "ve", "[v]", "vazo"), ("Y", "ye", "[y]", "yıldız"), ("Z", "ze", "[z]", "zil")]
NOV = set("A E M İ O N U L B T K".split())
acells = "".join(
    f'<div class="ac{" nov" if l in NOV else ""}"><b>{l}</b><span class="an">{n}</span><span class="as">{snd}</span><span class="aw">{w}</span></div>'
    for l, n, snd, w in ALPH)
pages.append(page(f'''<h1>Mon alphabet complet : 29 lettres</h1>
<p class="lead">Chaque case : la lettre, <b>son nom</b> en turc (pour épeler), son son, et un mot-exemple. Les cases grisées sont les
lettres de novembre ; toutes les autres arrivent ce mois-ci.</p>
<div class="agrid">{acells}</div>
<div class="tipbox"><b>À retenir :</b> une lettre = un son, toujours. Les 6 lettres propres au turc : Ç [tch], Ğ (muet, jamais au début d'un mot),
I sans point (≈ « eu »), Ö [eu], Ş [ch], Ü [u]. Les pièges pour une lectrice française : C = [dj], S = [ss] (jamais [z]),
G = [gu] (jamais [j]), U = [ou], E = [è]. Il n'y a pas de Q, W ni X.
<br><span class="mini">Mot nouveau : renk « rènnk » = couleur. Ordre alphabétique turc : c avant ç, ı avant i, o avant ö, s avant ş, u avant ü.</span></div>''',
                  "Alphabet"))

# 5. Lexique
VOC = [
    ("L'hiver", [("kış", "keuch", "hiver"), ("ceket", "djè-kèt", "veste"), ("çizme", "tchiz-mè", "botte"),
                 ("hava", "ha-va", "le temps, l'air"), ("bahçe", "bah-tchè", "jardin"), ("kardan adam", "kar-dann a-damm", "bonhomme de neige")]),
    ("Le temps qui passe", [("bugün", "bou-gunn", "aujourd'hui"), ("yarın", "ya-reunn", "demain"), ("dün", "dunn", "hier"),
                            ("Saat kaç ?", "sa-at katch", "quelle heure est-il ?"), ("buçuk", "bou-tchouk", "et demie"),
                            ("gece", "guè-djè", "nuit")]),
    ("Mon corps (nouveau)", [("saç", "satch", "cheveux"), ("diş", "dich", "dent"), ("parmak", "par-mak", "doigt"),
                             ("sağ", "saa", "droite"), ("sol", "sol", "gauche")]),
    ("Petits mots utiles", [("var", "var", "il y a"), ("yok", "yok", "il n'y a pas"), ("kim ?", "kimm", "qui ?"),
                            ("ne ?", "nè", "quoi ?"), ("çok", "tchok", "très, beaucoup"), ("her", "hèr", "chaque")]),
    ("Les jours", [("Pazartesi", "pa-zar-tè-si", "lundi"), ("Salı", "sa-leu", "mardi"), ("Çarşamba", "tchar-chamm-ba", "mercredi"),
                   ("Perşembe", "pèr-chèmm-bè", "jeudi"), ("Cuma", "djou-ma", "vendredi"), ("Cumartesi", "djou-mar-tè-si", "samedi"),
                   ("Pazar", "pa-zar", "dimanche")]),
    ("Calculer", [("artı", "ar-teu", "plus"), ("eksi", "èk-si", "moins"), ("çarpı", "tchar-peu", "fois"),
                  ("kere", "kè-rè", "fois (dans « iki kere üç »)"), ("eşittir", "è-chit-tir", "égale")]),
]
voc_html = "".join(f'<div class="vblock"><h3>{t}</h3><table class="voc">' +
                   "".join(f'<tr><td class="tk">{a}</td><td class="ph">« {b} »</td><td>{c}</td></tr>' for a, b, c in items) +
                   "</table></div>" for t, items in VOC)
tens = [("10", "on", "onn"), ("20", "yirmi", "yir-mi"), ("30", "otuz", "o-touz"), ("40", "kırk", "keurk"), ("50", "elli", "èl-li"),
        ("60", "altmış", "alt-meuch"), ("70", "yetmiş", "yèt-mich"), ("80", "seksen", "sèk-sènn"), ("90", "doksan", "dok-sann"),
        ("100", "yüz", "yuz")]
num_html = '<div class="nums">' + "".join(f'<div><b>{a}</b><span class="tk">{b}</span><span class="ph">« {c} »</span></div>' for a, b, c in tens) + "</div>"
pages.append(page(f'''<h1>Mes mots de décembre</h1>
<p class="lead">La prononciation entre « » suit les règles de la page « Pour le papa ». Les mots des histoires sont expliqués sous chaque texte.</p>
<div class="vcols">{voc_html}</div>
<h2>Les dizaines jusqu'à 100</h2>{num_html}
<p class="mini">On ajoute l'unité derrière : 47 = kırk yedi, 99 = doksan dokuz. Pas de « soixante-dix » ni de « quatre-vingts » : le turc est
régulier. <b>Pluriel</b> : -lar après a, ı, o, u ; -ler après e, i, ö, ü (top → toplar, kedi → kediler).</p>''', "Lexique"))

# 6–17. Séquences : 3 pages par semaine (3 cartes par page)
for n in range(1, 5):
    seqs = W[n]["seq"]
    head = f'<div class="shead"><span class="wnum">Semaine {n}</span> <b>{W[n]["titre"]}</b> · {W[n]["sous"]}</div>'
    for k, (a, b, lab) in enumerate([(0, 3, "Les soirs · 10 à 15 min"), (3, 6, "Les soirs, puis samedi"),
                                      (6, 9, "Le week-end · 2 séquences de 15 min par jour")]):
        pages.append(page(head + f'<div class="tag">{lab}</div>' + "".join(card(s) for s in seqs[a:b]),
                          f"Séquences · semaine {n}", "seqpage"))

# 18. Hymne : vers 3 et 4 (strophe 1 complète)
VERS = [
    ("Korkma, sönmez bu şafaklarda yüzen al sancak;", "Kork-ma, seun-mèz bou cha-fak-lar-da yu-zènn al sann-djak", "novembre"),
    ("Sönmeden yurdumun üstünde tüten en son ocak.", "Seun-mè-dènn your-dou-moun us-tun-dè tu-tènn ènn sonn o-djak", "novembre"),
    ("O benim milletimin yıldızıdır, parlayacak;", "O bè-nim mil-lè-ti-minn yeul-deu-zeu-deur, par-la-ya-djak", "semaine 3 (séq. 3·8)"),
    ("O benimdir, o benim milletimindir ancak.", "O bè-nim-dir, o bè-nim mil-lè-ti-minn-dir ann-djak", "semaine 4 (séq. 4·7)"),
]
v_html = "".join(
    f'<div class="vers{" old" if w == "novembre" else ""}"><div class="vnum">Vers {i}<small>{w}</small></div>'
    f'<div class="vtxt{" small" if w == "novembre" else ""}">{t}</div><div class="vph">« {p} »</div></div>'
    for i, (t, p, w) in enumerate(VERS, 1))
pages.append(page(f'''<h1>L'hymne du mois · <span class="tk">İstiklal Marşı</span></h1>
<p class="lead">Écrit par le poète Mehmet Akif Ersoy et adopté par la Grande Assemblée nationale de Turquie le 12 mars 1921
(date généralement citée, à confirmer sur une source officielle). Ce mois-ci : <b>les vers 3 et 4</b>. Avec eux, Neyla connaît
toute la première strophe.</p>
{v_html}
<div class="sens"><h3>Ce que ça veut dire (version simplifiée)</h3>
<p>« N'aie pas peur ! Le drapeau rouge qui flotte dans le ciel du matin ne s'éteindra jamais, tant que le dernier foyer de notre pays restera allumé.
C'est l'étoile de mon peuple, elle brillera ! Il est à moi, il n'appartient qu'à mon peuple. » <span class="mini">(traduction libre, non officielle)</span></p>
<p class="mini">Mot à mot (vers 3 et 4) : <b>o</b> il, lui (le drapeau) · <b>millet</b> le peuple, la nation · <b>yıldız</b> étoile ·
<b>parlayacak</b> brillera · <b>benimdir</b> est à moi · <b>ancak</b> seulement.</p></div>
<div class="warn"><b>À vérifier par le papa :</b> texte et traduction à faire vérifier par un locuteur natif. Pour la mélodie,
cherchez vous-même un enregistrement issu d'une source officielle : aucun lien n'est fourni ici. La phonétique est une approximation.</div>
<p class="verif">Texte à vérifier avant apprentissage : comparer avec le texte officiel publié par la Grande Assemblée nationale de Turquie (TBMM).</p>''', "Hymne"))

# 19. Tableau de jetons
DAYS = ["L", "M", "M", "J", "V", "S1", "S2", "D1", "D2"]
grid = "".join(
    f'<tr><th>Semaine {n}</th>' + "".join(f'<td><div class="tok"><small>{d}</small></div></td>' for d in DAYS)
    + '<td><div class="tok bonus"><small>+1</small></div></td></tr>' for n in range(1, 5))
counter = "".join(f'<div class="cnt"><small>{i}</small></div>' for i in range(1, 16))
pages.append(page(f'''<h1>Mon tableau de jetons · <span class="tk">jetonlarım</span></h1>
<p class="lead"><b>1 jeton</b> par séance réalisée : 9 séances par semaine (5 soirs + 2 le samedi + 2 le dimanche) · <b>+1 jeton bonus</b>
si les 9 séances de la semaine sont faites. Maximum : 9 jetons + 1 bonus = 10 par semaine, soit 40 pour le mois.
Les défis experts ne rapportent pas de jeton en plus : ils rapportent la fierté de les avoir réussis !</p>
<table class="tokens"><thead><tr><th></th>{"".join(f"<th>{d}</th>" for d in DAYS)}<th>Bonus</th></tr></thead><tbody>{grid}</tbody></table>
<div class="tokrow">
  <div class="box"><h3>Mon seuil d'échange : comment ça marche</h3>
    <p class="mini">C'est moi qui choisis mon seuil (je l'écris dans la case « Mon seuil du mois »).
    Quand j'atteins mon seuil, je choisis une récompense et mon compteur repart à zéro.
    Ce mois-ci, je peux garder mon seuil de novembre ou le changer (séquence 1·9).</p>
    <h3 style="margin-top:3mm">Mes défis experts réussis</h3><div class="defibox">{"".join("<span>★★</span>" for _ in range(12))}</div></div>
  <div class="box"><h3>Récompense en cours</h3><p>Je vise :</p><div class="wl"></div><div class="wl"></div>
    <h3 style="margin-top:4mm">Mon seuil du mois</h3>
    <div class="big-fill"><span class="fill short"></span> jetons</div></div>
</div>
<h2>Mon compteur vers le seuil</h2>
<p class="mini">Cocher un rond par jeton. Au seuil : on échange, on efface (ou on recommence sur la ligne suivante).</p>
<div class="counter">{counter}</div><div class="counter">{counter}</div>
<h2>Mon journal des échanges</h2>
<table class="journal"><thead><tr><th>Date</th><th>Jetons utilisés</th><th>Récompense choisie</th><th>Jetons gardés en réserve</th></tr></thead>
<tbody>{"<tr><td></td><td></td><td></td><td></td></tr>" * 4}</tbody></table>
<div class="reserve"><b>Ma réserve pour la fin d'année</b> (report de novembre + jetons que je décide de ne pas échanger) : <span class="fill short"></span> jetons
<span class="mini">— en juin, la réserve s'échange contre une grande récompense.</span></div>''', "Tableau de jetons"))

# 20. Catalogue + page du papa
pages.append(page(f'''<h1>Mon catalogue de récompenses</h1>
<p class="lead">À compléter avec Neyla (on garde celui de novembre s'il lui plaît). Le « prix » en jetons est décidé ensemble.</p>
<div class="cat">
 <div><h3>Petites</h3><p class="mini">= mon seuil</p><p class="ex">1 carte à collectionner</p><div class="wl"></div><div class="wl"></div></div>
 <div><h3>Moyennes</h3><p class="mini">= 2 × mon seuil</p><p class="ex">un petit cadeau</p><div class="wl"></div><div class="wl"></div></div>
 <div><h3>Grande</h3><p class="mini">réserve de fin d'année</p><p class="ex">une sortie choisie</p><div class="wl"></div><div class="wl"></div></div>
</div>
<h1 class="papa">Pour le papa</h1>
<div class="pcols">
<div>
<h3>Pourquoi ce mois est plus difficile</h3>
<p>Neyla trouvait novembre trop facile. Ce mois-ci, le niveau se rapproche du CE1-CE2 : les 18 lettres restantes, de vrais petits
textes avec questions, les nombres jusqu'à 100, l'heure, les premières multiplications, la grammaire (pluriel, var / yok).
Chaque carte a un <b>défi expert ★★</b> : si la séquence est trop facile, on passe directement au défi.</p>
<h3>Durée conseillée</h3>
<p>Soir : 10 à 15 min. Week-end : 2 séquences de 15 min le samedi et 2 le dimanche (30 min par jour, soit 1&nbsp;h pour le week-end).
Environ 2 h par semaine. Si une séquence est finie trop vite, faire le défi plutôt que d'allonger.</p>
<h3>Lire la phonétique « … »</h3>
<p class="mini"><b>e</b>→è · <b>u</b>→ou · <b>ü</b>→u · <b>ö</b>→eu · <b>ı</b>→eu · <b>c</b>→dj · <b>ç</b>→tch · <b>ş</b>→ch ·
<b>s</b>→ss · <b>g</b>→gu · <b>h</b> soufflé · <b>r</b> roulé · <b>ğ</b> muet · <b>an, en, on, in</b> jamais nasaux.
Transcriptions approximatives, identiques à celles de novembre.</p>
</div>
<div>
<h3>Conseils</h3>
<ul>
<li>La laisser lire seule d'abord ; aider seulement sur les mots nouveaux (expliqués sous chaque texte).</li>
<li>Valoriser l'effort et la réussite des défis, pas la vitesse.</li>
<li>Lui donner des rôles de grande : maîtresse, lectrice pour Nevra, autrice de devinettes ou de problèmes.</li>
<li>Si un exercice devient trop dur, revenir à la consigne de base, sans le défi. Une séance raccourcie compte.</li>
<li><b>Ne jamais retirer un jeton.</b></li>
</ul>
<h3>Signaux à observer</h3>
<p class="mini"><b>Ennui par facilité :</b> elle bâcle, dit « c'est trop facile » → défi expert tout de suite.<br>
<b>Ennui par difficulté :</b> elle évite, devine au hasard → revenir à l'étape 1, faire avec elle.<br>
<b>Ça marche :</b> elle réutilise les mots, veut lire à Nevra, invente ses propres questions.</p>
<h3>À savoir</h3>
<p class="mini">Adaptation libre inspirée des programmes de CE1-CE2 ; ce n'est pas un programme officiel turc. Les textes, problèmes,
devinettes et le jeu « Kurt, saat kaç ? » ont été écrits pour ce livret : faites-les relire par un locuteur natif.</p>
</div></div>''', "Récompenses · Pour le papa"))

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
h1.papa {{ margin-top: 6mm; padding-top: 4mm; border-top: 0.3mm solid #ccc; }}
h2 {{ font-size: 12pt; margin: 5mm 0 2mm; color: #222; }}
h3 {{ font-size: 10pt; margin: 3mm 0 1mm; color: {ACCENT}; }}
p {{ margin: 0 0 2mm; }}
.lead {{ color: #444; margin-bottom: 4mm; }}
.mini {{ font-size: 8.2pt; color: #555; line-height: 1.35; }}
.tk {{ font-weight: 700; color: #111; }}
.ph {{ color: #666; font-style: italic; font-weight: 400; }}
.acc {{ color: {ACCENT}; }}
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
.cv-letters {{ margin-top: 10mm; display: flex; flex-wrap: wrap; gap: 2.5mm; }}
.cv-letters span {{ width: 13mm; height: 13mm; border: 0.5mm solid {ACCENT}; border-radius: 2mm; display: flex;
  align-items: center; justify-content: center; font-size: 17pt; font-weight: 700; color: {ACCENT}; }}
.cv-letters span:nth-child(3n+1) {{ background: {ACCENT}; color: #fff; }}
.cv-theme {{ margin-top: 12mm; font-size: 24pt; font-weight: 800; line-height: 1.15; }}
.cv-theme small {{ display: block; font-size: 9pt; font-weight: 600; letter-spacing: 1.5pt; text-transform: uppercase; color: #888; margin-bottom: 1.5mm; }}
.cv-theme span {{ font-size: 14pt; font-weight: 500; color: #444; }}
.cv-goals {{ margin-top: 10mm; background: {TINT}; border-radius: 3mm; padding: 5mm 7mm; }}
.cv-goals h3 {{ margin: 0 0 2mm; font-size: 11pt; }}
.cv-goals ol {{ margin: 0; padding-left: 5mm; font-size: 11pt; line-height: 1.6; }}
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
.prog td.t {{ width: 16mm; color: #555; }} .prog td.k {{ width: 10mm; text-align: center; }}

/* imagier */
.lgrid {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 2.5mm; }}
.lcell {{ border: 0.3mm solid #bbb; border-radius: 2mm; padding: 2mm 2.5mm; display: grid;
  grid-template-columns: 15mm 1fr; grid-template-rows: auto auto 1fr; column-gap: 2mm; min-height: 42mm; }}
.lbig {{ grid-row: 1 / 3; font-size: 20pt; font-weight: 800; color: {ACCENT}; line-height: 1.1; }}
.lword b {{ font-size: 12pt; display: block; }} .lword span {{ display: block; font-size: 8pt; }}
.lsound {{ font-size: 7.6pt; color: #666; grid-column: 1 / 3; margin-top: 1mm; }}
.ldraw {{ grid-column: 1 / 3; border: 0.3mm dashed #ccc; border-radius: 1.5mm; margin-top: 1.5mm; min-height: 14mm; }}
.lcell.tip {{ display: block; background: {TINT}; border: none; font-size: 9pt; }}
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
.voc td {{ padding: 0.9mm 1mm; border-bottom: 0.2mm solid #e2e2e2; vertical-align: top; font-size: 8.8pt; }}
.voc td.tk {{ white-space: nowrap; }} .voc td.ph {{ font-size: 8.2pt; }}
.nums {{ display: grid; grid-template-columns: repeat(6, 1fr); gap: 1.5mm; margin-bottom: 2mm; }}
.nums div {{ border: 0.3mm solid #ccc; border-radius: 1.5mm; padding: 1.5mm; text-align: center; }}
.nums b {{ display: block; font-size: 14pt; color: {ACCENT}; }} .nums span {{ display: block; font-size: 8.4pt; }}

/* séquences */
.shead {{ font-size: 11pt; margin-bottom: 1mm; }}
.tag {{ font-size: 8pt; color: #777; text-transform: uppercase; letter-spacing: 1pt; margin-bottom: 2.5mm; }}
.card {{ border: 0.3mm solid #bdbdbd; border-left: 1.2mm solid {ACCENT}; border-radius: 2mm; padding: 2.2mm 3.5mm 2mm;
  margin-bottom: 2.4mm; break-inside: avoid; }}
.chead {{ display: flex; align-items: baseline; gap: 2.5mm; margin-bottom: 0.8mm; }}
.code {{ font-weight: 800; color: {ACCENT}; font-size: 10pt; }}
.ctitle {{ font-weight: 800; font-size: 11pt; flex: 1; }}
.cmeta {{ font-size: 8.4pt; color: #555; white-space: nowrap; background: #f1f1f1; border-radius: 1mm; padding: 0.3mm 1.8mm; }}
.lbl {{ font-size: 7.4pt; text-transform: uppercase; letter-spacing: 0.6pt; color: #888; font-weight: 700; margin-right: 1mm; }}
.cline {{ font-size: 8.8pt; color: #444; }}
.duo {{ float: right; font-size: 8pt; color: {ACCENT}; font-weight: 600; }}
.cons {{ font-weight: 600; margin: 0.6mm 0; }}
.steps {{ margin: 0.5mm 0 0; padding-left: 4.5mm; font-size: 9pt; }}
.steps li {{ margin-bottom: 0.3mm; }}
.ws {{ margin-top: 1.5mm; }}
.wsrow {{ display: flex; gap: 3mm; align-items: stretch; }}
.wsrow > * {{ flex: 1; }}
.done {{ font-size: 8.2pt; color: #444; white-space: nowrap; margin-left: 1mm; }}
.ws-trace {{ display: flex; flex-direction: column; gap: 1mm; }}
.trace {{ height: 11mm; border-bottom: 0.3mm solid #999; border-top: 0.2mm dashed #ddd; position: relative; overflow: hidden; }}
.trace span {{ position: absolute; bottom: -1.6mm; left: 1mm; font-size: 25pt; letter-spacing: 3.2mm; color: #c8c8c8; font-weight: 300; }}
.drawbox {{ border: 0.3mm dashed #aaa; border-radius: 1.5mm; position: relative; }}
.drawbox span {{ position: absolute; top: 1mm; left: 2mm; font-size: 7.8pt; color: #888; }}
.readlist {{ display: flex; flex-wrap: wrap; gap: 2mm; align-content: center; }}
.readlist span {{ border: 0.3mm solid #ccc; border-radius: 1.5mm; padding: 0.3mm 2mm; font-size: 11pt; font-weight: 600; }}
.readlist.big span {{ font-size: 15pt; }}
.calc {{ display: grid; grid-template-columns: 1fr 1fr; gap: 1.5mm 6mm; }}
.calc div {{ display: flex; justify-content: space-between; align-items: baseline; border-bottom: 0.2mm solid #e2e2e2; }}
.calc .op {{ font-size: 13pt; font-weight: 600; }} .calc .tro {{ font-size: 8.2pt; color: #666; font-style: italic; }}
.numgrid {{ display: grid; grid-template-columns: repeat(5, 1fr); gap: 1.2mm; }}
.numgrid div {{ border: 0.3mm solid #ccc; border-radius: 1.2mm; text-align: center; padding: 0.6mm; }}
.numgrid b {{ color: {ACCENT}; font-size: 11pt; display: block; }} .numgrid span {{ font-size: 8.4pt; }}
.idcard {{ display: flex; gap: 3mm; border: 0.4mm solid {ACCENT}; border-radius: 2mm; padding: 2mm; }}
.idphoto {{ width: 20mm; height: 22mm; border: 0.3mm dashed #aaa; font-size: 7.5pt; color: #999; display: flex; align-items: center; justify-content: center; text-align: center; }}
.idtxt {{ flex: 1; display: flex; flex-direction: column; justify-content: space-around; }}
.flag {{ width: 48mm; height: 32mm; flex: 0 0 48mm !important; }}
.phrases {{ display: grid; grid-template-columns: 1fr 1fr; gap: 0.4mm 5mm; }}
.phrases div {{ display: flex; align-items: baseline; gap: 1.5mm; }}
.phrases b {{ font-size: 12pt; }} .phrases span {{ font-size: 8pt; color: #777; margin-left: auto; }}
.dictee {{ display: grid; grid-template-columns: repeat(8, 1fr); gap: 2mm; }}
.dictee div {{ height: 10mm; border-bottom: 0.4mm solid #999; border-left: 0.2mm dashed #ddd; }}
.choice {{ display: flex; gap: 6mm; align-items: center; }}
.bilan {{ display: grid; grid-template-columns: 1fr 1fr; gap: 0.8mm 5mm; font-size: 9pt; }}

/* hymne */
.vers {{ border: 0.3mm solid #bbb; border-radius: 2mm; padding: 4mm 5mm; margin-bottom: 4mm; }}
.vnum {{ font-weight: 800; color: {ACCENT}; font-size: 10pt; }} .vnum small {{ color: #888; font-weight: 500; margin-left: 2mm; }}
.vtxt {{ font-size: 16pt; font-weight: 700; margin: 1.5mm 0; line-height: 1.3; }}
.vph {{ font-size: 11pt; font-style: italic; color: #555; margin-bottom: 2.5mm; }}
.vchunks {{ display: flex; flex-wrap: wrap; gap: 1.5mm; }}
.vchunks span {{ border: 0.3mm solid #ddd; border-radius: 1.2mm; padding: 1mm 2mm; text-align: center; }}
.vchunks b {{ display: block; font-size: 10pt; }} .vchunks i {{ font-size: 8pt; color: #666; }}
.sens {{ background: {TINT}; border-radius: 2mm; padding: 3mm 5mm; margin-bottom: 4mm; }}
.sens h3 {{ margin-top: 0; }} .sens p {{ font-size: 11pt; }} .sens p.mini {{ font-size: 8.4pt; }}
.warn {{ border: 0.4mm solid #333; border-radius: 2mm; padding: 3mm 4mm; font-size: 8.8pt; margin-bottom: 3mm; }}
.tip2 {{ font-size: 9pt; color: #444; }}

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
.big-fill {{ font-size: 14pt; font-weight: 700; margin: 2mm 0 3mm; }}
.nw {{ white-space: nowrap; }}
.oneline {{ white-space: nowrap; font-size: 8.3pt; }}
.verif {{ margin-top: 3mm; font-size: 8.8pt; font-weight: 600; border-top: 0.3mm solid #ccc; padding-top: 2mm; }}
.counter {{ display: flex; gap: 1.8mm; margin-bottom: 2mm; }}
.cnt {{ width: 9mm; height: 9mm; border: 0.4mm solid {ACCENT}; border-radius: 50%; position: relative; }}
.cnt small {{ position: absolute; inset: 0; display: flex; align-items: center; justify-content: center; font-size: 7pt; color: #bbb; }}
.journal th {{ font-size: 8pt; color: #666; text-align: left; border-bottom: 0.4mm solid #999; padding: 1mm; }}
.journal td {{ border-bottom: 0.2mm solid #ccc; height: 7.5mm; }}
.reserve {{ margin-top: 4mm; background: {TINT}; border-radius: 2mm; padding: 3mm 4mm; }}

/* catalogue + papa */
.cat {{ display: grid; grid-template-columns: repeat(3, 1fr); gap: 4mm; }}
.cat > div {{ border: 0.3mm solid #bbb; border-radius: 2mm; padding: 2.5mm 3.5mm; }}
.cat h3 {{ margin: 0; }} .cat .ex {{ color: #aaa; font-style: italic; margin: 1mm 0 0; }}
.pcols {{ display: grid; grid-template-columns: 1fr 1fr; gap: 7mm; font-size: 9pt; }}
.pcols h3:first-child {{ margin-top: 0; }}
.pcols ul {{ margin: 0; padding-left: 4mm; }} .pcols li {{ margin-bottom: 0.8mm; }}

/* décembre : niveau renforcé */
.defi {{ margin-top: 1.2mm; font-size: 8.6pt; background: {TINT}; border-radius: 1mm; padding: 0.8mm 2mm; }}
.defi b {{ color: {ACCENT}; }}
.story {{ border: 0.4mm solid {ACCENT}; border-radius: 2mm; padding: 2mm 3mm; }}
.sttl {{ font-weight: 800; color: {ACCENT}; font-size: 10pt; }}
.sttxt {{ font-size: 12pt; line-height: 1.55; margin: 1mm 0; }}
.qs {{ display: flex; flex-direction: column; gap: 1mm; }}
.qs div {{ display: flex; gap: 2mm; align-items: baseline; }}
.q {{ font-weight: 700; white-space: nowrap; }}
.ans {{ display: inline-block; flex: 1; min-width: 40mm; border-bottom: 0.3mm solid #999; height: 5mm; }}
.probs p {{ display: flex; gap: 2mm; align-items: baseline; margin: 0 0 1.5mm; font-size: 9.6pt; }}
.probs p.mini {{ display: block; font-size: 8pt; }}
.clocks {{ display: flex; gap: 6mm; }}
.clk {{ text-align: center; }} .clk svg {{ width: 24mm; height: 24mm; display: block; margin: auto; }}
.clk span {{ font-size: 8.4pt; }}
.ftab {{ width: 100%; font-size: 9.6pt; }}
.ftab th {{ text-align: left; font-size: 8pt; color: #777; border-bottom: 0.4mm solid #999; padding: 0.6mm 1mm; }}
.ftab td {{ border-bottom: 0.2mm solid #ccc; padding: 0.8mm 1mm; height: 6mm; }}
.ftab td.tk {{ width: 35%; }}
.cols2 {{ display: grid; grid-template-columns: 1fr 1fr; gap: 6mm; }}
.months {{ display: grid; grid-template-columns: repeat(6, 1fr); gap: 1.2mm; }}
.months span {{ border: 0.3mm solid #ccc; border-radius: 1.2mm; text-align: center; padding: 0.8mm; }}
.months b {{ display: block; font-size: 10pt; }} .months i {{ font-size: 7.6pt; color: #666; }}
.agrid {{ display: grid; grid-template-columns: repeat(6, 1fr); gap: 2mm; }}
.ac {{ border: 0.4mm solid {ACCENT}; border-radius: 2mm; padding: 1.5mm 2mm; display: flex; flex-direction: column; min-height: 30mm; }}
.ac.nov {{ border-color: #ccc; background: #f3f3f3; }}
.ac b {{ font-size: 20pt; color: {ACCENT}; line-height: 1.1; }} .ac.nov b {{ color: #777; }}
.ac .an {{ font-size: 8.6pt; font-weight: 700; }} .ac .as {{ font-size: 8pt; color: #555; }} .ac .aw {{ font-size: 8.6pt; font-style: italic; margin-top: auto; }}
.tipbox {{ background: {TINT}; border-radius: 2mm; padding: 3mm 4mm; margin-top: 4mm; font-size: 9pt; }}
.defibox {{ display: flex; flex-wrap: wrap; gap: 1.5mm; }}
.defibox span {{ border: 0.4mm solid {ACCENT}; border-radius: 1mm; padding: 0.5mm 1.5mm; font-size: 8pt; color: #ccc; }}
.vers.old {{ border-style: dashed; }} .vtxt.small {{ font-size: 12pt; }}
'''

HTML = f'''<!doctype html>
<html lang="fr"><head><meta charset="utf-8"><title>Neyla · Mois 2 · Décembre 2026</title>
<style>{CSS}</style></head><body>{"".join(pages)}</body></html>'''

# « week-end » ne doit jamais être coupé au trait d'union en fin de ligne
HTML = re.sub(r"([Ww]eek-end)", r'<span class="nw">\1</span>', HTML)
OUT.write_text(HTML, encoding="utf-8")
print(f"{OUT} · {PAGE_NO[0]} pages")
