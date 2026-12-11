# Emploi du temps

Script AutoHotkey pour Windows : ton emploi du temps de la semaine s'affiche par-dessus l'écran tant que tu maintiens un raccourci.
Marche avec n'importe quel lien iCal (`.ics`) : ADE, Google Agenda, Outlook…

- grille de la semaine, une couleur par matière, salle en gras, enseignants
- trait rouge à l'heure actuelle
- carte « en cours » / « prochain cours » avec le temps restant
- flèches ← → pour changer de semaine, ↑ ou ↓ pour revenir à la semaine en cours
- copie locale : marche hors ligne, mise à jour toutes les 3 h

## Installation

1. Installe **AutoHotkey v2** : https://www.autohotkey.com
2. Télécharge ce dépôt (**Code > Download ZIP**) et décompresse-le où tu veux.
3. Double-clique sur `emploi-du-temps.ahk`. Une icône **H** apparaît près de l'horloge et un `config.ini` est créé.
   Clic droit sur l'icône > **Modifier la config**, colle ton lien iCal après `url=`, enregistre, puis clic droit > **Reload Script**.
4. Pour qu'il se lance avec Windows : clic droit sur l'icône **H** > **Lancer au démarrage**.

## Trouver ton lien iCal

- **ADE** : dans l'emploi du temps, l'option d'export (souvent une icône de calendrier ou « Exporter l'agenda ») donne un lien qui finit par `calType=ical…`.
- **Google Agenda** : Paramètres de l'agenda > Intégrer l'agenda > *Adresse secrète au format iCal*.
- **Outlook** : Paramètres > Calendrier > Calendriers partagés > Publier un calendrier > lien *ICS*.

Ton lien reste dans `config.ini`, qui n'est jamais envoyé sur GitHub (`.gitignore`).

## Choisir le raccourci

Clic droit sur l'icône **H** > **Modifier la config**, change `raccourci=`, enregistre, puis clic droit > **Reload Script**.

| Touche(s) | À écrire |
|---|---|
| Win + Maj + E | `#+e` (par défaut) |
| Ctrl + Maj + F1 | `^+F1` |
| Verr. Maj + E | `CapsLock & e` |
| Touche Copilot | `+#F23` |
| AltGr + Copilot | `<^>!+#F23` |

Symboles : `#` Win, `+` Maj, `^` Ctrl, `!` Alt, `<^>!` AltGr. Liste des noms de touches : https://www.autohotkey.com/docs/v2/KeyList.htm

`mode=maintenir` : visible tant que tu gardes la touche enfoncée. `mode=basculer` : un appui affiche, un autre cache. Échap ferme toujours.

## Licence

MIT
