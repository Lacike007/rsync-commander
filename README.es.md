<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Un gestor de archivos de dos paneles (al estilo de Total Commander) construido sobre `rsync`, para **macOS**, **Linux** y **Windows**.
Transferencias con verificación, servidores por SSH, copias de seguridad programadas, borrado seguro y ayuda opcional de IA – en una ventana y en el terminal.

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · Español · **[Polski](README.pl.md)**

**❓ [Guía práctica](docs/HOWTO.md)** – recetas paso a paso; la misma guía se abre con el botón **?** de la ventana de la app.

![Rsync Commander: dos paneles, cinco fotos seleccionadas para la copia de seguridad](docs/screenshots/en/main.png)
<sub>Linux (KDE), apariencia oscura; las ventanas de macOS y Windows tienen la misma disposición.</sub>

## Qué hace

- **Transferencias:** copiar, mover, espejo (`--delete`), verificación por suma de comprobación, pausa, cancelación y reanudación, límite de velocidad que se puede cambiar sobre la marcha
- **Servidores por SSH:** explorar, subir y descargar directamente en un panel, transferencia **de servidor a servidor**, recursos compartidos de red SMB/AFP/NFS
- **Herramientas:** comparar carpetas y archivos, buscar archivos y duplicados, sumas de comprobación, uso del espacio, renombrado por lotes
- **Copias de seguridad programadas:** a una hora, a diario o en los días de la semana elegidos, conservando las versiones antiguas o con instantáneas fechadas
- **Sobrescribir y eliminar** (`F8`) y **borrado de un lápiz USB o una tarjeta de memoria completos**
- **IA:** menú propio, tu propia clave de API, MCP para Claude Desktop y Claude Code, voz a texto con un whisper local
- **Terminal:** `rscc` para scripts y cron, y `rscc ui` – dos paneles como en mc
- **Dispositivos de red:** consola serie y subida/descarga por TFTP
- Pestañas, favoritos, portapapeles al estilo del Finder, arrastrar y soltar, vista previa y edición
- Seis idiomas de interfaz (inglés, eslovaco, checo, francés, español, polaco), apariencia clara y oscura, un tema Norton / Volkov Commander

Todas las funciones en detalle: **[Todas las funciones](docs/FEATURES.md)**.

**Novedades de la 3.1:** **Sobrescribir y eliminar** (con un aviso honesto según el tipo de disco), una versión de terminal completa de dos paneles
(`rscc ui`), **transferencias y copias de seguridad programadas**, **seguridad de los discos de red** (nada se escribe en el disco local cuando un
recurso compartido desaparece), más **IA** (Copilot, ordenar una carpeta, MCP) y Ajustes en seis pestañas.
[Notas de la versión](https://github.com/Lacike007/rsync-commander/releases/latest)

**Próximamente:** transferencia **de servidor a servidor**, **borrado de un lápiz USB o una tarjeta de memoria completos**, un
**menú de IA** con «qué hacer con los elementos seleccionados», **voz a texto** con un whisper local (gestor de modelos en
Ajustes → IA) y **listas en un panel** (Abrir lista de archivos).

| | |
|---|---|
| ![Tools menu](docs/screenshots/en/tools.png) | ![Folder comparison](docs/screenshots/en/compare.png) |
| **Menú Herramientas** | **Comparación de carpetas** – elige la dirección para cada archivo |
| ![What takes up space](docs/screenshots/en/space.png) | ![Find duplicates](docs/screenshots/en/duplicates.png) |
| **Qué ocupa espacio** | **Buscar duplicados** por contenido |
| ![rscc ui – two panes in the terminal](docs/screenshots/en/terminal-panes.png) | ![rscc commands in the terminal](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – dos paneles en el terminal, también por ssh | **`rscc`** en scripts y cron – copiar y verificar con sumas de comprobación |

![Serial console](docs/screenshots/en/serial.png)

## Instalación

**macOS** (13 o posterior) y **Linux** – un solo comando:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

En el Mac también puedes descargar `RsyncCommander.zip` de la [última versión](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Ubuntu, Debian, KDE neon, Mint), repositorio apt:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 u 11, 64 bits): descarga `rsync-commander-<version>-windows-x64-setup.exe` de la
[página de versiones](https://github.com/Lacike007/rsync-commander/releases/latest) y ejecútalo (no hacen falta derechos de administrador).

Más información: **[docs/INSTALL.md](docs/INSTALL.md)** – requisitos, otras distribuciones de Linux, compilación desde el código fuente.

## Documentación

Los documentos enlazados están en inglés.

- [Guía práctica](docs/HOWTO.md) – recetas paso a paso
- [Todas las funciones](docs/FEATURES.md) – funciones, uso, qué conviene saber
- [Detalles de instalación](docs/INSTALL.md) – requisitos, rsync, Linux, Windows
- [Seguridad](SECURITY.md) – cómo protege la app tus datos; cómo informar de una vulnerabilidad
- [Desarrollo](docs/DEVELOPMENT.md) – compilación, pruebas, licencias de los componentes incluidos
- `man rscc` – el comando de terminal

## Licencia y contribuciones

[MIT](LICENSE) – usa, modifica y redistribuye el código libremente; solo conserva el texto de la licencia.
Las bifurcaciones (forks) y los pull requests son bienvenidos.

El instalador de Windows incluye rsync, OpenSSH y otros programas GPL/LGPL de [MSYS2](https://www.msys2.org).
Sus archivos de código fuente exactos se publican para cada versión en
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), y el código fuente completo
correspondiente también está disponible previa solicitud mediante un issue. Las licencias de todos los componentes incluidos y
las notas sobre marcas: [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md#licenses-of-bundled-components-and-trademarks).

¿Tienes una idea o has encontrado un problema?

- [Sugerencia o error](https://github.com/Lacike007/rsync-commander/issues/new/choose) – mediante Issues
- [Pregunta o comentario](https://github.com/Lacike007/rsync-commander/discussions) – mediante Discussions
