import SwiftUI
import ChessKit

/// Lista de jugadas en parejas («1. e4 e5»). `seleccion` es el número de jugadas hechas
/// en la posición que se ve (nil = la última).
struct ListaJugadasView: View {
    let sanes: [String]
    let fen: String
    @Binding var seleccion: Int?
    var simbolos: [Int: String] = [:]      // índice de jugada → «??», «?!»…
    var colores: [Int: Color] = [:]

    #if os(tvOS)
    static let anchoNumero: CGFloat = 70
    static let anchoCelda: CGFloat = 118
    static let separacion: CGFloat = 18
    /// Ancho mínimo y máximo de la lista en el panel.
    static let ancho: (min: CGFloat, max: CGFloat) = (430, 480)
    static let alto: CGFloat = 400
    #else
    static let anchoNumero: CGFloat = 42
    static let anchoCelda: CGFloat = 70
    static let separacion: CGFloat = 4
    static let ancho: (min: CGFloat, max: CGFloat) = (170, 240)
    static let alto: CGFloat = 220
    #endif

    private var negrasEmpiezan: Bool { fen.split(separator: " ").dropFirst().first == "b" }
    private var numInicial: Int { Int(fen.split(separator: " ").last ?? "1") ?? 1 }

    private struct Fila: Identifiable {
        let numero: Int
        let blancas: Int?
        let negras: Int?
        var id: Int { numero }
    }

    private var filas: [Fila] {
        var r: [Fila] = []
        var i = 0
        var num = numInicial
        if negrasEmpiezan, !sanes.isEmpty {
            r.append(Fila(numero: num, blancas: nil, negras: 0)); i = 1; num += 1
        }
        while i < sanes.count {
            r.append(Fila(numero: num, blancas: i, negras: i + 1 < sanes.count ? i + 1 : nil))
            i += 2; num += 1
        }
        return r
    }

    /// La lista va en su propio recuadro de alto fijo: al anotarse una jugada solo crece por dentro
    /// (y baja sola hasta la última), sin mover lo que hay debajo.
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Jugadas").font(.caption.bold()).foregroundStyle(.secondary)
                .padding(.leading, 4)
            if sanes.isEmpty {
                Text("Todavía no hay jugadas.").font(.callout).foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                desplazable
            }
        }
        .padding(8)
        .frame(height: Self.alto)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.secondary.opacity(0.25)))
    }

    private var desplazable: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(filas) { f in
                        HStack(spacing: Self.separacion) {
                            #if os(tvOS)
                            // En la tele solo se selecciona el número: lleva a esa jugada (tras la de
                            // las negras; pulsando otra vez, a la de las blancas). Menos paradas con el mando.
                            Button { irA(f) } label: { numero(f) }
                                .buttonStyle(.bordered)
                                .encimaAlEnfocar()
                            #else
                            numero(f)
                            #endif
                            celda(f.blancas)
                            celda(f.negras)
                        }
                        .id(f.numero)
                    }
                }
                .font(.body.monospacedDigit())
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            #if os(tvOS)
            // Sin `scrollClipDisabled`: las filas no deben salirse del recuadro. Margen para el resalte del foco.
            .contentMargins(.horizontal, 4, for: .scrollContent)
            .contentMargins(.vertical, 8, for: .scrollContent)
            #endif
            .onAppear { if let u = filas.last?.numero { proxy.scrollTo(u, anchor: .bottom) } }
            .onChange(of: sanes.count) {
                if let u = filas.last?.numero { withAnimation { proxy.scrollTo(u, anchor: .bottom) } }
            }
        }
    }

    /// Ancho para tres cifras: a partir de la jugada 10 el número se partía en dos líneas.
    private func numero(_ f: Fila) -> some View {
        Text("\(f.numero).").foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: Self.anchoNumero, alignment: .trailing)
    }

    private func irA(_ f: Fila) {
        let actual = seleccion ?? sanes.count
        var destino = (f.negras ?? f.blancas ?? 0) + 1
        if actual == destino, let b = f.blancas, f.negras != nil { destino = b + 1 }
        seleccion = destino == sanes.count ? nil : destino
    }

    @ViewBuilder
    private func celda(_ i: Int?) -> some View {
        if let i {
            let activa = (seleccion ?? sanes.count) == i + 1
            #if os(tvOS)
            HStack(spacing: 2) {
                JugadaTexto(san: sanes[i])
                if let s = simbolos[i] { Text(s).foregroundStyle(colores[i] ?? .primary).bold() }
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .lineLimit(1)
            .frame(minWidth: Self.anchoCelda, alignment: .leading)
            .background(activa ? Color.accentColor.opacity(0.35) : .clear, in: RoundedRectangle(cornerRadius: 5))
            #else
            Button {
                seleccion = i + 1 == sanes.count ? nil : i + 1
            } label: {
                HStack(spacing: 2) {
                    JugadaTexto(san: sanes[i])
                    if let s = simbolos[i] { Text(s).foregroundStyle(colores[i] ?? .primary).bold() }
                }
                .padding(.horizontal, 6).padding(.vertical, 2)
                .lineLimit(1)
                .frame(minWidth: Self.anchoCelda, alignment: .leading)
                .background(activa ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            #endif
        } else {
            Text("…").frame(minWidth: Self.anchoCelda, alignment: .leading).foregroundStyle(.secondary)
        }
    }
}

/// Botones para ir a la primera, anterior, siguiente o última posición.
struct NavegacionView: View {
    let total: Int
    @Binding var seleccion: Int?

    private var actual: Int { seleccion ?? total }

    var body: some View {
        HStack(spacing: 18) {
            boton("backward.end.fill", String(localized: "Primera jugada"), activo: actual > 0) { seleccion = total == 0 ? nil : 0 }
            boton("chevron.backward", String(localized: "Jugada anterior"), activo: actual > 0) { ir(actual - 1) }
            boton("chevron.forward", String(localized: "Jugada siguiente"), activo: actual < total) { ir(actual + 1) }
            boton("forward.end.fill", String(localized: "Última jugada"), activo: actual < total) { seleccion = nil }
        }
        .imageScale(.large)
    }

    private func ir(_ n: Int) {
        let v = min(max(0, n), total)
        seleccion = v == total ? nil : v
    }

    /// Sin jugadas hacia ese lado, el botón queda desactivado y apagado (en la tele el estilo
    /// sin borde no se atenuaba solo y parecía pulsable).
    private func boton(_ icono: String, _ titulo: String, activo: Bool, accion: @escaping () -> Void) -> some View {
        BotonFlecha(icono: icono, titulo: titulo, accion: accion)
            .disabled(!activo)
            .atenuado(!activo)
            #if !os(tvOS)
            .keyboardShortcut(atajo(icono), modifiers: [])
            #endif
    }

    #if !os(tvOS)
    private func atajo(_ icono: String) -> KeyEquivalent {
        switch icono {
        case "chevron.backward": .leftArrow
        case "chevron.forward": .rightArrow
        case "backward.end.fill": .upArrow
        default: .downArrow
        }
    }
    #endif
}

/// Evaluación de Stockfish explicada: quién va mejor y por cuánto (en peones), o el mate.
/// Sustituye al número suelto («-7.01») que no se entendía.
struct EtiquetaEvaluacion: View {
    let evaluacion: Evaluacion

    private var blancasMejor: Bool { evaluacion.puntos >= 0 }

    private var texto: String {
        if let m = evaluacion.mate {
            return m > 0 ? String(localized: "Mate en \(abs(m)) para las blancas") : String(localized: "Mate en \(abs(m)) para las negras")
        }
        let v = abs(Double(evaluacion.cp ?? 0) / 100)
        if v < 0.3 { return String(localized: "Igualados") }
        let n = v.formatted(.number.precision(.fractionLength(v >= 10 ? 0 : 1)))
        return blancasMejor ? String(localized: "Ventaja blancas · \(n) peones") : String(localized: "Ventaja negras · \(n) peones")
    }

    var body: some View {
        let igualados = evaluacion.mate == nil && abs(evaluacion.cp ?? 0) < 30
        HStack(spacing: 8) {
            if !igualados {
                Circle()
                    .fill(blancasMejor ? Color.white : Color.black)
                    .overlay(Circle().strokeBorder(Color.gray, lineWidth: 1.5))
                    .frame(width: 16, height: 16)
            }
            Text(texto)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color.gray.opacity(0.18), in: Capsule())
        .accessibilityLabel("Evaluación de Stockfish: \(texto)")
    }
}

/// Flecha de navegación que, con el foco del mando (tele) o el puntero encima (Mac, iPad),
/// enseña encima un rótulo con lo que hace.
private struct BotonFlecha: View {
    let icono: String
    let titulo: String
    let accion: () -> Void
    @State private var encima = false
    #if os(tvOS)
    @FocusState private var enfocado: Bool
    #endif

    var body: some View {
        Button(action: accion) { Image(systemName: icono) }
            .buttonStyle(.borderless)
            .accessibilityLabel(titulo)
            #if os(tvOS)
            .focused($enfocado)
            .onChange(of: enfocado) { encima = enfocado }
            #else
            .help(titulo)
            .onHover { encima = $0 }
            #endif
            .overlay(alignment: .top) {
                if encima {
                    Text(titulo)
                        .font(.caption.weight(.semibold))
                        .fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                        .offset(y: -44)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .zIndex(encima ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: encima)
    }
}

/// Elegir una opción de una lista. En el Apple TV abre una pantalla propia con botones
/// (el Picker de SwiftUI se quedaba vacío y bloqueado en la tele); en el resto, el Picker de siempre.
struct SelectorOpciones<Valor: Hashable>: View {
    let titulo: String
    @Binding var seleccion: Valor
    let opciones: [(valor: Valor, nombre: String)]

    var body: some View {
        #if os(tvOS)
        NavigationLink {
            ListaEleccion(titulo: titulo, seleccion: $seleccion, opciones: opciones)
        } label: {
            HStack {
                Text(titulo)
                Spacer()
                Text(opciones.first { $0.valor == seleccion }?.nombre ?? "").foregroundStyle(.secondary)
            }
        }
        #else
        Picker(titulo, selection: $seleccion) {
            ForEach(opciones.indices, id: \.self) { i in Text(opciones[i].nombre).tag(opciones[i].valor) }
        }
        #endif
    }
}

/// Pantalla de elección para la tele: una fila por opción, con ✓ en la elegida; al pulsar, vuelve.
struct ListaEleccion<Valor: Hashable>: View {
    let titulo: String
    @Binding var seleccion: Valor
    let opciones: [(valor: Valor, nombre: String)]
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        List {
            ForEach(opciones.indices, id: \.self) { i in
                Button {
                    seleccion = opciones[i].valor
                    cerrar()
                } label: {
                    HStack {
                        Text(opciones[i].nombre)
                        Spacer()
                        if opciones[i].valor == seleccion {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
        }
        .navigationTitle(titulo)
    }
}

/// Separaciones que cambian en la tele (allí el botón con el foco crece y necesita aire).
enum Espacio {
    static var botones: CGFloat {
        #if os(tvOS)
        return 26
        #else
        return 8
        #endif
    }
    /// Separación entre botones gruesos (estilo Duolingo): la de siempre, o más en la tele.
    static func duo(_ normal: CGFloat) -> CGFloat {
        #if os(tvOS)
        return max(normal, 22)
        #else
        return normal
        #endif
    }
}

#if os(tvOS)
/// El botón con el foco se dibuja por encima de sus vecinos para que no le tapen el resalte.
private struct EncimaAlEnfocar: ViewModifier {
    @FocusState private var enfocado: Bool
    func body(content: Content) -> some View {
        content.focused($enfocado).zIndex(enfocado ? 1 : 0)
    }
}
#endif

extension View {
    /// Apaga visiblemente un control desactivado.
    func atenuado(_ apagado: Bool) -> some View {
        opacity(apagado ? 0.25 : 1)
    }

    /// En el Apple TV pone el botón enfocado por encima de los demás; en el resto no hace nada.
    func encimaAlEnfocar() -> some View {
        #if os(tvOS)
        modifier(EncimaAlEnfocar())
        #else
        self
        #endif
    }

    /// En el Apple TV, una zona a la que se llega con el mando desde cualquier fila o columna.
    func seccionDeFoco() -> some View {
        #if os(tvOS)
        focusSection()
        #else
        self
        #endif
    }
}

extension EnvironmentValues {
    /// Lo pone `DisposicionTablero`: desplaza su panel hasta la vista con ese id (p. ej. la respuesta del profesor).
    @Entry var desplazarPanel: (String, UnitPoint) -> Void = { _, _ in }
}

/// Coloca el tablero y el panel lateral uno al lado del otro si hay sitio, o uno encima del otro.
/// El panel se desplaza si no cabe; cuando cambia `foco`, baja hasta la vista con ese id
/// (por ejemplo, el aviso del tutor) para que sus botones queden a la vista y no bajo el menú.
struct DisposicionTablero<Tablero: View, Panel: View>: View {
    var foco: String? = nil
    @ViewBuilder var tablero: () -> Tablero
    @ViewBuilder var panel: () -> Panel

    #if os(tvOS)
    /// En la tele, mientras se juega no se ven las pestañas: el tablero ocupa todo el alto.
    /// El botón Menú (o «atrás») las vuelve a enseñar; al moverse por el tablero se ocultan otra vez.
    @State private var pestanasVisibles = false
    private var margenVertical: CGFloat { 24 }
    #else
    private var margenVertical: CGFloat { 4 }
    #endif

    private static var panelMinimo: CGFloat {
        #if os(tvOS)
        return 520
        #elseif os(macOS)
        return 320
        #else
        return 300
        #endif
    }

    var body: some View {
        GeometryReader { g in
            if g.size.width > g.size.height * 1.15 {
                // El tablero ocupa todo el alto disponible; el panel se queda con lo que sobre.
                HStack(alignment: .top, spacing: 12) {
                    tablero()
                        .frame(width: max(200, min(g.size.height - 2 * margenVertical, g.size.width - Self.panelMinimo)))
                        .seccionDeFoco()
                    panelDesplazable
                        .seccionDeFoco()
                }
                .padding(.horizontal, 4)
                .padding(.vertical, margenVertical)
            } else {
                // En vertical, el tablero ocupa todo el ancho (si queda sitio para el panel).
                VStack(spacing: 6) {
                    tablero()
                        .frame(maxWidth: .infinity)
                        .frame(height: max(200, min(g.size.width, g.size.height - 170)))
                    panelDesplazable
                }
                .padding(.horizontal, 2)
            }
        }
        #if os(tvOS)
        // En la tele el título de la pantalla se come ~150 puntos: se quita para que el tablero
        // ocupe todo el alto bajo la barra de pestañas (el botón Menú del mando sigue volviendo atrás).
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(pestanasVisibles ? .visible : .hidden, for: .tabBar)
        .ignoresSafeArea(.container, edges: pestanasVisibles ? .bottom : .vertical)
        .animation(.easeOut(duration: 0.25), value: pestanasVisibles)
        // Primera pulsación de Menú: enseñar las pestañas. Con ellas visibles, Menú hace lo de siempre.
        .onExitCommand(perform: pestanasVisibles ? nil : { pestanasVisibles = true })
        .onMoveCommand { d in if pestanasVisibles, d != .up { pestanasVisibles = false } }
        #endif
    }

    /// Relleno de arriba y abajo del panel (para que su alto mínimo sea justo lo visible).
    private static var rellenoPanel: CGFloat {
        #if os(tvOS)
        return 12 + 16
        #else
        return 16
        #endif
    }

    /// El panel ocupa al menos todo el alto visible: un `Spacer()` en el panel deja los botones abajo.
    private var panelDesplazable: some View {
        GeometryReader { geo in
        ScrollViewReader { proxy in
            ScrollView {
                panel()
                    .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - Self.rellenoPanel), alignment: .topLeading)
                    #if os(tvOS)
                    .padding(.horizontal, 18)   // aire para que el resalte del foco no se corte en los bordes
                    .padding(.top, 12)
                    #endif
                    .padding(.bottom, 16)
                    .environment(\.desplazarPanel) { id, ancla in
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(120))
                            withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(id, anchor: ancla) }
                        }
                    }
            }
            #if os(tvOS)
            .scrollClipDisabled()
            #endif
            .onChange(of: foco) { _, nuevo in
                guard let nuevo else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(120))
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(nuevo, anchor: .bottom) }
                }
            }
        }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Tarjeta de texto con fondo suave.
struct Tarjeta<Contenido: View>: View {
    var color: Color = .gray
    @ViewBuilder var contenido: () -> Contenido

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { contenido() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

extension Piece.Color {
    var codigo: String { self == .white ? "w" : "b" }
}
