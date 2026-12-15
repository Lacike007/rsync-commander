<img src="docs/icon.png" width="128" align="right" alt="">

# Rsync Commander

Un gestor de archivos de dos paneles (al estilo de Total Commander) construido sobre `rsync`, para **macOS**
(con integración en el menú contextual del Finder y progreso en la barra de menús), **[Linux](#linux-kde-y-otros-escritorios)**
y **[Windows](#windows)**.

**[English](README.md)** · **[Slovensky](README.sk.md)** · **[Čeština](README.cs.md)** · **[Français](README.fr.md)** · Español · **[Polski](README.pl.md)**

**❓ [Guía práctica](docs/HOWTO.md)** (en inglés) – recetas paso a paso: copiar a un disco externo,
mover con seguridad, copias de seguridad en espejo, verificación, SSH, favoritos, solución de problemas. La misma guía
se abre con el botón **?** de la ventana de la app.

![Rsync Commander: dos paneles, cinco fotos seleccionadas para la copia de seguridad](docs/screenshots/en/main.png)
<sub>Linux (KDE), apariencia oscura; las ventanas de macOS y Windows tienen la misma disposición.</sub>

**Novedades de la 3.1:** **Sobrescribir y eliminar** (con un aviso honesto según el tipo de disco), una versión de terminal completa de dos paneles
(`rscc ui`), **transferencias y copias de seguridad programadas**, **seguridad de los discos de red** (nada se escribe en el disco local cuando un
recurso compartido desaparece), más **IA** (Copilot, ordenar una carpeta, MCP) y Ajustes en seis pestañas.
[Notas de la versión](https://github.com/Lacike007/rsync-commander/releases/latest)

**En la próxima versión:** transferencia **de servidor a servidor**, **borrado de una memoria USB o tarjeta de memoria entera**, un
**menú IA** con "qué hacer con los elementos seleccionados", **transcripción de voz** con un whisper local (gestor de modelos en
Ajustes → IA) y **listas en un panel** (Abrir lista de archivos).

- copiar, mover, reflejar (`--delete`) y verificación por suma de comprobación
- pregunta antes de sobrescribir: lista los archivos que ya existen en el destino y son distintos, con los tamaños de ambos lados
- un límite de velocidad que puedes cambiar mientras se ejecuta una transferencia
- pausar, cancelar y reanudar transferencias interrumpidas
- progreso en la ventana (línea de estado y un panel plegable con la salida de rsync), en una ventana Transferencias, en la barra de menús, en el icono del Dock y, opcionalmente, en Terminal
- crear, renombrar y eliminar carpetas directamente en los paneles; favoritos editables
- **Sobrescribir y eliminar** (`F8`): los archivos se sobrescriben antes de borrarse – fiable en memorias USB, tarjetas de memoria y discos duros; en SSD, sistemas de archivos con copia al escribir, discos de red y carpetas en la nube la app dice con honestidad que no garantiza nada. Véase [Overwrite and Delete](docs/HOWTO.md#overwrite-and-delete)
- comparación de carpetas con vista previa: para cada archivo eliges si se transfiere y en qué dirección
- tareas guardadas (p. ej., una copia de seguridad periódica con un clic), una cola de transferencias opcional
- portapapeles como en el Finder (`⌘C`, `⌘V`, `⌥⌘V`), arrastrar y soltar entre paneles y desde/hacia el Finder
- pestañas en los paneles, historial atrás/adelante, filtro rápido, tamaños de carpetas, búsqueda de archivos, renombrado por lotes, Terminal o SSH en la carpeta abierta
- interfaz en inglés, eslovaco, checo, francés, español y polaco, que se puede cambiar en ejecución
- apariencia clara y oscura, o la del sistema; un tema Norton / Volkov Commander (paneles azules, encabezados amarillos, marco doble) y colores personalizados
- abrir archivos en sus apps predeterminadas, vista previa con Espacio (Quick Look), editar en un editor con F4 – también archivos en un servidor
- servidores por SSH: navegar directamente en un panel, subir y descargar, archivos de clave, contraseñas en el llavero de macOS, importación de sitios de FileZilla; recursos compartidos de red SMB/AFP/NFS
- **de servidor a servidor:** el servidor A en un panel, el servidor B en el otro, `F5` – rsync se ejecuta en A y envía directamente a B (con la clave de host de B fijada), o a través de este equipo cuando A no llega a B. Véase [Transfer from one server to another](docs/HOWTO.md#transfer-from-one-server-to-another)
- opcionalmente sin el icono de la barra de menús – como una app normal del Dock
- **Herramientas:** comparar carpetas y archivos, buscar archivos y duplicados, renombrado por lotes, cambiar fecha y atributos,
  sumas de comprobación (SHA-256, SHA-1, MD5, SHA-512, CRC32), tamaños de carpetas y qué ocupa espacio – también en servidores por SSH
- **Transferencias y copias de seguridad programadas:** en 10 minutos, a una hora, a diario, en días de la semana elegidos o cada N horas;
  una copia actual, versiones antiguas guardadas aparte, o instantáneas con fecha (enlaces físicos, se conservan las últimas N); reintenta cuando el
  servidor o el disco no está disponible, mantiene el equipo despierto. Véase [Scheduled transfers](docs/HOWTO.md#scheduled-transfers-and-backups)
- **Para dispositivos de red:** consola serie por cable USB y subida/descarga por TFTP (firmware, configuraciones)
- **Borrar una memoria USB o tarjeta de memoria entera:** todos los sectores se sobrescriben con ceros y después se crea una partición exFAT/FAT32 nueva; solo se ofrecen memorias USB y tarjetas, nunca discos internos ni de copia de seguridad (menú Herramientas; `rscc wipe-device`)
- **Listas en un panel:** resultados de búsqueda, duplicados, diferencias de la comparación de carpetas o una lista de rutas en texto (menú Panel en macOS, Archivo en Linux y Windows → *Abrir lista de archivos…*) mostrados como un panel desde el que puedes copiar, mover o eliminar
- **IA** (menú propio en la barra de menús): pregunta a Claude, ChatGPT o Gemini sobre los archivos seleccionados, abre un agente de IA (Claude Code, Gemini CLI, Codex)
  en la carpeta, o usa tu propia clave de API para obtener respuestas directamente en la app – incl. "qué hacer con los elementos seleccionados" (la IA propone
  pasos seguros como ZIP, PDF, carpeta nueva; nada se ejecuta antes de que lo revises); transcripción de voz con un whisper instalado localmente (los modelos se descargan y se gestionan en Ajustes → IA → Transcripción de voz); Claude Desktop y Claude Code pueden usar
  Rsync Commander como herramienta mediante MCP (`rscc mcp`: "copia Documentos al servidor y verifícalo", "¿qué transferencia
  falló hoy y por qué?")
- **En el terminal:** `rscc` (paquete `rsync-commander-cli` en servidores Linux) – copiar, mover, reflejar y verificar desde
  un script o cron, con el mismo motor, favoritos y contraseñas que la ventana, p. ej. `rscc copy ~/Photos +backup`;
  `rscc rm` elimina enviando a la Papelera, de forma permanente o sobrescribiendo; `rscc ui` abre dos paneles como mc (cola, archivos comprimidos como carpetas, comparar, renombrado por lotes, duplicados).
  Véase [Terminal and scripts](docs/HOWTO.md#terminal-and-scripts-rscc) y `man rscc`

| | |
|---|---|
| ![Menú Herramientas](docs/screenshots/en/tools.png) | ![Comparación de carpetas](docs/screenshots/en/compare.png) |
| **Menú Herramientas** | **Comparación de carpetas** – elige la dirección para cada archivo |
| ![Qué ocupa espacio](docs/screenshots/en/space.png) | ![Buscar duplicados](docs/screenshots/en/duplicates.png) |
| **Qué ocupa espacio** | **Buscar duplicados** por contenido |
| ![rscc ui – dos paneles en el terminal](docs/screenshots/en/terminal-panes.png) | ![comandos rscc en el terminal](docs/screenshots/en/terminal-commands.png) |
| **`rscc ui`** – dos paneles en el terminal, también por ssh | **`rscc`** en scripts y cron – copiar y verificar con sumas de comprobación |

![Consola serie](docs/screenshots/en/serial.png)

## Requisitos

| Qué | Necesario | Nota |
|---|---|---|
| macOS | 13 o posterior, Apple Silicon o Intel | |
| rsync en tu Mac | **nada que instalar** – la app funciona con el `openrsync` incluido en macOS | limitado: el progreso es solo una estimación y se rechazan las rutas de servidor con espacios o caracteres especiales |
| rsync 3.1 o posterior | **recomendado** (`brew install rsync`) | la app ofrece instalarlo en el primer inicio, véase [Instalar rsync](#instalar-rsync) |
| Homebrew | solo para instalar el rsync más reciente | el botón *Instalar* también lo configura si falta |
| Archivos comprimidos | **nada que instalar** – el `tar` incluido en macOS lee zip, tar (gz, bz2, xz, zst), 7z, rar, cab, lha, cpio, xar, deb, rpm | `arj` y los archivos 7z / rar que tar no puede leer necesitan 7-Zip (`brew install sevenzip`) |
| Herramientas opcionales | whisper.cpp y ffmpeg (transcripción de voz), LibreOffice (documentos a PDF), 7-Zip | se usan solo si están instaladas; **Herramientas auxiliares…** las lista con el comando de instalación |
| Para servidores | acceso SSH al servidor y `rsync` instalado **en el servidor** | los tamaños de carpetas, la búsqueda y el renombrado por lotes también usan los `du`, `find`, `mv` y `stat` estándar del servidor |
| Para compilar desde el código fuente | Command Line Tools (`xcode-select --install`) | no hace falta Xcode completo |

No hace falta nada más: la app no instala nada por sí sola. **Herramientas auxiliares…** en el menú de la app
(y en Ajustes) muestra cuáles de estas herramientas están instaladas y cómo añadir las que faltan; se
abre solo en el primer inicio si falta algo recomendado.

## Instalación

### Un solo comando (macOS y Linux)

```sh
curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
```

En el Mac descarga la app de la última versión, verifica su SHA-256 y la coloca en
Aplicaciones (al descargarla con curl no lleva marca de cuarentena, así que se abre sin bloqueos). En
Linux con apt (Ubuntu, Debian, KDE neon, Mint) añade el repositorio firmado e instala el paquete
– las versiones posteriores llegan con las actualizaciones del sistema. En Fedora, RHEL (dnf/yum), openSUSE (zypper) y Arch Linux
(pacman) instala las dependencias con el gestor de paquetes y la app desde el tar.gz en
`~/.local` (ejecútalo como usuario normal; sudo pide la contraseña). Las descargas se comprueban con el
manifiesto firmado de la versión (Ed25519; la clave pública está dentro del script, no en la versión). Esto necesita
OpenSSL 3 (en el Mac `brew install openssl@3`) o python3; si no se encuentra ninguno, el instalador se detiene
en lugar de continuar en silencio – vuelve a ejecutarlo con `RSC_GET_UNVERIFIED=1` para aceptar solo el SHA-256 de la
versión. Lee antes el script si quieres:
[`scripts/get.sh`](scripts/get.sh).

### App precompilada

1. Descarga `RsyncCommander.zip` de la [última versión](https://github.com/Lacike007/rsync-commander/releases/latest)
   y descomprímelo. La app funciona en Apple Silicon e Intel, macOS 13 o posterior.
   Desde la versión 2.4, cada versión indica en sus notas la suma de comprobación SHA-256 del zip
   (y como `RsyncCommander.zip.sha256`); compárala con `shasum -a 256 RsyncCommander.zip`.
2. Mueve `Rsync Commander.app` a tu carpeta Aplicaciones. Algunas versiones anteriores se
   instalaban con otro nombre de app; elimina esa copia antigua al actualizar.
   Los ajustes, favoritos, registros y contraseñas guardadas se importan en el primer inicio.
3. La app no está firmada con un certificado de Apple, por lo que macOS la bloquea en el primer inicio.
   Permítela en Ajustes del Sistema → Privacidad y seguridad → *Abrir de todos modos*, o ejecuta:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Rsync Commander.app"
   ```
4. Ábrela. Los elementos del menú contextual del Finder se registran solos (quizá solo después de
   `killall Finder`).

### Desde el código fuente

Necesitas macOS 13 o posterior y las Command Line Tools (`xcode-select --install`). No hace falta
Xcode completo.

```sh
git clone https://github.com/Lacike007/rsync-commander.git
cd rsync-commander
./scripts/build.sh install
```

El script compila la app, la instala en `~/Applications/Rsync Commander.app`, registra los
elementos del menú contextual del Finder y la inicia. macOS pide permiso la primera vez que la app
accede a carpetas protegidas (Documentos, discos externos).

## Instalar rsync

macOS solo incluye `openrsync`, que no puede informar del progreso total (`--info=progress2`). La
app funciona con él, pero el porcentaje es solo una estimación basada en el número de archivos y no hay
tiempo restante. Se recomienda rsync 3.1 o posterior.

**Con un clic:** si la app no encuentra un rsync moderno, ofrece un botón *Instalar* al abrir la
ventana. Lo mismo está en el menú del icono de la barra de menús (*Instalar un rsync más reciente…*). Se abre una ventana de
Terminal y ejecuta la instalación – si también falta Homebrew, se instala primero
(pide la contraseña de tu Mac).

**Manualmente:**

1. Instala [Homebrew](https://brew.sh) si no lo tienes:
   ```sh
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
2. Instala rsync:
   ```sh
   brew install rsync
   ```
3. Vuelve a la app – encuentra el nuevo rsync por sí sola (busca en `/opt/homebrew/bin` y
   `/usr/local/bin`).

Para usar un rsync en otra ubicación:

```sh
defaults write local.rsynccommander rsyncPath /path/to/rsync
```

## Uso

La ventana se abre en cuanto inicias la app; tras cerrarla, vuelve a abrirla desde el icono de la barra de menús. O desde el Finder: selecciona archivos o carpetas → clic derecho
→ **Servicios** → *Rsync: Copiar a… / Mover a… / Reflejar en… / Verificar con…*. La carpeta con
los elementos seleccionados se abre en el panel izquierdo.

El **panel activo** (el que pulsaste por última vez; su ruta está en negrita) es el origen, el **otro panel** es el destino. La
flecha de los botones indica la dirección.

| Acción | Qué hace |
| --- | --- |
| Copiar | copia los elementos seleccionados al otro panel; no elimina nada en el destino |
| Mover | copia y después elimina del origen (con la verificación activada, solo si tiene éxito) |
| Reflejar | hace que el destino sea una copia exacta del origen – **elimina** los archivos sobrantes allí |
| Verificar | no copia nada; compara sumas de comprobación y lista las diferencias |
| Nueva carpeta | crea una carpeta en el panel activo (`a/b/c` crea carpetas anidadas) |
| Renombrar | renombra el elemento seleccionado en el panel activo |
| Eliminar | mueve los elementos seleccionados a la Papelera o los elimina permanentemente, incluidas las carpetas |

Sin selección, Reflejar y Verificar actúan sobre carpetas completas: el contenido del panel activo
frente al contenido del otro. Con selección, solo sobre los elementos seleccionados.

| Tecla | |
| --- | --- |
| `Tab` | cambiar de panel |
| `Enter`, doble clic, `⌘O` | abrir carpeta; abrir un archivo en su app predeterminada |
| `Espacio` o `⌘Y` | vista previa con Quick Look, como en el Finder |
| `⌫`, o `Enter` en la fila `..` | un nivel arriba |
| `⌘[` / `⌘]` | carpeta anterior / siguiente (historial) |
| `⌘C`, `⌘V`, `⌥⌘V` | copiar al portapapeles, pegar, mover aquí |
| `⌘F` | filtrar nombres en el panel (`Esc` borra el filtro) |
| `⌥⌘I` | calcular tamaños de carpetas |
| `⇧⌘.` | mostrar u ocultar archivos ocultos (también la casilla *Archivos ocultos*) |
| `⌘T`, `⌘W`, `⌃Tab` | nueva pestaña, cerrar pestaña, pestaña siguiente |
| `⌘D` | comparar las carpetas de los paneles |
| `⇧⌘F` | buscar archivos |
| `⇧⌘R` | renombrar por lotes la selección |
| `⌥⌘T` | Terminal (SSH en un servidor) en la carpeta abierta |
| `⌘S` | guardar la transferencia como tarea |
| `F5` / `F6` | copiar / mover |
| `F4` | editar el archivo en un editor (también directamente en un servidor) |
| `F2` o `⇧F6` | renombrar |
| `F7` o `⇧⌘N` | nueva carpeta |
| `F8` o `⌘⌫` | eliminar |
| `⌘R` | actualizar |
| escribir | saltar a un nombre |

Un panel se actualiza solo cuando otra app guarda, renombra o elimina algo en la carpeta que
muestra (por ejemplo, una descarga terminada); la selección y la posición de desplazamiento se conservan. Funciona
con carpetas locales; los paneles que muestran un servidor o un archivo comprimido se actualizan con `⌘R`.

**Favoritos:** clic derecho en una carpeta → *Añadir a Favoritos* o *Quitar de Favoritos*; si la
carpeta ya está, el menú lo indica. El clic derecho en un espacio vacío se aplica a la carpeta
abierta en ese momento en el panel. El botón de carpeta a la izquierda de la ruta abre la lista de
favoritos, volúmenes montados y destinos recientes; allí también puedes restaurar la lista
predeterminada y, en *Editar favoritos…*, cambiar el nombre y la ruta de un elemento y, en un servidor, su
dirección, usuario, puerto y archivo de clave. El menú contextual también tiene Renombrar, Eliminar y Nueva carpeta.

**Idioma:** la interfaz está disponible en inglés, eslovaco, checo, francés, español y polaco. Sigue el idioma del
sistema de forma predeterminada; cámbialo en el menú del icono de la barra de menús o en el menú de la app →
*Jazyk / Language*.

Debajo de los paneles están las opciones de rsync: verificar tras la transferencia, simulación, límite de velocidad, modo
archivo, compresión, patrones de exclusión, argumentos personalizados y una vista previa del comando.

Durante una transferencia, el icono de la barra de menús muestra el porcentaje y la velocidad. Su menú permite pausar
o cancelar cada tarea, cambiar su límite de velocidad o abrir una ventana de Terminal con el progreso.

### Conviene saber

- **Cambiar el límite de velocidad durante una transferencia** la interrumpe y la reanuda de inmediato con el
  nuevo límite (rsync no puede hacerlo de otro modo). Gracias a `--partial` continúa el archivo en
  curso.
- **La ventana de Terminal es solo una vista previa del registro.** Cerrarla no detiene la transferencia.
- **La verificación** informa de lo que falta o es distinto en el destino. Los archivos que
  sobran en el destino solo se muestran al reflejar.
- **Servidores:** el botón de red sobre un panel se conecta a un servidor por SSH (o monta un
  recurso compartido SMB/AFP/NFS). Puedes navegar por el servidor, subir y descargar, y guardarlo
  en Favoritos. Debe tener rsync instalado y permitir el acceso SSH – un alojamiento con solo
  SFTP/FTP y sin shell no funciona. Los pasos están en la
  [guía](docs/HOWTO.md#connect-to-a-server-ssh--sftp).
- **Archivos comprimidos:** se abren como carpetas (Enter o doble clic en un zip, tar.gz, 7z, rar …). Son
  de solo lectura: navegar, abrir archivos y copiar elementos hacia fuera con F5, arrastrar y soltar o ⌘C/⌘V. Véase la
  [guía](docs/HOWTO.md#open-an-archive-like-a-folder).
- **Buscar archivos** (`⇧⌘F`) busca por nombre y, opcionalmente, texto dentro de los archivos.
- **Idiomas**: eslovaco, inglés, francés, español, checo y polaco (los cuatro últimos traducidos por IA).
- **IA** (`⌥⌘J`): los archivos seleccionados a Claude, ChatGPT o Gemini con una pregunta predefinida o propia (sin clave,
  la app no envía nada por sí sola) y un agente de IA (Claude Code, Gemini CLI, Codex) en Terminal en la carpeta; Ajustes → IA → Básico.
  Con tu propia clave de API (Claude, OpenAI, Gemini) o tu propio servidor (Ollama, LM Studio) la IA responde directamente en la
  app y sugiere nombres de archivo según el contenido en Renombrado por lotes; desactivado de forma predeterminada, Ajustes → IA → IA con clave.
- **TFTP** (Herramientas): envía firmware o una configuración a un switch, router, etc., o recibe un archivo de él.
- **Consola serie** (Herramientas): encuentra por sí sola el cable de consola USB y la velocidad de la línea y abre la consola de un switch o router en tu terminal (PuTTY en Windows).
- **Fecha y atributos** (`⌥⌘A`): fecha de modificación (también a partir del EXIF de una foto), solo lectura, oculto, ejecutable – en bloque.
- **Qué ocupa espacio** (`⌥⌘U`): los elementos más grandes de una carpeta, también en un servidor; profundizar, mostrar en el panel, mover a la Papelera.
- **Buscar duplicados** (`⌥⇧⌘F`): archivos con contenido idéntico (SHA-256), marca las copias y muévelas a la Papelera.
- **Comparar archivos** (`⌥⌘D`): dos archivos de texto línea a línea en color, archivos binarios byte a byte.
- **Sumas de comprobación** (`⌥⌘K`): SHA-256, SHA-1, MD5, SHA-512, CRC32, comparación con una suma del portapapeles,
  verificación desde `SHA256SUMS`, también en servidores; busca un archivo en VirusTotal por su suma (el archivo no se sube).
- **Mover** también elimina los archivos `.DS_Store` del origen (cuando está activada su exclusión), para que no
  queden carpetas aparentemente vacías.
- Si los elementos no aparecen en el menú del Finder: Ajustes del Sistema → Teclado → Funciones rápidas de teclado →
  Servicios → Archivos y carpetas, o ejecuta `killall Finder`.
- Los registros están en `~/Library/Logs/RsyncCommander/`.

## Seguridad

- **Versión de terminal (`rscc`, `rscc ui`):** los nombres de archivo, rutas y mensajes de un servidor, un archivo comprimido o el motor
  se muestran como texto sin formato – los caracteres de control y los que invierten el sentido del texto (que podrían hacer que
  `invoice\u202Efdp.exe` parezca `invoiceexe.pdf`) se escriben como `\xNN` / `\uNNNN`, nunca se pasan al terminal
  y nunca se interpretan como marcado Rich/Textual. En los paneles, la contraseña de ssh se pide en un diálogo: `rscc --askpass`
  se conecta a los paneles por 127.0.0.1 con un token aleatorio de un solo uso que solo conocen los procesos iniciados por los paneles;
  nada va al disco ni al terminal. Ejecutado como root, `rscc` no lee ni escribe archivos de Python compilados.
- **Sobrescribir y eliminar:** el diálogo de eliminación puede sobrescribir un archivo con datos aleatorios antes de borrarlo, de modo que
  las herramientas de recuperación habituales no puedan restaurarlo. Funciona en memorias USB, tarjetas de memoria y HDD (no se puede excluir del todo
  que se lean los chips en un laboratorio en la memoria flash). No garantiza nada en SSD, sistemas de archivos con copia al escribir
  (APFS, btrfs, ZFS), instantáneas, discos de red y carpetas sincronizadas con la nube, y la app lo dice antes de
  empezar. Para esos discos usa mejor el cifrado de disco (FileVault, LUKS, BitLocker) desde el principio. Los enlaces simbólicos
  nunca se siguen y los archivos en servidores nunca se tocan. Se puede desactivar en Ajustes; `rscc rm --overwrite` hace lo mismo en el terminal.
- **Borrar una memoria USB o tarjeta entera:** solo se ofrecen memorias USB externas y tarjetas de memoria de hasta 2 TB – nunca un disco
  interno, del sistema o de copia de seguridad, una partición, un medio en vivo ni un disco giratorio. Justo antes de escribir, la app comprueba
  de nuevo el dispositivo (número de serie, tamaño, modelo, particiones); confirmas con una pequeña suma tras ver la línea completa del
  dispositivo, y la línea de comandos (`--yes`) debe nombrar exactamente qué dispositivo se borra.
- **De servidor a servidor:** cuando el servidor A no puede iniciar sesión en B, la app crea una clave en A y añade su parte pública al
  `authorized_keys` de B con la opción `restrict` (sin terminal, sin reenvío). No limita lo que se puede ejecutar en
  B, así que úsalo solo cuando confíes en A tanto como en B – si no, transfiere a través de este equipo. La clave de host de B nunca se
  acepta a ciegas (A recibe la clave que tu equipo ya conoce) y *Revocar el acceso entre servidores…* elimina la clave.
- **Transcripción de voz:** el audio nunca sale del equipo. Los modelos se descargan solo de la fuente oficial de whisper.cpp
  y se verifican por tamaño y SHA-256 antes de usarse; solo se pueden eliminar los modelos de la carpeta propia de la app.
- **Contraseñas guardadas de servidores:** `rscc` usa el monedero del sistema solo en un equipo con escritorio. Por ssh y en un
  servidor sin escritorio, una contraseña nunca se lee ni se guarda en un monedero – se pide cada vez y se olvida.
  En **Ajustes** cada usuario puede desactivar para sí mismo las contraseñas guardadas; **para todo el equipo** pueden
  prohibirse o permitirse de nuevo solo con la contraseña de administrador (macOS la pide en su propia ventana, Linux mediante
  polkit, Windows mediante UAC; en un servidor `sudo rscc policy saved-passwords off`). Esto escribe
  `/etc/rsync-commander/policy.conf` (en Windows `C:\ProgramData\Rsync Commander\policy.conf`, legible por todos,
  escribible solo por administradores) y se aplica a `rscc`, la ventana de la app y su motor. Al desactivarlas, la
  app ofrece eliminar las contraseñas ya guardadas – solo de tu propio monedero; los demás usuarios del equipo tienen
  sus propios monederos y eliminan las suyas ellos mismos (mientras estén prohibidas no se usan). Las claves de API de la IA no se
  ven afectadas. Usa claves ssh en los servidores.
- **Copias de seguridad programadas:** la limpieza de instantáneas elimina solo carpetas con nombres como los que crea la app
  (`2026-12-12_1500`) y solo las que ella misma ha registrado; la carpeta de versiones (`_verzie`) y el enlace de la instantánea
  aceptan solo nombres relativos seguros, comprobados de nuevo por el motor. Los duplicados se eliminan solo después de comprobar de nuevo cada archivo
  (el mismo archivo, contenido sin cambios, queda una copia). Renombrar varios elementos nunca sobrescribe otro
  archivo, tampoco cuando solo cambian las mayúsculas y minúsculas.
- **Usa rsync 3.1 o posterior** (`brew install rsync`). El rsync incluido en macOS pasa la
  ruta del servidor a un shell, así que un nombre de archivo con caracteres especiales podría ejecutarse
  como un comando en el servidor. Con un rsync más reciente la app envía por eso los nombres protegidos
  (`-s`), y con el rsync incluido se niega a trabajar con rutas de servidor que contengan
  espacios o caracteres especiales.
- **Las contraseñas** de servidores se guardan solo en el llavero de macOS, y solo si marcas la
  casilla. Una contraseña guardada se usa únicamente para la petición exacta que ssh construye para ese servidor; ante
  cualquier otra pregunta del servidor la app siempre te pregunta a ti. Las frases de contraseña de las claves nunca las
  guarda la app.
- **Una contraseña guardada solo se entrega a un ssh que la propia app haya iniciado.** Para cada
  conexión, la app en ejecución crea una clave de un solo uso válida durante dos minutos y que
  entrega la contraseña una vez. Ejecutar el binario de la app con `--askpass` desde otro lugar no obtiene
  nada del llavero. (Ninguna app puede protegerse del todo de otro programa que ya
  se ejecuta con tu cuenta: ese programa puede, por ejemplo, darle a la app su propio ssh mediante
  `-e` en Opciones adicionales o un `ProxyCommand` en `~/.ssh/config`, y ese ssh pasa a ser
  el de la app. Si eso te preocupa, activa la confirmación con Touch ID de abajo o usa una clave.)
- **Solo un ssh iniciado por la propia app puede pedir la contraseña**: la app comprueba que
  el proceso que la pide es su propio descendiente, así que una clave copiada de otro proceso no sirve de nada.
  En Ajustes también puedes exigir **Touch ID o la contraseña de tu Mac** antes de cada uso de una
  contraseña guardada. La forma más segura de iniciar sesión sigue siendo una clave SSH en lugar de una contraseña.
- **La clave de host del servidor** se verifica como con ssh normal; ante un servidor desconocido la app pregunta.
- **Las claves de API de IA** (Ajustes → IA → IA con clave) se guardan en el llavero (Linux: llavero del sistema mediante
  `secret-tool`, Windows: Administrador de credenciales), nunca en el archivo de ajustes. Los archivos van a un servicio de IA
  solo después de que pulses Enviar, y la ventana muestra antes qué archivos van adónde. Un servidor de IA propio debe
  ser `https://`; `http://` sin cifrar se acepta solo para este equipo y direcciones de redes privadas, de modo que
  ni la clave ni los archivos viajan sin cifrar por internet. Los nombres sugeridos por la IA solo se
  muestran en la tabla de Renombrado por lotes y pasan sus comprobaciones habituales (sin barra, sin conflicto con nombres existentes).
- **El nombre de un servidor debe ser un nombre corriente**: letras, dígitos, puntos, guiones, opcionalmente
  `user@`. Una dirección que empiece por un guion se rechaza en todas partes (campo de ruta, ventana
  Conectar, favoritos, importación de FileZilla, tareas guardadas), porque ssh la leería como una opción.
- **La ruta de un archivo de clave no puede contener comillas, apóstrofos ni barras invertidas.** Una ruta así
  nunca se guarda ni se usa, venga de donde venga (el formulario, una importación de favoritos, FileZilla),
  porque dentro del comando ssh podría convertirse en otra opción de ssh.
- **Las conexiones SSH compartidas** que abrió la app se cierran al salir. Los scripts temporales y
  las listas de tu carpeta temporal privada se eliminan después de usarse.
- **La app se compila con el hardened runtime**, de modo que otro programa no puede cargar su propia
  biblioteca en ella para leer sus elementos del llavero.
- **Las rutas del portapapeles y de arrastrar y soltar** se aceptan solo si son rutas de
  archivo correctas o direcciones `user@server:path`, y se pasan a rsync tras un separador
  `--`. Así, otra aplicación no puede colar a través del portapapeles una "ruta"
  que rsync leería como una opción.
- **Tamaños de carpetas, búsqueda y renombrado por lotes en un servidor** ejecutan los comandos `du`, `find` y
  `mv` en el servidor por SSH con tu cuenta. El renombrado por lotes cambia los nombres en cuanto
  confirmas y no se puede deshacer.
- **Editar un archivo en un servidor (F4)** sobrescribe el archivo justo después de guardar en el
  editor, sin preguntar.
- **Los archivos comprimidos solo se leen.** El listado y la extracción ejecutan el `tar` del sistema (o 7-Zip si
  está instalado); no se escribe nada en un archivo comprimido. Los elementos que abres o copias hacia fuera se extraen
  primero a tu carpeta temporal privada y se eliminan al salir de la app. Las entradas cuya ruta
  contiene `..` no se muestran y no se pueden extraer. Los archivos extraídos de un archivo comprimido descargado
  conservan su marca de cuarentena, así que macOS avisa antes de abrirlos igual que lo haría
  tras descomprimir en el Finder; si no se puede poner la marca, la extracción falla. Las copias hechas
  con F5 también conservan la marca cuando hay un rsync más reciente instalado (el rsync incluido en macOS
  no puede transportarla). Un enlace simbólico dentro de un archivo comprimido nunca se abre, solo se copia como enlace.
- **El archivo de exportación de favoritos** se cifra con la contraseña que elijas (AES-256-GCM,
  clave derivada con scrypt, N = 2^17, r = 8, p = 1, que necesita 128 MB de memoria por cada intento;
  los archivos de versiones anteriores, hechos con PBKDF2-HMAC-SHA256, aún se pueden importar, pero las versiones
  anteriores no pueden leer los archivos nuevos); sin ella no se puede leer nada de su interior, y un archivo modificado se
  rechaza. Las contraseñas de servidores se incluyen solo si marcas la casilla. Su fortaleza es la fortaleza
  de la contraseña: un código de 6 dígitos detiene a un lector casual, no a quien prueba todos los códigos, así que la
  app avisa cuando la contraseña parece débil (aun así puedes usarla). Al importar, cada elemento se comprueba como cualquier entrada externa
  (nombres de servidor, rutas, puertos, rutas de claves) y nada de lo que ya tienes se sobrescribe.
- **Buscar en el contenido de archivos en un servidor** ejecuta allí `grep` por SSH con tu cuenta.
- **Crear PDF desde documentos** ejecuta LibreOffice con ajustes que impiden que el documento
  acceda a la red: ni imágenes ni archivos enlazados de la web o de un recurso compartido de red, ni actualización
  de vínculos, ni macros. Una petición así le diría al autor eso y desde dónde abriste el
  documento. El PDF usa las copias guardadas dentro del documento. Con Microsoft Office en Windows,
  las macros y la actualización de vínculos están desactivadas, pero Word aún puede cargar una plantilla a la que apunte el documento en
  un recurso compartido de red; convierte allí con LibreOffice los documentos de remitentes desconocidos.
- **Descargar de un servidor sin rsync** (por SSH y `tar`) descomprime primero en una carpeta oculta
  dentro del destino y mueve a su sitio solo los elementos que pediste. Un servidor
  no puede colar otros archivos (por ejemplo `.zshrc` al descargar en tu carpeta personal),
  y no puede cambiar los permisos de la carpeta de destino.
- **El renombrado por lotes en un servidor** nunca sobrescribe un elemento existente, ni siquiera uno oculto que
  no aparezca en la lista; se detiene en el primer nombre que ya está ocupado.
- **Un nombre de archivo con un salto de línea en un servidor** se muestra con `\#012` en lugar del salto; nunca
  puede convertirse en una segunda entrada inventada en la lista.
- **La única conexión a algo que no sean tus servidores es la comprobación de actualizaciones.** Al iniciar, como
  máximo una vez al día, la app consulta la API pública de GitHub para obtener el número de la última versión
  (`api.github.com`, sin cuenta, sin identificadores; GitHub ve tu dirección IP como en cualquier
  visita a una página). En macOS y Linux no descarga ni instala nada – solo ofrece abrir la
  página de la versión (Windows puede instalar la actualización a petición, véase [Windows](#windows)).
  Desactívala en Ajustes ("Comprobar una vez al día si hay una nueva versión"); **Buscar actualizaciones…**
  en el menú sigue funcionando a petición.
- **Comprimir a ZIP / 7z / tar.gz** no guarda en el archivo tu nombre de cuenta ni de grupo,
  ni los atributos extendidos de macOS (como la dirección desde la que se descargó un archivo). El archivo
  se escribe primero en una carpeta oculta y después recibe un nombre libre sin sobrescribir
  nada, de modo que un enlace colocado con ese nombre en una carpeta compartida no pueda redirigirlo.
- **La app no está firmada** con un certificado de Apple. Si prefieres no ejecutar un
  binario descargado, compílala desde el código fuente.

Informa de los problemas de seguridad a través de
[Issues](https://github.com/Lacike007/rsync-commander/issues/new/choose).

## Desarrollo

```sh
./scripts/build.sh            # builds build/Rsync Commander.app
./scripts/build.sh install    # + installs, registers the services and launches
./scripts/build.sh package    # universal app (arm64 + x86_64) zipped to build/RsyncCommander.zip
swift scripts/make_icon.swift # regenerates Resources/AppIcon.icns
./scripts/test.sh             # headless tests: self-tests and real local transfers with each rsync found
```

Las mismas pruebas se ejecutan en GitHub Actions con cada push y pull request (`.github/workflows/test.yml`).

El núcleo se puede probar sin la interfaz:

```sh
.build/release/RsyncCommander --headless copy /destination /source --bw 10
.build/release/RsyncCommander -forceSystemRsync YES --headless verify /destination /source
.build/release/RsyncCommander -language en --headless copy /destination /source
```

| Archivo | Contenido |
| --- | --- |
| `RsyncCommand.swift` | encontrar rsync y construir sus argumentos |
| `RsyncJob.swift` | ejecutar una tarea por fases (transferencia, verificación, eliminación del origen), leer el progreso |
| `CommanderWindow.swift`, `FilePane.swift` | la ventana de dos paneles |
| `OptionsView.swift` | opciones bajo los paneles (SwiftUI) |
| `AppDelegate.swift` | icono de la barra de menús, Dock, servicios del Finder, notificaciones |
| `Remote.swift` | SSH: conexión compartida, archivos de clave, listado de carpetas en un servidor |
| `Keychain.swift`, `FileZillaImport.swift` | contraseñas del llavero y el diálogo de contraseña, importación de FileZilla |
| `LogPane.swift`, `TransfersWindow.swift`, `SettingsWindow.swift` | salida de rsync en la ventana, ventana de transferencias, ajustes |
| `RsyncInstaller.swift` | el asistente de instalación de rsync |
| `Localization.swift`, `Translations.swift` | cambio de idioma y las traducciones al inglés |

Las cadenas del código fuente están en eslovaco; `L("…")` busca el texto en inglés en `Translations.swift`, que está
generado. Tras añadir o cambiar texto de la interfaz, ejecuta `python3 scripts/l10n/wrap.py`: envuelve las cadenas
eslovacas nuevas en `L()` y lista las que aún no tienen inglés; añádelas a
`scripts/l10n/en.py` y ejecútalo de nuevo.

El código evita deliberadamente las macros de SwiftUI (`@State`, etc.), que no están disponibles sin
Xcode completo.

## Linux (KDE y otros escritorios)

En Linux, Rsync Commander es una **ventana Qt** (`linux/rsync_commander.py`, PySide6) sobre el mismo
motor que en macOS: las fuentes de Swift se compilan allí sin ventana y se encargan del listado,
los archivos comprimidos, las transferencias y la comprobación de sobrescritura; la ventana los controla. Probado en KDE neon
24.04 (Plasma).

### Instalar desde el repositorio apt (Ubuntu, Debian, KDE neon, Mint)

La forma más sencilla es añadir el repositorio de Rsync Commander
[lacike007.github.io/rsync-commander](https://lacike007.github.io/rsync-commander) – cuatro comandos en un terminal:

```sh
sudo curl -fsSLo /usr/share/keyrings/rsync-commander.gpg https://lacike007.github.io/rsync-commander/rsync-commander.gpg
sudo curl -fsSLo /etc/apt/sources.list.d/rsync-commander.sources https://lacike007.github.io/rsync-commander/rsync-commander.sources
sudo apt update
sudo apt install rsync-commander
```

Los dos primeros comandos descargan la clave pública con la que se firman los paquetes y añaden la fuente a
`/etc/apt/sources.list.d`. Rsync Commander aparece entonces en el menú de aplicaciones y en Discover, y las nuevas
versiones llegan con las actualizaciones normales del sistema (Discover, `sudo apt upgrade`). Cuando la app encuentra una nueva
versión (Ayuda → Buscar actualizaciones), **Actualizar ahora** la instala mediante apt directamente desde la ventana (el sistema
pide la contraseña; solo se actualiza Rsync Commander) y reinicia la app. Con la instalación desde tar.gz la
app solo abre la página de la versión.
Las herramientas recomendadas vienen incluidas (archivos comprimidos, contraseñas en el monedero, recursos compartidos de red, fotos HEIC –
`libheif-examples`, unir PDF – `poppler-utils`). Si falta alguna, la app ofrece instalarla
la primera vez que se necesita (el sistema pide la contraseña), y Ayuda → Herramientas auxiliares… tiene un botón
**Instalar lo que falta**.
Huella de la clave: `7F31 5B66 7CEB C34F 2885  D116 7FFC 8235 A573 62CD`.

**Sin terminal:** descarga `rsync-commander-cli_<version>_amd64.deb` y `rsync-commander_<version>_all.deb`
de la [página de versiones](https://github.com/Lacike007/rsync-commander/releases/latest) y ábrelos en este orden
(Discover, o ambos a la vez: `sudo apt install ./rsync-commander*.deb`). El primero es el motor con el
comando de terminal `rscc`, el segundo la ventana. Los paquetes añaden por sí solos el mismo repositorio
(como hace Chrome), así que las actualizaciones posteriores llegan por Discover.

**Desinstalar:** `sudo apt remove rsync-commander rsync-commander-cli`; elimina el repositorio con
`sudo rm /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg`.

Necesita glibc 2.38 o posterior (Ubuntu 24.04+, Debian 13+, Mint 22+) y una CPU x86_64.
Para otras distribuciones (Fedora, Arch…) la página de versiones tiene `rsync-commander-<version>-linux-x86_64.tar.gz`:
descomprímelo y ejecuta `./install.sh` (sin sudo; `./install.sh --venv` si la distribución no tiene PySide6).

### Compilar desde el código fuente

```sh
git clone https://github.com/Lacike007/rsync-commander.git && cd rsync-commander
./scripts/linux/install-deps.sh --all     # apt packages for running, the window and building (asks first)
./scripts/linux/install-swift.sh          # Swift into your home folder, no sudo
./scripts/linux/build.sh                  # builds build/linux/rsynccommander
./scripts/linux/install.sh                # ~/.local/bin/rsync-commander + an entry in the application menu
./scripts/test.sh                         # the tests, including a click-through of the window
```

`./scripts/linux/install-deps.sh --check` solo lista lo que falta,
`./scripts/linux/build.sh --docker` compila sin Swift en el host y
`./scripts/linux/install.sh --uninstall` lo elimina de nuevo. Cada ejecución de pruebas en GitHub Actions
también sube el motor compilado como el artefacto `rsynccommander-linux`.

La ventana está organizada como la de macOS:

- dos paneles con pestañas, historial, favoritos, servidores, discos y un filtro; vista rápida con Espacio
- copiar, mover, reflejar, verificar y comparar carpetas, la pregunta de sobrescritura, opciones de transferencia con una
  vista previa del comando rsync
- transferencias en paralelo o en cola, la ventana Transferencias con un límite de velocidad por tarea, tareas guardadas
- archivos comprimidos como carpetas, arrastrar entre paneles y a Dolphin, el portapapeles, la papelera con vaciado
- edición de archivos en un servidor, búsqueda de archivos, renombrado por lotes, tamaños de carpetas
- acciones rápidas: comprimir a ZIP, 7z o tar.gz, convertir imágenes con calidad y tamaño, PDF, girar, reconocer texto (OCR, en este equipo), transferencias por SSH a un servidor sin rsync
- el diálogo de conexión (SSH con puerto y clave; SMB, AFP y NFS mediante `gio`), importación desde FileZilla
- transferencia de servidor a servidor, listas en un panel, el menú IA y la transcripción de voz (whisper.cpp)
- favoritos con colores e iconos, exportación e importación de `.rscfav` (el mismo archivo que en macOS)
- contraseñas de servidores en el monedero del sistema (KWallet, GNOME Keyring mediante `secret-tool`)
- ajustes: idioma, apariencia clara y oscura, temas de paneles, editor, comprobación de actualizaciones
- un icono en la bandeja con el progreso de las transferencias; en el primer inicio la app pregunta si sigue ejecutándose tras cerrar la ventana (el icono de la bandeja suele estar oculto o faltar)

Borrar una memoria entera necesita `udisks2`, `exfatprogs` y `dosfstools` (el deb los recomienda; la app ofrece instalarlos cuando faltan), la transcripción de voz necesita `whisper.cpp` y `ffmpeg` (opcionales, no incluidos).

En comparación con macOS, solo falta confirmar una contraseña guardada con la huella dactilar. La comprobación de
actualizaciones funciona como en macOS: como máximo una vez al día, una petición anónima a GitHub; se puede desactivar
en Ajustes. Los ajustes están en `~/.config/rsync-commander`, los registros en `~/.local/state/rsynccommander/logs`.

**Para el mantenedor:** `./scripts/linux/package.sh` genera el `.deb` y el `.tar.gz` en `dist/`
(GitHub Actions también los sube como el artefacto `rsync-commander-linux-packages`), y
`./scripts/linux/apt-repo.sh --publish` genera y publica el repositorio apt (la clave de firma está en
`~/.config/rsync-commander-release/gnupg`).

## Windows

En Windows, Rsync Commander es la misma ventana Qt que en Linux, sobre el mismo motor. rsync, ssh
y bsdtar vienen incluidos (de [MSYS2](https://www.msys2.org); sus licencias se instalan en
`engine\tools\share\licenses`), así que no hay que instalar nada más. Windows 10 u 11, 64 bits.

**Instalar:** descarga `rsync-commander-<version>-windows-x64-setup.exe` de la
[página de versiones](https://github.com/Lacike007/rsync-commander/releases/latest) y ejecútalo. Se instala
para el usuario actual, sin derechos de administrador, y añade Rsync Commander al menú Inicio.
Desinstálalo en Configuración → Aplicaciones.

El instalador no está firmado, así que Windows SmartScreen muestra *"Windows protegió su PC"*
la primera vez: haz clic en **Más información → Ejecutar de todas formas**. Antes puedes comparar el archivo con la suma de comprobación
SHA-256 de las notas de la versión (`certutil -hashfile <file> SHA256`).

Conviene saber en Windows:

- Las contraseñas de servidores se guardan en el Administrador de credenciales de Windows.
- Cada comando en un servidor abre su propia conexión SSH (el ssh incluido no puede compartir una).
  Con una contraseña que no está guardada, se pide cada vez – guardarla o usar una clave lo evita.
- Cancelar una transferencia puede dejar un archivo temporal (`.name.XXXXXX`) en la carpeta de destino.
- Las fotos HEIC las lee el propio Windows, con **Extensiones de imagen HEIF** (gratuitas) y **Extensiones de vídeo
  HEVC** (pueden ser de pago) de Microsoft Store; el instalador las ofrece en su última página cuando
  faltan. Convertir HEIC a JPEG, PNG o PDF funciona; Windows no puede guardar HEIC, así que girar
  una foto HEIC o guardar como HEIC no está disponible allí.
- Borrar una memoria USB o tarjeta entera pide derechos de administrador (UAC) una vez, antes de empezar a escribir.
- La transcripción de voz y `ffmpeg` son opcionales y no están incluidos; **Ayuda → Herramientas auxiliares…** muestra cómo añadirlos.
- Actualizaciones: **Ayuda → Buscar actualizaciones… → Actualizar ahora** descarga el nuevo instalador, comprueba su firma, lo instala y
  reinicia la app (desde la versión 2.7.2; las versiones anteriores se actualizan ejecutando a mano el nuevo instalador).

## Licencia y contribuciones

[MIT](LICENSE) – usa, modifica y redistribuye el código libremente; solo conserva el texto de la licencia.
Los forks y los pull requests son bienvenidos.

Los iconos de favoritos de `Resources/Emoji` son [Fluent Emoji](https://github.com/microsoft/fluentui-emoji)
de Microsoft, usados bajo la licencia MIT (texto en `Resources/Emoji/LICENSE`);
`scripts/fetch_emoji.py` los descarga de nuevo.

El motor de Linux (deb y tar.gz) se compila con la biblioteca estándar de Swift, Foundation e ICU enlazadas;
sus licencias (Apache-2.0 con Runtime Library Exception, Unicode License v3) se instalan junto a
la app (`/usr/share/doc/rsync-commander`, o `licenses` en el tar.gz).

El instalador de Windows también contiene programas y bibliotecas independientes con sus propias licencias:
Python (PSF), Qt, PySide6 y Shiboken6 (LGPL-3.0), cryptography con OpenSSL (Apache-2.0), pypdf (BSD),
el bootloader de PyInstaller (GPL-2.0 con la excepción del bootloader), el runtime de Swift y Foundation
(Apache-2.0) con ICU (Unicode License v3), libxml2 (MIT), libcurl (licencia de curl) y zlib, el
runtime de Microsoft Visual C++, y de [MSYS2](https://www.msys2.org) rsync, OpenSSH (ssh, ssh-keygen),
bsdtar, bash (`sh.exe`), coreutils (`rm.exe`) y el msys2-runtime con sus bibliotecas (rsync, bash,
coreutils y msys2-runtime son GPL-3.0; libiconv, libintl, libidn2 y gcc-libs son (L)GPL). La
carpeta instalada lista cada uno con su versión, el texto de la licencia y la dirección de su código fuente
(`THIRD-PARTY-NOTICES.txt`, `licenses`, `engine\tools\VERSIONS.txt`). Los archivos fuente exactos de MSYS2
de los paquetes incluidos se publican para cada versión en
[rsync-commander-sources](https://github.com/Lacike007/rsync-commander-sources/releases), enlazados desde cada
versión (y publicados en [repo.msys2.org](https://repo.msys2.org/msys/sources/)); durante al
menos tres años después de que una versión se distribuyera por última vez, el código fuente completo correspondiente de estos
componentes GPL/LGPL también está disponible bajo petición mediante un issue, por no más del coste de
proporcionarlo. No contiene ningún códec HEVC: las fotos HEIC las leen las extensiones propias de Windows. Cada compilación toma el último rsync y
OpenSSH de MSYS2, y una comprobación semanal en GitHub busca nuevos CVE para las versiones de la última
versión y abre un issue cuando alguno aplica; una corrección llega a los usuarios de Windows con la siguiente versión
mediante la actualización con un clic.

Las herramientas que la app solo inicia cuando están instaladas (rsync de Homebrew, 7-Zip, LibreOffice, heif-convert,
pdfunite, tesseract, herramientas de comparación como VS Code, Meld, KDiff3 o WinMerge, los agentes de IA Claude Code, Gemini CLI y
Codex) no forman parte de la app y conservan sus propias licencias; **Ayuda → Herramientas auxiliares** lista cada una con su
finalidad. Las funciones de IA sin clave solo abren las páginas web de Claude, ChatGPT y Gemini, y la ventana de
sumas de comprobación solo la página de VirusTotal – la app no les envía nada por sí sola. Las API de Anthropic, OpenAI y Google
se llaman solo después de que introduzcas tu propia clave en Ajustes → IA → IA con clave, y solo cuando pulsas Enviar;
se aplican las condiciones del servicio.
Claude, Anthropic, ChatGPT, OpenAI, Gemini, Google, Ollama, LM Studio, VirusTotal, Total Commander, Norton Commander, FileZilla, PuTTY, macOS, Finder, Windows y otros nombres son marcas comerciales de sus propietarios y se mencionan solo para describir con qué funciona o a qué se parece la app; Rsync Commander no
está afiliado a ellos.

¿Tienes una idea o has encontrado un problema?

- [Sugerencia o error](https://github.com/Lacike007/rsync-commander/issues/new/choose) – mediante Issues
- [Pregunta o comentario](https://github.com/Lacike007/rsync-commander/discussions) – mediante Discussions
