# Ajedrez IA

App para **aprender y practicar ajedrez** en iPhone, iPad, Mac y Apple TV, con Stockfish 17 dentro de la app y un profesor de inteligencia artificial que explica las jugadas.

- Partidas contra Stockfish con avisos del tutor (amenazas, jugadas mejores, mate y ahogado explicados).
- 28 lecciones en 5 niveles, problemas tácticos de Lichess y entrenador de aperturas.
- Análisis de partidas con gráfica, precisión y resumen.
- Profesor de IA: Apple Intelligence (en el dispositivo) o Claude, ChatGPT y Gemini con tu propia clave de API.
- Partidas por turnos con Game Center, por la red local («En casa») y por iCloud entre tus propios dispositivos.

App Store: *Ajedrez IA* (de pago). Este repositorio contiene el código fuente completo, publicado según la licencia GPL v3 de Stockfish.

## Compilar

Necesitas Xcode 26 o posterior.

1. Clona el repositorio y abre `AjedrezIA.xcodeproj`.
2. Xcode descarga los paquetes de Swift Package Manager: [chesskit-swift](https://github.com/chesskit-app/chesskit-swift) y [chesskit-engine](https://github.com/chesskit-app/chesskit-engine) (que incluye Stockfish 17).
3. Cambia el equipo de firma y el identificador del paquete por los tuyos. Para iCloud, CloudKit y Game Center necesitas tu propio contenedor (el esquema de CloudKit está en `CloudKit/esquema.ckdb`).
4. Elige el esquema `AjedrezIA` y el destino (iPhone, iPad, Mac o Apple TV) y compila.

Las redes neuronales de Stockfish (`AjedrezIA/Recursos/*.nnue`) se publican en <https://tests.stockfishchess.org/nns>. Si no están en tu copia, descarga `nn-1111cefa1111.nnue` y `nn-37f18f62d772.nnue` desde ahí y ponlas en `AjedrezIA/Recursos/`.

## Licencia

Ajedrez IA es software libre: puedes redistribuirlo y modificarlo según los términos de la **GNU General Public License v3** o posterior (ver [LICENSE](LICENSE)). Se distribuye sin ninguna garantía.

Copyright © 2026 Marta Gómez Colmenarejo.

### Componentes de terceros

| Componente | Autor | Licencia |
|---|---|---|
| Stockfish 17 y sus redes NNUE | Los autores de Stockfish | GPL v3 |
| chesskit-swift, chesskit-engine | chesskit-app | MIT |
| Piezas «Clásicas» (cburnett) | Colin M. L. Burnett | GPL v2 o posterior |
| Piezas «Imprenta» (merida) | Armando Hernández Marroquín | GPL v2 o posterior |
| Piezas «Con volumen» (spatial) | Maurizio Monge | MIT |
| Problemas tácticos y aperturas | Lichess | CC0 (dominio público) |
| Piezas «ChatGPT» y «Gemini» | Generadas con esas IA para esta app | GPL v3, como el resto |

## Privacidad

Ver la [política de privacidad](docs/privacidad.md). En resumen: la app no recoge datos para su autora, no tiene publicidad ni analítica, y solo envía datos a una IA externa si eliges Claude, ChatGPT o Gemini y das permiso.

## Soporte

Abre una incidencia en la pestaña [Issues](../../issues) de este repositorio.
