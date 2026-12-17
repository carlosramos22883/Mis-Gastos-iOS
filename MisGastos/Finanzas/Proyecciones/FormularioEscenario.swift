import SwiftUI

// MARK: - Modelos del escenario (como lo guarda la web)

nonisolated struct DatosEscenario: Decodable {
    var modoTarjetas: String? = nil
    var perdidaRotar: Double? = nil
    var sobrante: String? = nil
    var orden: String? = nil
    var prioridad: [String]? = nil
    var meta: MetaEscenario? = nil
    var palancas: [Palanca]? = nil
}

nonisolated struct MetaEscenario: Decodable { let que: String; let mes: String }

/// Lo que cambia frente a «Si sigo igual». Campos según el tipo:
/// prestamo (mes, monto, tasa, plazo, comision?, cuota?, destino?), venta (mes, monto, descripcion?, destino?),
/// gasto / ingreso (desde, hasta?, monto, descripcion?), unico (mes, monto ±, descripcion?),
/// pagar (mes, deuda, monto? = toda), cuotas (mes, deuda, plazo, tasa?, comision?). Claves de deuda "tarjeta:ID" / "prestamo:ID".
nonisolated struct Palanca: Codable, Hashable {
    var tipo: String
    var descripcion: String? = nil
    var mes: String? = nil
    var desde: String? = nil
    var hasta: String? = nil
    var monto: Double? = nil
    var tasa: Double? = nil
    var plazo: Int? = nil
    var comision: Double? = nil
    var cuota: Double? = nil
    var destino: [String]? = nil
    var deuda: String? = nil
}

private let tiposPalanca: [(String, String)] = [
    ("prestamo", "Tomar un préstamo"), ("venta", "Vender algo"), ("gasto", "Cambiar el gasto de vida"),
    ("ingreso", "Ingreso extra (o menos ingreso) al mes"), ("unico", "Algo de una vez (aguinaldo, renta…)"),
    ("pagar", "Pagar una deuda en un mes"), ("cuotas", "Pasar una deuda a cuotas (ExtraYA, Minicuotas…)"),
]

private let mesesCortos = ["Ene", "Feb", "Mar", "Abr", "May", "Jun", "Jul", "Ago", "Sep", "Oct", "Nov", "Dic"]
private func nombreMes(_ m: String) -> String {
    guard m.count >= 7, let n = Int(m.dropFirst(5).prefix(2)), (1...12).contains(n) else { return m }
    return "\(mesesCortos[n - 1]) \(m.prefix(4))"
}

/// Meses "Y-m" desde `desde` (cuántos); si `actual` queda fuera, también va (para no perderlo al editar).
private func meses(_ desde: String, _ cuantos: Int, actual: String? = nil) -> [String] {
    let partes = desde.split(separator: "-").compactMap { Int($0) }
    var (a, m) = partes.count == 2 ? (partes[0], partes[1]) : (Calendar.current.component(.year, from: .now), Calendar.current.component(.month, from: .now))
    var lista: [String] = []
    for _ in 0..<cuantos {
        lista.append(String(format: "%04d-%02d", a, m))
        m += 1; if m > 12 { m = 1; a += 1 }
    }
    if let actual, !lista.contains(actual) { lista.insert(actual, at: 0) }
    return lista
}

/// Una línea por palanca, como en la web.
func resumenPalanca(_ p: Palanca, _ nombres: [String: String]) -> String {
    func d(_ v: Double?) -> String { Formato.dinero(v ?? 0) }
    func m(_ v: String?) -> String { v.map(nombreMes) ?? "" }
    let destinos = (p.destino ?? []).isEmpty ? "" : " → paga: " + (p.destino ?? []).map { nombres[$0] ?? $0 }.joined(separator: ", ")
    let rango = " al mes desde \(m(p.desde))" + (p.hasta.map { " hasta \(m($0))" } ?? "")
    let tasa = p.tasa.map { $0.formatted() } ?? "0"
    switch p.tipo {
    case "prestamo": return "Préstamo de \(d(p.monto)) en \(m(p.mes)) · \(tasa) % · \(p.plazo ?? 0) meses" + (p.cuota.map { " · cuota \(d($0))" } ?? "") + (p.comision.map { " · comisión \(d($0))" } ?? "") + destinos
    case "venta": return "Vender \(p.descripcion ?? "algo") por \(d(p.monto)) en \(m(p.mes))" + destinos
    case "gasto": return "Gasto de vida de \(d(p.monto))" + rango
    case "ingreso": return ((p.monto ?? 0) < 0 ? "Entra menos: " : "Ingreso extra de ") + d(abs(p.monto ?? 0)) + rango + (p.descripcion.map { " (\($0))" } ?? "")
    case "unico": return ((p.monto ?? 0) < 0 ? "Sale " : "Entra ") + d(abs(p.monto ?? 0)) + " en \(m(p.mes))" + (p.descripcion.map { " · \($0)" } ?? "")
    case "pagar": return "Pagar " + (p.monto.map { "\(d($0)) de " } ?? "todo ") + (nombres[p.deuda ?? ""] ?? p.deuda ?? "") + " en \(m(p.mes))"
    default: return "Pasar \(nombres[p.deuda ?? ""] ?? p.deuda ?? "") a \(p.plazo ?? 0) cuotas en \(m(p.mes)) · \(tasa) %" + (p.comision.map { " · comisión \(d($0))" } ?? "")
    }
}

enum ResultadoEscenario { case guardado(id: Int, nuevo: Bool), eliminado(id: Int) }

/// Escenario de una proyección (como el formulario de la web): datos generales, orden de pago, meta y palancas.
struct FormularioEscenario: View {
    let escenario: EscenarioMini?
    let mesInicio: String
    let deudas: [DeudaProyeccion]
    let alTerminar: (ResultadoEscenario) -> Void
    @Environment(\.dismiss) private var cerrar

    @State private var nombre = ""
    @State private var modoTarjetas = "intereses"
    @State private var perdidaRotar = "1"
    @State private var sobrante = "abonar"
    @State private var orden = "mas_cara"
    @State private var prioridad: [String] = []
    @State private var metaQue = ""
    @State private var metaMes = ""
    @State private var palancas: [Palanca] = []
    // La palanca que se está armando
    @State private var tipo = "prestamo"
    @State private var pDescripcion = ""
    @State private var pMes = ""
    @State private var pHasta = ""
    @State private var pMonto = ""
    @State private var pTasa = ""
    @State private var pPlazo = "60"
    @State private var pComision = ""
    @State private var pCuota = ""
    @State private var pSale = false
    @State private var pDestino: [String] = []
    @State private var pDeuda = ""
    @State private var pError: String?

    @State private var errores: [String: String] = [:]
    @State private var error: String?
    @State private var guardando = false
    @State private var borrar = false
    @State private var iniciado = false

    /// Sin la hipoteca, como en la web.
    private var sinHipoteca: [DeudaProyeccion] { deudas.filter { !$0.hipoteca } }
    private var nombres: [String: String] { Dictionary(sinHipoteca.map { ($0.clave, $0.nombre) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre del escenario", text: $nombre, prompt: Text("Ej: Préstamo BAC y vender el Kia"))
                    ErrorCampo(texto: errores["nombre"])
                    Picker("Las tarjetas…", selection: $modoTarjetas) {
                        Text("Pagan sus intereses").tag("intereses")
                        Text("Se rotan con avances").tag("rotar")
                    }
                    if modoTarjetas == "rotar" {
                        LabeledContent("% que se pierde al mes") { TextField("1", text: $perdidaRotar).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                    }
                    Picker("Cuando ya no haya tarjetas ni personas", selection: $sobrante) {
                        Text("Abonar a los préstamos").tag("abonar")
                        Text("Ahorrarlo").tag("ahorrar")
                    }
                }
                Section {
                    Picker("Lo que sobra paga primero…", selection: $orden) {
                        Text("La deuda más cara").tag("mas_cara")
                        Text("La más pequeña").tag("mas_pequena")
                        Text("El orden que yo elija").tag("personalizado")
                    }
                    if orden == "personalizado" {
                        seleccionOrdenada(titulo: "Primero estas, en este orden (luego las demás)", seleccion: $prioridad)
                        ErrorCampo(texto: errores["prioridad"])
                    }
                } footer: { Text(orden == "mas_cara" ? "Menos intereses." : orden == "mas_pequena" ? "Salen rápido." : "") }
                Section("Meta (opcional)") {
                    Picker("Quiero lograr…", selection: $metaQue) {
                        Text("Sin meta").tag("")
                        Text("Tarjetas en $0").tag("tarjetas")
                        Text("Deudas con personas pagadas").tag("personas")
                        Text("Sin deudas (menos la hipoteca)").tag("sin_deudas")
                        ForEach(sinHipoteca, id: \.clave) { Text("Pagar \($0.nombre)").tag($0.clave) }
                    }
                    if !metaQue.isEmpty {
                        Picker("Para (mes)", selection: $metaMes) {
                            Text("Elige").tag("")
                            ForEach(meses(mesInicio, 180, actual: metaMes.isEmpty ? nil : metaMes), id: \.self) { Text(nombreMes($0)).tag($0) }
                        }
                        ErrorCampo(texto: errores["meta_mes"])
                    }
                }
                Section {
                    ForEach(Array(palancas.enumerated()), id: \.offset) { i, p in
                        Text(resumenPalanca(p, nombres)).font(.subheadline)
                            .swipeActions { Button("Quitar", role: .destructive) { palancas.remove(at: i) } }
                    }
                    ErrorCampo(texto: errores["palancas"])
                } header: { Text("Palancas") } footer: {
                    Text("Lo que cambia frente a «Si sigo igual». Sin palancas, el escenario solo cambia cómo se manejan las tarjetas. Desliza una para quitarla.")
                }
                armarPalanca
                if let error, errores.isEmpty { Text(error).foregroundStyle(.red) }
                if escenario != nil {
                    Section { Button("Eliminar escenario", role: .destructive) { borrar = true } }
                }
            }
            .navigationTitle(escenario == nil ? "Nuevo escenario" : "Editar escenario")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { Task { await guardar() } }.disabled(guardando) }
            }
            .confirmationDialog("¿Eliminar este escenario?", isPresented: $borrar, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) { Task { await eliminar() } }
            } message: { Text("«\(nombre)» se borra; tus datos reales no cambian.") }
            .onAppear(perform: iniciar)
        }
    }

    private var armarPalanca: some View {
        Section("Agregar una palanca") {
            Picker("Tipo", selection: $tipo) { ForEach(tiposPalanca, id: \.0) { Text($0.1).tag($0.0) } }
            if ["venta", "ingreso", "unico"].contains(tipo) { TextField("Descripción (opcional)", text: $pDescripcion) }
            Picker(["gasto", "ingreso"].contains(tipo) ? "Desde" : "Mes", selection: $pMes) {
                ForEach(meses(mesInicio, 120, actual: pMes.isEmpty ? nil : pMes), id: \.self) { Text(nombreMes($0)).tag($0) }
            }
            if ["gasto", "ingreso"].contains(tipo) {
                Picker("Hasta (opcional)", selection: $pHasta) {
                    Text("Sin fin").tag("")
                    ForEach(meses(mesInicio, 120, actual: pHasta.isEmpty ? nil : pHasta), id: \.self) { Text(nombreMes($0)).tag($0) }
                }
            }
            if ["pagar", "cuotas"].contains(tipo) {
                Picker("Deuda", selection: $pDeuda) {
                    Text("Elige").tag("")
                    ForEach(sinHipoteca, id: \.clave) { Text("\($0.nombre) · \(Formato.dinero($0.saldo))").tag($0.clave) }
                }
            }
            if tipo != "cuotas" { CampoMonto(etiqueta: tipo == "pagar" ? "Monto (vacío = toda la deuda)" : "Monto", valor: $pMonto) }
            if ["prestamo", "cuotas"].contains(tipo) {
                LabeledContent("Tasa anual %") { TextField("0", text: $pTasa).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                LabeledContent("Plazo (meses)") { TextField("60", text: $pPlazo).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                CampoMonto(etiqueta: "Comisión (opcional)", valor: $pComision)
            }
            if tipo == "prestamo" { CampoMonto(etiqueta: "Cuota (opcional, si te la dieron)", valor: $pCuota) }
            if tipo == "unico" { Toggle("Es un gasto (sale dinero)", isOn: $pSale) }
            if tipo == "ingreso" { Toggle("Entra menos (se resta)", isOn: $pSale) }
            if ["prestamo", "venta"].contains(tipo) { seleccionOrdenada(titulo: "¿Qué deudas paga primero? (en ese orden)", seleccion: $pDestino) }
            if let pError { Text(pError).font(.caption).foregroundStyle(.red) }
            Button("Agregar palanca", systemImage: "plus.circle", action: agregar)
        }
    }

    /// Elegir varias deudas en orden: se numeran según se van marcando.
    private func seleccionOrdenada(titulo: String, seleccion: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(.subheadline.weight(.medium))
            ForEach(sinHipoteca, id: \.clave) { d in
                let i = seleccion.wrappedValue.firstIndex(of: d.clave)
                Button {
                    if let i { seleccion.wrappedValue.remove(at: i) } else { seleccion.wrappedValue.append(d.clave) }
                } label: {
                    HStack {
                        Image(systemName: i != nil ? "checkmark.circle.fill" : "circle")
                        Text((i.map { "\($0 + 1). " } ?? "") + "\(d.nombre) · \(Formato.dinero(d.saldo))").foregroundStyle(.primary)
                    }
                }.buttonStyle(.borderless)
            }
        }
    }

    private func iniciar() {
        guard !iniciado else { return }
        iniciado = true
        pMes = mesInicio
        guard let e = escenario else { return }
        let d = e.datos
        nombre = e.nombre
        modoTarjetas = d?.modoTarjetas ?? "intereses"
        perdidaRotar = (d?.perdidaRotar ?? 1).formatted(.number.grouping(.never))
        sobrante = d?.sobrante ?? "abonar"
        orden = d?.orden ?? "mas_cara"
        prioridad = d?.prioridad ?? []
        metaQue = d?.meta?.que ?? ""
        metaMes = d?.meta?.mes ?? ""
        palancas = d?.palancas ?? []
    }

    private func agregar() {
        let monto = Double(pMonto)
        let texto = pDescripcion.trimmingCharacters(in: .whitespaces)
        let desc: String? = texto.isEmpty ? nil : texto
        let firmado = monto.map { pSale ? -$0 : $0 }
        var p = Palanca(tipo: tipo)
        switch tipo {
        case "prestamo": p = Palanca(tipo: tipo, mes: pMes, monto: monto, tasa: Double(pTasa), plazo: Int(pPlazo), comision: Double(pComision), cuota: Double(pCuota), destino: pDestino.isEmpty ? nil : pDestino)
        case "venta": p = Palanca(tipo: tipo, descripcion: desc, mes: pMes, monto: monto, destino: pDestino.isEmpty ? nil : pDestino)
        case "gasto": p = Palanca(tipo: tipo, desde: pMes, hasta: pHasta.isEmpty ? nil : pHasta, monto: monto)
        case "ingreso": p = Palanca(tipo: tipo, descripcion: desc, desde: pMes, hasta: pHasta.isEmpty ? nil : pHasta, monto: firmado)
        case "unico": p = Palanca(tipo: tipo, descripcion: desc, mes: pMes, monto: firmado)
        case "pagar": p = Palanca(tipo: tipo, mes: pMes, monto: monto, deuda: pDeuda.isEmpty ? nil : pDeuda)
        default: p = Palanca(tipo: tipo, mes: pMes, tasa: Double(pTasa), plazo: Int(pPlazo), comision: Double(pComision), deuda: pDeuda.isEmpty ? nil : pDeuda)
        }
        var faltan: [String] = []
        if pMes.isEmpty { faltan.append(["gasto", "ingreso"].contains(tipo) ? "desde" : "mes") }
        if ["prestamo", "venta", "gasto", "ingreso", "unico"].contains(tipo) && (monto ?? 0) == 0 { faltan.append("monto") }
        if ["prestamo", "cuotas"].contains(tipo) && p.plazo == nil { faltan.append("plazo") }
        if ["pagar", "cuotas"].contains(tipo) && p.deuda == nil { faltan.append("deuda") }
        guard faltan.isEmpty else { pError = "Falta: \(faltan.joined(separator: ", "))."; return }
        palancas.append(p)
        pError = nil; pDescripcion = ""; pMonto = ""; pComision = ""; pCuota = ""; pDestino = []; pSale = false
    }

    private func guardar() async {
        struct Cuerpo: Encodable {
            let nombre: String; let modoTarjetas: String; let perdidaRotar: Double?; let sobrante: String
            let orden: String; let prioridad: [String]; let metaQue: String?; let metaMes: String?; let palancas: [Palanca]
        }
        var revisar: [String: String] = [:]
        let n = nombre.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { revisar["nombre"] = "Escribe el nombre del escenario." }
        if orden == "personalizado" && prioridad.isEmpty { revisar["prioridad"] = "Elige en qué orden pagar las deudas." }
        if !metaQue.isEmpty && metaMes.isEmpty { revisar["meta_mes"] = "Elige para cuándo quieres lograr la meta." }
        guard revisar.isEmpty else { errores = revisar; return }
        guardando = true; errores = [:]; error = nil
        defer { guardando = false }
        let cuerpo = Cuerpo(nombre: n, modoTarjetas: modoTarjetas, perdidaRotar: modoTarjetas == "rotar" ? Double(perdidaRotar) : nil, sobrante: sobrante,
                            orden: orden, prioridad: orden == "personalizado" ? prioridad : [], metaQue: metaQue.isEmpty ? nil : metaQue,
                            metaMes: metaQue.isEmpty ? nil : metaMes, palancas: palancas)
        do {
            let r: Envoltura<EscenarioMini> = if let e = escenario { try await API.shared.put("/proyecciones/\(e.id)", cuerpo) } else { try await API.shared.post("/proyecciones", cuerpo) }
            alTerminar(.guardado(id: r.data.id, nuevo: escenario == nil)); cerrar()
        } catch let f as FallaAPI { errores = f.campos; error = f.mensaje } catch { self.error = error.localizedDescription }
    }

    private func eliminar() async {
        guard let e = escenario else { return }
        do { try await API.shared.borrar("/proyecciones/\(e.id)"); alTerminar(.eliminado(id: e.id)); cerrar() }
        catch { self.error = error.localizedDescription }
    }
}
