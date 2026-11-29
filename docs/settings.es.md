[English](settings.md) | [Русский](settings.ru.md) | [Español](settings.es.md)

# Ajustes

Todo está en el menú del icono de Moody Dimmer en la barra de menús. Los cambios se aplican al instante y se
recuerdan. El menú está en inglés, ruso y español. Las opciones con marca se activan y desactivan sin cerrar el menú,
así que puedes cambiar varias seguidas.

## Valores por defecto

| Ajuste | Por defecto |
|---|---|
| Efecto activado/desactivado | activado |
| Mantener iluminado | Todas las ventanas de la app |
| Quitar el efecto al arrastrar | activado |
| Ocultar en capturas de pantalla | activado |
| Oscurecer la barra de menús | activado |
| No oscurecer las ventanas en mosaico | activado |
| Oscurecer solo la pantalla activa | desactivado |
| Iluminar la ventana bajo el puntero | desactivado |
| Respuesta háptica del trackpad | activado |
| Oscurecer / Desenfoque / Grano | 50 % / no / no |
| Animación | 150 ms |
| Atajo de teclado | ⌃⌥⌘D |
| Agitar el puntero para alternar | activado |
| Icono de la barra de menús | Cascada, tema «Como el sistema» |
| Idioma | Como el sistema |
| Abrir al iniciar sesión | desactivado |

## Interruptor Moody Dimmer

El interruptor de la parte superior del menú activa o desactiva el efecto. Mientras está desactivado, el icono de la
barra de menús se ve atenuado y la app no hace nada: solo espera a que el efecto se vuelva a activar con el
interruptor, el atajo de teclado o agitando el puntero.

## Dar acceso de Accesibilidad…

Solo aparece mientras Moody Dimmer no tiene acceso de Accesibilidad. Abre *Ajustes del Sistema → Privacidad y
seguridad → Accesibilidad*. Sin acceso, el efecto sigue los cambios entre apps, pero no los cambios de ventana dentro
de una misma app (diálogos, una segunda ventana, ventanas que se mueven).

## Mantener iluminado

Qué sigue iluminado mientras todo lo demás se oscurece:

- **Solo la ventana activa**: solo la ventana delantera de la app activa. Foco estricto en una sola ventana.
- **Todas las ventanas de la app**: todas las ventanas visibles de la app activa, para que un diálogo o un panel no
  oscurezca la ventana principal de la app. Una ventana de otra app que quede entre las ventanas de la app se ilumina
  entera, para que no parezca un parche oscuro sobre ellas.

Cuando la app activa no tiene ventanas (cerraste la última, o una app se cerró y el foco no pasó a ninguna parte),
sigue iluminada con la misma regla la ventana superior que quede en pantalla, para que las ventanas restantes no se
pierdan en el fondo oscurecido. En el escritorio (Finder activo sin ventanas: hiciste clic en un ítem del escritorio o
cambiaste a Finder) y con la pantalla vacía no hay efecto, para que los ítems del escritorio no queden oscurecidos. Un
clic en una zona vacía del escritorio no cambia nada, y cerrar o minimizar la última ventana de Finder (una carpeta, la
Papelera) tampoco cuenta como el escritorio: el efecto sigue en las demás ventanas.

## Varias pantallas

Cada pantalla funciona por separado:

- La pantalla con la ventana activa la mantiene iluminada. Cada una de las demás mantiene iluminada su propia ventana
  superior: la que está mayormente en esa pantalla y por encima de las demás allí. La regla de *Mantener iluminado* y
  *No oscurecer las ventanas en mosaico* se aplican en cada pantalla.
- Una ventana de la pantalla activa que se extiende a otra sigue iluminada también allí.
- Una pantalla sin ventanas no recibe efecto. Un vídeo o una app a pantalla completa en una pantalla quita el efecto
  solo en ella.
- *Iluminar la ventana bajo el puntero* funciona en todas las pantallas, para las ventanas por debajo de la ventana
  superior de esa pantalla.
- *Quitar el efecto al arrastrar* quita el efecto solo de la pantalla bajo el puntero.
- Con *Oscurecer solo la pantalla activa*, las demás pantallas no reciben ningún efecto.

Trabajar con el escritorio (Finder activo sin ventanas) quita el efecto de todas las pantallas, igual que Mission
Control, App Exposé y Mostrar escritorio.

## Comportamiento

- **Quitar el efecto al arrastrar**: cuando lo que arrastras (un archivo, un clip, un texto) sale de las ventanas de
  la app de origen, el efecto se desvanece para que veas dónde soltarlo. Vuelve al soltar el botón del ratón. Con
  varias pantallas solo se quita en la que está el puntero, y pasa con él a otra pantalla.
- **Ocultar en capturas de pantalla**: las capturas, las grabaciones de pantalla y la pantalla compartida no muestran
  el efecto, mientras que en tu pantalla sigue. Cómo se comporta:
  - ⌘⇧3 (toda la pantalla de una vez): el efecto sigue en pantalla y la captura sale sin él.
  - ⌘⇧4, ⌘⇧4 + espacio y ⌘⇧5: el efecto se aparta mientras eliges qué capturar, así ves lo que obtendrás, y vuelve
    cuando la captura se hace o se cancela.
  - Otras apps de capturas (Shottr, Vorsaint y similares) con la congelación de pantalla activada: la imagen congelada
    ya está sin el efecto, así que seleccionas sobre lo que obtendrás.
  - Las mismas apps sin congelar la pantalla: **el efecto sigue en pantalla mientras seleccionas, pero la captura sale
    sin él**, así que lo que ves difiere del resultado en el brillo (las ventanas son las mismas). Moody Dimmer no
    puede saber cuándo otra app empieza a seleccionar. Para ver el resultado mientras seleccionas, activa la
    congelación de pantalla en los ajustes de la app.
  - La grabación y la pantalla compartida usan la misma captura, así que los demás ven tu pantalla sin el efecto.
  - Las pantallas que un programa transmite a otro dispositivo (una pantalla virtual enviada a un iPad, un adaptador
    DisplayLink, AirPlay, Sidecar) conservan el efecto: esos programas obtienen la imagen capturándola, así que si no,
    no mostrarían el efecto. Las capturas de esas pantallas lo incluyen.
  - Las apps capturan la pantalla con macOS, que deja fuera el efecto; una app que la capture de otra forma lo
    mostraría. Comprobado con la herramienta de capturas de macOS, Shottr y Vorsaint.

  Desactívalo cuando quieras el efecto en una captura, por ejemplo para mostrar cómo se ve.
- **Oscurecer la barra de menús**: el efecto cubre también la barra de menús. En macOS 26 y posteriores la barra de
  menús es translúcida, así que con un oscurecimiento fuerte se vuelve oscura mientras sus iconos pueden seguir
  oscuros. Desactívalo para que el efecto termine en el borde inferior de la barra de menús. Con la barra de menús
  oculta automáticamente, el efecto siempre cubre toda la pantalla.
- **No oscurecer las ventanas en mosaico**: las ventanas colocadas junto a la activa (en mitades, tercios o cuartos de
  la pantalla con macOS, Rectangle, Magnet y similares) siguen iluminadas con ella, así que cambiar entre ellas no
  produce destellos. macOS no indica qué ventanas están en mosaico, así que se deduce por su alineación: no se
  superponen, se tocan por un borde y cada una está pegada a los bordes de la pantalla (sin la barra de menús ni el
  Dock), en una esquina o a lo alto o ancho de toda ella. No hace falta llenar la pantalla: tres cuartos con el cuarto
  restante vacío también cuentan. Las ventanas que simplemente están una al lado de otra no cuentan. Si una ventana de otra app en el mosaico cambia de tamaño por su
  cuenta, se tiene en cuenta en el siguiente clic o cambio de ventana.
- **Oscurecer solo la pantalla activa**: con varias pantallas, solo la de la ventana activa recibe el efecto (la que
  contiene la mayor parte de la ventana); las demás se quedan como están, por ejemplo con documentación o un chat en
  un segundo monitor. El efecto pasa de una pantalla a otra con la ventana activa. Desactivado por defecto: entonces
  cada pantalla funciona por separado y en ella sigue iluminada su ventana superior (la que está mayormente en esa
  pantalla y por encima de las demás), con la misma regla de Mantener iluminado; una pantalla sin ventanas no recibe
  efecto.
- **Iluminar la ventana bajo el puntero**: cuando el puntero se detiene 1,5 segundos sobre una ventana oscurecida, el
  efecto pasa por debajo de esa ventana, así que se ven ella y todas las ventanas que tiene encima; no pasa a estar
  activa. A partir de ahí, mover el puntero a otra ventana que no sea la activa lleva el efecto debajo de esa ventana,
  y moverlo a la ventana activa, al escritorio, a la barra de menús o al Dock hace que el efecto vuelva. Una ventana
  que forma parte de un mosaico (ver *No oscurecer las ventanas en mosaico*) se ilumina con todas las ventanas del
  mosaico. Solo
  participan las ventanas oscurecidas: no el escritorio, la barra de menús, el Dock ni las ventanas que ya están
  iluminadas. Desactivado por defecto. Mientras está activado, la app sigue el puntero, con el mismo coste que *Agitar
  el puntero para alternar* (compartido si ambos están activados).
- **Respuesta háptica del trackpad**: toques suaves del trackpad Force Touch. Al arrastrar un control deslizante, un
  toque en cada paso del 1 % que crece con el valor (ninguno en 0, uno algo más firme al final); cuando agitar el
  puntero alterna el efecto, una vibración breve que crece al activarlo y se apaga al desactivarlo. Solo con un
  trackpad: con un ratón no hay ninguna. Funciona incluso con *Clic fuerte y respuesta háptica* desactivado en Ajustes
  del Sistema. Activado por defecto.

## Efecto

Tres controles definen los efectos y se pueden combinar: **Oscurecer** (una capa negra sobre el fondo), **Desenfoque**
(un desenfoque del fondo) y **Grano** (grano de película estático). Un control en 0 desactiva su efecto.

## Controles deslizantes

Arrastra un control, haz clic en cualquier punto o desplázate sobre él con el trackpad o la rueda del ratón. El valor
actual aparece a la derecha. El símbolo del control se mueve con el valor.

| Control | Rango | Cómo se traduce en el efecto |
|---|---|---|
| Oscurecer | no–100 % | opacidad de la capa negra = x (lineal; 100 % es negro total) |
| Desenfoque | no–100 % | radio = 50 × x^1,6 pt: 10 % ≈ 1, 30 % ≈ 7, 50 % ≈ 17, 80 % ≈ 35, 100 % = 50 |
| Grano | no–100 % | grano de película estático, opacidad = 0,5 × x^0,75 (los valores bajos siguen siendo visibles) |
| Animación | instantánea–400 ms | cuánto duran los cambios de foco y de efecto; *instantánea* cambia al momento |

## Activación rápida

Dos formas de activar o desactivar el efecto sin abrir el menú. Ambas funcionan en cualquier app y no necesitan
permisos adicionales.

- **Atajo de teclado**: ⌃⌥⌘D por defecto. Haz clic en el elemento y pulsa un atajo nuevo; debe incluir dos de las teclas ⌘,
  ⌥ y ⌃ (una con F1–F12): solo con ⌘ le quitaría un comando a todas las apps (⌘W, ⌘S…), solo con ⌥ la escritura de
  un carácter (⌥E, ⌥A…). Esc cancela, Suprimir quita el atajo. Las letras se muestran como en la distribución
  latina, sea cual sea la distribución activa. Un atajo que ya usa macOS (Spotlight, Mission Control, capturas y
  similares) no se acepta, y el actual sigue funcionando. Si el atajo guardado deja de funcionar, por ejemplo tras
  cambiar los atajos de macOS, el menú lo marca como no disponible. Los atajos de otras apps no se pueden detectar: si
  el tuyo no responde, probablemente otra app usa las mismas teclas.
- **Agitar el puntero para alternar**: agita el puntero rápido de un lado a otro sin moverlo del sitio, en cualquier
  dirección (izquierda y derecha, arriba y abajo o en diagonal), dos o tres vaivenes rápidos. Importa la rapidez de los
  vaivenes (alrededor de una décima de segundo cada uno), no la amplitud: sirve desde un movimiento corto hasta un
  barrido de un tercio de la pantalla, y un ligero arco no importa. Cada sacudida alterna el efecto una sola vez; para
  volver a alternarlo, deja quieto el puntero un momento. No lo activan los vaivenes lentos, los movimientos en círculo,
  un zigzag que cruza la pantalla, el apuntar pasándose del objetivo ni arrastrar. Si no lo usas, desactívalo: así la
  app deja de recibir los movimientos del puntero por completo (salvo que *Iluminar la ventana bajo el puntero* esté
  activado).

## Icono de la barra de menús

- **Estilo**: *Cascada* (una ventana iluminada delante de otra oscurecida) o *Ventana* (una sola ventana).
- **Tema**:
  - *Como el sistema*: negro o blanco como los iconos del propio sistema en la barra de menús. Sigue a la barra:
    el modo claro u oscuro (incluido el automático según la hora del día) y, con la barra translúcida, el fondo de
    pantalla detrás de ella.
  - *Claro*: siempre negro, para una barra de menús clara.
  - *Oscuro*: siempre blanco, para una barra de menús oscura.

## Idioma

*Como el sistema* elige el primero de inglés, ruso o español entre los idiomas preferidos del sistema; si no hay
ninguno, inglés. También puedes elegir *English*, *Русский* o *Español*. El menú cambia al instante, sin reabrir la app.

## Abrir al iniciar sesión

Abre Moody Dimmer al iniciar sesión. Si macOS pide aprobación antes, la app lo indica y abre *Ajustes del Sistema →
General → Ítems de inicio*, donde lo activas.

## Buscar actualizaciones…

Pregunta a GitHub por la última versión, solo cuando eliges esta opción: la app nunca comprueba nada en segundo plano.
Mientras comprueba, la opción muestra un indicador de progreso y el menú sigue abierto. Si hay una versión nueva, el
aviso enlaza a su página de publicación. Si la app se instaló con Homebrew, el aviso también muestra el comando de
actualización (`brew update && brew upgrade moody-dimmer`) con un botón para copiarlo. La app no descarga ni instala
nada por sí misma.

## Salir

Cierra Moody Dimmer.

## Cuándo se aparta el efecto por sí solo

No hace falta ningún ajuste para esto:

- Spaces a pantalla completa (vídeo, reproductores, apps a pantalla completa) y ventanas sin bordes que cubren toda la
  pantalla (juegos);
- Mission Control, App Exposé y Mostrar escritorio;
- al arrastrar fuera de la app de origen (si *Quitar el efecto al arrastrar* está activado);
- mientras eliges qué capturar con ⌘⇧4 o ⌘⇧5 (si *Ocultar en capturas de pantalla* está activado).
