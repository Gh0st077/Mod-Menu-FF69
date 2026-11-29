# GH0ST Menu — Free Fire iOS

Tweak de **Theos/Logos** para Free Fire y Free Fire MAX. El menú funciona con UIKit y eventos táctiles: no lee ni escribe memoria del juego, no busca offsets y no enlaza funciones internas.

## Funciones

- Botón flotante y panel translúcido.
- Mira vectorial centrada, independiente del juego.
- Fuego rápido: cinco repeticiones breves del evento táctil original al soltar.
- Anti-retroceso: compensación vertical progresiva ajustable de 0.5 a 8.
- ESP visual: cajas rojas y líneas sobre indicadores enemigos detectados en pantalla.
- Último contacto: conserva una caja naranja discontinua durante 2,5 segundos al perderse el indicador.
- Aimbot visual: durante un arrastre, corrige el movimiento hacia el objetivo más próximo a la mira, dentro de un radio de 180 puntos.
- Suavidad del aimbot configurable entre 0,08 y 1.
- Captura reducida a 416 × 234 y análisis en cola secundaria, aproximadamente cada 150 ms.
- Contador FPS basado en `CADisplayLink`.
- Modo discreto: botón semitransparente, sin modificar la escena del juego.
- Preferencias guardadas con `NSUserDefaults`.
- Compatible con paquetes **rootless** y **rootful**, iOS 13 o posterior, arm64/arm64e.

## Requisitos

- Dispositivo con jailbreak y inyección de tweaks operativa: ElleKit, Substitute o libhooker, según el jailbreak.
- Free Fire instalado desde App Store (`com.dts.freefireth`) o Free Fire MAX (`com.dts.freefiremax`).
- macOS, Linux o WSL con Theos y su toolchain de iOS.

En un iPhone **sin jailbreak** este proyecto no puede inyectarse. Un archivo IPA no basta: haría falta firmar e inyectar la dylib con una herramienta compatible, algo que no incluye este paquete.

## Compilar desde Windows con GitHub Actions

Es la opción más sencilla: GitHub proporciona temporalmente el Mac y Xcode; no necesitas instalar Theos en Windows.

1. Crea un repositorio en GitHub y sube todos los archivos de esta carpeta.
2. Abre la pestaña **Actions** del repositorio.
3. Selecciona **Compilar GhostMenu** y pulsa **Run workflow**.
4. Al terminar, descarga `GhostMenu-rootless` para Dopamine/palera1n moderno o `GhostMenu-rootful` para checkra1n/unc0ver.

También se compila automáticamente al subir cambios en el tweak. El paquete `.deb` queda en **Artifacts**, no en Releases.

## Compilar localmente en macOS

```sh
git clone --recursive https://github.com/theos/theos.git "$HOME/theos"
brew install ldid dpkg
export THEOS="$HOME/theos"
make -f build.mk rootless
```

Los paquetes se generan en `packages/`. Para rootful:

```sh
export THEOS="$HOME/theos"
make -f build.mk rootful
```

## Instalación

Sustituye `IP_DEL_IPHONE` por la dirección local del teléfono. Ajusta el nombre del `.deb` al que haya generado Theos.

### Rootless

```sh
scp packages/com.gh0st77.ghostmenu_1.0_iphoneos-arm64.deb root@IP_DEL_IPHONE:/tmp/
ssh root@IP_DEL_IPHONE "dpkg -i /tmp/com.gh0st77.ghostmenu_1.0_iphoneos-arm64.deb"
```

### Rootful

```sh
scp packages/com.gh0st77.ghostmenu_1.0_iphoneos-arm.deb root@IP_DEL_IPHONE:/tmp/
ssh root@IP_DEL_IPHONE "dpkg -i /tmp/com.gh0st77.ghostmenu_1.0_iphoneos-arm.deb"
```

Cierra Free Fire completamente y vuelve a abrirlo. En el administrador de tweaks, comprueba que GhostMenu esté habilitado únicamente para Free Fire.

## Controles

| Acción | Resultado |
|---|---|
| Pulsar **G** | Abrir o cerrar el menú |
| Arrastrar **G** | Mover el botón |
| Mantener **G** 1.2 s | Activar/desactivar modo discreto |
| Mira superpuesta | Mostrar/ocultar la cruz central |
| Fuego rápido | Activar macro al soltar el toque |
| Anti-retroceso | Activar compensación durante el toque |
| ESP + último contacto | Mostrar cajas, líneas y última posición conocida |
| Aimbot al arrastrar | Corregir arrastres hacia el objetivo más cercano |
| Deslizador | Ajustar intensidad de compensación |
| Deslizador inferior | Ajustar rapidez/suavidad del aimbot |
| **OCULTAR** | Cerrar panel y atenuar el botón |

### Cómo funciona ESP y aimbot sin offsets

El detector procesa la imagen presentada en la ventana principal y busca grupos de píxeles compatibles con los indicadores rojos de enemigo. De esos grupos estima una caja corporal y un punto cercano a la cabeza. Las cajas naranjas representan únicamente el último contacto visual guardado durante 2,5 segundos, no la posición actual obtenida del motor. El aimbot modifica la trayectoria de arrastre para acercar ese punto a la mira.

Por tanto, el sistema necesita que el marcador rojo sea visible al menos una vez y puede confundir otros elementos rojos del HUD con enemigos. Una pared no revela por sí misma una posición nunca detectada. En partidas clasificatorias, usa el ESP y el aimbot únicamente donde tengas autorización.

Para anti-retroceso, empieza en **2.0–3.0** y prueba en entrenamiento. La compensación empieza en cero y se estabiliza después de unos 0.57 segundos; no mueve la mira hasta que mantienes el dedo.

## Desinstalar

```sh
ssh root@IP_DEL_IPHONE "dpkg -r com.gh0st77.ghostmenu"
```

## Diagnóstico

- **No aparece el botón:** revisa que el Bundle ID del juego sea uno de los dos incluidos, que el tweak esté habilitado para ese proceso y que la inyección de tweaks funcione.
- **La mira está descentrada:** gira el dispositivo una vez; el overlay recalcula su posición cada 0.5 segundos.
- **Fuego rápido no cambia nada:** ese modo de juego puede no procesar los eventos sintéticos de `sendEvent:`. Los demás controles seguirán funcionando.
- **Se cierra el juego:** desactiva primero Fuego rápido y Anti-retroceso; prueba únicamente el overlay para aislar el problema.
- **ESP no dibuja cajas:** comprueba que los marcadores enemigos rojos estén activados y visibles; otros colores de interfaz no coinciden con el filtro.
- **Aimbot no corrige:** el objetivo debe estar a menos de 180 puntos de la mira y debes estar arrastrando la cámara. Sube el deslizador de suavidad hacia RÁPIDO para aumentar la corrección.
- **Cajas falsas:** el reconocimiento por color puede reaccionar a elementos rojos del entorno o HUD; no hay clasificación neuronal ni información interna de entidades.

## Anticheat

El diseño minimiza la superficie técnica: no usa `task_for_pid`, lecturas de memoria, hooks de metal/Unity, offsets, nombres de símbolos internos, tramas de red ni archivos del juego. La ocultación del botón solo reduce su presencia visual.

**Indetectabilidad absoluta no es garantizable.** Cargar una dylib y modificar `UITouch`/`sendEvent:` sigue siendo instrumentación del proceso, y Garena puede cambiar sus comprobaciones o aplicar sanciones. Los eventos repetidos también pueden producir patrones de entrada artificiales. No se incluye un bypass del anticheat ni afirmaciones falsas de evasión.
