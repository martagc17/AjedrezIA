import SwiftUI
import ChessKit

struct Flecha: Hashable {
    var desde: Square
    var hasta: Square
    var color: Color = .green

    init(_ uci: String, color: Color = .green) {
        let p = UCI.partes(uci)
        desde = p?.desde ?? .a1
        hasta = p?.hasta ?? .a1
        self.color = color
    }
}

enum TemaTablero: String, CaseIterable, Identifiable {
    case madera, verde, azul, blanco, gris, nogal, morado, noche
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .madera: String(localized: "Madera")
        case .verde: String(localized: "Verde torneo")
        case .azul: String(localized: "Azul")
        case .blanco: String(localized: "Blanco suave")
        case .gris: String(localized: "Gris piedra")
        case .nogal: String(localized: "Nogal oscuro")
        case .morado: String(localized: "Mármol morado")
        case .noche: String(localized: "Noche")
        }
    }
    private static func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
    var claro: Color {
        switch self {
        case .madera: Self.c(240, 217, 181)
        case .verde: Self.c(238, 238, 210)
        case .azul: Self.c(222, 227, 230)
        case .blanco: Self.c(246, 248, 249)
        case .gris: Self.c(224, 224, 224)
        case .nogal: Self.c(200, 160, 120)
        case .morado: Self.c(232, 226, 240)
        case .noche: Self.c(110, 120, 135)
        }
    }
    var oscuro: Color {
        switch self {
        case .madera: Self.c(181, 136, 99)
        case .verde: Self.c(118, 150, 86)
        case .azul: Self.c(140, 162, 173)
        case .blanco: Self.c(226, 231, 235)
        case .gris: Self.c(150, 150, 150)
        case .nogal: Self.c(120, 80, 50)
        case .morado: Self.c(150, 125, 180)
        case .noche: Self.c(60, 70, 85)
        }
    }
}

/// Juegos de piezas. Los dibujos vienen de Lichess (ver Ajustes › Créditos).
/// Cómo se mueve el foco por el tablero con el mando del Apple TV.
enum ModoMandoTV: String, CaseIterable, Identifiable {
    case direccion, orden, mezcla
    var id: String { rawValue }
    static let clave = "tablero.mandoTV"
    static let porDefecto = ModoMandoTV.direccion

    var nombre: String {
        switch self {
        case .direccion: String(localized: "Saltar por dirección")
        case .orden: String(localized: "Recorrer en orden")
        case .mezcla: String(localized: "Mezcla (pieza por dirección, destino en orden)")
        }
    }
}

/// Tamaño de las piezas dentro de la casilla (se guarda en cada dispositivo).
enum TamanoPiezas: String, CaseIterable, Identifiable {
    case pequenas, medianas, normales, grandes, muyGrandes
    var id: String { rawValue }
    static let clave = "tablero.tamanoPiezas"
    static let porDefecto = TamanoPiezas.normales

    var nombre: String {
        switch self {
        case .pequenas: String(localized: "Pequeñas")
        case .medianas: String(localized: "Medianas")
        case .normales: String(localized: "Normales")
        case .grandes: String(localized: "Grandes")
        case .muyGrandes: String(localized: "Muy grandes")
        }
    }

    /// Parte de la casilla que ocupa la pieza.
    var factor: CGFloat {
        switch self {
        case .pequenas: 0.72
        case .medianas: 0.83
        case .normales: 0.94
        case .grandes: 1.0
        case .muyGrandes: 1.08
        }
    }
}

enum JuegoPiezas: String, CaseIterable, Identifiable {
    // Redondeadas, Elegantes, Cálidas y Brillantes (Lichess, CC BY-NC-SA) se quitaron en la build 35:
    // su licencia no permite uso comercial y la app va a costar 2 €.
    case simbolos, cburnett, merida, spatial, chatgpt, gemini
    var id: String { rawValue }
    static let clave = "tablero.piezas"
    static let porDefecto = JuegoPiezas.chatgpt
    var nombre: String {
        switch self {
        case .simbolos: String(localized: "Símbolos")
        case .cburnett: String(localized: "Clásicas")
        case .merida: String(localized: "Imprenta")
        case .spatial: String(localized: "Con volumen")
        case .chatgpt: "ChatGPT"
        case .gemini: "Gemini"
        }
    }
}

/// Tablero interactivo. Se mueve tocando la pieza y luego la casilla, o arrastrando
/// (en el Apple TV, con el mando: elegir pieza y casilla).
struct TableroView: View {
    let tablero: EstadoTablero
    var blancasAbajo = true
    var ultima: String? = nil
    var flechas: [Flecha] = []
    var interactivo = true
    /// Solo se pueden mover las piezas de este color (nil = las del bando al que le toca).
    var colorJugable: Piece.Color? = nil
    var marcas: [Square: Color] = [:]
    /// En mate o ahogado, marca por qué: ✕ en las casillas a las que el rey no puede ir
    /// y flecha roja desde la pieza que da jaque.
    var explicarFinal = true
    var alMover: (String) -> Void = { _ in }

    @AppStorage("tablero.tema") private var tema = TemaTablero.madera.rawValue
    @AppStorage("tablero.coordenadas") private var coordenadas = true

    @State private var seleccion: Square?
    @State private var arrastre: (desde: Square, punto: CGPoint)?
    @State private var promocion: (desde: Square, hasta: Square)?
    @State private var mostrarPromocion = false
    #if os(tvOS)
    @FocusState private var foco: Square?
    /// Última casilla con el foco: mientras juega el rival el foco se queda ahí.
    @State private var ultimoFoco: Square?
    /// Casilla a la que se acaba de mandar el foco desde el código (para no redirigirlo otra vez).
    @State private var destinoForzado: Square?
    @AppStorage(ModoMandoTV.clave) private var modoMandoGuardado = ModoMandoTV.porDefecto.rawValue
    #endif

    private var colores: TemaTablero { TemaTablero(rawValue: tema) ?? .madera }

    var body: some View {
        GeometryReader { geo in
            let lado = min(geo.size.width, geo.size.height)
            let c = lado / 8
            let final = explicarFinal ? tablero.explicacionFinal : nil
            let todas = flechas + (final?.atacantes.map { Flecha(UCI.texto($0.square, final!.rey), color: .red) } ?? [])
            ZStack(alignment: .topLeading) {
                casillas(c)
                if let u = ultima, let p = UCI.partes(u) {
                    resalte(p.desde, c, Color.yellow.opacity(0.45))
                    resalte(p.hasta, c, Color.yellow.opacity(0.45))
                }
                ForEach(Array(marcas.keys), id: \.self) { sq in resalte(sq, c, marcas[sq]!.opacity(0.5)) }
                if tablero.enJaque, let rey = tablero.casillaRey {
                    Circle()
                        .fill(RadialGradient(colors: [.red, .red.opacity(0)], center: .center, startRadius: 0, endRadius: c * 0.6))
                        .frame(width: c, height: c)
                        .offset(origen(rey, c))
                }
                if let f = final, !f.esMate {
                    // Rey ahogado: no está en jaque, pero no puede moverse.
                    Circle()
                        .fill(RadialGradient(colors: [.orange, .orange.opacity(0)], center: .center, startRadius: 0, endRadius: c * 0.6))
                        .frame(width: c, height: c)
                        .offset(origen(f.rey, c))
                }
                if let s = seleccion {
                    // Casilla de la pieza elegida: recuadro verde (la pieza va «levantada», ver abajo).
                    Rectangle()
                        .strokeBorder(Color.green, lineWidth: max(4, c * 0.07))
                        .background(Rectangle().fill(Color.green.opacity(0.28)))
                        .frame(width: c, height: c)
                        .offset(origen(s, c))
                        .allowsHitTesting(false)
                    ForEach(tablero.destinos(desde: s), id: \.self) { d in
                        let ocupada = tablero.pieza(en: d) != nil
                        Circle()
                            .strokeBorder(Color.black.opacity(ocupada ? 0.35 : 0), lineWidth: c * 0.08)
                            .background(Circle().fill(Color.black.opacity(ocupada ? 0 : 0.22)).padding(c * 0.34))
                            .frame(width: c, height: c)
                            .offset(origen(d, c))
                    }
                }
                if coordenadas { etiquetas(c) }
                // Al arrastrar, la pieza se queda en su casilla (algo transparente) y se marca
                // con un recuadro la casilla donde se soltaría.
                if let a = arrastre, let destino = casilla(en: a.punto, c), destino != a.desde,
                   tablero.destinos(desde: a.desde).contains(destino) {
                    Rectangle()
                        .strokeBorder(Color.green.opacity(0.85), lineWidth: max(3, c * 0.08))
                        .background(Rectangle().fill(Color.green.opacity(0.18)))
                        .frame(width: c, height: c)
                        .offset(origen(destino, c))
                        .allowsHitTesting(false)
                }
                ForEach(tablero.piezas, id: \.square) { p in
                    let arrastrando = arrastre?.desde == p.square
                    // La pieza elegida flota: algo más grande, subida y con sombra debajo.
                    let elevada = seleccion == p.square && !arrastrando
                    PiezaView(pieza: p, tamano: c)
                        .scaleEffect(elevada ? 1.12 : 1)
                        .shadow(color: .black.opacity(elevada ? 0.45 : 0), radius: c * 0.06, x: 0, y: c * 0.09)
                        .offset(y: elevada ? -c * 0.1 : 0)
                        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: elevada)
                        .opacity(arrastrando ? 0.55 : 1)
                        .offset(origen(p.square, c))
                        .zIndex(elevada ? 1 : 0)
                        .allowsHitTesting(false)
                }
                ForEach(todas, id: \.self) { f in
                    FlechaView(desde: centro(f.desde, c), hasta: centro(f.hasta, c), grosor: c * 0.16)
                        .fill(f.color.opacity(0.75))
                        .allowsHitTesting(false)
                }
                // Las ✕ van encima de las flechas para que no las tapen.
                if let f = final {
                    ForEach(f.atacadas, id: \.self) { sq in
                        Image(systemName: "xmark")
                            .font(.system(size: c * 0.55, weight: .heavy))
                            .foregroundStyle(Color(red: 0.85, green: 0, blue: 0))
                            .shadow(color: .white.opacity(0.9), radius: 1.5)
                            .frame(width: c, height: c)
                            .offset(origen(sq, c))
                            .allowsHitTesting(false)
                    }
                }
                #if os(tvOS)
                rejillaTV(c)
                #endif
            }
            .frame(width: lado, height: lado)
            #if !os(tvOS)
            .contentShape(Rectangle())
            .gesture(gesto(c))
            #endif
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        // En árabe la interfaz va de derecha a izquierda, pero el tablero no se invierte.
        .environment(\.layoutDirection, .leftToRight)
        .confirmationDialog("Coronar el peón", isPresented: $mostrarPromocion, titleVisibility: .visible) {
            ForEach([Piece.Kind.queen, .rook, .bishop, .knight], id: \.self) { k in
                Button(k.nombreLocal.capitalized) {
                    if let p = promocion { alMover(UCI.texto(p.desde, p.hasta, k)) }
                    promocion = nil
                }
            }
            Button("Cancelar", role: .cancel) { promocion = nil }
        }
        .onChange(of: tablero.fen) { seleccion = nil }
    }

    // MARK: Dibujo

    private func casillas(_ c: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { fila in
                HStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { col in
                        Rectangle()
                            .fill((fila + col) % 2 == 0 ? colores.claro : colores.oscuro)
                            .frame(width: c, height: c)
                    }
                }
            }
        }
    }

    private func resalte(_ sq: Square, _ c: CGFloat, _ color: Color) -> some View {
        Rectangle().fill(color).frame(width: c, height: c).offset(origen(sq, c))
    }

    private func etiquetas(_ c: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<8, id: \.self) { i in
                let fila = blancasAbajo ? 8 - i : i + 1
                Text("\(fila)")
                    .font(.system(size: c * 0.25, weight: .bold, design: .rounded))
                    .foregroundStyle(i % 2 == 0 ? colores.oscuro : colores.claro)
                    .offset(x: c * 0.05, y: CGFloat(i) * c + c * 0.01)
                let col = blancasAbajo ? i : 7 - i
                Text(Square.File.allCases[col].rawValue)
                    .font(.system(size: c * 0.25, weight: .bold, design: .rounded))
                    .foregroundStyle(i % 2 == 0 ? colores.claro : colores.oscuro)
                    .offset(x: CGFloat(i) * c + c * 0.79, y: 7 * c + c * 0.66)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Coordenadas

    private func columnaFila(_ sq: Square) -> (col: Int, fila: Int) {
        let f = sq.file.number - 1
        let r = sq.rank.value
        return blancasAbajo ? (f, 8 - r) : (7 - f, r - 1)
    }

    private func origen(_ sq: Square, _ c: CGFloat) -> CGSize {
        let (col, fila) = columnaFila(sq)
        return CGSize(width: CGFloat(col) * c, height: CGFloat(fila) * c)
    }

    private func centro(_ sq: Square, _ c: CGFloat) -> CGPoint {
        let o = origen(sq, c)
        return CGPoint(x: o.width + c / 2, y: o.height + c / 2)
    }

    private func casilla(en p: CGPoint, _ c: CGFloat) -> Square? {
        let col = Int(floor(p.x / c)), fila = Int(floor(p.y / c))
        guard (0..<8).contains(col), (0..<8).contains(fila) else { return nil }
        let f = blancasAbajo ? col : 7 - col
        let r = blancasAbajo ? 8 - fila : fila + 1
        return Square("\(Square.File.allCases[f].rawValue)\(r)")
    }

    // MARK: Interacción

    private func puedeMover(_ sq: Square) -> Bool {
        guard interactivo, let p = tablero.pieza(en: sq), p.color == tablero.turno else { return false }
        if let c = colorJugable, c != p.color { return false }
        return !tablero.terminada
    }

    private func tocar(_ sq: Square) {
        guard interactivo else { return }
        if let s = seleccion, s != sq, tablero.destinos(desde: s).contains(sq) {
            intentar(s, sq)
        } else if puedeMover(sq) {
            seleccion = seleccion == sq ? nil : sq
        } else {
            seleccion = nil
        }
    }

    private func intentar(_ d: Square, _ h: Square) {
        seleccion = nil
        guard tablero.destinos(desde: d).contains(h) else { return }
        if tablero.esPromocion(desde: d, hasta: h) {
            promocion = (d, h)
            mostrarPromocion = true
        } else {
            alMover(UCI.texto(d, h))
        }
    }

    #if !os(tvOS)
    private func gesto(_ c: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard interactivo else { return }
                let distancia = hypot(v.translation.width, v.translation.height)
                if arrastre == nil, distancia > 6, let sq = casilla(en: v.startLocation, c), puedeMover(sq) {
                    arrastre = (sq, v.location)
                    seleccion = sq
                } else if arrastre != nil {
                    arrastre?.punto = v.location
                }
            }
            .onEnded { v in
                if let a = arrastre {
                    arrastre = nil
                    if let destino = casilla(en: v.location, c), destino != a.desde {
                        intentar(a.desde, destino)
                    }
                } else if let sq = casilla(en: v.location, c) {
                    tocar(sq)
                }
            }
    }
    #endif

    #if os(tvOS)
    // MARK: Mando del Apple TV
    // Solo se puede ir a tus piezas que tienen jugada y, con una elegida, también a sus destinos
    // (se puede cambiar de pieza en cualquier momento; pulsar la elegida la suelta). «Saltar por dirección»: las demás casillas están desactivadas y el
    // sistema salta a la más cercana. «Recorrer en orden»: el foco se redirige a la siguiente o la
    // anterior de la lista (derecha/arriba, izquierda/abajo). «Mezcla»: dirección para elegir pieza,
    // orden para el destino. Menú suelta la pieza elegida.

    private var modoMando: ModoMandoTV { ModoMandoTV(rawValue: modoMandoGuardado) ?? .porDefecto }
    private var usarOrden: Bool { modoMando == .orden || (modoMando == .mezcla && seleccion != nil) }

    private var piezasMovibles: [Square] {
        tablero.piezas.map(\.square).filter { puedeMover($0) && !tablero.destinos(desde: $0).isEmpty }
    }

    /// Tus piezas que pueden mover y, si hay una elegida, también sus destinos
    /// (se puede cambiar de pieza sin soltar la elegida).
    private var permitidas: [Square] {
        guard interactivo else { return [] }
        let piezas = piezasMovibles
        guard let s = seleccion else { return piezas }
        return piezas + tablero.destinos(desde: s).filter { !piezas.contains($0) }
    }

    private func distancia(_ a: Square, _ b: Square) -> Double {
        let (ca, fa) = columnaFila(a), (cb, fb) = columnaFila(b)
        return hypot(Double(ca - cb), Double(fa - fb))
    }

    private func cercana(a sq: Square, en lista: [Square]) -> Square? {
        lista.min { distancia($0, sq) < distancia($1, sq) }
    }

    /// De abajo arriba y de izquierda a derecha, tal como se ve el tablero.
    private func ordenadas(_ l: [Square]) -> [Square] {
        l.sorted { a, b in
            let (ca, fa) = columnaFila(a), (cb, fb) = columnaFila(b)
            return fa != fb ? fa > fb : ca < cb
        }
    }

    private func forzar(_ sq: Square) {
        destinoForzado = sq
        foco = sq
    }

    private func tocarTV(_ sq: Square) {
        let antes = seleccion
        tocar(sq)
        if let s = seleccion, s != antes {
            // Pieza elegida: el foco va al destino más cercano.
            if let d = cercana(a: s, en: tablero.destinos(desde: s)) { forzar(d) }
        } else if seleccion == nil, let a = antes, a == sq {
            forzar(a)
        }
    }

    private func casillaEn(col: Int, fila: Int) -> Square? {
        guard (0..<8).contains(col), (0..<8).contains(fila) else { return nil }
        let f = blancasAbajo ? col : 7 - col
        let r = blancasAbajo ? 8 - fila : fila + 1
        return Square("\(Square.File.allCases[f].rawValue)\(r)")
    }

    /// La casilla permitida más cercana hacia (dx, dy) en pantalla: cuenta lo que avanza
    /// en esa dirección y penaliza el doble lo que se desvía de lado.
    private func enDireccion(desde o: Square, dx: Int, dy: Int, en lista: [Square]) -> Square? {
        let (c0, f0) = columnaFila(o)
        var mejor: (sq: Square, puntos: Int)?
        for sq in lista where sq != o {
            let (c, f) = columnaFila(sq)
            let avance = dx != 0 ? (c - c0) * dx : (f - f0) * dy
            guard avance > 0 else { continue }
            let lateral = abs(dx != 0 ? f - f0 : c - c0)
            let puntos = avance + 2 * lateral
            if mejor == nil || puntos < mejor!.puntos { mejor = (sq, puntos) }
        }
        return mejor?.sq
    }

    /// Todas las casillas pueden tener el foco; aquí se manda a la que toca según el modo.
    private func redirigir(_ viejo: Square?, _ nuevo: Square?) {
        guard let nuevo else { return }
        ultimoFoco = nuevo
        if nuevo == destinoForzado { destinoForzado = nil; return }
        let lista = permitidas
        guard !lista.isEmpty else { return }
        guard let viejo else {
            // Se entra al tablero desde el panel: a la permitida más cercana.
            if !lista.contains(nuevo), let c = cercana(a: nuevo, en: lista) { forzar(c) }
            return
        }
        let (c0, f0) = columnaFila(viejo), (c1, f1) = columnaFila(nuevo)
        let dx = (c1 - c0).signum(), dy = (f1 - f0).signum()
        if usarOrden {
            let orden = ordenadas(lista)
            if let i = orden.firstIndex(of: viejo) {
                let adelante = dx > 0 || dy < 0
                let t = orden[(i + (adelante ? 1 : orden.count - 1)) % orden.count]
                if t != nuevo { forzar(t) }
            } else if let c = cercana(a: nuevo, en: lista), c != nuevo {
                forzar(c)
            }
            return
        }
        if let t = enDireccion(desde: viejo, dx: dx, dy: dy, en: lista) {
            if t != nuevo { forzar(t) }
        } else if dx > 0 {
            // Nada más a la derecha: al borde del tablero; el siguiente toque pasa al panel.
            if let borde = casillaEn(col: 7, fila: f0), borde != nuevo { forzar(borde) }
        } else {
            forzar(viejo)
        }
    }

    private func rejillaTV(_ c: CGFloat) -> some View {
        let lista = permitidas
        return VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { fila in
                HStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { col in
                        let sq = casilla(en: CGPoint(x: (CGFloat(col) + 0.5) * c, y: (CGFloat(fila) + 0.5) * c), c) ?? .a1
                        Button { tocarTV(sq) } label: { Color.clear.frame(width: c, height: c) }
                            .buttonStyle(EstiloCasillaTV(resaltar: lista.contains(sq), elegida: sq == seleccion))
                            .focused($foco, equals: sq)
                            // Mientras no te toca, solo sigue activa la casilla donde estaba el foco.
                            .disabled(lista.isEmpty && sq != ultimoFoco)
                    }
                }
            }
        }
        .onChange(of: foco) { viejo, nuevo in redirigir(viejo, nuevo) }
        .onChange(of: piezasMovibles.isEmpty) { _, vacia in
            // Vuelve a tocarte: si el foco seguía en el tablero, pasa a tu pieza más cercana.
            if !vacia, foco != nil, let u = ultimoFoco, let p = cercana(a: u, en: piezasMovibles) { forzar(p) }
        }
        .onExitCommand(perform: seleccion == nil ? nil : {
            let s = seleccion
            seleccion = nil
            if let s { forzar(s) }
        })
    }
    #endif
}

#if os(tvOS)
struct EstiloCasillaTV: ButtonStyle {
    /// Casilla a la que se puede ir (tu pieza o un destino): borde amarillo. Las demás, si
    /// tienen el foco un instante (al pasar de largo o en el borde), solo un borde tenue.
    var resaltar = true
    /// Casilla de la pieza elegida: con el foco, el borde es verde como su recuadro.
    var elegida = false

    func makeBody(configuration: Configuration) -> some View {
        Envoltura(contenido: configuration.label, resaltar: resaltar, elegida: elegida)
    }

    private struct Envoltura<Contenido: View>: View {
        let contenido: Contenido
        let resaltar: Bool
        let elegida: Bool
        @Environment(\.isFocused) private var enfocada
        private var color: Color {
            guard enfocada else { return .clear }
            if elegida { return .green }
            return resaltar ? .yellow : .white.opacity(0.35)
        }
        var body: some View {
            contenido
                .overlay(Rectangle().strokeBorder(color, lineWidth: resaltar || elegida ? 6 : 3))
                .contentShape(Rectangle())
        }
    }
}
#endif

/// Pieza dibujada con los glifos de ajedrez: las blancas, figura blanca con contorno negro.
struct PiezaView: View {
    let pieza: Piece
    let tamano: CGFloat
    /// Fuera del tablero (fichas de jugadas…) la pieza llena siempre su hueco.
    var segunAjuste = true
    @AppStorage(JuegoPiezas.clave) private var juego = JuegoPiezas.porDefecto.rawValue
    @AppStorage(TamanoPiezas.clave) private var tamanoElegido = TamanoPiezas.porDefecto.rawValue

    private var factor: CGFloat {
        segunAjuste ? (TamanoPiezas(rawValue: tamanoElegido) ?? .porDefecto).factor : 0.94
    }

    var body: some View {
        let j = JuegoPiezas(rawValue: juego) ?? .porDefecto
        if j == .simbolos {
            simbolo
        } else {
            Image("\(j.rawValue)_\(pieza.color == .white ? "w" : "b")\(letra)")
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: tamano * factor, height: tamano * factor)
                .frame(width: tamano, height: tamano)
        }
    }

    private var letra: String {
        switch pieza.kind {
        case .king: "K"
        case .queen: "Q"
        case .rook: "R"
        case .bishop: "B"
        case .knight: "N"
        case .pawn: "P"
        }
    }

    private var simbolo: some View {
        ZStack {
            if pieza.color == .white {
                Text(Glifos.relleno(pieza.kind)).foregroundStyle(.white)
                Text(Glifos.contorno(pieza.kind)).foregroundStyle(.black)
            } else {
                Text(Glifos.relleno(pieza.kind)).foregroundStyle(.black)
                    .shadow(color: .white.opacity(0.6), radius: 0.8)
            }
        }
        .font(.system(size: tamano * 0.82 * factor / 0.94))
        .frame(width: tamano, height: tamano)
        .minimumScaleFactor(0.5)
    }
}

struct FlechaView: Shape {
    let desde: CGPoint
    let hasta: CGPoint
    let grosor: CGFloat

    func path(in rect: CGRect) -> Path {
        let dx = hasta.x - desde.x, dy = hasta.y - desde.y
        let largo = max(1, hypot(dx, dy))
        let ux = dx / largo, uy = dy / largo
        let px = -uy, py = ux
        let punta = grosor * 2.4
        let finCuerpo = CGPoint(x: hasta.x - ux * punta, y: hasta.y - uy * punta)
        let w = grosor / 2
        var p = Path()
        p.move(to: CGPoint(x: desde.x + px * w, y: desde.y + py * w))
        p.addLine(to: CGPoint(x: finCuerpo.x + px * w, y: finCuerpo.y + py * w))
        p.addLine(to: CGPoint(x: finCuerpo.x + px * grosor * 1.3, y: finCuerpo.y + py * grosor * 1.3))
        p.addLine(to: hasta)
        p.addLine(to: CGPoint(x: finCuerpo.x - px * grosor * 1.3, y: finCuerpo.y - py * grosor * 1.3))
        p.addLine(to: CGPoint(x: finCuerpo.x - px * w, y: finCuerpo.y - py * w))
        p.addLine(to: CGPoint(x: desde.x - px * w, y: desde.y - py * w))
        p.closeSubpath()
        return p
    }
}

/// Barra vertical de evaluación (blancas abajo).
struct BarraEvaluacion: View {
    let evaluacion: Evaluacion?
    var blancasAbajo = true

    var body: some View {
        GeometryReader { g in
            let f = evaluacion?.fraccionBlancas ?? 0.5
            ZStack(alignment: blancasAbajo ? .bottom : .top) {
                Rectangle().fill(Color(white: 0.2))
                Rectangle().fill(Color(white: 0.95)).frame(height: g.size.height * f)
            }
            .overlay(alignment: .center) {
                Text(evaluacion?.texto ?? "")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(.gray)
                    .rotationEffect(.degrees(-90))
                    .fixedSize()
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .animation(.easeInOut(duration: 0.3), value: f)
        }
        .frame(width: 16)
    }
}
