<div align="center">
  <img src="Assets/Icons/icon.svg" alt="Zom Nom Defense Icon" width="128" height="128">
  
  # Zom Nom Defense: Click. Aim. Survive.
  
  <a href="https://saebyn.itch.io/zom-nom-defense">download at Itch.io</a>
</div>

A lighthearted zombie tower defense game with a click-to-kill twist, built with Godot 4.

> 🧟‍♂️ Defend Survivors from Waves of zombies with a mouse or controller. Defeat zombies for Scrap, build automated Turrets, and make permanent Tech Tree choices that shape your playstyle.

---

## 🎮 What Is This?

**Zom Nom Defense** is a lo-fi, chaotic tower defense/clicker hybrid where:
- You **click zombies** to deal manual damage and earn "scrap"
- You spend scrap to **place obstacles and turrets** to automate defense
- You **defend survivors** on a car, by a campfire, or at an inflatable pool party
- You **earn XP** to meet Player Level requirements for new buildings and click upgrades
- You make **permanent strategic choices** in a branching tech tree (choose Double Tap or Shock Click)

**Genre**: Tower Defense / Clicker Hybrid  
**Platform**: PC (Steam release: **Not implemented**; under consideration)\
**Tone**: Silly but strategic - light-hearted post-apocalypse chaos

---

## ⚠️ Work in Progress

This is a **part-time passion project**. Core systems are functional, but many features and content are still in development.

See the [Game Design Document](docs/zom_nom_defense_gdd.md) for feature status, the [open issues](https://github.com/saebyn/zom-nom-defense/issues?q=is%3Aissue+is%3Aopen) for known bugs and feature requests, and the [project boards](https://github.com/saebyn/zom-nom-defense/projects) for development priorities.

---

## 📺 Watch Development Live!

This game is being developed **live on stream**!

**🔴 Twitch**: [twitch.tv/saebyn](https://twitch.tv/saebyn)  
**📅 Schedule**: Sunday mornings  
**🎥 VODs**: [@saebynVODs on YouTube](https://www.youtube.com/@saebynVODs)

Come hang out, watch the chaos unfold, and see how the sausage gets made! 🧟‍♂️✨

---

## 🚀 Getting Started

### Prerequisites

- Godot Engine **4.7.x**. Use [4.7.2 stable](https://godotengine.org/download/archive/4.7.2-stable/) to match CI and the release export templates.

### Running the Game

1. Clone this repository with submodules:
   ```bash
   git clone --recurse-submodules <repository-url>
   ```
   Or if already cloned:
   ```bash
   git submodule update --init --recursive
   ```
2. Open the project in Godot by importing the `project.godot` file
3. Press F5 or click the "Play" button to run the game

### Controller

Move the pointer with the right stick. Aim at a zombie and press **A / Cross** to attack, or aim at a Scrap Pickup to collect Scrap.

| Control | Default action |
|---|---|
| Left stick | Pan the camera |
| Bumpers / triggers | Rotate the camera / zoom out and in |
| Left / right stick click | Focus on Survivors / zoom all the way out |
| D-pad left / right | Select the previous / next occupied Hotbar slot. During placement, rotate the Building. |
| A / Cross | Attack, collect Scrap, place a Building, confirm a choice, or advance dialogue |
| B / Circle | Cancel placement or go back |
| X / Square | Remove a Building, or customize a Hotbar slot under the pointer |
| Y / Triangle | Toggle the Tech Tree |
| D-pad up / down | Speed up / slow down, including pause at the lowest speed |
| Start / Back | Pause menu / statistics |

In menus, use the D-pad to move focus or the right stick to point and **A / Cross** to click. Hold it to drag. Use the bumpers to switch Settings tabs. **Settings → Controller** and **Settings → Keybindings** can be changed and reset separately.

### Debug tools

Enable `zom_nom_defense/debug/enable_tools` in Project Settings to make Test Scenario available in Scenario Select. During any Scenario, point at the ground and use these shortcuts to spawn a zombie at the cursor:

| Shortcut | Zombie |
|---|---|
| Z | Basic |
| Ctrl+Z | Sprinter |
| Shift+Z | Tank |
| Alt+Z | Boss |

### Running Tests

This project uses [GUT (Godot Unit Testing)](https://github.com/bitwes/Gut) for automated testing.

```bash
./run_tests.sh
```

See [tests/README.md](tests/README.md) for more details.

---

## 📚 Documentation

Project documentation and authoring guides:

- **[Game Design Document](docs/zom_nom_defense_gdd.md)** - Full game vision
- **[Ubiquitous Language](docs/UBIQUITOUS_LANGUAGE.md)** - Canonical domain terminology for code and docs
- **[Architecture](docs/ARCHITECTURE.md)** - System architecture, camera boundaries, spawn areas
- **[Class Hierarchy](docs/CLASS_HIERARCHY.md)** - Naming conventions and complete class reference
- **[Tech Tree Editor](addons/tech_tree_editor/README.md)** - How to author and validate tech nodes in Godot
- **[Visual Style Guide](docs/visual_style_guide.md)** - Art direction, color palette, and UI theme
- **[Logging](docs/LOGGING.md)** - `MyLogger` API reference
- **[Adding Settings](docs/adding_settings.md)** - How-to guide for new settings
- **[Links](docs/LINKS.md)** - Helpful resources, tools, and reference links collected during development

---

## 🤝 Contributing & Feedback

Feedback and contributions are welcome! The best places to start:

- 🐛 **[Open Issues](https://github.com/saebyn/zom-nom-defense/issues?q=is%3Aissue+is%3Aopen)** — bug reports, feature requests, and help-wanted items
- 🗺️ **[Project Boards](https://github.com/saebyn/zom-nom-defense/projects)** — roadmap and current development priorities
- 💬 Drop by the [Twitch stream](https://twitch.tv/saebyn) on Sunday mornings to chat live

When filing a bug, please include reproduction steps. Balance feedback and design suggestions are also very welcome!

---

## 📜 License

This project is licensed under the GNU Affero General Public License v3.0 - see the [LICENSE](LICENSE) file for details.

---

## 🎮 Why "Zom Nom Defense"?

Because zombies go "nom nom nom" and puns are mandatory in lighthearted apocalypse games. 🧟‍♂️🍔

**Tagline**: Click. Aim. Survive.

---

**Built with** [Godot 4](https://godotengine.org/) | **Repo**: [github.com/saebyn/zom-nom-defense](https://github.com/saebyn/zom-nom-defense)
