# Pulse Symbols Third-Party Notices

`PulseSymbols-Regular.ttf` is a separate font asset distributed alongside Pulse (GPL-3.0). It is derived from the audited Private Use Area subsets of Nerd Fonts v3.5.1 `SymbolsNerdFontMono-Regular.ttf` (`NerdFontsSymbolsOnly.tar.xz`, SHA-256 `01172f37db8543edb102e5cb5c64101c9f4686630804d49b419aa07b23a69996`), built reproducibly by `tools/fonts/build-symbols.py`.

## Combined font license and modifications

Because this combined font incorporates SIL Open Font License 1.1 font components (Font Awesome Free, Pomicons, Weather Icons), `PulseSymbols-Regular.ttf` as a whole is licensed under the **SIL Open Font License, Version 1.1** (`licenses/sil-ofl-1.1.txt`), separate from Pulse's GPL-3.0 source code. The symbols taken from the other sets also keep the licenses in the table below, and their notices must stay with the font. It is renamed to **Pulse Symbols** (`PulseSymbols-Regular`) to respect all Reserved Font Names (`Font Awesome`, `Pomicons`, `Bitstream`, `Vera`) and to distinguish it from upstream Nerd Fonts.

Modifications made by `tools/fonts/build-symbols.py`:
- Removed all Font Logos glyphs (`U+F300..U+F385`) and all 14 non-PUA glyphs.
- Scaled standard icons to fit a `0.60 em` monospace cell (`advanceWidth = 1228` at `UPM = 2048`) and scaled Powerline separators (`U+E0B0..U+E0D7`) across the full Menlo `1.1x` cell height (`[-602, 2020]`).
- Aligned `OS/2` and `hhea` metrics with Menlo (`ascent = 1901`, `descent = -483`, `lineGap = 0`).
- Dropped FontForge private/hinting tables (`PfEd`, `cvt `, `GDEF`, `gasp`), set `post` format 3.0, and fixed timestamps for reproducible output.
- Replaced all `name` table entries to remove Reserved Font Names and upstream font names.

## Included icon sets

| Icon set | Upstream source | Version (pinned via Nerd Fonts v3.5.1) | License | RFN / notes | Codepoint ranges | Count |
| --- | --- | --- | --- | --- | --- | ---: |
| Pomicons | https://github.com/gabrielelana/pomicons | 1.001 (`d04478259e7b`) | SIL OFL 1.1 | RFN: `Pomicons` (`licenses/pomicons-ofl-1.1.txt`) | `U+E000..U+E00A` | 11 |
| Powerline Symbols | https://github.com/powerline/powerline | 1.000 (`11808cbe5c16`) | MIT | `licenses/powerline-symbols-mit.txt` | `U+E0A0..U+E0A2`, `U+E0B0..U+E0B3` | 7 |
| Powerline Extra | https://github.com/ryanoasis/powerline-extra-symbols | 1.200 (`ae05de7c51f6`) | MIT | Non-PUA `U+2630` excluded (`licenses/powerline-extra-mit.txt`) | `U+E0A3`, `U+E0B4..U+E0C8`, `U+E0CA`, `U+E0CC..U+E0D7` | 33 |
| Font Awesome Extension | https://github.com/AndreLZGava/font-awesome-extension | 0.0.3 (`09d80249058e`) | MIT | `licenses/font-awesome-extension-mit.txt` | `U+E200..U+E2A9` | 170 |
| Weather Icons | https://github.com/erikflowers/weather-icons | 2.0.10 (`a85ba96d252d`) | SIL OFL 1.1 | Declared in upstream README (`licenses/weather-icons-readme-ofl-1.1.md`, `licenses/sil-ofl-1.1.txt`) | `U+E300..U+E3EB` | 228 |
| Seti-UI + Nerd Fonts Custom | https://github.com/jesseweed/seti-ui & https://github.com/ryanoasis/nerd-fonts | 0.8.1 (`2d6c5e68b4de`) / 3.5.1 | MIT | `licenses/seti-ui-mit.md`, `licenses/nerd-fonts-license.md` | `U+E5FA..U+E6BB` | 194 |
| Devicons (+ Vorillaz Devicons) | https://github.com/devicons/devicon & https://github.com/vorillaz/devicons | 2.17.0 (`54cfe13ac10e`) / 1.8.1 | MIT | `licenses/devicons-mit.txt` (Vorillaz MIT declared in upstream README) | `U+E700..U+E958` | 601 |
| Codicons | https://github.com/microsoft/vscode-codicons | 0.0.45 (`43b423c3ded3`) | CC BY 4.0 (code: MIT) | `licenses/codicons-cc-by-4.0.txt`, `licenses/codicons-code-mit.txt` | `U+EA60..U+EC84` | 540 |
| Font Awesome Free | https://github.com/FortAwesome/Font-Awesome | 6.5.1 (`deeea78c52bf`) + 7.3.1 `fa-volume` | SIL OFL 1.1 (fonts) / CC BY 4.0 (icons) | RFN: `Font Awesome` (`licenses/font-awesome-ofl-1.1-cc-by-4.0.txt`) | `U+ED00..U+EDFF`, `U+EE0C..U+F2FF` | 1476 |
| Progress Indicators (`extraglyphs.sfd`) | https://github.com/source-foundry/Hack | 3.003 (`b47d21f808fb`) | MIT / Bitstream Vera | RFNs: `Bitstream`, `Vera` (`licenses/hack-mit-bitstream-vera.md`) | `U+EE00..U+EE0B` | 12 |
| Octicons | https://github.com/primer/octicons | 18.3.0 (`680a88807991`) | MIT | Non-PUA `U+2665`, `U+26A1` excluded (`licenses/octicons-mit.txt`) | `U+F400..U+F533` | 308 |
| Material Design Icons | https://github.com/Templarian/MaterialDesign-Font | Oct 6, 2022 (`d72e30826e67`) | Apache 2.0 (Pictogrammers Free License) | `licenses/materialdesign-pictogrammers-free.txt`, `licenses/apache-2.0.txt` | `U+F0001..U+F1AF0` | 6896 |

Total glyphs: **10,476**.

## Excluded sets and missing codepoints

### Non-PUA codepoints (14 excluded)

Excluded so `Pulse Symbols` never overrides ordinary text, symbols, emoji, or box drawing:
- `U+23FB..U+23FE`, `U+2B58`: IEC Power Symbols (5)
- `U+2630`: Trigram for Heaven (1)
- `U+2665`: Black Heart Suit (1)
- `U+26A1`: High Voltage Sign (1)
- `U+276C..U+2771`: Heavy Angle Brackets (6)

### Font Logos (`U+F300..U+F385`, 134 excluded)

Excluded because Nerd Fonts lists `lukas-w/font-logos` as unlicensed and it redistributes third-party OS/distribution brand logos without established rights. Note that Font Awesome's own OS icons (`U+F179` Apple, `U+F17A` Windows, `U+F17B` Android, `U+F17C` Linux) remain included under Font Awesome Free's license.

The following 134 codepoints stay missing from `PulseSymbols-Regular.ttf`:

- `U+F300` linux-alpine
- `U+F301` linux-aosc
- `U+F302` linux-apple
- `U+F303` linux-archlinux
- `U+F304` linux-centos
- `U+F305` linux-coreos
- `U+F306` linux-debian
- `U+F307` linux-devuan
- `U+F308` linux-docker
- `U+F309` linux-elementary
- `U+F30A` linux-fedora
- `U+F30B` linux-fedora_inverse
- `U+F30C` linux-freebsd
- `U+F30D` linux-gentoo
- `U+F30E` linux-linuxmint
- `U+F30F` linux-linuxmint_inverse
- `U+F310` linux-mageia
- `U+F311` linux-mandriva
- `U+F312` linux-manjaro
- `U+F313` linux-nixos
- `U+F314` linux-opensuse
- `U+F315` linux-raspberry_pi
- `U+F316` linux-redhat
- `U+F317` linux-sabayon
- `U+F318` linux-slackware
- `U+F319` linux-slackware_inverse
- `U+F31A` linux-tux
- `U+F31B` linux-ubuntu
- `U+F31C` linux-ubuntu_inverse
- `U+F31D` linux-almalinux
- `U+F31E` linux-archlabs
- `U+F31F` linux-artix
- `U+F320` linux-budgie
- `U+F321` linux-deepin
- `U+F322` linux-endeavour
- `U+F323` linux-ferris
- `U+F324` linux-flathub
- `U+F325` linux-gnu_guix
- `U+F326` linux-illumos
- `U+F327` linux-kali_linux
- `U+F328` linux-openbsd
- `U+F329` linux-parrot
- `U+F32A` linux-pop_os
- `U+F32B` linux-rocky_linux
- `U+F32C` linux-snappy
- `U+F32D` linux-solus
- `U+F32E` linux-void
- `U+F32F` linux-zorin
- `U+F330` linux-codeberg
- `U+F331` linux-kde_neon
- `U+F332` linux-kde_plasma
- `U+F333` linux-kubuntu
- `U+F334` linux-kubuntu_inverse
- `U+F335` linux-forgejo
- `U+F336` linux-freecad
- `U+F337` linux-garuda
- `U+F338` linux-gimp
- `U+F339` linux-gitea
- `U+F33A` linux-hyperbola
- `U+F33B` linux-inkscape
- `U+F33C` linux-kdenlive
- `U+F33D` linux-krita
- `U+F33E` linux-lxle
- `U+F33F` linux-mxlinux
- `U+F340` linux-parabola
- `U+F341` linux-puppy
- `U+F342` linux-qubesos
- `U+F343` linux-tails
- `U+F344` linux-trisquel
- `U+F345` linux-archcraft
- `U+F346` linux-arcolinux
- `U+F347` linux-biglinux
- `U+F348` linux-crystal
- `U+F349` linux-locos
- `U+F34A` linux-xerolinux
- `U+F34B` linux-arduino
- `U+F34C` linux-kicad
- `U+F34D` linux-octoprint
- `U+F34E` linux-openscad
- `U+F34F` linux-osh
- `U+F350` linux-oshwa
- `U+F351` linux-prusaslicer
- `U+F352` linux-reprap
- `U+F353` linux-riscv
- `U+F354` linux-awesome
- `U+F355` linux-bspwm
- `U+F356` linux-dwm
- `U+F357` linux-enlightenment
- `U+F358` linux-fluxbox
- `U+F359` linux-hyprland
- `U+F35A` linux-i3
- `U+F35B` linux-jwm
- `U+F35C` linux-qtile
- `U+F35D` linux-sway
- `U+F35E` linux-xmonad
- `U+F35F` linux-cinnamon
- `U+F360` linux-freedesktop
- `U+F361` linux-gnome
- `U+F362` linux-gtk
- `U+F363` linux-lxde
- `U+F364` linux-lxqt
- `U+F365` linux-mate
- `U+F366` linux-vanilla
- `U+F367` linux-wayland
- `U+F368` linux-xfce
- `U+F369` linux-xorg
- `U+F36A` linux-fdroid
- `U+F36B` linux-fosdem
- `U+F36C` linux-osi
- `U+F36D` linux-wikimedia
- `U+F36E` linux-mpv
- `U+F36F` linux-neovim
- `U+F370` linux-thunderbird
- `U+F371` linux-tor
- `U+F372` linux-vscodium
- `U+F373` linux-kde
- `U+F374` linux-postmarketos
- `U+F375` linux-qt
- `U+F376` linux-libreoffice
- `U+F377` linux-libreofficebase
- `U+F378` linux-libreofficecalc
- `U+F379` linux-libreofficedraw
- `U+F37A` linux-libreofficeimpress
- `U+F37B` linux-libreofficemath
- `U+F37C` linux-libreofficewriter
- `U+F37D` linux-tumbleweed
- `U+F37E` linux-leap
- `U+F37F` linux-typst
- `U+F380` linux-nobara
- `U+F381` linux-river
- `U+F382` linux-openwrt
- `U+F383` linux-wireguard
- `U+F384` linux-ffmpeg
- `U+F385` linux-cachyos
