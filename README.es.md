<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Un gestor de archivos de dos paneles (al estilo de Total Commander) construido sobre `rsync`, para **macOS**, **Linux** y **Windows**, **con IA cuando tú quieras**.
Transferencias con verificación, servidores por SSH, copias de seguridad programadas y borrado seguro – en una ventana y en el terminal.
La IA es opcional y viene desactivada por defecto; si la activas, sugiere qué hacer con los archivos seleccionados y responde preguntas sobre ellos. Sitio web: **[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander/es/)**

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · Español · **[Polski](README.pl.md)**

**❓ [Guía práctica](docs/HOWTO.md)** – recetas paso a paso; la misma guía se abre con el botón **?** de la ventana de la app.

![Rsync Commander: dos paneles, cinco fotos seleccionadas para la copia de seguridad](docs/screenshots/es/main.png)
<sub>Linux (KDE), apariencia oscura; las ventanas de macOS y Windows tienen la misma disposición.</sub>

## IA opcional, en tus condiciones

No necesitas la IA para usar Rsync Commander: viene desactivada por defecto y la aplicación funciona por completo sin ella. Si la activas,
te ayuda con lo que ya haces con tus archivos – y nunca actúa por su cuenta.

- **¿Qué hacer con lo seleccionado?** Di lo que quieres («prepara esto para enviarlo a un cliente») y la IA
  propone pasos de un conjunto fijo que la app sabe hacer – carpeta nueva, ZIP, PDF, convertir imágenes, reconocer
  texto, sumas de comprobación, copiar al otro panel. Tú los revisas y desmarcas; no se elimina ni se sobrescribe nada.
  Solo se envían nombres, tipos y tamaños.
- **Respuestas dentro de la app:** resumir, traducir, describir fotos, nombres según el contenido en el renombrado
  por lotes, ordenar una carpeta desordenada (con deshacer), resumir una comparación de carpetas, explicar una
  transferencia fallida; describe con palabras una búsqueda, exclusiones o una programación y la IA rellena el formulario.
- **Tu clave, tu elección:** Claude, OpenAI o Gemini con tu propia clave de API, o un modelo local (Ollama, LM Studio)
  para que nada salga del ordenador. Sin clave: Claude, ChatGPT o Gemini en el navegador, o Claude Code, Gemini CLI,
  Codex en la carpeta. Desactivada hasta que la actives; los archivos solo salen al pulsar Enviar.
- **Claude puede usar la app** mediante MCP (`rscc mcp`): hacer copias, copiar, verificar, «¿qué transferencia falló hoy y por qué?»
- **Voz a texto** con un whisper local – no se sube ningún audio.
- **Traducción sin conexión** de documentos, subtítulos (también de vídeos MKV), PDF e imágenes con un modelo Ollama local: nada sale del ordenador.

| | |
|---|---|
| ![¿Qué hacer con lo seleccionado? (IA)](docs/screenshots/es/ai-plan.png) | ![Respuesta de la IA en la app](docs/screenshots/es/ai-answer.png) |
| **¿Qué hacer con lo seleccionado?** – pasos sugeridos, se ejecutan solo después de que los revises | **Respuestas dentro de la app** con tu propia clave |

## Qué hace

- **Transferencias:** copiar, mover, espejo (`--delete`), verificación por suma de comprobación, pausa, cancelación y reanudación, límite de velocidad que se puede cambiar sobre la marcha
- **Servidores por SSH:** explorar, subir y descargar directamente en un panel, transferencia **de servidor a servidor**, recursos compartidos de red SMB/AFP/NFS; se muestra el espacio libre del servidor
- **Almacenamiento en la nube** con rclone: S3, OneDrive, Dropbox, Google Drive y Proton Drive (experimental) se abren en un panel; copia en ambos sentidos, y el resultado dice con honestidad si se compararon sumas de comprobación o solo tamaños (Google Drive con rclone puede no funcionar, [detalles](docs/HOWTO.md#google-drive-three-ways))
- **Herramientas:** comparar carpetas y archivos, buscar archivos y duplicados, sumas de comprobación, uso del espacio, renombrado por lotes
- **Copias de seguridad programadas:** a una hora, a diario o en los días de la semana elegidos, conservando las versiones antiguas o con instantáneas fechadas
- **Copias en un disco:** las carpetas elegidas se copian cuando conecta un disco externo, una memoria USB o una tarjeta SD; se conservan las versiones anteriores de los archivos modificados (sin cifrado), [cómo](docs/HOWTO.md#backups-to-a-disk)
- **Sobrescribir y eliminar** (`F8`) y **borrado o cambio de nombre de un lápiz USB, una tarjeta de memoria o un disco externo completos**
- **IA:** menú propio, tu propia clave de API o un modelo local, MCP para Claude Desktop y Claude Code, voz a texto (ver arriba)
- **Terminal:** `rscc` para scripts y cron, y `rscc ui` – dos paneles como en mc
- **Enviar a una tele o un proyector:** vídeos, música, fotos y presentaciones sin cable (DLNA y Chromecast), controlados desde el ordenador
- **Herramientas para PDF y vídeos:** dividir, extraer páginas, girar, reducir, proteger con contraseña y desbloquear PDF; conservar las pistas de audio y los subtítulos elegidos de vídeos MKV, también de varios a la vez (los programas gratuitos Ghostscript y MKVToolNix solo se llaman, no se incluyen)
- **Dispositivos de red:** consola serie y subida/descarga por TFTP
- Pestañas, favoritos, portapapeles al estilo del Finder, arrastrar y soltar, vista previa, información de un archivo y edición
- Seis idiomas de interfaz (inglés, eslovaco, checo, francés, español, polaco), apariencia clara y oscura, un tema Norton / Volkov Commander

Todas las funciones en detalle: **[Todas las funciones](docs/FEATURES.md)**. En el sitio web: [todo lo que sabe hacer](https://lacike007.github.io/rsync-commander/es/features.html) y [cómo se prueba](https://lacike007.github.io/rsync-commander/es/features.html#testing).

**Novedades de la 3.6.0:** **copias en un disco** que se inician al conectarlo y conservan las versiones anteriores de los
archivos modificados; la aplicación para Mac trae su propio **GNU rsync** y ya no usa el `openrsync` integrado en macOS
(con él, mover puede quedarse colgado para siempre y un espejo con versiones antiguas puede borrar archivos sin
guardarlos y anunciar éxito); y correcciones de **casos en los que se podían perder archivos** o se daba por terminada
una transferencia aunque faltaba algo.
[Notas de la versión](https://github.com/Lacike007/rsync-commander/releases/latest)

| | |
|---|---|
| ![Menú contextual de un documento con las acciones rápidas: comprimir, crear PDF, traducir](docs/screenshots/es/context-menu.png) | ![Acciones rápidas para tres fotos: comprimir, convertir, PDF, reconocer texto, girar, traducir](docs/screenshots/es/context-image.png) |
| **Clic derecho en un documento** | **Clic derecho en fotos** |
| ![Acciones rápidas para la grabación de una clase: voz a texto, pistas de audio y subtítulos, traducción](docs/screenshots/es/context-media.png) | ![Menú contextual con el submenú IA: preguntar sobre los archivos seleccionados o abrir un agente de IA en la carpeta](docs/screenshots/es/context-ai.png) |
| **Clic derecho en un vídeo** | **IA con el clic derecho** |
| ![Herramientas de audio y vídeo: falta una, con la orden para instalarla, y otra usa su propia ruta](docs/screenshots/es/helper-media.png) | ![Propuesta para ordenar ocho archivos en cuatro carpetas, cada fila se puede desmarcar](docs/screenshots/es/ai-tidy.png) |
| **Comprueba sus herramientas auxiliares** | **Ordenar una carpeta** |
| ![Menú de IA](docs/screenshots/es/ai-menu.png) | ![Ajustes – IA con clave](docs/screenshots/es/settings-ai.png) |
| **Menú de IA** junto a Herramientas | **Ajustes → IA** – Claude, OpenAI, Gemini o un modelo local |
| ![Tools menu](docs/screenshots/es/tools.png) | ![Folder comparison](docs/screenshots/es/compare.png) |
| **Menú Herramientas** | **Comparación de carpetas** – elige la dirección para cada archivo |
| ![What takes up space](docs/screenshots/es/space.png) | ![Find duplicates](docs/screenshots/es/duplicates.png) |
| **Qué ocupa espacio** | **Buscar duplicados** por contenido |
| ![Información de un vídeo: duración, resolución, pistas de audio, subtítulos](docs/screenshots/es/info.png) | ![Enviar a TV o proyector: lista de dispositivos](docs/screenshots/es/send-tv.png) |
| **Información** de un archivo (Alt+Enter), aquí un vídeo | **Enviar a TV o proyector** sin cable |
| ![Traducción de subtítulos: idioma de destino, tono y modelo local](docs/screenshots/es/translate.png) | ![Transcripción terminada con el texto, el archivo guardado y el botón Mostrar en el panel](docs/screenshots/es/transcribe.png) |
| **Traducción sin conexión** de subtítulos y documentos | **Voz a texto** en tu propio ordenador |
| ![Una carpeta de la nube en el panel izquierdo, junto a una copia local](docs/screenshots/es/cloud-pane.png) | ![Ventana Funciones y complementos con el estado de cada grupo de funciones](docs/screenshots/es/features.png) |
| **Una carpeta de la nube en un panel,** copia en los dos sentidos | **Funciones y complementos:** qué está listo y qué falta |
| ![rscc ui – two panes in the terminal](docs/screenshots/es/terminal-panes.png) | ![rscc commands in the terminal](docs/screenshots/es/terminal-commands.png) |
| **`rscc ui`** – dos paneles en el terminal, también por ssh | **`rscc`** en scripts y cron – copiar y verificar con sumas de comprobación |

![Serial console](docs/screenshots/es/serial.png)

## Instalación

**macOS** (13 o posterior) y **Linux** – un solo comando:

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

En Ubuntu 24.04 y Linux Mint 22 (misma base) el comando único también funciona: esos sistemas no tienen paquetes de PySide6, así que la app se instala desde el tar.gz con su propio entorno de Python. Las versiones nuevas no llegan entonces por apt: la app las avisa y abre la página de la versión, o ejecuta el comando de nuevo.

En el Mac también puedes descargar `RsyncCommander.zip` de la [última versión](https://github.com/Lacike007/rsync-commander/releases/latest).

**Linux** (Debian 13+, Ubuntu 25.04+, KDE neon – sistemas que incluyen PySide6), repositorio apt, pasos manuales:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update && sudo apt install rsync-commander
```

**Windows** (10 u 11, 64 bits): descarga `rsync-commander-<version>-windows-x64-setup.exe` de la
[página de versiones](https://github.com/Lacike007/rsync-commander/releases/latest) y ejecútalo (no hacen falta derechos de administrador).

**Windows en ARM** (ARM64, p. ej. portátiles con Snapdragon): descarga en su lugar `rsync-commander-<versión>-windows-arm64-setup.exe`: versión nativa (portátil: `…-windows-arm64-portable.zip`, `…-windows-arm64-cli-portable.zip`). Los rsync, ssh y bsdtar incluidos son programas x64 que Windows ejecuta emulados. El instalador x64 también funciona en ARM.

**Versión portátil** (Windows y Linux, sin instalación, también desde una memoria USB): descomprima
`rsync-commander-<versión>-windows-x64-portable.zip` o `rsync-commander-<versión>-linux-x86_64-portable.tar.gz` y
ejecute `Rsync Commander.exe` o `./rsync-commander`. Los ajustes, los favoritos y los registros se quedan en la carpeta
`data` a su lado, guardar las contraseñas de los servidores está desactivado por defecto y los favoritos de la memoria
funcionan aunque reciba otra letra de unidad. La primera vez, SmartScreen de Windows avisa de que el programa no está
firmado (Más información → Ejecutar de todas formas). El zip para Mac ya funciona desde cualquier lugar. Solo para la terminal (rscc con sus dos paneles, sin ventana), más pequeño: `…-windows-x64-cli-portable.zip` y `…-linux-x86_64-cli-portable.tar.gz`. Detalles:
`portable.txt` en el archivo.

**AppImage** (Linux x86_64, un solo archivo, con su propio Python y Qt): `chmod +x rsync-commander-<versión>-linux-x86_64.AppImage && ./rsync-commander-<versión>-linux-x86_64.AppImage` – necesita rsync y ssh del sistema y FUSE (o `--appimage-extract-and-run`); véase [docs/INSTALL.md](docs/INSTALL.md#appimage-linux-x86_64).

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
- Correo electrónico (sin cuenta de GitHub): <rsynccommander.relapse181@passmail.net>
