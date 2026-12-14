[English](performance.md) | [Русский](performance.ru.md) | [Español](performance.es.md)

# Rendimiento y energía

Moody Dimmer está pensada para no costar casi nada mientras funciona.

## Cuánto cuesta

Medido en macOS 27.2 en Apple silicon:

- **En reposo, con el efecto activado o desactivado:** ~0 % de CPU y ningún despertar.
- **Memoria:** unos 15 MB tras abrirla. Tras mucho uso puede quedarse más alta, hasta unos 30 MB: el asignador de
  memoria guarda la memoria que la app ha liberado para reutilizarla. No es una fuga.

Cambiar de ventana o mover el puntero cuesta un poco mientras ocurre, como mucho un par de por ciento de un núcleo
aunque no pare, y nada en cuanto termina. Las cifras varían según el Mac, la versión de macOS y los ajustes, así que
son aproximadas.

## Por qué es barata

- Sin temporizadores ni sondeo: la app reacciona a eventos (cambios de app y de ventana que avisa macOS, clics del
  ratón, el atajo de teclado) y entre medias no hace nada. Las ráfagas de eventos, como al arrastrar una ventana, se
  agrupan en una sola actualización. La única excepción es un modo de reserva: si alguna versión de macOS deja de
  enviar las notificaciones de ventanas de WindowServer (privadas, pero presentes en macOS 26 y 27), mientras el
  efecto está activado la app revisa la lista de ventanas 5 veces por segundo para notar Mission Control, Mostrar
  escritorio y la interfaz de captura de pantalla.
- Los movimientos del puntero solo llegan mientras *Agitar el puntero para alternar* o *Iluminar la ventana bajo el
  puntero* están activados, y cada uno cuesta un par de comparaciones. Con ambos desactivados, a la app no le llega
  ningún movimiento del puntero. Con solo la iluminación activada, mientras el puntero se mueve su posición se lee 20
  veces por segundo en vez de en cada movimiento (hasta 120 por segundo), lo que cuesta menos de la mitad.
- El efecto son capas estáticas de Core Animation que compone WindowServer. En reposo no se anima nada, y la textura
  del grano se genera una sola vez.

## Qué es lo que más cuesta

El desenfoque. WindowServer lo calcula en la GPU y lo recalcula cuando cambia el contenido de debajo. El
oscurecimiento y el grano casi no cuestan nada.

## Comprobarlo uno mismo

```sh
P=$(pgrep -x MoodyDimmer)
top -l 6 -s 5 -c d -pid $P -stats pid,command,cpu,idlew,power   # CPU, despertares y energía, cada 5 s
footprint $P | grep phys_footprint                               # memoria
leaks $P | grep "leaks for"                                      # fugas de memoria
```

Con `-c d`, `top` muestra los despertares de cada muestra; sin él, la columna es un total acumulado desde el
arranque. No toques el ratón mientras mides el reposo: con una de las funciones anteriores activada, la app recibe
cada movimiento del puntero.
