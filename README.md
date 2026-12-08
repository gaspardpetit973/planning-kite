# Planning kite & wing — Guyane

Application qui place automatiquement les cours de kite et de wing sur les créneaux où le vent,
la marée et la météo sont bons.

**Ouvrir l'appli : https://gaspardpetit973.github.io/planning-kite/**

## Comment ça marche

- **Vent, rafales, pluie, nuages** : AROME Outre-mer Guyane 2,5 km (Météo-France) pour les 48 premières
  heures, puis ECMWF IFS-HRES. Les autres modèles de Windguru (GFS, ICON, GDPS) sont dans le menu.
- **Marée et houle** : Open-Meteo (modèle, heures de pleine et basse mer fiables, hauteur approximative).
- Toutes les 3 heures, GitHub lance `arome_guyane.py`, qui télécharge la dernière prévision AROME
  (données ouvertes Météo-France, Licence Ouverte 2.0) et publie `arome.json` avec la page.

## Bon à savoir

- Les élèves, les cours confirmés et les réglages restent **dans le navigateur** de chaque appareil.
  Ils ne sont pas dans ce dépôt et ne sont pas partagés entre le téléphone et l'ordinateur.
- Pour forcer une mise à jour AROME : onglet **Actions** → « Mise à jour AROME et page » → **Run workflow**.

Sources : [AROME Outre-mer Guyane](https://www.data.gouv.fr/datasets/paquets-arome-outre-mer-guyane-resolution-0-025deg-1) ·
[Open-Meteo](https://open-meteo.com)
