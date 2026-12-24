# OCU Game Jam

A Godot roguelike web crawler developed for the OCU Game Jam. It turns a user-entered website into an encounter, with cards, points, XP, and upgrades carried into later battles.

## Features

- Scrapes a URL's title, HTML size, links, stylesheets, scripts, images, and page fragments.
- Uses that scraped data to build enemy cards and encounters.
- Includes drag-and-drop card combat, sacrifice actions, XP/level progression, points, and a card shop.
- Adds card rewards after wins and lets the player follow scraped links as the next encounter.
- Built in Godot 4.6 with a separate Python scraper using `requests` and `BeautifulSoup`.

## Run

The Godot project and export presets are present. From the project directory:

```sh
cd ocugamejam
godot --path .
```

The scraper dependencies are listed in `build/linux/scraper/requirements.txt`.
