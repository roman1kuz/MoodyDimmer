# Moody Dimmer

Un atenuador de ventanas gratuito y de código abierto para macOS. Oscurece y desenfoca las ventanas inactivas, para
que solo destaque la ventana en la que trabajas y el resto deje de distraerte. Si conoces HazeOver o Monocle, es la
misma idea.

[![Última versión](https://img.shields.io/github/v/release/roman1kuz/MoodyDimmer)](https://github.com/roman1kuz/MoodyDimmer/releases/latest)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-blue)](#instalación)
[![Licencia: GPL-3.0](https://img.shields.io/github/license/roman1kuz/MoodyDimmer)](LICENSE)

![Moody Dimmer oscurece y desenfoca las ventanas inactivas en macOS y mantiene iluminada la ventana activa](docs/images/screenshot.png)

[English](README.md) · [Русский](README.ru.md) · **Español**

_**M**y **O**ccasionally **O**dd **D**immer **Y**ields **D**arkness, **I**f **M**acOS **M**ostly **E**xecutes **R**equests._

## Funciones

- **Oscurecer, desenfocar, grano de película:** combínalos como quieras, cada uno con su propia intensidad.
- **Mantiene iluminado lo importante:** la ventana activa o todas las ventanas de su app. Las ventanas en mosaico junto
  a ella también siguen iluminadas.
- **Varias pantallas:** cada pantalla mantiene iluminada su propia ventana superior
  ([detalles](docs/settings.es.md#varias-pantallas)).
- **Un vistazo a otra ventana:** deja el puntero 1,5 segundos sobre una ventana oscurecida para verla sin cambiar a
  ella (opcional).
- **Suave:** transiciones sin parpadeos al cambiar el foco.
- **Se aparta solo:** a pantalla completa, en Mission Control y en Mostrar escritorio, al arrastrar archivos a otra app
  y mientras eliges qué capturar. Las capturas, las grabaciones y la pantalla compartida salen sin el efecto.
- **Activación rápida:** ⌃⌥⌘D o una sacudida rápida del puntero.
- **Ligero:** casi no usa CPU en reposo, sin temporizadores de sondeo ([mediciones](docs/performance.es.md)).
- **Idiomas:** inglés, ruso y español.

## Instalación

Requiere un Mac con Apple silicon y macOS 26 o posterior (desarrollada y probada en macOS 27).

**Homebrew** (recomendado):

```sh
brew install --cask roman1kuz/tap/moody-dimmer
```

Para actualizar:

```sh
brew update && brew upgrade moody-dimmer
```

**O descarga** el DMG desde [Releases](https://github.com/roman1kuz/MoodyDimmer/releases/latest) y arrastra la app a
Aplicaciones.

### Primer arranque

Moody Dimmer no está notarizada por Apple (eso requiere una cuenta de desarrollador de pago), así que macOS bloquea el
primer arranque de una copia descargada, y de nuevo tras cada actualización. Abre *Ajustes del Sistema → Privacidad y
seguridad* y haz clic en *Abrir igualmente*. El acceso de Accesibilidad se concede una sola vez y se mantiene entre
actualizaciones.

## Permisos

- **Accesibilidad:** permite que el efecto siga las ventanas dentro de una app (diálogos, segundas ventanas, ventanas
  que se mueven). Sin ella, el efecto solo sigue los cambios entre apps. Mientras no se conceda, el menú muestra *Dar
  acceso de Accesibilidad…*.
- **Grabación de pantalla:** no hace falta.

## Uso

Haz clic en el icono de la barra de menús para abrir los ajustes. Activa o desactiva el efecto con el interruptor de la
parte superior del menú, con ⌃⌥⌘D o con una sacudida rápida del puntero. Todos los ajustes se explican en
[docs/settings.es.md](docs/settings.es.md).

## Privacidad

Todo se queda en tu Mac:

- sin telemetría ni analíticas;
- sin conexiones en segundo plano ni búsqueda automática de actualizaciones;
- el acceso de Accesibilidad solo sirve para encontrar la ventana activa y su posición en la pantalla.

La app solo se conecta a la red cuando eliges *Buscar actualizaciones…*: pregunta a GitHub por el número de la última
versión y no descarga nada.

El desenfoque no protege la privacidad: con *Ocultar en capturas de pantalla* activado (lo predeterminado), al compartir
o grabar la pantalla tus ventanas se ven sin el efecto.

## Desinstalar

1. Desactiva *Abrir al iniciar sesión* si lo activaste y elige *Salir* en el menú.
2. Mueve Moody Dimmer de Aplicaciones a la Papelera. Si lo instalaste con Homebrew:
   `brew uninstall --cask --zap moody-dimmer` (`--zap` también borra los ajustes).
3. En Ajustes del Sistema → Privacidad y seguridad → Accesibilidad, quita Moody Dimmer de la lista.

## Compilar desde el código

Necesita las Command Line Tools de Xcode (`xcode-select --install`). Una compilación propia se abre sin el aviso.

```sh
git clone https://github.com/roman1kuz/MoodyDimmer.git && cd MoodyDimmer
./scripts/make-cert.sh             # una vez: certificado local de firma de código
./scripts/build-app.sh --install   # compilar, copiar a /Applications y abrir
```

La compilación también crea un DMG en `build/`. Detalles: [docs/building.es.md](docs/building.es.md).

## Documentación

- [Ajustes](docs/settings.es.md): todos los ajustes y qué hace cada uno.
- [Cómo funciona](docs/how-it-works.es.md): la superposición, el seguimiento del foco, solución de problemas,
  limitaciones.
- [Rendimiento y energía](docs/performance.es.md): cuánto cuesta y cómo comprobarlo.
- [Compilación](docs/building.es.md): compilación, firma de código, el icono de la app.

## ¿Por qué Moody Dimmer?

Nació de la curiosidad y de una necesidad práctica: un experimento de desarrollo asistido por IA que se convirtió en
algo que de verdad uso, así que decidí compartirlo.

## Comentarios

¿Encontraste un error o tienes una idea? [Abre un issue](https://github.com/roman1kuz/MoodyDimmer/issues). Moody
Dimmer es un proyecto personal en el que trabajo en mi tiempo libre, así que las respuestas pueden tardar.

## Licencia

Copyright © 2026 roman1kuz. Moody Dimmer es software libre bajo la [GNU General Public License v3.0](LICENSE): puedes
usarlo, estudiarlo, modificarlo y compartirlo, y cualquier versión que distribuyas debe seguir abierta bajo la misma
licencia. El nombre «Moody Dimmer» y el icono de la app no están cubiertos por la licencia; consulta
[TRADEMARK.md](TRADEMARK.md).

Se ofrece tal cual, sin garantía alguna. Depende de mecanismos internos no documentados de macOS, así que una
actualización del sistema podría romperlo (consulta las [limitaciones](docs/how-it-works.es.md#limitaciones)).

---

Creado con la ayuda de [Claude](https://claude.ai), de Anthropic.
