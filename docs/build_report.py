"""Regenerate the project report from measured benchmark CSV files."""
from __future__ import annotations

import csv
from pathlib import Path
from xml.sax.saxutils import escape

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle,
    Image, PageBreak, Preformatted,
)

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "docs" / "report.pdf"
TMP = ROOT / "tmp" / "pdfs"
TMP.mkdir(parents=True, exist_ok=True)

FONT_PAIRS = [
    (r"C:\Windows\Fonts\arial.ttf", r"C:\Windows\Fonts\arialbd.ttf"),
    ("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
     "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"),
    ("/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf",
     "/usr/share/fonts/truetype/liberation2/LiberationSans-Bold.ttf"),
]
font_pair = next(((a,b) for a,b in FONT_PAIRS if Path(a).exists() and Path(b).exists()), None)
if font_pair:
    pdfmetrics.registerFont(TTFont("BodyFont", font_pair[0]))
    pdfmetrics.registerFont(TTFont("BodyFont-Bold", font_pair[1]))
else:
    raise RuntimeError("An Arial, DejaVu Sans or Liberation Sans font pair is required")

with (ROOT / "results" / "lookup.csv").open(newline="") as f:
    lookup = list(csv.DictReader(f))
with (ROOT / "results" / "failure.csv").open(newline="") as f:
    failure = list(csv.DictReader(f))
with (ROOT / "results" / "republication.csv").open(newline="") as f:
    republish = list(csv.DictReader(f))[0]

sizes = [int(x["nodes"]) for x in lookup]
fig, axes = plt.subplots(1, 2, figsize=(7.1, 3.1))
axes[0].plot(sizes, [float(x["lookup_mean_us"])/1000 for x in lookup], "o-", color="#1f77b4")
axes[0].set(xlabel="Nombre de pairs", ylabel="Temps moyen (ms)", title="GET")
axes[1].plot(sizes, [float(x["join_mean_us"])/1000 for x in lookup], "s-", color="#ef7d23")
axes[1].set(xlabel="Nombre de pairs", ylabel="Temps moyen (ms)", title="JOIN")
for ax in axes:
    ax.grid(alpha=.25)
fig.tight_layout()
CHART = TMP / "latencies.png"
fig.savefig(CHART, dpi=180)
plt.close(fig)

styles = getSampleStyleSheet()
styles.add(ParagraphStyle(name="TitleFr", fontName="BodyFont-Bold", fontSize=22, leading=27,
                          alignment=TA_CENTER, textColor=colors.HexColor("#17365A"), spaceAfter=12))
styles.add(ParagraphStyle(name="SubFr", fontName="BodyFont", fontSize=11, leading=15,
                          alignment=TA_CENTER, textColor=colors.HexColor("#455A64"), spaceAfter=22))
styles.add(ParagraphStyle(name="H1Fr", fontName="BodyFont-Bold", fontSize=13, leading=17,
                          textColor=colors.HexColor("#17365A"), spaceBefore=14, spaceAfter=7))
styles.add(ParagraphStyle(name="BodyFr", fontName="BodyFont", fontSize=9.4, leading=14, spaceAfter=8))
styles.add(ParagraphStyle(name="SmallFr", fontName="BodyFont", fontSize=8, leading=11, spaceAfter=5))
styles.add(ParagraphStyle(name="CodeFr", fontName="Courier", fontSize=8, leading=11,
                          leftIndent=8, spaceBefore=4, spaceAfter=10))

story = []
def title(s): story.append(Paragraph(escape(s), styles["H1Fr"]))
def para(s): story.append(Paragraph(s, styles["BodyFr"]))
def code(s): story.append(Preformatted(s, styles["CodeFr"]))
def table(headers, rows, widths=None):
    data = [[Paragraph(escape(str(v)), styles["SmallFr"]) for v in headers]]
    data += [[Paragraph(escape(str(v)), styles["SmallFr"]) for v in row] for row in rows]
    t = Table(data, colWidths=widths, repeatRows=1, hAlign="LEFT")
    t.setStyle(TableStyle([
        ("BACKGROUND", (0,0), (-1,0), colors.HexColor("#DFEAF4")),
        ("GRID", (0,0), (-1,-1), .35, colors.HexColor("#CAD5DF")),
        ("VALIGN", (0,0), (-1,-1), "TOP"),
        ("LEFTPADDING", (0,0), (-1,-1), 6),
        ("RIGHTPADDING", (0,0), (-1,-1), 6),
        ("TOPPADDING", (0,0), (-1,-1), 5),
        ("BOTTOMPADDING", (0,0), (-1,-1), 5),
    ]))
    story.append(t)
    story.append(Spacer(1, 8))

story += [Spacer(1, 34*mm), Paragraph("Kademlia DHT en Erlang", styles["TitleFr"]),
          Paragraph("Conception, implémentation et évaluation expérimentale", styles["SubFr"])]
para("Projet ADCC - sujet Kademlia. Rapport généré à partir du code et des fichiers CSV du dépôt. "
     "Les chiffres présentés ci-dessous proviennent d'une exécution locale réelle, et non des graphiques illustratifs du document préparatoire.")
title("1. Introduction")
para("Une table de hachage distribuée permet de retrouver une valeur par sa clé sans serveur central. "
     "Chaque pair possède une partie des données et une connaissance partielle du réseau. Ce projet réalise "
     "les mécanismes essentiels de Kademlia avec des processus Erlang communiquant par PID.")
title("2. Fondements théoriques")
para("Kademlia définit la distance entre deux identifiants par leur XOR : d(a,b) = a bxor b. "
     "Les contacts sont regroupés en buckets suivant le bit le plus significatif de cette distance. "
     "La symétrie du XOR rend utiles les informations apprises par les requêtes entrantes. "
     "Le papier de Maymounkov et Mazières décrit aussi des recherches parallèles asynchrones et le stockage "
     "près de la clé [1].")
story.append(PageBreak())
title("3. Exigences retenues")
table(["Exigence", "Réalisation"], [
    ("Concurrence", "Un gen_server par pair ; opérations longues dans des travailleurs"),
    ("RPC", "PING, STORE, FIND_NODE, FIND_VALUE ; nonce de 16 octets"),
    ("Routage", "k buckets, capacité k, ordre LRU, PING avant remplacement"),
    ("Données", "k réplicas cibles ; republication toutes les t secondes"),
    ("Validation", "EUnit, Common Test, stress test de 1 000 pairs"),
], [43*mm, 132*mm])
title("4. Architecture")
para("Le premier pair n'est qu'un point d'entrée. JOIN vérifie sa disponibilité, lance FIND_NODE sur son propre ID "
     "et apprend les contacts obtenus. Chaque pair garde son état local : ID, buckets, valeurs et entrées dont il est "
     "propriétaire. Les réponses aux RPC sont envoyées directement au processus de travail émetteur ; le pair peut "
     "répondre à d'autres messages pendant une recherche.")
title("5. Choix de conception")
para("Le paramètre pédagogique k est partagé entre la largeur des ID, la capacité des buckets et le nombre de "
     "réplicas. Ce choix suit le sujet fourni, bien que l'article distingue ces quantités. Les recherches explorent "
     "les contacts découverts par lots d'au plus alpha. Cette politique favorise une terminaison claire dans ce "
     "simulateur, au prix de RPC supplémentaires par rapport à une recherche Kademlia optimisée.")
para("Une copie issue de STORE ne republie pas automatiquement la valeur. Seul le pair qui a appelé PUT marque "
     "la clé comme propriétaire. Cela évite une cascade de republications et permet de reconstituer les réplicas "
     "tant que ce pair reste disponible.")
title("6. Implémentation - extraits")
code("distance(A, B) -> A bxor B.\n\nNonce = crypto:strong_rand_bytes(16),\nPeer ! {rpc, Nonce, SelfId, SelfNode, Payload, ReplyPid}.")
para("Le travailleur associe chaque réponse à son nonce et applique rpc_timeout aux réponses manquantes. "
     "Les pairs non répondants sont retirés de la table locale ; la recherche continue avec les autres candidats.")
story.append(PageBreak())
title("7. Protocole et JOIN")
para("La requête est {rpc, Nonce, SenderId, SenderNodePid, Payload, ReplyPid}. La réponse est "
     "{rpc_reply, Nonce, ResponderId, ResponderPid, Result}. Le ReplyPid supplémentaire sépare l'identité "
     "du pair du processus qui attend la réponse. Un PING précède le remplacement d'un contact dans un bucket plein.")
title("8. Tolérance aux pannes")
para("PUT cherche les k ID les plus proches et tente STORE jusqu'à k confirmations ou épuisement des candidats. "
     "FIND_VALUE interroge progressivement les pairs joignables. Le test ciblé arrête jusqu'à k-1 des cinq "
     "réplicas, puis cherche depuis un sixième pair qui ne stocke pas la valeur. Le propriétaire survivant "
     "republie périodiquement les entrées éligibles.")
title("9. Méthode de test")
para("Les mesures utilisent Erlang/OTP 29.1.2 sur Windows, avec tous les pairs dans une seule VM. "
     "Configuration de scalabilité : k=20, alpha=3, timeout=100 ms, t=600 s. Chaque taille utilise une "
     "création progressive, un PUT, puis 10 GET pour 10 pairs ou 20 GET pour les autres tailles. "
     "Les durées sont mesurées en microsecondes avec timer:tc. Une seule série a été exécutée ; "
     "les moyennes ne sont pas accompagnées d'intervalles de confiance.")
title("10. Résultats expérimentaux")
rows = [(x["nodes"], f'{float(x["join_mean_us"])/1000:.2f}',
         f'{float(x["lookup_mean_us"])/1000:.3f}',
         f'{float(x["lookup_p95_us"])/1000:.3f}',
         f'{x["successes"]}/{x["trials"]}') for x in lookup]
table(["Pairs", "JOIN moyen (ms)", "GET moyen (ms)", "GET P95 (ms)", "Succès"], rows,
      [24*mm, 42*mm, 42*mm, 40*mm, 27*mm])
story.append(Image(str(CHART), width=170*mm, height=74*mm))
story.append(PageBreak())
title("10. Résultats expérimentaux - pannes")
table(["Réplicas en panne", "Succès", "GET moyen (ms)"],
      [(f'{x["failed_replicas"]}/5',f'{x["successes"]}/{x["trials"]}',
        f'{float(x["lookup_mean_us"])/1000:.3f}') for x in failure],
      [57*mm, 45*mm, 73*mm])
para(f"Avec k=4 et t=1 s, un réplica de remplacement a reçu la valeur après "
     f"{float(republish['restore_time_us'])/1000:.0f} ms "
     f"(restauration observée : {republish['restored']}). "
     "Ce délai dépend du timer et ne garantit pas une borne pour toutes les pannes.")
title("11. Limites")
para("Le test s'exécute dans une seule VM : les latences réseau, partitions, pertes de paquets et sécurité des "
     "messages ne sont pas évaluées. Les valeurs sont volatiles ; il n'y a pas de persistance ni de résolution "
     "de conflits. La détection de collision d'ID est locale, donc un petit espace peut encore créer des "
     "doublons. La republication cesse si le pair propriétaire tombe ; les copies passives ne deviennent pas "
     "automatiquement propriétaires. Le benchmark teste une clé et une exécution par taille.")
title("12. Conclusion")
para("Les tests unitaires et d'intégration valident les opérations RPC, la recherche, la réplication et la "
     "republication. La série de 1 000 pairs a obtenu 20 GET réussis sur 20, avec un temps moyen observé "
     f"de {float(lookup[-1]['lookup_mean_us'])/1000:.3f} ms. Le scénario k-1 pannes a récupéré "
     f"la valeur dans {failure[-1]['successes']} recherches sur {failure[-1]['trials']}. "
     "Ces résultats démontrent le fonctionnement du simulateur dans la configuration testée.")
title("13. Références")
para("[1] P. Maymounkov et D. Mazières, <i>Kademlia: A Peer-to-peer Information System Based on the XOR Metric</i>, IPTPS 2002. "
     "https://pdos.csail.mit.edu/~petar/papers/maymounkov-kademlia-lncs.pdf")
para("[2] Erlang/OTP, documentation de gen_server. https://www.erlang.org/doc/apps/stdlib/gen_server.html")

def footer(canvas, doc):
    canvas.saveState()
    canvas.setFont("BodyFont", 8)
    canvas.setFillColor(colors.HexColor("#607080"))
    canvas.drawString(18*mm, 14*mm, "Kademlia DHT - rapport expérimental")
    canvas.drawRightString(192*mm, 14*mm, str(doc.page))
    canvas.restoreState()

doc = SimpleDocTemplate(str(OUT), pagesize=A4, rightMargin=18*mm, leftMargin=18*mm,
                        topMargin=18*mm, bottomMargin=20*mm,
                        title="Kademlia DHT en Erlang - rapport experimental",
                        author="Projet ADCC")
doc.build(story, onFirstPage=footer, onLaterPages=footer)
print(OUT)
